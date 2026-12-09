local Config = Open77AfkConfig
local Rules = Open77AfkRules

Open77AfkActivity = {}

local activityCfg = Config.activity

local active = false
local armed = false
local clearSent = false
local armAt = 0
local armDeadline = 0
local localPlayerId = nil
local onActivityCallback = nil
local baseline = nil
local pttKey = tostring(activityCfg.defaultPttKey or "N"):upper()

local function monotonic()
    return Open77.time.monotonic()
end

local function isInputCaptured()
    if type(Open77.input) ~= "table" or type(Open77.input.isCaptured) ~= "function" then
        return false
    end
    local ok, captured = pcall(Open77.input.isCaptured)
    return ok and captured == true
end

local function isMenuOpen()
    if type(Open77.session) ~= "table" or type(Open77.session.menuState) ~= "function" then
        return false
    end
    local ok, state = pcall(Open77.session.menuState)
    return ok and type(state) == "table" and state.open == true
end

local function readAimState()
    if type(Open77.character) ~= "table" or type(Open77.character.aimState) ~= "function" then
        return nil
    end
    local ok, state = pcall(Open77.character.aimState)
    if ok and type(state) == "table" then
        return state
    end
    return nil
end

local function readVoiceStatus()
    if type(Open77.voice) ~= "table" or type(Open77.voice.status) ~= "function" then
        return nil
    end
    local ok, status = pcall(Open77.voice.status)
    if ok and type(status) == "table" then
        return status
    end
    return nil
end

local function readLocalCharSnapshot()
    local okState, state = pcall(Open77.character.state)
    if not okState or type(state) ~= "table" then
        return nil
    end

    local okArmed, armedWeapon = pcall(Open77.character.isArmed)
    local okEmoting, emoting = pcall(Open77.character.isEmoting)
    local okAnim, animClip = pcall(Open77.character.animation)

    return {
        position = state.position,
        yaw = state.yaw,
        speed = tonumber(state.speed) or 0,
        groundSpeed = tonumber(state.groundSpeed) or 0,
        crouched = state.crouched == true,
        sliding = state.sliding == true,
        vaulting = state.vaulting == true,
        grounded = state.grounded ~= false,
        inVehicle = state.inVehicle == true,
        armed = okArmed and armedWeapon == true,
        emoting = okEmoting and emoting == true,
        animation = okAnim and animClip or nil,
    }
end

local function notifyActivity(cause)
    if not active or not armed or clearSent then
        return
    end
    clearSent = true
    if type(onActivityCallback) == "function" then
        onActivityCallback(cause or "activity")
    end
end

local function captureBaseline()
    local charSnap = readLocalCharSnapshot()
    if charSnap == nil then
        return false
    end
    local aim = readAimState()
    local voice = readVoiceStatus()

    baseline = {
        position = charSnap.position,
        yaw = charSnap.yaw,
        crouched = charSnap.crouched,
        sliding = charSnap.sliding,
        vaulting = charSnap.vaulting,
        grounded = charSnap.grounded,
        inVehicle = charSnap.inVehicle,
        armed = charSnap.armed,
        emoting = charSnap.emoting,
        animation = charSnap.animation,
        aimSequence = aim and aim.stateSequence or nil,
        inputCaptured = isInputCaptured(),
        menuOpen = isMenuOpen(),
        voiceProximity = voice and voice.proximityDistance or nil,
    }
    armed = true
    return true
end

function Open77AfkActivity.refreshPttKey()
    if type(Open77) ~= "table" or type(Open77.exports) ~= "table" or type(Open77.exports.call) ~= "function" then
        return
    end
    CreateThread(function()
        local ok, promise = pcall(Open77.exports.call, "open77_voice", "getPushToTalkKey")
        if not ok or promise == nil or type(promise.await) ~= "function" then
            return
        end
        local okAwait, key = pcall(function() return promise:await() end)
        if okAwait and type(key) == "string" and key ~= "" then
            pttKey = key:upper()
        end
    end)
end

function Open77AfkActivity.isActive()
    return active
end

function Open77AfkActivity.start(playerId, callback)
    localPlayerId = tonumber(playerId)
    onActivityCallback = callback
    active = true
    armed = false
    clearSent = false
    baseline = nil

    local now = monotonic()
    armAt = now + ((tonumber(Config.armGraceMs) or 600) / 1000.0)
    armDeadline = now + ((tonumber(Config.maxCaptureWaitMs) or 1500) / 1000.0)
end

function Open77AfkActivity.stop()
    active = false
    armed = false
    clearSent = false
    baseline = nil
    onActivityCallback = nil
end

function Open77AfkActivity.tick()
    if not active or clearSent then
        return
    end

    local now = monotonic()
    if not armed then
        if now < armAt then
            return
        end
        if isInputCaptured() and now < armDeadline then
            return
        end
        captureBaseline()
        return
    end

    -- 1. Movement & character posture / state changes.
    local charSnap = readLocalCharSnapshot()
    if charSnap ~= nil then
        if charSnap.speed > activityCfg.speedThreshold or charSnap.groundSpeed > activityCfg.speedThreshold then
            notifyActivity("movement")
            return
        end
        local moved = Rules.distance3D(charSnap.position, baseline.position)
        if moved ~= nil and moved > activityCfg.moveDistanceMeters then
            notifyActivity("movement")
            return
        end
        if activityCfg.dismissOnYawChange and Rules.yawDeltaDegrees(charSnap.yaw, baseline.yaw) > activityCfg.yawThresholdDegrees then
            notifyActivity("rotation")
            return
        end
        if charSnap.crouched ~= baseline.crouched
            or charSnap.sliding ~= baseline.sliding
            or charSnap.vaulting ~= baseline.vaulting
            or charSnap.grounded ~= baseline.grounded
            or charSnap.inVehicle ~= baseline.inVehicle
            or charSnap.armed ~= baseline.armed
            or charSnap.emoting ~= baseline.emoting
            or charSnap.animation ~= baseline.animation then
            notifyActivity("posture")
            return
        end
    end

    -- 2. Aiming, firing, or weapon state sequence changes.
    local aim = readAimState()
    if aim ~= nil then
        if aim.aiming == true or aim.firing == true or (baseline.aimSequence ~= nil and aim.stateSequence ~= baseline.aimSequence) then
            notifyActivity("combat")
            return
        end
    end

    -- 3. Voice chat activity (PTT transmitting, VAD voice level, or proximity reach change).
    local voice = readVoiceStatus()
    if voice ~= nil then
        if voice.transmitting == true then
            notifyActivity("voice")
            return
        end
        if voice.voiceActivation == true and (tonumber(voice.inputLevel) or 0) > activityCfg.voiceVadLevelThreshold then
            notifyActivity("voice")
            return
        end
        if baseline.voiceProximity ~= nil and voice.proximityDistance ~= nil
            and math.abs(voice.proximityDistance - baseline.voiceProximity) > 0.05 then
            notifyActivity("voice")
            return
        end
    end

    -- 4. Menus, animation wheels, radial wheels, or any WebUI overlay capture.
    local captured = isInputCaptured()
    if captured and not baseline.inputCaptured then
        notifyActivity("ui_interaction")
        return
    elseif not captured and baseline.inputCaptured then
        baseline.inputCaptured = false
    end

    local menuOpen = isMenuOpen()
    if menuOpen and not baseline.menuOpen then
        notifyActivity("menu")
        return
    elseif not menuOpen and baseline.menuOpen then
        baseline.menuOpen = false
    end

    -- 5. Keyboard, mouse, PTT key, and gamepad inputs while gameplay owns input.
    if not captured and type(Open77.input) == "table" and type(Open77.input.isDown) == "function" then
        if pttKey ~= "" then
            local okPtt, pttDown = pcall(Open77.input.isDown, pttKey)
            if okPtt and pttDown == true then
                notifyActivity("voice")
                return
            end
        end

        for _, key in ipairs(activityCfg.movementKeys or {}) do
            local okKey, down = pcall(Open77.input.isDown, key)
            if okKey and down == true then
                notifyActivity("input")
                return
            end
        end

        for _, btn in ipairs(activityCfg.gamepadButtons or {}) do
            local okBtn, down = pcall(Open77.input.isDown, btn)
            if okBtn and down == true then
                notifyActivity("gamepad")
                return
            end
        end

        if type(Open77.input.axis) == "function" then
            local deadzone = tonumber(activityCfg.stickDeadzone) or 0.25
            for _, axisName in ipairs(activityCfg.gamepadAxes or {}) do
                local okAxis, value = pcall(Open77.input.axis, axisName)
                if okAxis and Rules.isFinite(value) and math.abs(value) > deadzone then
                    notifyActivity("gamepad")
                    return
                end
            end
        end
    end
end

-- Voice chat events
AddEventHandler("open77:voice:pushToTalkKeyChanged", function(key)
    if type(key) == "string" and key ~= "" then
        pttKey = key:upper()
    end
end)

AddEventHandler("open77:voice:talkingChanged", function(playerId, talking)
    if localPlayerId ~= nil and tonumber(playerId) == localPlayerId and talking == true then
        notifyActivity("voice")
    end
end)

AddEventHandler("open77:voice:proximityRequested", function()
    notifyActivity("voice")
end)

AddEventHandler("open77:voice:proximityChanged", function(playerId)
    if localPlayerId == nil or tonumber(playerId) == localPlayerId then
        notifyActivity("voice")
    end
end)

AddEventHandler("open77:voice:proximityModeChanged", function()
    notifyActivity("voice")
end)

-- Animations wheel & RP animations events
RegisterNetEvent("open77_animations:menu", function()
    notifyActivity("animations_wheel")
end)

AddEventHandler("onPlayerAnimationChanged", function(playerId, state)
    if localPlayerId ~= nil and tonumber(playerId) ~= localPlayerId then
        return
    end
    if type(state) == "table" and state.active == true then
        notifyActivity("animation")
    end
end)

-- Menus, context menus, chat, interactions, seating, and gunfire events
AddEventHandler("open77:menuStateChanged", function(open)
    if open == "1" or open == true then
        notifyActivity("menu")
    end
end)

AddEventHandler("open77:contextmenu:opened", function()
    notifyActivity("context_menu")
end)

AddEventHandler("open77:contextmenu:selected", function()
    notifyActivity("context_menu")
end)

AddEventHandler("open77:interaction", function()
    notifyActivity("interaction")
end)

AddEventHandler("onPlayerInteractionStarted", function()
    notifyActivity("player_interaction")
end)

AddEventHandler("onPlayerInteractionChanged", function()
    notifyActivity("player_interaction")
end)

AddEventHandler("open77:chat:open", function()
    notifyActivity("chat")
end)

AddEventHandler("open77:playerGunfire", function()
    notifyActivity("gunfire")
end)

AddEventHandler("open77:seating:state", function()
    notifyActivity("seating")
end)

local Config = Open77AfkConfig
local Rules = Open77AfkRules

local RESOURCE = GetCurrentResourceName()
local EVENT_PLAYER_CHANGED = "open77_afk:playerChanged"
local EVENT_ROSTER = "open77_afk:roster"
local EVENT_CONFIG = "open77_afk:config"
local EVENT_CLEAR = "open77_afk:clear"
local EVENT_SYNC_REQUEST = "open77_afk:syncRequest"
local EVENT_LOCAL_CHANGED = "open77_afk:changed"
local EVENT_FEATURE_CHANGED = "open77_afk:featureStateChanged"

local DEFAULTS = {
    enabled = Config.enabled ~= false,
    maxDistance = tonumber(Config.icon and Config.icon.maxDistance) or 1.0,
    icon = Rules.normalizeIcon(Config.icon and Config.icon.style, "keyboard-off"),
}

local DECLARATION = {
    enabled = {
        value = DEFAULTS.enabled,
        type = "boolean",
        apply = "live",
        label = "AFK Icons Enabled",
        group = "AFK",
        order = 1,
        description = "Master on/off toggle for /afk and overhead AFK icons.",
    },
    maxDistance = {
        value = DEFAULTS.maxDistance,
        type = "number",
        min = 0.5,
        max = 50.0,
        step = 0.25,
        unit = "m",
        apply = "live",
        label = "AFK Icon Display Radius",
        group = "AFK",
        order = 2,
        description = "Maximum player-to-player distance (metres) at which an overhead AFK icon appears.",
    },
    icon = {
        value = DEFAULTS.icon,
        type = "enum",
        choices = { "keyboard-off", "headphones-off" },
        apply = "live",
        label = "AFK Icon Style",
        group = "AFK",
        order = 3,
        description = "Overhead SVG icon rendered above AFK players.",
    },
}

local Tune = nil
if type(Open77) == "table" and type(Open77.tunables) == "table"
    and type(Open77.tunables.declare) == "function" then
    local ok, proxy = pcall(Open77.tunables.declare, DECLARATION)
    if ok then
        Tune = proxy
    else
        print(("[%s] tunables unavailable, using defaults: %s"):format(RESOURCE, tostring(proxy)))
    end
end

local fallbackConfig = {
    enabled = DEFAULTS.enabled,
    maxDistance = DEFAULTS.maxDistance,
    icon = DEFAULTS.icon,
}

local afkPlayers = {} -- [playerId] = { startedAt = number, reason = string }
local lastCommandAt = {}
local lastSyncAt = {}
local lastSuggestionAt = {}
local lastFeatureEnabled = DEFAULTS.enabled

local CHAT_SUGGESTIONS = {
    {
        command = "/" .. Config.command,
        help = "Toggle your overhead AFK icon (clears automatically when you move or interact).",
        parameters = {
            { name = "reason", help = "Optional short away note (max 48 chars)." },
        },
    },
}

local function normalizePlayerId(value)
    local id = tonumber(value)
    if id == nil or id <= 0 or id ~= math.floor(id) then
        return nil
    end
    return id
end

local function nowSeconds()
    return Open77.time.monotonic()
end

local function readConfig()
    local cfg = {
        enabled = fallbackConfig.enabled,
        maxDistance = fallbackConfig.maxDistance,
        icon = fallbackConfig.icon,
    }
    if Tune ~= nil then
        local okEnabled, vEnabled = pcall(function() return Tune.enabled end)
        if okEnabled and type(vEnabled) == "boolean" then
            cfg.enabled = vEnabled
        end
        local okDist, vDist = pcall(function() return Tune.maxDistance end)
        if okDist and Rules.isFinite(vDist) then
            cfg.maxDistance = Rules.clamp(vDist, 0.5, 50.0)
        end
        local okIcon, vIcon = pcall(function() return Tune.icon end)
        if okIcon and type(vIcon) == "string" then
            cfg.icon = Rules.normalizeIcon(vIcon, DEFAULTS.icon)
        end
    end
    return cfg
end

local function isFeatureEnabled()
    return readConfig().enabled == true
end

local function sendChat(playerId, text)
    local id = normalizePlayerId(playerId)
    if id == nil then
        print(("[%s] %s"):format(RESOURCE, tostring(text)))
        return
    end

    local message = {
        type = "system",
        author = Config.messages.author,
        text = tostring(text),
        color = Config.messages.color,
    }

    if type(Open77) == "table" and type(Open77.chat) == "table" and type(Open77.chat.send) == "function" then
        local ok = pcall(Open77.chat.send, id, message)
        if ok then return end
    end
    pcall(TriggerClientEvent, "chat:addMessage", id, message)
end

local function buildRoster()
    local list = {}
    for playerId, record in pairs(afkPlayers) do
        list[#list + 1] = {
            playerId = playerId,
            reason = record.reason,
        }
    end
    table.sort(list, function(left, right)
        return left.playerId < right.playerId
    end)
    return list
end

local function setAfk(playerId, active, reason, cause)
    local id = normalizePlayerId(playerId)
    if id == nil then
        return false, "invalid_player"
    end

    if active == true then
        if not isFeatureEnabled() then
            return false, "feature_disabled"
        end
        local cleanReason = Rules.sanitizeReason(reason, Config.maxReasonBytes)
        local existing = afkPlayers[id]
        if existing ~= nil and existing.reason == cleanReason then
            return true, cleanReason
        end

        afkPlayers[id] = {
            startedAt = nowSeconds(),
            reason = cleanReason,
        }

        TriggerClientEvent(EVENT_PLAYER_CHANGED, -1, {
            playerId = id,
            active = true,
            reason = cleanReason,
        })
        TriggerEvent(EVENT_LOCAL_CHANGED, id, true, cleanReason, cause or "command")

        if cleanReason ~= "" then
            sendChat(id, Config.messages.enabledWithReason:format(cleanReason))
        else
            sendChat(id, Config.messages.enabled)
        end
        return true, cleanReason
    end

    if afkPlayers[id] == nil then
        return false, "not_afk"
    end

    afkPlayers[id] = nil
    local clearCause = Rules.sanitizeReason(cause, 32)
    if clearCause == "" then
        clearCause = "activity"
    end

    TriggerClientEvent(EVENT_PLAYER_CHANGED, -1, {
        playerId = id,
        active = false,
        reason = "",
    })
    TriggerEvent(EVENT_LOCAL_CHANGED, id, false, "", clearCause)

    if clearCause ~= "disconnected" and clearCause ~= "resource_stopping" and clearCause ~= "feature_disabled" then
        sendChat(id, Config.messages.cleared)
    end
    return true
end

local function clearAllAfk(cause)
    local ids = {}
    for playerId in pairs(afkPlayers) do
        ids[#ids + 1] = playerId
    end
    for _, id in ipairs(ids) do
        setAfk(id, false, "", cause)
    end
end

local function pushConfig(target)
    local cfg = readConfig()
    TriggerClientEvent(EVENT_CONFIG, target, cfg)
    return cfg
end

local function syncFeatureTransition()
    local cfg = pushConfig(-1)
    if cfg.enabled ~= lastFeatureEnabled then
        lastFeatureEnabled = cfg.enabled
        if not cfg.enabled then
            clearAllAfk("feature_disabled")
        end
        TriggerEvent(EVENT_FEATURE_CHANGED, cfg.enabled)
    elseif not cfg.enabled and next(afkPlayers) ~= nil then
        clearAllAfk("feature_disabled")
    end
    return cfg.enabled
end

local function setFeatureEnabled(enabled)
    local desired = enabled == true
    fallbackConfig.enabled = desired
    if Tune ~= nil and type(Open77) == "table" and type(Open77.tunables) == "table"
        and type(Open77.tunables.set) == "function" then
        pcall(Open77.tunables.set, "enabled", desired)
    end
    syncFeatureTransition()
    return isFeatureEnabled()
end

local function toggleFeature()
    return setFeatureEnabled(not isFeatureEnabled())
end

local function clearIfPastGrace(playerId, cause)
    local id = normalizePlayerId(playerId)
    if id == nil then return end
    local record = afkPlayers[id]
    if record == nil then return end

    local graceSeconds = (tonumber(Config.armGraceMs) or 600) / 1000.0
    if nowSeconds() - record.startedAt < graceSeconds then
        return
    end
    setAfk(id, false, "", cause)
end

local function isAnimationActive(state)
    if type(state) == "table" then
        return state.active == true
    end
    if type(state) == "string" and state ~= "" then
        if type(json) == "table" and type(json.decode) == "function" then
            local ok, decoded = pcall(json.decode, state)
            if ok and type(decoded) == "table" then
                return decoded.active == true
            end
        end
        return state:find('"active"%s*:%s*true') ~= nil
    end
    return false
end

RegisterCommand(Config.command, function(player, args)
    local id = normalizePlayerId(player)
    if id == nil then
        print(("[%s] /%s is only available to an authenticated player."):format(RESOURCE, Config.command))
        return
    end

    if not isFeatureEnabled() then
        sendChat(id, Config.messages.featureDisabled)
        return
    end

    local now = nowSeconds()
    local cooldown = tonumber(Config.commandCooldownSeconds) or 0.5
    if lastCommandAt[id] ~= nil and (now - lastCommandAt[id]) < cooldown then
        return
    end
    lastCommandAt[id] = now

    local rawReason = ""
    if type(args) == "table" and #args > 0 then
        local parts = {}
        for i = 1, #args do
            parts[#parts + 1] = tostring(args[i])
        end
        rawReason = table.concat(parts, " ")
    end
    local cleanReason = Rules.sanitizeReason(rawReason, Config.maxReasonBytes)

    local current = afkPlayers[id]
    if current ~= nil and (cleanReason == "" or cleanReason == current.reason) then
        setAfk(id, false, "", "command")
        return
    end

    setAfk(id, true, cleanReason, "command")
end, false)

-- ACL-restricted operator commands for toggling the AFK feature from console/Warden/admin chat.
RegisterCommand("afk.toggle", function(player)
    local enabled = toggleFeature()
    sendChat(player, ("AFK icons %s."):format(enabled and "enabled" or "disabled"))
end, true)

RegisterCommand("afk.enable", function(player)
    setFeatureEnabled(true)
    sendChat(player, "AFK icons enabled.")
end, true)

RegisterCommand("afk.disable", function(player)
    setFeatureEnabled(false)
    sendChat(player, "AFK icons disabled.")
end, true)

RegisterNetEvent("chat:ready", function()
    local id = normalizePlayerId(source)
    if id == nil then return end

    local now = nowSeconds()
    if lastSuggestionAt[id] ~= nil and (now - lastSuggestionAt[id]) < 1.0 then
        return
    end
    lastSuggestionAt[id] = now

    if type(Open77) == "table" and type(Open77.chat) == "table" and type(Open77.chat.addSuggestions) == "function" then
        local ok = pcall(Open77.chat.addSuggestions, id, CHAT_SUGGESTIONS)
        if ok then return end
    end
    pcall(TriggerClientEvent, "chat:addSuggestions", id, CHAT_SUGGESTIONS)
end)

RegisterNetEvent(EVENT_SYNC_REQUEST, function()
    local id = normalizePlayerId(source)
    if id == nil then return end

    local now = nowSeconds()
    if lastSyncAt[id] ~= nil and (now - lastSyncAt[id]) < 1.0 then
        return
    end
    lastSyncAt[id] = now

    pushConfig(id)
    TriggerClientEvent(EVENT_ROSTER, id, buildRoster())
end)

RegisterNetEvent(EVENT_CLEAR, function(cause)
    local id = normalizePlayerId(source)
    if id == nil then return end
    if afkPlayers[id] == nil then return end

    local cleanCause = Rules.sanitizeReason(cause, 32)
    if cleanCause == "" then cleanCause = "activity" end
    setAfk(id, false, "", cleanCause)
end)

AddEventHandler("onPlayerConnected", function(playerIdStr)
    local id = normalizePlayerId(playerIdStr)
    if id == nil then return end
    pushConfig(id)
end)

AddEventHandler("onTunableChanged", function()
    syncFeatureTransition()
end)

-- Server-side automatic dismissal hooks complement the client activity monitor.
AddEventHandler("chat:message", function(playerId)
    clearIfPastGrace(playerId, "chat")
end)

AddEventHandler("onPlayerAnimationChanged", function(playerId, state)
    if isAnimationActive(state) then
        clearIfPastGrace(playerId, "animation")
    end
end)

AddEventHandler("onPlayerEnteringVehicle", function(playerId)
    clearIfPastGrace(playerId, "vehicle")
end)

AddEventHandler("onPlayerEnteredVehicle", function(playerId)
    clearIfPastGrace(playerId, "vehicle")
end)

AddEventHandler("onPlayerLeftVehicle", function(playerId)
    clearIfPastGrace(playerId, "vehicle")
end)

AddEventHandler("onPlayerWeaponChanged", function(playerId)
    clearIfPastGrace(playerId, "weapon")
end)

AddEventHandler("onPlayerLifeStateChanged", function(playerId, _revision, phase)
    if phase ~= "alive" then
        setAfk(playerId, false, "", "life_state")
    end
end)

AddEventHandler("onPlayerBucketChange", function(playerId)
    setAfk(playerId, false, "", "bucket_changed")
end)

AddEventHandler("onPlayerDisconnected", function(playerId)
    local id = normalizePlayerId(playerId)
    if id == nil then return end
    lastCommandAt[id] = nil
    lastSyncAt[id] = nil
    lastSuggestionAt[id] = nil
    setAfk(id, false, "", "disconnected")
end)

AddEventHandler("onResourceStart", function(name)
    if name ~= RESOURCE then return end
    lastFeatureEnabled = isFeatureEnabled()
    pushConfig(-1)
    if type(Open77) == "table" and type(Open77.chat) == "table" and type(Open77.chat.addSuggestions) == "function" then
        pcall(Open77.chat.addSuggestions, -1, CHAT_SUGGESTIONS)
    else
        pcall(TriggerClientEvent, "chat:addSuggestions", -1, CHAT_SUGGESTIONS)
    end
end)

AddEventHandler("onResourceStop", function(name)
    if name ~= RESOURCE then return end
    clearAllAfk("resource_stopping")
end)

-- Server local events so any server script can toggle AFK without touching exports.
AddEventHandler("open77_afk:setFeatureEnabled", function(enabled)
    setFeatureEnabled(enabled == true)
end)

AddEventHandler("open77_afk:toggleFeature", function()
    toggleFeature()
end)

exports("isAfk", function(playerId)
    local id = normalizePlayerId(playerId)
    if id == nil then return false, nil end
    local record = afkPlayers[id]
    if record == nil then return false, nil end
    return true, {
        playerId = id,
        reason = record.reason,
        startedAt = record.startedAt,
    }
end)

exports("list", function()
    return buildRoster()
end)

exports("setAfk", function(playerId, active, reason, cause)
    return setAfk(playerId, active == true, reason, cause or "export")
end)

exports("isFeatureEnabled", isFeatureEnabled)
exports("setFeatureEnabled", setFeatureEnabled)
exports("toggleFeature", toggleFeature)

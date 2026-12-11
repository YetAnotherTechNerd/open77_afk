local Config = Open77AfkConfig
local Rules = Open77AfkRules

Open77AfkPlate = {}

local iconCfg = Config.icon

local page = nil
local uiReady = false
local pageFailed = false

local runtimeCfg = {
    enabled = Config.enabled ~= false,
    maxDistance = tonumber(iconCfg.maxDistance) or 1.0,
    icon = Rules.normalizeIcon(iconCfg.style, "keyboard-off"),
}

local anchorsByPlayer = {} -- [playerId] = { handle, entity, requestedEntity, fallbackEntity, reason, offsetZ, anchorMaxDistance, occluded, blockedStrikes }
local lastSyncSignature = ""
local lastFovFactor = 1.0

local function isLocalThirdPerson()
    if type(Open77) ~= "table" or type(Open77.perspective) ~= "table" or type(Open77.perspective.state) ~= "function" then
        return false
    end
    local ok, state = pcall(Open77.perspective.state)
    if not ok or type(state) ~= "table" then
        return false
    end
    return state.mode == "tps"
end

local function readCameraView()
    if type(Open77) ~= "table" or type(Open77.camera) ~= "table" or type(Open77.camera.view) ~= "function" then
        return nil
    end
    local ok, view = pcall(Open77.camera.view)
    if not ok or type(view) ~= "table" then
        return nil
    end
    return view
end

local function readLocalPosition()
    if type(Open77) ~= "table" or type(Open77.character) ~= "table" then
        return nil
    end
    if type(Open77.character.position) == "function" then
        local ok, x, y, z = pcall(Open77.character.position)
        if ok and Rules.isFinite(x) and Rules.isFinite(y) and Rules.isFinite(z) then
            return { x = x, y = y, z = z }
        end
    end
    if type(Open77.character.state) == "function" then
        local ok, state = pcall(Open77.character.state)
        if ok and type(state) == "table" and type(state.position) == "table" then
            local p = state.position
            if Rules.isFinite(p.x) and Rules.isFinite(p.y) and Rules.isFinite(p.z) then
                return { x = p.x, y = p.y, z = p.z }
            end
        end
    end
    return nil
end

local function resolveEntityForPlayer(playerId, isLocal)
    if type(Open77) ~= "table" or type(Open77.players) ~= "table" or type(Open77.players.entity) ~= "function" then
        return nil
    end
    local ok, entity = pcall(Open77.players.entity, playerId)
    if not ok or entity == nil then
        return nil
    end
    if isLocal and (entity == 0 or entity == "0") then
        local okState, charState = pcall(Open77.character.state)
        if okState and type(charState) == "table" and charState.attached and charState.engineId ~= nil then
            return entity, charState.engineId
        end
        return nil
    end
    return entity, nil
end

local function readEntityContext(entity, isLocal)
    local stateArg = isLocal and nil or entity
    local okState, state = pcall(Open77.character.state, stateArg)
    if okState and type(state) == "table" then
        local pos = state.position
        if pos == nil and type(Open77.character.position) == "function" then
            local okPos, x, y, z = pcall(Open77.character.position, stateArg)
            if okPos and Rules.isFinite(x) and Rules.isFinite(y) and Rules.isFinite(z) then
                pos = { x = x, y = y, z = z }
            end
        end
        return {
            position = pos,
            crouched = state.crouched == true,
            inVehicle = state.inVehicle == true,
            alive = state.alive ~= false,
        }
    end

    if type(Open77.character.position) == "function" then
        local okPos, x, y, z = pcall(Open77.character.position, stateArg)
        if okPos and Rules.isFinite(x) and Rules.isFinite(y) and Rules.isFinite(z) then
            return {
                position = { x = x, y = y, z = z },
                crouched = false,
                inVehicle = false,
                alive = true,
            }
        end
    end
    return nil
end

local function isOccludedByStaticGeometry(cameraPos, targetPos, offsetZ)
    if iconCfg.occlusionEnabled ~= true or cameraPos == nil or targetPos == nil then
        return false
    end
    if type(Open77) ~= "table" or type(Open77.world) ~= "table" or type(Open77.world.raycast) ~= "function" then
        return false
    end

    local aimZ = targetPos.z + math.max(0.8, (offsetZ or 2.2) - 0.55)
    local toPos = { x = targetPos.x, y = targetPos.y, z = aimZ }
    local segLen = Rules.distance3D(cameraPos, toPos)
    if segLen == nil or segLen < 0.45 then
        return false
    end

    local ok, hitResult = pcall(Open77.world.raycast, cameraPos, toPos, {
        static = true,
        dynamic = false,
    })
    if not ok or type(hitResult) ~= "table" or hitResult.hit ~= true then
        return false
    end

    local hitDist = tonumber(hitResult.distance)
    if hitDist ~= nil and hitDist < 0.30 then
        return false
    end
    if hitDist ~= nil and hitDist >= (segLen - 0.35) then
        return false
    end
    return true
end

local function buildSyncPayload(fovFactor)
    local players = {}
    local sigParts = {
        runtimeCfg.icon,
        string.format("%.4f", fovFactor),
    }

    local ordered = {}
    for _, record in pairs(anchorsByPlayer) do
        ordered[#ordered + 1] = record
    end
    table.sort(ordered, function(a, b) return a.playerId < b.playerId end)

    for _, record in ipairs(ordered) do
        players[record.handle] = {
            playerId = record.playerId,
            reason = record.reason,
            icon = runtimeCfg.icon,
            color = iconCfg.color or "#FCEE0A",
            accent = iconCfg.accent or "#FCEE0A",
            background = iconCfg.background or "#0A1220D9",
        }
        sigParts[#sigParts + 1] = table.concat({
            record.handle,
            tostring(record.playerId),
            record.reason or "",
        }, ":")
    end

    local payload = {
        config = {
            refDistance = tonumber(iconCfg.refDistance) or 1.6,
            minDepth = tonumber(iconCfg.minDepth) or 0.5,
            minScale = tonumber(iconCfg.minScale) or 0.25,
            maxScale = tonumber(iconCfg.maxScale) or 2.5,
            fovFactor = fovFactor,
        },
        players = players,
    }

    return payload, table.concat(sigParts, "|")
end

local function pushSync(force)
    if not page or not uiReady then return end
    local payload, sig = buildSyncPayload(lastFovFactor)
    if not force and sig == lastSyncSignature then
        return
    end
    lastSyncSignature = sig
    pcall(function()
        page:send("afk:sync", payload)
    end)
end

local function pushClear()
    lastSyncSignature = ""
    if not page or not uiReady then return end
    pcall(function()
        page:send("afk:clear", {})
    end)
end

local function removeRecord(playerId)
    local record = anchorsByPlayer[playerId]
    if record == nil then return end
    anchorsByPlayer[playerId] = nil
    if type(Open77) == "table" and type(Open77.anchors) == "table" and type(Open77.anchors.remove) == "function" then
        pcall(Open77.anchors.remove, record.handle)
    end
end

local function removeAllAnchors()
    local ids = {}
    for playerId in pairs(anchorsByPlayer) do
        ids[#ids + 1] = playerId
    end
    for _, playerId in ipairs(ids) do
        removeRecord(playerId)
    end
    pushClear()
end

local function createAnchorFor(candidate, anchorMaxDistance)
    if not page then return nil end

    local function tryCreate(entityValue)
        return Open77.anchors.create({
            render = "page",
            page = page,
            entity = entityValue,
            offset = { x = 0.0, y = 0.0, z = candidate.offsetZ },
            maxDistance = anchorMaxDistance,
            minDistance = 0.0,
            visible = not candidate.occluded,
            tag = "afk." .. tostring(candidate.playerId),
        })
    end

    local ok, handle = pcall(tryCreate, candidate.entity)
    local usedEntity = candidate.entity
    if (not ok or handle == nil) and candidate.fallbackEntity ~= nil then
        ok, handle = pcall(tryCreate, candidate.fallbackEntity)
        if ok and handle ~= nil then
            usedEntity = candidate.fallbackEntity
        end
    end

    if not ok or handle == nil then
        return nil
    end

    local record = {
        playerId = candidate.playerId,
        handle = tostring(handle),
        entity = usedEntity,
        requestedEntity = candidate.entity,
        fallbackEntity = candidate.fallbackEntity,
        reason = candidate.reason,
        offsetZ = candidate.offsetZ,
        anchorMaxDistance = anchorMaxDistance,
        occluded = candidate.occluded == true,
        blockedStrikes = candidate.occluded and (tonumber(iconCfg.occlusionHideStrikes) or 2) or 0,
    }
    anchorsByPlayer[candidate.playerId] = record
    return record
end

function Open77AfkPlate.init()
    if page ~= nil or pageFailed then return end
    if type(Open77) ~= "table" or type(Open77.webui) ~= "table" or type(Open77.webui.create) ~= "function" then
        pageFailed = true
        return
    end

    local ok, created, reason = pcall(Open77.webui.create, {
        entry = "web/index.html",
        layer = "hud",
        width = 1920,
        height = 1080,
        fps = 60,
        zIndex = 635,
        transparent = true,
        visible = true,
    })
    if not ok or created == nil then
        pageFailed = true
        print(("[open77_afk] WebUI creation failed: %s"):format(tostring(reason or created)))
        return
    end

    page = created
    uiReady = false
    pcall(function()
        page:on("afk:uiReady", function()
            uiReady = true
            pushSync(true)
        end)
    end)
end

function Open77AfkPlate.applyConfig(patch)
    if type(patch) ~= "table" then return end
    if type(patch.enabled) == "boolean" then
        runtimeCfg.enabled = patch.enabled
    end
    if Rules.isFinite(patch.maxDistance) and patch.maxDistance > 0 then
        runtimeCfg.maxDistance = Rules.clamp(patch.maxDistance, 0.5, 50.0)
    end
    if type(patch.icon) == "string" then
        runtimeCfg.icon = Rules.normalizeIcon(patch.icon, iconCfg.style)
    end
    lastSyncSignature = ""
end

function Open77AfkPlate.getConfig()
    return {
        enabled = runtimeCfg.enabled,
        maxDistance = runtimeCfg.maxDistance,
        icon = runtimeCfg.icon,
    }
end

function Open77AfkPlate.hasActive()
    return next(anchorsByPlayer) ~= nil
end

function Open77AfkPlate.reconcile(afkRoster, localPlayerId, effectiveEnabled)
    if effectiveEnabled == false or runtimeCfg.enabled == false then
        if next(anchorsByPlayer) ~= nil or lastSyncSignature ~= "" then
            removeAllAnchors()
        end
        return
    end

    if page == nil then
        if not pageFailed then
            Open77AfkPlate.init()
        end
        if page == nil then return end
    end

    if type(Open77) ~= "table" or type(Open77.anchors) ~= "table" or type(Open77.anchors.create) ~= "function" then
        return
    end

    local localPos = readLocalPosition()
    local view = readCameraView()
    local cameraPos = view and view.position or nil
    if view and Rules.isFinite(view.fov) then
        lastFovFactor = Rules.computeFovFactor(view.fov, iconCfg.refFov)
    end

    local showLocal = iconCfg.showOnLocalInThirdPerson == true and isLocalThirdPerson()
    local displayRange = runtimeCfg.maxDistance
    local anchorMaxDistance = displayRange + (tonumber(iconCfg.anchorDistancePadding) or 8.0)

    local candidates = {}
    for playerId, entry in pairs(afkRoster or {}) do
        local isLocal = localPlayerId ~= nil and playerId == localPlayerId
        if not isLocal or showLocal then
            local entity, fallbackEntity = resolveEntityForPlayer(playerId, isLocal)
            if entity ~= nil then
                local ctx = readEntityContext(entity, isLocal)
                if ctx ~= nil and ctx.alive and ctx.position ~= nil then
                    local inRange, dist
                    if isLocal then
                        inRange, dist = true, 0.0
                    elseif localPos ~= nil then
                        inRange, dist = Rules.isWithinDisplayRange(localPos, ctx.position, displayRange)
                    else
                        inRange, dist = false, nil
                    end

                    if inRange then
                        local offsetZ = Rules.postureOffsetZ(ctx.crouched, ctx.inVehicle, iconCfg)
                        local occluded = (not isLocal) and isOccludedByStaticGeometry(cameraPos, ctx.position, offsetZ)
                        candidates[#candidates + 1] = {
                            playerId = playerId,
                            isLocal = isLocal,
                            entity = entity,
                            fallbackEntity = fallbackEntity,
                            reason = type(entry) == "table" and entry.reason or "",
                            offsetZ = offsetZ,
                            distance = dist or 0.0,
                            occluded = occluded,
                        }
                    end
                end
            end
        end
    end

    local selected = Rules.selectNearestPlayers(candidates, iconCfg.maxVisibleIcons)
    local keep = {}
    for _, candidate in ipairs(selected) do
        keep[candidate.playerId] = candidate
    end

    local toRemove = {}
    for playerId in pairs(anchorsByPlayer) do
        if keep[playerId] == nil then
            toRemove[#toRemove + 1] = playerId
        end
    end
    for _, playerId in ipairs(toRemove) do
        removeRecord(playerId)
    end

    local hideStrikes = tonumber(iconCfg.occlusionHideStrikes) or 2
    for _, candidate in ipairs(selected) do
        local existing = anchorsByPlayer[candidate.playerId]
        if existing == nil then
            createAnchorFor(candidate, anchorMaxDistance)
        else
            local patch = {}
            local dirty = false

            if existing.requestedEntity ~= candidate.entity and existing.fallbackEntity ~= candidate.entity then
                patch.entity = existing.entity == existing.fallbackEntity
                    and (candidate.fallbackEntity or candidate.entity) or candidate.entity
                existing.requestedEntity = candidate.entity
                existing.fallbackEntity = candidate.fallbackEntity
                existing.entity = patch.entity
                dirty = true
            end

            if math.abs(existing.offsetZ - candidate.offsetZ) > 0.01 then
                patch.offset = { x = 0.0, y = 0.0, z = candidate.offsetZ }
                existing.offsetZ = candidate.offsetZ
                dirty = true
            end

            if math.abs(existing.anchorMaxDistance - anchorMaxDistance) > 0.05 then
                patch.maxDistance = anchorMaxDistance
                existing.anchorMaxDistance = anchorMaxDistance
                dirty = true
            end

            local desiredOccluded = existing.occluded
            if candidate.occluded then
                existing.blockedStrikes = (existing.blockedStrikes or 0) + 1
                if existing.blockedStrikes >= hideStrikes then
                    desiredOccluded = true
                end
            else
                existing.blockedStrikes = 0
                desiredOccluded = false
            end

            if desiredOccluded ~= existing.occluded then
                existing.occluded = desiredOccluded
                patch.visible = not desiredOccluded
                dirty = true
            end

            existing.reason = candidate.reason

            if dirty then
                local ok, updated = pcall(Open77.anchors.update, existing.handle, patch)
                if not ok or updated == false then
                    removeRecord(candidate.playerId)
                    createAnchorFor(candidate, anchorMaxDistance)
                end
            end
        end
    end

    if next(anchorsByPlayer) == nil then
        if lastSyncSignature ~= "" then
            pushClear()
        end
    else
        pushSync(false)
    end
end

function Open77AfkPlate.updateFov()
    if next(anchorsByPlayer) == nil then
        return false
    end
    local view = readCameraView()
    if view and Rules.isFinite(view.fov) then
        local factor = Rules.computeFovFactor(view.fov, iconCfg.refFov)
        if math.abs(factor - lastFovFactor) > 0.005 then
            lastFovFactor = factor
            pushSync(false)
        end
    end
    return true
end

function Open77AfkPlate.reset()
    anchorsByPlayer = {}
    pushClear()
end

function Open77AfkPlate.clear()
    anchorsByPlayer = {}
    lastSyncSignature = ""
    if type(Open77) == "table" and type(Open77.anchors) == "table" and type(Open77.anchors.clear) == "function" then
        pcall(Open77.anchors.clear)
    end
    pushClear()
    page = nil
    uiReady = false
    pageFailed = false
end

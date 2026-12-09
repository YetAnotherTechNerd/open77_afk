local Config = Open77AfkConfig
local Rules = Open77AfkRules

Open77AfkPlate = {}

local plateCfg = Config.plate
local anchorsByPlayer = {} -- [playerId] = { handle, entity, reason, offsetZ, scale }
local anchorsById = {}     -- [handle] = record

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

local function buildPresentation(reason, scale)
    local sublabel = reason
    if type(sublabel) ~= "string" or sublabel == "" then
        sublabel = plateCfg.defaultSublabel or ""
    end
    return {
        label = plateCfg.label or "AFK",
        sublabel = sublabel,
        color = plateCfg.color or "#FCEE0A",
        accent = plateCfg.accent or "#FCEE0A",
        background = plateCfg.background or "#0A1220E6",
        scale = scale,
        progress = -1.0,
        showDistance = false,
    }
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

local function removeRecord(playerId)
    local record = anchorsByPlayer[playerId]
    if record == nil then return end
    anchorsByPlayer[playerId] = nil
    anchorsById[record.handle] = nil
    if type(Open77) == "table" and type(Open77.anchors) == "table" and type(Open77.anchors.remove) == "function" then
        pcall(Open77.anchors.remove, record.handle)
    end
end

local function createAnchorFor(candidate, fov)
    local initialDepth = candidate.distance or plateCfg.refDistance
    local initialScale = Rules.computePerspectiveScale(initialDepth, fov, plateCfg)
    local presentation = buildPresentation(candidate.reason, initialScale)

    local function tryCreate(entityValue)
        return Open77.anchors.create({
            render = "card",
            entity = entityValue,
            offset = { x = 0.0, y = 0.0, z = candidate.offsetZ },
            maxDistance = plateCfg.maxDistance,
            minDistance = 0.0,
            visible = true,
            tag = "afk." .. tostring(candidate.playerId),
            presentation = presentation,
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
        scale = initialScale,
    }
    anchorsByPlayer[candidate.playerId] = record
    anchorsById[record.handle] = record
    return record
end

function Open77AfkPlate.hasActive()
    return next(anchorsByPlayer) ~= nil
end

function Open77AfkPlate.reconcile(afkRoster, localPlayerId)
    if type(Open77) ~= "table" or type(Open77.anchors) ~= "table" or type(Open77.anchors.create) ~= "function" then
        return
    end

    local view = readCameraView()
    local cameraPos = view and view.position or nil
    local fov = view and view.fov or plateCfg.refFov
    local showLocal = plateCfg.showOnLocalInThirdPerson == true and isLocalThirdPerson()

    local candidates = {}
    for playerId, entry in pairs(afkRoster or {}) do
        local isLocal = localPlayerId ~= nil and playerId == localPlayerId
        if not isLocal or showLocal then
            local entity, fallbackEntity = resolveEntityForPlayer(playerId, isLocal)
            if entity ~= nil then
                local ctx = readEntityContext(entity, isLocal)
                if ctx ~= nil and ctx.alive then
                    local dist = Rules.distance3D(cameraPos, ctx.position)
                    if dist == nil or dist <= (plateCfg.maxDistance + 5.0) then
                        candidates[#candidates + 1] = {
                            playerId = playerId,
                            entity = entity,
                            fallbackEntity = fallbackEntity,
                            reason = type(entry) == "table" and entry.reason or "",
                            offsetZ = Rules.postureOffsetZ(ctx.crouched, ctx.inVehicle, plateCfg),
                            distance = dist or 0.0,
                        }
                    end
                end
            end
        end
    end

    local selected = Rules.selectNearestPlayers(candidates, plateCfg.maxVisiblePlates)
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

    for _, candidate in ipairs(selected) do
        local existing = anchorsByPlayer[candidate.playerId]
        if existing == nil then
            createAnchorFor(candidate, fov)
        else
            local patch = {}
            local dirty = false

            if existing.requestedEntity ~= candidate.entity and existing.fallbackEntity ~= candidate.entity then
                patch.entity = existing.entity == existing.fallbackEntity and (candidate.fallbackEntity or candidate.entity) or candidate.entity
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

            if existing.reason ~= candidate.reason then
                existing.reason = candidate.reason
                patch.presentation = buildPresentation(existing.reason, existing.scale)
                dirty = true
            end

            if dirty then
                local ok, updated = pcall(Open77.anchors.update, existing.handle, patch)
                if not ok or updated == false then
                    removeRecord(candidate.playerId)
                    createAnchorFor(candidate, fov)
                end
            end
        end
    end
end

function Open77AfkPlate.updateScales()
    if next(anchorsByPlayer) == nil then
        return false
    end
    if type(Open77) ~= "table" or type(Open77.anchors) ~= "table" then
        return false
    end

    local rows
    if type(Open77.anchors.frame) == "function" then
        local ok, result = pcall(Open77.anchors.frame)
        if ok and type(result) == "table" then
            rows = result
        end
    elseif type(Open77.anchors.list) == "function" then
        local ok, result = pcall(Open77.anchors.list)
        if ok and type(result) == "table" then
            rows = result
        end
    end

    if type(rows) ~= "table" then
        return true
    end

    local view = readCameraView()
    local fov = view and view.fov or plateCfg.refFov
    local epsilon = tonumber(plateCfg.scaleEpsilon) or 0.015

    for i = 1, #rows do
        local row = rows[i]
        local id = row and tostring(row.id) or nil
        local record = id and anchorsById[id] or nil
        if record ~= nil and row.projected == true and row.onScreen == true then
            local depth = row.depth
            if not Rules.isFinite(depth) and type(row.screen) == "table" then
                depth = row.screen.depth
            end
            if not Rules.isFinite(depth) then
                depth = row.distance
            end
            if Rules.isFinite(depth) and depth > 0 then
                local targetScale = Rules.computePerspectiveScale(depth, fov, plateCfg)
                if math.abs(targetScale - record.scale) >= epsilon then
                    record.scale = targetScale
                    pcall(Open77.anchors.update, record.handle, {
                        presentation = buildPresentation(record.reason, targetScale),
                    })
                end
            end
        end
    end

    return true
end

function Open77AfkPlate.reset()
    anchorsByPlayer = {}
    anchorsById = {}
end

function Open77AfkPlate.clear()
    anchorsByPlayer = {}
    anchorsById = {}
    if type(Open77) == "table" and type(Open77.anchors) == "table" and type(Open77.anchors.clear) == "function" then
        pcall(Open77.anchors.clear)
    end
end

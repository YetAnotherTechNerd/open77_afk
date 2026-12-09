local Config = Open77AfkConfig
local Plate = Open77AfkPlate
local Activity = Open77AfkActivity

local RESOURCE = GetCurrentResourceName()
local EVENT_PLAYER_CHANGED = "open77_afk:playerChanged"
local EVENT_ROSTER = "open77_afk:roster"
local EVENT_CLEAR = "open77_afk:clear"
local EVENT_SYNC_REQUEST = "open77_afk:syncRequest"

local running = true
local afkRoster = {} -- [playerId] = { reason = string }

local function normalizePlayerId(value)
    local id = tonumber(value)
    if id == nil or id <= 0 or id ~= math.floor(id) then
        return nil
    end
    return id
end

local function resolveLocalId()
    if type(Open77) == "table" and type(Open77.players) == "table" and type(Open77.players.localId) == "function" then
        local ok, id = pcall(Open77.players.localId)
        local normalized = ok and normalizePlayerId(id) or nil
        if normalized ~= nil then return normalized end
    end
    return nil
end

local function requestClear(cause)
    local localId = resolveLocalId()
    if localId ~= nil and afkRoster[localId] ~= nil then
        afkRoster[localId] = nil
        Plate.reconcile(afkRoster, localId)
    end
    Activity.stop()
    pcall(TriggerServerEvent, EVENT_CLEAR, tostring(cause or "activity"))
end

local function syncLocalActivity(localId)
    if localId ~= nil and afkRoster[localId] ~= nil then
        if not Activity.isActive() then
            Activity.start(localId, requestClear)
        end
    else
        if Activity.isActive() then
            Activity.stop()
        end
    end
end

RegisterNetEvent(EVENT_PLAYER_CHANGED, function(payload)
    if not running or type(payload) ~= "table" then return end
    local id = normalizePlayerId(payload.playerId)
    if id == nil then return end

    if payload.active == true then
        afkRoster[id] = { reason = tostring(payload.reason or "") }
    else
        afkRoster[id] = nil
    end

    local localId = resolveLocalId()
    Plate.reconcile(afkRoster, localId)
    if localId ~= nil and id == localId then
        syncLocalActivity(localId)
    end
end)

RegisterNetEvent(EVENT_ROSTER, function(list)
    if not running or type(list) ~= "table" then return end
    local nextRoster = {}
    for _, entry in ipairs(list) do
        if type(entry) == "table" then
            local id = normalizePlayerId(entry.playerId)
            if id ~= nil then
                nextRoster[id] = { reason = tostring(entry.reason or "") }
            end
        end
    end
    afkRoster = nextRoster

    local localId = resolveLocalId()
    Plate.reconcile(afkRoster, localId)
    syncLocalActivity(localId)
end)

AddEventHandler("onClientResourceStart", function(name)
    if name ~= RESOURCE then return end
    Activity.refreshPttKey()
    pcall(TriggerServerEvent, EVENT_SYNC_REQUEST)
end)

AddEventHandler("open77:worldReady", function()
    Plate.reset()
    Activity.stop()
    pcall(TriggerServerEvent, EVENT_SYNC_REQUEST)
end)

AddEventHandler("onClientResourceStop", function(name)
    if name ~= RESOURCE then return end
    running = false
    Activity.stop()
    Plate.clear()
end)

-- Plate reconciliation & perspective scale loop.
CreateThread(function()
    local nextReconcileAt = 0
    while running do
        local now = Open77.time.monotonic()
        if now >= nextReconcileAt then
            nextReconcileAt = now + ((tonumber(Config.plate.reconcileMs) or 250) / 1000.0)
            local localId = resolveLocalId()
            Plate.reconcile(afkRoster, localId)
        end

        local hasPlates = Plate.updateScales()
        if hasPlates then
            Wait(tonumber(Config.plate.scalePollMs) or 33)
        else
            Wait(tonumber(Config.plate.reconcileMs) or 250)
        end
    end
end)

-- Local AFK activity monitor loop (active only while the local player is AFK).
CreateThread(function()
    while running do
        if Activity.isActive() then
            Activity.tick()
            Wait(tonumber(Config.activity.pollMs) or 50)
        else
            Wait(250)
        end
    end
end)

exports("isAfk", function(playerId)
    local id = normalizePlayerId(playerId)
    if id == nil then return false, nil end
    local entry = afkRoster[id]
    if entry == nil then return false, nil end
    return true, entry.reason
end)

exports("isLocalAfk", function()
    local localId = resolveLocalId()
    if localId == nil then return false, nil end
    local entry = afkRoster[localId]
    if entry == nil then return false, nil end
    return true, entry.reason
end)

exports("list", function()
    local out = {}
    for id, entry in pairs(afkRoster) do
        out[#out + 1] = { playerId = id, reason = entry.reason }
    end
    table.sort(out, function(left, right) return left.playerId < right.playerId end)
    return out
end)

exports("clear", function(cause)
    local localId = resolveLocalId()
    if localId == nil or afkRoster[localId] == nil then
        return false, "not_afk"
    end
    requestClear(cause or "export")
    return true
end)

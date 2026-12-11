Open77AfkRules = {}

Open77AfkRules.VALID_ICONS = {
    ["keyboard-off"] = true,
    ["headphones-off"] = true,
}

function Open77AfkRules.isFinite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

function Open77AfkRules.clamp(value, low, high)
    if not Open77AfkRules.isFinite(value) then
        return low
    end
    if value < low then return low end
    if value > high then return high end
    return value
end

function Open77AfkRules.normalizeIcon(value, fallback)
    local defaultIcon = (type(fallback) == "string" and Open77AfkRules.VALID_ICONS[fallback])
        and fallback or "keyboard-off"
    if type(value) ~= "string" then
        return defaultIcon
    end
    local normalized = value:lower():match("^%s*(.-)%s*$") or ""
    if Open77AfkRules.VALID_ICONS[normalized] then
        return normalized
    end
    return defaultIcon
end

function Open77AfkRules.sanitizeReason(raw, maxBytes)
    if raw == nil then return "" end
    local text = tostring(raw):gsub("[%c]", " ")
    text = text:gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    if text == "" then return "" end

    local limit = tonumber(maxBytes) or 48
    if limit <= 0 then return "" end

    if #text > limit then
        if utf8 and type(utf8.offset) == "function" then
            local ok, boundary = pcall(utf8.offset, text, 0, limit + 1)
            if ok and boundary and boundary > 1 then
                text = text:sub(1, boundary - 1)
            else
                text = text:sub(1, limit)
            end
        else
            text = text:sub(1, limit)
        end
        text = text:match("^%s*(.-)%s*$") or ""
    end

    return text
end

function Open77AfkRules.computeFovFactor(fovDegrees, refFov)
    local targetRef = Open77AfkRules.isFinite(refFov) and refFov or 68.0
    if not Open77AfkRules.isFinite(fovDegrees) or fovDegrees <= 1.0 or fovDegrees >= 179.0 then
        return 1.0
    end
    local clampedFov = Open77AfkRules.clamp(fovDegrees, 20.0, 120.0)
    local refHalfTan = math.tan(math.rad(targetRef) * 0.5)
    local curHalfTan = math.tan(math.rad(clampedFov) * 0.5)
    if curHalfTan <= 0 then
        return 1.0
    end
    local factor = refHalfTan / curHalfTan
    return math.floor(factor * 10000 + 0.5) / 10000
end

function Open77AfkRules.computePerspectiveScale(depth, fovDegrees, iconConfig)
    local cfg = iconConfig or {}
    local minScale = tonumber(cfg.minScale) or 0.25
    local maxScale = tonumber(cfg.maxScale) or 2.5
    local refDistance = tonumber(cfg.refDistance) or 1.6
    local minDepth = tonumber(cfg.minDepth) or 0.5
    local refFov = tonumber(cfg.refFov) or 68.0

    if not Open77AfkRules.isFinite(depth) or depth <= 0 then
        return maxScale
    end

    local effectiveDepth = math.max(depth, minDepth)
    local fovFactor = Open77AfkRules.computeFovFactor(fovDegrees, refFov)

    local raw = (refDistance / effectiveDepth) * fovFactor
    local clamped = Open77AfkRules.clamp(raw, minScale, maxScale)
    return math.floor(clamped * 1000 + 0.5) / 1000
end

function Open77AfkRules.distance3D(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then
        return nil
    end
    if not Open77AfkRules.isFinite(a.x) or not Open77AfkRules.isFinite(a.y) or not Open77AfkRules.isFinite(a.z) then
        return nil
    end
    if not Open77AfkRules.isFinite(b.x) or not Open77AfkRules.isFinite(b.y) or not Open77AfkRules.isFinite(b.z) then
        return nil
    end
    local dx = a.x - b.x
    local dy = a.y - b.y
    local dz = a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function Open77AfkRules.isWithinDisplayRange(localPos, targetPos, maxDistance)
    if not Open77AfkRules.isFinite(maxDistance) or maxDistance <= 0 then
        return false, nil
    end
    local dist = Open77AfkRules.distance3D(localPos, targetPos)
    if dist == nil then
        return false, nil
    end
    return dist <= maxDistance, dist
end

function Open77AfkRules.yawDeltaDegrees(a, b)
    if not Open77AfkRules.isFinite(a) or not Open77AfkRules.isFinite(b) then
        return 0
    end
    local diff = (a - b) % 360
    if diff > 180 then
        diff = 360 - diff
    elseif diff < -180 then
        diff = diff + 360
    end
    return math.abs(diff)
end

function Open77AfkRules.postureOffsetZ(isCrouched, isInVehicle, iconConfig)
    local cfg = iconConfig or {}
    if isInVehicle == true then
        return tonumber(cfg.offsetVehicle) or 1.65
    end
    if isCrouched == true then
        return tonumber(cfg.offsetCrouched) or 1.54
    end
    return tonumber(cfg.offsetStanding) or 2.22
end

function Open77AfkRules.selectNearestPlayers(candidates, limit)
    if type(candidates) ~= "table" then return {} end
    local maxCount = tonumber(limit) or 28
    if maxCount <= 0 then return {} end

    local copy = {}
    for _, item in ipairs(candidates) do
        if type(item) == "table" and item.playerId ~= nil then
            copy[#copy + 1] = item
        end
    end

    table.sort(copy, function(left, right)
        local ld = Open77AfkRules.isFinite(left.distance) and left.distance or math.huge
        local rd = Open77AfkRules.isFinite(right.distance) and right.distance or math.huge
        if math.abs(ld - rd) > 1e-6 then
            return ld < rd
        end
        return (tonumber(left.playerId) or 0) < (tonumber(right.playerId) or 0)
    end)

    if #copy <= maxCount then
        return copy
    end

    local trimmed = {}
    for i = 1, maxCount do
        trimmed[i] = copy[i]
    end
    return trimmed
end

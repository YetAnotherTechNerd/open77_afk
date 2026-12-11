-- Standalone Lua 5.4 unit tests for Open77AfkRules and Open77AfkConfig.
-- Run with: lua tests/rules_test.lua

local function loadChunk(path)
    local chunk, err = loadfile(path)
    assert(chunk, ("failed to load %s: %s"):format(path, tostring(err)))
    chunk()
end

loadChunk("shared/config.lua")
loadChunk("shared/rules.lua")

local Rules = Open77AfkRules
local Config = Open77AfkConfig

local function assertNear(actual, expected, tolerance, label)
    local diff = math.abs(actual - expected)
    assert(diff <= tolerance, ("%s: expected %.4f +/- %.4f, got %.4f"):format(
        label, expected, tolerance, actual))
end

local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print(("[PASS] %s"):format(name))
end

test("computePerspectiveScale scales inversely with depth at reference FOV", function()
    local cfg = Config.icon
    local atRef = Rules.computePerspectiveScale(cfg.refDistance, cfg.refFov, cfg)
    local atDouble = Rules.computePerspectiveScale(cfg.refDistance * 2.0, cfg.refFov, cfg)
    local atQuad = Rules.computePerspectiveScale(cfg.refDistance * 4.0, cfg.refFov, cfg)

    assertNear(atRef, 1.0, 0.002, "scale at refDistance")
    assertNear(atDouble, 0.5, 0.002, "scale at 2x distance")
    assertNear(atQuad, 0.25, 0.002, "scale at 4x distance")
    assertNear(atDouble / atRef, 0.5, 0.002, "2x distance ratio")
end)

test("computeFovFactor and computePerspectiveScale scale proportionally with zoom FOV", function()
    local cfg = Config.icon
    assertNear(Rules.computeFovFactor(cfg.refFov, cfg.refFov), 1.0, 1e-4, "ref FOV factor")
    assertNear(Rules.computeFovFactor(0 / 0, cfg.refFov), 1.0, 1e-4, "NaN FOV fallback")

    local wide = Rules.computePerspectiveScale(3.2, 68.0, cfg)
    local zoomed = Rules.computePerspectiveScale(3.2, 34.0, cfg)
    assert(zoomed > wide, "narrower FOV must enlarge icon proportionally to character")
    local expectedRatio = math.tan(math.rad(68.0) * 0.5) / math.tan(math.rad(34.0) * 0.5)
    assertNear(zoomed / wide, expectedRatio, 0.01, "FOV proportionality ratio")
end)

test("computePerspectiveScale clamps to minScale, maxScale, and handles invalid depth", function()
    local cfg = Config.icon
    assertNear(Rules.computePerspectiveScale(0.1, cfg.refFov, cfg), cfg.maxScale, 0.001, "near clamp")
    assertNear(Rules.computePerspectiveScale(200.0, cfg.refFov, cfg), cfg.minScale, 0.001, "far clamp")
    assertNear(Rules.computePerspectiveScale(-5.0, cfg.refFov, cfg), cfg.maxScale, 0.001, "negative depth")
    assertNear(Rules.computePerspectiveScale(0 / 0, cfg.refFov, cfg), cfg.maxScale, 0.001, "NaN depth")
end)

test("isWithinDisplayRange enforces 1 m default display radius around player", function()
    local origin = { x = 10.0, y = 20.0, z = 5.0 }
    assertNear(Config.icon.maxDistance, 1.0, 1e-6, "default maxDistance is 1.0 m")

    local okSelf, dSelf = Rules.isWithinDisplayRange(origin, { x = 10.0, y = 20.0, z = 5.0 }, 1.0)
    assert(okSelf == true and dSelf == 0.0, "0 m must be in range")

    local okNear, dNear = Rules.isWithinDisplayRange(origin, { x = 10.95, y = 20.0, z = 5.0 }, 1.0)
    assert(okNear == true and math.abs(dNear - 0.95) < 1e-6, "0.95 m must be in range")

    local okEdge, dEdge = Rules.isWithinDisplayRange(origin, { x = 11.0, y = 20.0, z = 5.0 }, 1.0)
    assert(okEdge == true and math.abs(dEdge - 1.0) < 1e-6, "1.0 m boundary must be in range")

    local okOutside = Rules.isWithinDisplayRange(origin, { x = 11.01, y = 20.0, z = 5.0 }, 1.0)
    assert(okOutside == false, "1.01 m must be outside 1 m range")

    local okFar = Rules.isWithinDisplayRange(origin, { x = 12.5, y = 20.0, z = 5.0 }, 1.0)
    assert(okFar == false, "2.5 m must be outside 1 m range")

    assert(Rules.isWithinDisplayRange(nil, origin, 1.0) == false, "nil localPos rejected")
    assert(Rules.isWithinDisplayRange(origin, origin, 0) == false, "zero maxDistance rejected")
end)

test("normalizeIcon accepts keyboard-off and headphones-off and rejects unknown styles", function()
    assert(Rules.normalizeIcon("keyboard-off", "keyboard-off") == "keyboard-off")
    assert(Rules.normalizeIcon(" HEADPHONES-OFF ", "keyboard-off") == "headphones-off")
    assert(Rules.normalizeIcon("invalid-icon", "keyboard-off") == "keyboard-off")
    assert(Rules.normalizeIcon(nil, "headphones-off") == "headphones-off")
end)

test("sanitizeReason strips control characters, trims whitespace, and caps length", function()
    assert(Rules.sanitizeReason("  brb\n\tcoffee  ", 48) == "brb coffee")
    assert(Rules.sanitizeReason("", 48) == "")
    assert(Rules.sanitizeReason(nil, 48) == "")
    local long = string.rep("a", 80)
    assert(#Rules.sanitizeReason(long, 48) == 48)
end)

test("distance3D computes Euclidean distance and rejects malformed points", function()
    assertNear(Rules.distance3D({ x = 0, y = 0, z = 0 }, { x = 3, y = 4, z = 0 }), 5.0, 1e-6, "3-4-5")
    assert(Rules.distance3D(nil, { x = 0, y = 0, z = 0 }) == nil)
    assert(Rules.distance3D({ x = 0, y = 0 }, { x = 0, y = 0, z = 0 }) == nil)
end)

test("yawDeltaDegrees handles 0/360 wrap-around cleanly", function()
    assertNear(Rules.yawDeltaDegrees(355, 5), 10.0, 1e-6, "355 vs 5")
    assertNear(Rules.yawDeltaDegrees(5, 355), 10.0, 1e-6, "5 vs 355")
    assertNear(Rules.yawDeltaDegrees(10, 190), 180.0, 1e-6, "opposite")
end)

test("postureOffsetZ picks standing, crouched, or vehicle height", function()
    local cfg = Config.icon
    assertNear(Rules.postureOffsetZ(false, false, cfg), cfg.offsetStanding, 1e-6, "standing")
    assertNear(Rules.postureOffsetZ(true, false, cfg), cfg.offsetCrouched, 1e-6, "crouched")
    assertNear(Rules.postureOffsetZ(true, true, cfg), cfg.offsetVehicle, 1e-6, "vehicle wins")
end)

test("selectNearestPlayers sorts by distance then playerId and enforces quota cap", function()
    local selected = Rules.selectNearestPlayers({
        { playerId = 9, distance = 12.0 },
        { playerId = 4, distance = 5.0 },
        { playerId = 2, distance = 5.0 },
        { playerId = 7, distance = 25.0 },
    }, 3)
    assert(#selected == 3)
    assert(selected[1].playerId == 2)
    assert(selected[2].playerId == 4)
    assert(selected[3].playerId == 9)
end)

print(("All %d open77_afk rules tests passed."):format(passed))

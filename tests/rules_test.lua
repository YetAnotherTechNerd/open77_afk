-- Standalone Lua 5.4 unit tests for Open77AfkRules and Open77AfkConfig.
-- Run with: lua open77_afk/tests/rules_test.lua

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
    local cfg = Config.plate
    local atRef = Rules.computePerspectiveScale(5.0, cfg.refFov, cfg)
    local atDouble = Rules.computePerspectiveScale(10.0, cfg.refFov, cfg)
    local atQuad = Rules.computePerspectiveScale(20.0, cfg.refFov, cfg)

    assertNear(atRef, 1.0, 0.002, "scale at refDistance")
    assertNear(atDouble, 0.5, 0.002, "scale at 2x distance")
    assertNear(atQuad, 0.25, 0.002, "scale at 4x distance")
    assertNear(atDouble / atRef, 0.5, 0.002, "2x distance ratio")
end)

test("computePerspectiveScale scales proportionally with camera zoom FOV", function()
    local cfg = Config.plate
    local wide = Rules.computePerspectiveScale(10.0, 68.0, cfg)
    local zoomed = Rules.computePerspectiveScale(10.0, 34.0, cfg)
    assert(zoomed > wide, "narrower FOV must enlarge plate proportionally to character")
    local expectedRatio = math.tan(math.rad(68.0) * 0.5) / math.tan(math.rad(34.0) * 0.5)
    assertNear(zoomed / wide, expectedRatio, 0.01, "FOV proportionality ratio")
end)

test("computePerspectiveScale clamps to minScale, maxScale, and handles invalid depth", function()
    local cfg = Config.plate
    assertNear(Rules.computePerspectiveScale(0.2, cfg.refFov, cfg), cfg.maxScale, 0.001, "near clamp")
    assertNear(Rules.computePerspectiveScale(200.0, cfg.refFov, cfg), cfg.minScale, 0.001, "far clamp")
    assertNear(Rules.computePerspectiveScale(-5.0, cfg.refFov, cfg), cfg.maxScale, 0.001, "negative depth")
    assertNear(Rules.computePerspectiveScale(0 / 0, cfg.refFov, cfg), cfg.maxScale, 0.001, "NaN depth")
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
    local cfg = Config.plate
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

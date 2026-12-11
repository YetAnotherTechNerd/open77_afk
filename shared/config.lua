Open77AfkConfig = {
    enabled = true,
    persistClientToggle = true,
    kvpEnabledKey = "afk.enabled",

    command = "afk",
    maxReasonBytes = 48,
    commandCooldownSeconds = 0.5,
    armGraceMs = 600,
    maxCaptureWaitMs = 1500,

    icon = {
        style = "keyboard-off", -- "keyboard-off" or "headphones-off"
        color = "#FCEE0A",
        accent = "#FCEE0A",
        background = "#0A1220D9",
        maxDistance = 1.0, -- Display radius around the player (metres)
        anchorDistancePadding = 8.0,
        refDistance = 1.6,
        minDepth = 0.5,
        refFov = 68.0,
        minScale = 0.25,
        maxScale = 2.5,
        offsetStanding = 2.22,
        offsetCrouched = 1.54,
        offsetVehicle = 1.65,
        maxVisibleIcons = 28,
        reconcileMs = 100,
        fovPollMs = 100,
        occlusionEnabled = true,
        occlusionHideStrikes = 2,
        showOnLocalInThirdPerson = true,
    },

    activity = {
        pollMs = 50,
        moveDistanceMeters = 0.18,
        speedThreshold = 0.08,
        dismissOnYawChange = true,
        yawThresholdDegrees = 18.0,
        stickDeadzone = 0.25,
        voiceVadLevelThreshold = 0.12,
        defaultPttKey = "N",
        movementKeys = {
            "W", "A", "S", "D", "UP", "DOWN", "LEFT", "RIGHT",
            "SPACE", "SHIFT", "CTRL", "C", "F", "R", "E", "Q",
            "G", "V", "X", "TAB", "MOUSE1", "MOUSE2",
        },
        gamepadButtons = {
            "padA", "padB", "padX", "padY",
            "padLB", "padRB",
            "padUp", "padDown", "padLeft", "padRight",
        },
        gamepadAxes = {
            "padLeftStickX", "padLeftStickY",
            "padRightStickX", "padRightStickY",
            "padLeftTrigger", "padRightTrigger",
        },
    },

    messages = {
        enabled = "You are now AFK. Move or interact to clear your status.",
        enabledWithReason = "You are now AFK (%s). Move or interact to clear your status.",
        cleared = "You are no longer AFK.",
        featureDisabled = "AFK mode is currently disabled on this server.",
        author = "AFK",
        color = { 252, 238, 10 },
    },
}

-- Keep backwards-compatible alias for callers inspecting Open77AfkConfig.plate
Open77AfkConfig.plate = Open77AfkConfig.icon

# open77_afk

Overhead AFK status icon resource for **OPEN//77** (*Cyberpunk 2077* multiplayer).

## Features

- **`/afk [reason]` command** with chat auto-complete suggestion: toggles an overhead AFK icon above the player's character (with an optional short caption when a reason is provided).
- **Overhead away-from-keyboard SVG icon** (`keyboard-off` by default, or `headphones-off`):
  - Rendered on a transparent HUD WebUI layer driven natively per frame by `Open77.anchors` (`render = "page"`).
  - Scales proportionally with camera distance and zoom FOV (`1 / (depth * tan(fov / 2))`) so it grows and shrinks with the character model.
  - Adjusts height for standing, crouching, and vehicles, and hides behind static world geometry (`Open77.world.raycast`).
- **1 m proximity display radius**: when enabled, AFK icons start appearing once you are within **1.0 m** of an AFK player (measured character-to-character, never farther), working accurately in both first-person and third-person.
- **Pluggable on/off toggle**: can be toggled live by the server team from Warden tunables, server scripts/exports, ACL-restricted console/admin commands, or any client HUD/settings/radial menu.
- **Automatic dismissal on activity or interactions**:
  - **Movement & posture**: walking, sprinting, jumping, crouching, sliding, vaulting, turning (`yaw`), or entering/exiting a vehicle.
  - **Voice chat**: push-to-talk key (synced with `open77_voice`), active voice transmission (`Open77.voice.status().transmitting`), voice activation (`VAD`), or proximity reach changes.
  - **Animations wheel & emotes**: `/anim` menu (`open77_animations:menu`), starting an animation/emote (`onPlayerAnimationChanged`), or opening any custom radial/wheel WebUI (`Open77.input.isCaptured()`).
  - **In-game UI & interactions**: pause/vanilla menus (`open77:menuStateChanged`, `Open77.session.menuState()`), context menus (`open77:contextmenu:opened`), world/player interactions (`open77:interaction`, `onPlayerInteractionStarted`), text chat (`open77:chat:open`, `chat:message`), aiming/firing/weapon changes (`aimState`, `onPlayerWeaponChanged`), and keyboard/mouse/gamepad inputs.
- **Zero conflict with nameplate resources**: uses `Open77.anchors` + its own WebUI HUD overlay rather than `Open77.nameplates.set`, so it works cleanly alongside `open77_nameplates`, `rp_identity`, `rp_jobs`, `rp_admin`, and `rp_gangs`.

## Installation

1. Copy the `open77_afk` folder into your Open77 server's `resources/` directory (or clone it directly into `resources/open77_afk`).
2. Add `"open77_afk"` to `resources` (or `ensure` list) in your `server.jsonc` (`auto_start true` is enabled in `open77.lua`).

## Usage

- `/afk` — Enable or toggle off your overhead AFK icon.
- `/afk Coffee` — Enable your overhead AFK icon with a short away note below the icon (up to 48 bytes).
- Move, speak on voice chat, open the animations wheel, open chat/menus, draw/aim a weapon, or interact with the world to automatically clear your AFK status.

## Wiring the On/Off Toggle (Server & Client)

The server team can place the toggle wherever they want:

### 1. Warden Admin Panel (Live Tunables)
`open77_afk` declares a `"AFK"` tunable group automatically:
- `enabled` (`boolean`, default `true`) — Master server on/off switch.
- `maxDistance` (`number`, default `1.0` m, range `0.5`–`50.0` m) — Display radius around the player.
- `icon` (`"keyboard-off"` or `"headphones-off"`, default `"keyboard-off"`) — Overhead icon style.

Console / Warden commands (ACL-restricted):
- `afk.toggle`
- `afk.enable`
- `afk.disable`

### 2. From Any Server Script (Admin Menu / Gamemode)
```lua
-- Toggle or set the server-wide AFK feature:
local nowEnabled = exports.open77_afk:toggleFeature()
exports.open77_afk:setFeatureEnabled(false)
local enabled = exports.open77_afk:isFeatureEnabled()

-- Or via local server events:
TriggerEvent("open77_afk:setFeatureEnabled", false)
TriggerEvent("open77_afk:toggleFeature")
```

### 3. From Any Client UI (Pause/Settings Tab, HUD, Radial Wheel)
The client toggle is persisted per-server in `Open77.kvp` (`afk.enabled`):
```lua
-- Toggle AFK icon visibility for the local player:
local nowEnabled = exports.open77_afk:toggle()
exports.open77_afk:setEnabled(true) -- or { persist = false } for temporary override

-- Read current state for a checkbox/switch UI:
local state = exports.open77_afk:getToggleState()
-- state = { enabled, localEnabled, featureEnabled, maxDistance, icon }

-- Or wire directly with local client events:
TriggerEvent("open77_afk:toggle")
TriggerEvent("open77_afk:setEnabled", false)

AddEventHandler("open77_afk:toggleChanged", function(state)
    -- Update your settings UI toggle state
end)
```

## Configuration

Edit `shared/config.lua` (`Open77AfkConfig`) to change defaults:

- `enabled`, `persistClientToggle`, `kvpEnabledKey`
- `icon.style` (`"keyboard-off"` or `"headphones-off"`), `icon.color`, `icon.accent`, `icon.background`
- `icon.maxDistance` (`1.0` m), `icon.refDistance`, `icon.minScale`, `icon.maxScale`, `icon.showOnLocalInThirdPerson`
- `icon.offsetStanding`, `icon.offsetCrouched`, `icon.offsetVehicle`, `icon.occlusionEnabled`
- `armGraceMs`, `activity.moveDistanceMeters`, `activity.yawThresholdDegrees`, `activity.voiceVadLevelThreshold`

## Exports & Events Reference

### Server Exports (`exports.open77_afk`)
- `isAfk(playerId)` -> `boolean, { playerId, reason, startedAt } | nil`
- `list()` -> `{ { playerId = number, reason = string }, ... }`
- `setAfk(playerId, active, reason?, cause?)` -> `boolean, reasonOrError`
- `isFeatureEnabled()` -> `boolean`
- `setFeatureEnabled(enabled)` -> `boolean`
- `toggleFeature()` -> `boolean`

### Server Local Events
- `open77_afk:changed` (`playerId, active, reason, cause`)
- `open77_afk:featureStateChanged` (`enabled`)
- `open77_afk:setFeatureEnabled` (`enabled`)
- `open77_afk:toggleFeature`

### Client Exports (`exports.open77_afk`)
- `isAfk(playerId)` -> `boolean, reason | nil`
- `isLocalAfk()` -> `boolean, reason | nil`
- `list()` -> `{ { playerId = number, reason = string }, ... }`
- `clear(cause?)` -> `boolean, error?`
- `setEnabled(enabled, options?)` -> `boolean`
- `isEnabled()` -> `boolean` (effective: `featureEnabled and localEnabled`)
- `isLocalEnabled()` -> `boolean`
- `isFeatureEnabled()` -> `boolean`
- `toggle(options?)` -> `boolean`
- `getToggleState()` -> `{ enabled, localEnabled, featureEnabled, maxDistance, icon }`

### Client Local Events
- `open77_afk:setEnabled` (`enabled`)
- `open77_afk:toggle`
- `open77_afk:toggleChanged` (`state`)

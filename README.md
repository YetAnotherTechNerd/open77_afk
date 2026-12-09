# open77_afk

Overhead AFK status resource for **OPEN//77** (*Cyberpunk 2077* multiplayer).

## Features

- **`/afk [reason]` command** with chat auto-complete suggestion: toggles an overhead `AFK` plate (with optional short reason) above the player's character.
- **Distance-proportional overhead plate**: rendered natively with `Open77.anchors` (`render = "card"`) anchored to the player's streamed entity, hidden behind static world geometry, adjusted for standing/crouching/vehicle posture, and scaled proportionally to distance and camera FOV (`1 / (depth * tan(fov / 2))`) so the plate shrinks and grows with the character model.
- **Automatic dismissal on activity or interactions**:
  - **Movement & posture**: walking, sprinting, jumping, crouching, sliding, vaulting, turning (`yaw`), or entering/exiting a vehicle.
  - **Voice chat**: push-to-talk key (synced with `open77_voice`), active voice transmission (`Open77.voice.status().transmitting`), voice activation (`VAD`), or proximity reach changes.
  - **Animations wheel & emotes**: `/anim` menu (`open77_animations:menu`), starting an animation/emote (`onPlayerAnimationChanged`), or opening any custom radial/wheel WebUI (`Open77.input.isCaptured()`).
  - **In-game UI & interactions**: pause/vanilla menus (`open77:menuStateChanged`, `Open77.session.menuState()`), context menus (`open77:contextmenu:opened`), world/player interactions (`open77:interaction`, `onPlayerInteractionStarted`), text chat (`open77:chat:open`, `chat:message`), aiming/firing/weapon changes (`aimState`, `onPlayerWeaponChanged`), and keyboard/mouse/gamepad inputs.
- **Zero conflict with nameplate resources**: uses `Open77.anchors` rather than `Open77.nameplates.set`, so it works cleanly alongside `open77_nameplates`, `rp_identity`, `rp_jobs`, `rp_admin`, and `rp_gangs`, and can also display over the local player in third-person.

## Installation

1. Copy the `open77_afk` folder into your Open77 server's `resources/` directory.
2. Add `"open77_afk"` to `resources` (or `ensure` list) in your `server.jsonc` (note: `auto_start true` is enabled in `open77.lua`).
3. Ensure the server/client runs on an Open77 build supporting `Open77.anchors` native `"card"` rendering (`2.31.0+op77.7` / `2.31.13+op77.83+` for `frame()`).

## Usage

- `/afk` — Enable or toggle off your overhead `AFK` plate.
- `/afk Getting coffee` — Enable your overhead `AFK` plate with a short sublabel (up to 48 bytes).
- Move, speak on voice chat, open the animations wheel, open chat/menus, draw/aim a weapon, or interact with the world to automatically clear your AFK status.

## Configuration

Edit `shared/config.lua` (`Open77AfkConfig`) to tune:

- `plate.label`, `plate.color`, `plate.accent`, `plate.background`
- `plate.maxDistance`, `plate.refDistance`, `plate.minScale`, `plate.maxScale`, `plate.showOnLocalInThirdPerson`
- `plate.offsetStanding`, `plate.offsetCrouched`, `plate.offsetVehicle`
- `armGraceMs` (grace window after `/afk` before dismissal checks arm)
- `activity.moveDistanceMeters`, `activity.yawThresholdDegrees`, `activity.voiceVadLevelThreshold`

## Exports & Events

### Server Exports (`exports.open77_afk`)
- `isAfk(playerId)` -> `boolean, { playerId, reason, startedAt } | nil`
- `list()` -> `{ { playerId = number, reason = string }, ... }`
- `setAfk(playerId, active, reason?, cause?)` -> `boolean, reasonOrError`

### Server Local Event
- `open77_afk:changed` (`playerId, active, reason, cause`)

### Client Exports (`exports.open77_afk`)
- `isAfk(playerId)` -> `boolean, reason | nil`
- `isLocalAfk()` -> `boolean, reason | nil`
- `list()` -> `{ { playerId = number, reason = string }, ... }`
- `clear(cause?)` -> `boolean, error?`

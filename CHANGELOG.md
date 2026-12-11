# Changelog

All notable changes to **open77_afk** are documented in this file.

## [1.1.0] - 2026-12-11

### Changed
- **Overhead AFK Icon**: Replaced the `"AFK"` text plate with a crisp inline SVG away-from-keyboard icon (`keyboard-off` by default, `headphones-off` optional) rendered on a transparent WebUI HUD surface driven per frame by `Open77.anchors` (`render = "page"`), with perspective scaling proportional to depth and camera FOV (`1 / (depth * tan(fov / 2))`). Optional `/afk <reason>` text renders as a compact caption beneath the icon only when supplied.
- **1 m Proximity Radius**: Set default AFK icon display radius to `1.0` m around the player (character-to-character distance via `Open77AfkRules.isWithinDisplayRange`) so AFK icons appear only when close, working accurately in both first-person and third-person.

### Added
- **Pluggable Server & Client On/Off Toggles**:
  - Live Warden tunables (`Open77.tunables.declare` group `"AFK"`): `enabled`, `maxDistance`, and `icon`.
  - ACL-restricted operator commands: `afk.toggle`, `afk.enable`, `afk.disable`.
  - Server exports & events: `isFeatureEnabled`, `setFeatureEnabled`, `toggleFeature`, `open77_afk:setFeatureEnabled`, `open77_afk:toggleFeature`, and `open77_afk:featureStateChanged`.
  - Client exports & events: `setEnabled`, `toggle`, `isEnabled`, `isLocalEnabled`, `isFeatureEnabled`, `getToggleState`, `open77_afk:setEnabled`, `open77_afk:toggle`, and `open77_afk:toggleChanged`, persisted per-server via `Open77.kvp` (`afk.enabled`).
- **Static-Geometry Wall Occlusion**: Added `Open77.world.raycast` (`world.query` permission) occlusion checks with anti-flicker strike hysteresis so icons behind walls or floors stay hidden.
- **Tests**: Expanded `tests/rules_test.lua` to 10 unit tests covering `isWithinDisplayRange`, `normalizeIcon`, `computeFovFactor`, and close-range perspective scaling.

## [1.0.0] - 2026-12-09

### Added
- Initial release of `open77_afk`:
  - `/afk [reason]` chat command with auto-complete suggestion and server-authoritative AFK roster sync.
  - Distance-proportional overhead AFK plate anchored to streamed player entities (including third-person self-view) and posture-aware Z offsets.
  - Automatic dismissal on movement, posture/yaw changes, voice chat (PTT/VAD/proximity), animations wheel/emotes, menus, context menus, chat, weapon aim/fire, vehicles, and world/player interactions.
  - Server and client exports (`isAfk`, `list`, `setAfk`, `isLocalAfk`, `clear`) and Lua 5.4 unit tests.

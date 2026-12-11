resource "open77_afk"
version "1.1.0"
open77_version ">=0.0.1"
auto_start true
reload_policy "transactional"

shared_script "shared/config.lua"
shared_script "shared/rules.lua"

server_script "server/main.lua"

client_script "client/plate.lua"
client_script "client/activity.lua"
client_script "client/main.lua"

web_ui_page "web/index.html"
web_ui_auto_create false
web_files { "web/**" }

permissions {
    "network.events",
    "input.actions",
    "voice.client",
    "player.aim.read",
    "session.menus",
    "world.query",
}

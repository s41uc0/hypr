-- Hyprland config (Lua), ported from Raine's i3 config.
-- Lives in the hypr repo; ~/.config/hypr links here, so changes (also the ones
-- `hypr-ai` makes) show up as a git diff.
-- Press SUPER+A, describe a change in plain words, Claude applies it.

---------------------------------------------------------------- variables
local mod        = "SUPER"
local alt        = "ALT"
-- the terminal: SUPER+Return and the SUPER+A tile (exported below as TERMINAL)
local terminal   = "kitty"
-- Quickshell lock screen (quickshell-lock/, its own process, so the main shell cannot unlock it); plain hyprlock if it is down
local lock       = "qs -p $HOME/.config/hypr/quickshell-lock ipc call lock lock || hyprlock"
local screenshot = 'grim -g "$(slurp)" - | wl-copy -t image/png'

hl.env("HYPRCURSOR_SIZE", "18")
hl.env("XCURSOR_SIZE", "18")
hl.env("KITTY_CONFIG_DIRECTORY", os.getenv("HOME") .. "/.config/hypr/kitty")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("QS_ICON_THEME", "Papirus-Dark") -- Quickshell's icon lookups (bar tray, launcher); the dark variant matches the Nord palette
hl.env("TERMINAL", terminal)
hl.env("SSH_AUTH_SOCK", os.getenv("HOME") .. "/.bitwarden-ssh-agent.sock") -- Bitwarden SSH agent for every app in the session

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
-- the screen a cast window goes to (cast.py): out of the pointer's reach, also after a reload
hl.monitor({ output = "cast-window", mode = "1920x1080@60", position = "0x20000", scale = 1.5 })
hl.workspace_rule({ workspace = "name:cast", monitor = "cast-window", default = true })

-- xwayland apps render at 1x and the app scales itself, instead of being upscaled blurry (onlyoffice: omni)
hl.config({ xwayland = { force_zero_scaling = true } })

---------------------------------------------------------------- autostart
-- i3 exec_always -> run once at compositor start
hl.on("hyprland.start", function()
    hl.exec_cmd("bitwarden")
    hl.exec_cmd("spotify")
    hl.exec_cmd("discord")
    -- bar, notifications, the SUPER+A prompt and the keybind help: hypr/quickshell/
    -- (waybar/ is the old bar, kept as a fallback: waybar -c ~/.config/hypr/waybar/config.jsonc)
    hl.exec_cmd("qs -p $HOME/.config/hypr/quickshell")
    -- the lock screen, a separate Quickshell process (hypr-apply restarts only the one above)
    hl.exec_cmd("qs -p $HOME/.config/hypr/quickshell-lock")
    -- Vicinae (Raycast-style launcher) keeps a server running; SUPER+Space toggles its window
    hl.exec_cmd("vicinae server")
    -- Caps Lock LED on while Vicinae is open
    hl.exec_cmd("hypr-caps-led")
    -- background: dconf's org.gnome.desktop.background if set, else wallpaper.png
    -- next to this file, else plain Nord
    hl.exec_cmd([[img=$(dconf read /org/gnome/desktop/background/picture-uri-dark 2>/dev/null | tr -d "'" | sed 's|^file://||'); [ -f "$img" ] || img=$HOME/.config/hypr/wallpaper.png; if [ -f "$img" ]; then exec swaybg -i "$img" -m fill; else exec swaybg -c 2E3440; fi]])
end)

---------------------------------------------------------------- look (Nord, from i3)
hl.config({
    general = {
        gaps_in     = 0,
        gaps_out    = 0,
        border_size = 1,
        col = {
            active_border   = "rgb(81A1C1)",
            inactive_border = "rgb(2E3440)",
        },
        layout = "dwindle",
    },
    decoration = { rounding = 0 },
    group = {
        col = { border_active = "rgb(81A1C1)", border_inactive = "rgb(2E3440)" },
        groupbar = { text_color = "rgb(88C0D0)" },
    },
    dwindle = { preserve_split = true, force_split = 2 },
    misc    = { disable_hyprland_logo = true },
    input   = {
        kb_layout    = "us",
        kb_options   = "caps:menu", -- Caps Lock becomes the Menu key, bound to Vicinae below (it no longer toggles caps)
        follow_mouse = 1,
        touchpad     = { natural_scroll = true },
    },
})

-- Normal windows just fade in and out (the UI layers keep their default animations)
hl.animation({ leaf = "windowsIn",  enabled = true, speed = 3, bezier = "default", style = "popin 100%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 3, bezier = "default", style = "popin 100%" })

-- i3 smart_gaps / smart_no_gaps: no gaps/borders with a single window
hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
hl.workspace_rule({ workspace = "f[1]",   gaps_out = 0, gaps_in = 0 })
hl.window_rule({ name = "no-gaps-wtv1", match = { float = false, workspace = "w[tv1]" }, border_size = 0, rounding = 0 })
hl.window_rule({ name = "no-gaps-f1",   match = { float = false, workspace = "f[1]"   }, border_size = 0, rounding = 0 })
-- kitty must not start (or switch itself) to fullscreen/maximized
hl.window_rule({ name = "kitty-no-fullscreen", match = { class = "^kitty$" }, suppress_event = "fullscreen maximize", fullscreen_state = "0 0" })
-- the SUPER+A tile is a kitty too (class dev.hypr.ai) and asks for fullscreen the same way
hl.window_rule({ name = "hypr-ai-tile-no-fullscreen", match = { class = "^dev\\.hypr\\.ai$" }, suppress_event = "fullscreen maximize", fullscreen_state = "0 0" })

-- the Top 2000 visual radio (mpv, started from the bar panel): a small floating window top right, on every workspace
hl.window_rule({ name = "top2000-video", match = { class = "^top2000-video$" }, float = true, pin = true, size = "640 360", move = "100%-646 34" })

-- default workspaces: spotify on 10 (key 0), discord on 9, bitwarden on 8
hl.window_rule({ name = "spotify-ws",   match = { class = "^[Ss]potify$" },     workspace = "10 silent" })
hl.window_rule({ name = "discord-ws",   match = { class = "^[Dd]iscord$" },     workspace = "9 silent" })
hl.window_rule({ name = "bitwarden-ws", match = { class = "^[Bb]itwarden$" },   workspace = "8 silent" })

---------------------------------------------------------------- workspaces (named like i3)
local ws_names = { [1] = "main", [2] = "term", [3] = "docs", [4] = "mail", [9] = "bg", [10] = "misc" }
for i, name in pairs(ws_names) do
    hl.workspace_rule({ workspace = tostring(i), default_name = name })
end

-- SUPER+ALT+G: toggle all gaps off/on
local gaps_off = true
local function toggle_gaps()
    gaps_off = not gaps_off
    hl.config({ general = {
        gaps_in  = gaps_off and 0 or 10,
        gaps_out = gaps_off and 0 or 20,
    } })
end

-- Every bind goes through bind(): its description is what `hypr-help` shows.
-- A description starting with "." is hidden (it belongs to the line above it).
local function bind(keys, dispatcher, desc, opts)
    opts = opts or {}
    opts.description = desc
    return hl.bind(keys, dispatcher, opts)
end

---------------------------------------------------------------- core binds
-- holding SUPER shows the bar's slide-outs; the key still works for everything else
bind("SUPER_L", hl.dsp.global("quickshell:peek"), ".", { ignore_mods = true, transparent = true, non_consuming = true })
bind(mod .. " + Return",            hl.dsp.exec_cmd(terminal), "open a terminal")
bind(mod .. " + Q", hl.dsp.window.close(),     "close window")
bind(mod .. " + space",             hl.dsp.exec_cmd("vicinae toggle"), "Vicinae launcher (apps, clipboard, files, extensions)")
bind("Menu",                        hl.dsp.exec_cmd("vicinae toggle"), "Vicinae launcher on Caps Lock")
bind(mod .. " + period",            hl.dsp.exec_cmd("vicinae cmd launch core:search-emojis"), "Emoji picker (Vicinae)")
bind(mod .. " + SHIFT + N",         hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call network toggle"), "network panel (wifi, mullvad, tailscale)")
bind(mod .. " + M",                     hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call audio toggle"), "audio panel (devices, mixer, priorities, pipes)")
bind(mod .. " + D",                     hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call display toggle"), "displays: mode, scale, rotation, arrangement")
bind(mod .. " + C",                     hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call cast toggle"), "cast audio, a screen or a virtual screen to Chromecast / AirPlay / DLNA devices")
bind(mod .. " + P",                    hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call progress toggle"), "task progress (builds, downloads)")
bind(mod .. " + SHIFT + B",         hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call bar toggle"), "dynamic bar colours on/off")
bind(mod .. " + L",                 hl.dsp.exec_cmd(lock),     "lock screen")
bind("switch:on:Lid Switch",        hl.dsp.exec_cmd(lock),     "lock screen when the lid closes", { locked = true })
bind("Print",                      hl.dsp.exec_cmd(screenshot), "screenshot a region to the clipboard")

-- AI config prompt: describe a change, Claude applies it (see hypr-ai). The checkout's script is used when there
-- is one: the installed hypr-ai is only as new as the last rebuild.
bind(mod .. " + A", hl.dsp.exec_cmd([[sh -c 'p="$HOME/.config/hypr/../scripts/hypr-ai"; if [ -x "$p" ]; then exec "$p"; fi; exec hypr-ai']]), "ask Claude to change this config (opens a tiled session)")
bind(mod .. " + N", hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call notifications toggle"), "notification centre")
-- Claude Code permission requests (ApprovePanel.qml, hooks from quickshell/approve-install.py)
local approve = "qs -p $HOME/.config/hypr/quickshell ipc call approve "
bind(mod .. " + bracketright",         hl.dsp.exec_cmd(approve .. "accept"),     "approve the Claude permission request on screen")
bind(mod .. " + bracketleft",          hl.dsp.exec_cmd(approve .. "deny"),       "deny the Claude permission request on screen")
bind(mod .. " + SHIFT + bracketright", hl.dsp.exec_cmd(approve .. "toggleAuto"), "auto-approve every Claude permission request on/off")

-- keybind help: rare chord on purpose, so it never collides with an app
bind(mod .. " + CTRL + " .. alt .. " + H", hl.dsp.exec_cmd("hypr-help"), "show this keybind list")

---------------------------------------------------------------- audio / brightness
local fn = { locked = true, repeating = true }
bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 10%+"), "volume up", fn)
bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 10%-"), "volume down", fn)
bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), "mute speakers", { locked = true })
bind("XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), "mute microphone", { locked = true })
bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl set +5%"), "brightness up", fn)
bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"), "brightness down", fn)

---------------------------------------------------------------- focus / move
for _, d in ipairs({ "up", "down", "left", "right" }) do
    bind(mod .. " + " .. d,         hl.dsp.focus({ direction = d }),       "focus window " .. d)
    bind(mod .. " + SHIFT + " .. d, hl.dsp.window.move({ direction = d }), "move window " .. d)
end

---------------------------------------------------------------- splits / layouts (stacking, tabbed -> groups)
bind(mod .. " + SHIFT + H", hl.dsp.layout("preselect r"), "next window opens to the right")
bind(mod .. " + SHIFT + V", hl.dsp.layout("preselect d"), "next window opens below")
bind(mod .. " + SHIFT + D", hl.dsp.layout("togglesplit"), "toggle split direction")
bind(mod .. " + SHIFT + T", hl.dsp.group.toggle(),        "group windows as tabs (toggle)")
bind(mod .. " + SHIFT + S", hl.dsp.group.next(),          "next tab in group")
bind(mod .. " + Tab",       hl.dsp.group.next(),          "next tab in group")
bind(mod .. " + SHIFT + Tab", hl.dsp.group.prev(),        "previous tab in group")
bind(mod .. " + " .. alt .. " + G", toggle_gaps, "toggle window gaps on/off")
bind(mod .. " + SHIFT + F",hl.dsp.window.fullscreen(),   "fullscreen")

---------------------------------------------------------------- floating
bind(mod .. " + SHIFT + space", hl.dsp.window.float({ action = "toggle" }), "toggle floating")
bind(mod .. " + mouse:272", hl.dsp.window.drag(),   "drag window", { mouse = true })
bind(mod .. " + mouse:273", hl.dsp.window.resize(), "resize window", { mouse = true })

---------------------------------------------------------------- scratchpad
bind(mod .. " + SHIFT + minus", hl.dsp.window.move({ workspace = "special:scratch" }), "send window to scratchpad")
bind(mod .. " + minus",         hl.dsp.workspace.toggle_special("scratch"),            "show/hide scratchpad")

---------------------------------------------------------------- workspaces
-- Workspace k belongs to screen k, always: 1 on the primary screen, 2 on the next one to the right,
-- 3 on the one after, and so on. The display panel sets screen_order: the names of the screens in
-- use, the primary first, then the rest left to right (until it has, all screens by position), and
-- ws_override: workspaces forced onto another screen with CTRL+SUPER+<n> (workspace number -> screen
-- name). A workspace beyond the number of screens that is not forced anywhere belongs to no screen:
-- its key opens it on the focused screen when it is empty, and goes to the screen it is on when it
-- has windows.
screen_order = nil
ws_override = {}

local function screens_in_order()
    local present, list = {}, {}
    for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= "cast-window" then present[m.name] = m end   -- a cast window is hidden there (cast.py)
    end
    for _, name in ipairs(screen_order or {}) do
        if present[name] then
            list[#list + 1] = present[name]
            present[name] = nil
        end
    end
    if not screen_order then
        local rest = {}
        for _, m in pairs(present) do rest[#rest + 1] = m end
        table.sort(rest, function(a, b) return a.x < b.x end)
        for _, m in ipairs(rest) do list[#list + 1] = m end
    end
    return list
end

-- workspace number -> name of the screen it belongs to
local function assignments(list)
    local map, present = {}, {}
    for k, m in ipairs(list) do
        map[k] = m.name
        present[m.name] = true
    end
    for k, name in pairs(ws_override) do
        if present[name] then map[tonumber(k)] = name end
    end
    return map
end

-- tie each workspace to its screen inside hyprland, so no other way of getting there (the bar,
-- gestures, SUPER+ALT+arrows) puts it somewhere else. One that loses its screen is released: a
-- rule for a screen that does not exist is ignored.
local pinned = {}
local function pin_workspaces(map)
    for k, name in pairs(map) do
        hl.workspace_rule({ workspace = tostring(k), monitor = name, persistent = true, default_name = ws_names[k] })
    end
    for k in pairs(pinned) do
        if not map[k] then
            hl.workspace_rule({ workspace = tostring(k), monitor = "unset", persistent = false, default_name = ws_names[k] })
        end
    end
    pinned = {}
    for k in pairs(map) do pinned[k] = true end
end

-- workspace k onto screen `name` and shown there. It is moved, not swapped (that is what focusing on the
-- current monitor does): the workspace the screen showed before stays on it, hidden, instead of
-- landing on the screen k came from, which could be somewhere a workspace is pinned.
function bring_workspace(k, name)
    local w = hl.get_workspace(k)
    if w and w.monitor and w.monitor.name ~= name then
        hl.dispatch(hl.dsp.workspace.move({ id = k, monitor = name }))
    end
    hl.dispatch(hl.dsp.focus({ monitor = name }))
    hl.dispatch(hl.dsp.focus({ workspace = k }))
end

function goto_workspace(i)
    local map = assignments(screens_in_order())
    if map[i] then
        hl.dispatch(hl.dsp.focus({ workspace = i }))   -- goes to its own screen
        return
    end
    local w = hl.get_workspace(i)
    if w and w.windows and w.windows > 0 then
        hl.dispatch(hl.dsp.focus({ workspace = i }))   -- has windows: stays on the screen it is on
        return
    end
    local here = hl.get_active_monitor()
    if here then bring_workspace(i, here.name) end   -- empty: here
end

-- Puts every assigned workspace on its screen: pins them, and brings the ones that are somewhere
-- else. What each screen shows is left alone, so a reload or another screen going on or off does
-- not switch you away from what you were looking at; `fresh` (a screen was plugged in) also shows
-- workspace k on screen k. Runs when the screens in use change (the display panel tells), after a
-- reload, and when a screen is plugged in.
function arrange_workspaces(fresh)
    local list = screens_in_order()
    local map = assignments(list)
    pin_workspaces(map)
    local shown = {}
    for _, m in ipairs(list) do
        shown[m.name] = m.active_workspace and m.active_workspace.id
    end
    local back = hl.get_active_monitor()
    local back_name = back and back.name
    local keys = {}
    for k in pairs(map) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local name = map[k]
        local w = hl.get_workspace(k)
        local misplaced = w and w.monitor and w.monitor.name ~= name
        local default = list[k] and list[k].name == name
        if misplaced or (fresh and default and shown[name] ~= k) then
            bring_workspace(k, name)
        end
    end
    if back_name then hl.dispatch(hl.dsp.focus({ monitor = back_name })) end
end
-- a dock's screens come one after the other: wait until they have a position
hl.on("monitor.added", function()
    hl.timer(function() arrange_workspaces(true) end, { timeout = 1500, type = "oneshot" })
end)

for i = 1, 10 do
    local key = i % 10
    bind(mod .. " + " .. key,         function() goto_workspace(i) end,      i == 1 and "go to workspace 1..0 (on this screen, or focus the screen that has it)" or ".")
    bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }), i == 1 and "move window to workspace 1..0" or ".")
    bind(mod .. " + CTRL + " .. key,  hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call display assign " .. i), i == 1 and "force workspace 1..0 onto this screen (and keep it there)" or ".")
end

---------------------------------------------------------------- WM control
bind(mod .. " + CTRL + C", hl.dsp.exec_cmd("hypr-apply"), "validated config reload")
bind(mod .. " + SHIFT + C", hl.dsp.exec_cmd("qs -p $HOME/.config/hypr/quickshell ipc call cast activeWindow"), "cast the current window")
bind(mod .. " + " .. alt .. " + C", hl.dsp.exec_cmd(terminal .. [[ --directory $HOME sh -c 'd=$( { echo "$HOME"; find "$HOME" -mindepth 1 -maxdepth 3 -type d -not -path "*/.*"; } | fzf --prompt="claude in> ") && cd "$d" && exec claude --dangerously-skip-permissions']]), "open Claude in a directory picked with fzf (home first)")
bind(mod .. " + SHIFT + E", hl.dsp.exec_cmd(
    [[test "$(printf 'No\nYes, exit Hyprland' | fuzzel --dmenu -p 'Exit? ')" = "Yes, exit Hyprland" && hyprctl dispatch 'hl.dsp.exit()']]),
    "exit Hyprland (asks first)")

---------------------------------------------------------------- resize mode (SUPER+R)
bind(mod .. " + R", hl.dsp.submap("resize"), "resize mode (arrows, Return/Escape to leave)")
hl.define_submap("resize", function()
    bind("left",  hl.dsp.window.resize({ x = -40, y = 0,   relative = true }), "narrower", { repeating = true })
    bind("right", hl.dsp.window.resize({ x = 40,  y = 0,   relative = true }), "wider",    { repeating = true })
    bind("up",    hl.dsp.window.resize({ x = 0,   y = -40, relative = true }), "shorter",  { repeating = true })
    bind("down",  hl.dsp.window.resize({ x = 0,   y = 40,  relative = true }), "taller",   { repeating = true })
    bind("Return", hl.dsp.submap("reset"), "leave resize mode")
    bind("Escape", hl.dsp.submap("reset"), "leave resize mode")
end)

---------------------------------------------------------------- session mode (SUPER+S)
-- exit, reboot and power off ask first: the question, then the command for "Yes"
local function ask(question, command)
    return hl.dsp.exec_cmd([[test "$(printf 'No\nYes' | fuzzel --dmenu -p ']] .. question .. [[ ')" = Yes && ]] .. command)
end
bind(mod .. " + S", hl.dsp.submap("session"), "session mode (lock, exit, reboot, poweroff)")
hl.define_submap("session", "reset", function()
    bind("L",         hl.dsp.exec_cmd(lock),                  "lock")
    bind("SHIFT + E", ask("Exit Hyprland?", [[hyprctl dispatch 'hl.dsp.exit()']]), "exit Hyprland (asks first)")
    bind("SHIFT + R", ask("Reboot?", "systemctl reboot"),           "reboot (asks first)")
    bind("SHIFT + S", ask("Power off?", "systemctl poweroff -i"),   "power off (asks first)")
    bind("Return",    hl.dsp.submap("reset"),                 "leave session mode")
    bind("Escape",    hl.dsp.submap("reset"),                 "leave session mode")
end)

---------------------------------------------------------------- workspaces: SUPER + ALT + left/right
bind(mod .. " + " .. alt .. " + left",  hl.dsp.focus({ workspace = "e-1" }), "previous workspace")
bind(mod .. " + " .. alt .. " + right", hl.dsp.focus({ workspace = "e+1" }), "next workspace")

---------------------------------------------------------------- touchpad gestures
-- 3 fingers left/right: switch workspace (same as SUPER + ALT + left/right)
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

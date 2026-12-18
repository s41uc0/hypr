-- Hyprland config (Lua), ported from Raine's i3 config.
-- Lives in the hypr repo; ~/.config/hypr links here, so changes (also the ones
-- `hypr-ai` makes) show up as a git diff.
-- Press SUPER+A, describe a change in plain words, Claude applies it.

---------------------------------------------------------------- variables
local mod        = "SUPER"
local alt        = "ALT"
local terminal   = "ghostty"
local menu       = "hyprlauncher"
local lock       = "hyprlock"
local screenshot = 'grim -g "$(slurp)" - | wl-copy -t image/png'

hl.env("HYPRCURSOR_THEME", "rose-pine-hyprcursor")
hl.env("HYPRCURSOR_SIZE", "32")
hl.env("XCURSOR_SIZE", "32")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

---------------------------------------------------------------- autostart
-- i3 exec_always -> run once at compositor start
hl.on("hyprland.start", function()
    hl.exec_cmd("nm-applet --indicator")
    hl.exec_cmd("waybar")     -- replaces i3bar/i3status
    hl.exec_cmd("mako")       -- notifications (used by hypr-ai)
end)

---------------------------------------------------------------- look (Nord, from i3)
hl.config({
    general = {
        gaps_in     = 10,
        gaps_out    = 20,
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
    dwindle = { preserve_split = true },
    misc    = { disable_hyprland_logo = true },
    input   = {
        kb_layout    = "us",
        follow_mouse = 1,
        touchpad     = { natural_scroll = true },
    },
})

-- i3 smart_gaps / smart_no_gaps: no gaps/borders with a single window
hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
hl.workspace_rule({ workspace = "f[1]",   gaps_out = 0, gaps_in = 0 })
hl.window_rule({ name = "no-gaps-wtv1", match = { float = false, workspace = "w[tv1]" }, border_size = 0, rounding = 0 })
hl.window_rule({ name = "no-gaps-f1",   match = { float = false, workspace = "f[1]"   }, border_size = 0, rounding = 0 })

---------------------------------------------------------------- workspaces (named like i3)
local ws_names = { [1] = "main", [2] = "term", [3] = "docs", [4] = "mail", [9] = "bg", [10] = "misc" }
for i, name in pairs(ws_names) do
    hl.workspace_rule({ workspace = tostring(i), default_name = name })
end

---------------------------------------------------------------- core binds
hl.bind(mod .. " + Return",       hl.dsp.exec_cmd(terminal))
hl.bind(mod .. " + " .. alt .. " + Q", hl.dsp.window.close())
hl.bind(mod .. " + D",            hl.dsp.exec_cmd(menu))
hl.bind(mod .. " + L",            hl.dsp.exec_cmd(lock))
hl.bind("Print",                  hl.dsp.exec_cmd(screenshot))

-- AI config prompt: describe a change, Claude applies it (see hypr-ai)
hl.bind(mod .. " + A", hl.dsp.exec_cmd("hypr-ai"))

---------------------------------------------------------------- audio / brightness
local fn = { locked = true, repeating = true }
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 10%+"), fn)
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 10%-"), fn)
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl set +5%"), fn)
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"), fn)

---------------------------------------------------------------- focus / move
for _, d in ipairs({ "left", "right", "up", "down" }) do
    local key = d:sub(1, 1):upper() .. d:sub(2)
    hl.bind(mod .. " + " .. d,             hl.dsp.focus({ direction = d }))
    hl.bind(mod .. " + SHIFT + " .. d,     hl.dsp.window.move({ direction = d }))
end

---------------------------------------------------------------- splits / layouts (stacking, tabbed -> groups)
hl.bind(mod .. " + SHIFT + H", hl.dsp.layout("preselect r"))
hl.bind(mod .. " + SHIFT + V", hl.dsp.layout("preselect d"))
hl.bind(mod .. " + SHIFT + D", hl.dsp.layout("togglesplit"))
hl.bind(mod .. " + SHIFT + T", hl.dsp.group.toggle())
hl.bind(mod .. " + SHIFT + S", hl.dsp.group.next())
hl.bind(mod .. " + SHIFT + F", hl.dsp.window.fullscreen())

---------------------------------------------------------------- floating
hl.bind(mod .. " + SHIFT + space", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

---------------------------------------------------------------- scratchpad
hl.bind(mod .. " + SHIFT + minus", hl.dsp.window.move({ workspace = "special:scratch" }))
hl.bind(mod .. " + minus",         hl.dsp.workspace.toggle_special("scratch"))

---------------------------------------------------------------- workspaces
for i = 1, 10 do
    local key = i % 10
    hl.bind(mod .. " + " .. key,         hl.dsp.focus({ workspace = i }))
    hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end
hl.bind(mod .. " + " .. alt .. " + left",  hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mod .. " + " .. alt .. " + right", hl.dsp.focus({ workspace = "e+1" }))

---------------------------------------------------------------- WM control
hl.bind(mod .. " + " .. alt .. " + C", hl.dsp.exec_cmd("hypr-apply"))   -- validated reload
hl.bind(mod .. " + SHIFT + E", hl.dsp.exec_cmd(
    [[test "$(printf 'No\nYes, exit Hyprland' | fuzzel --dmenu -p 'Exit? ')" = "Yes, exit Hyprland" && hyprctl dispatch 'hl.dsp.exit()']]))

---------------------------------------------------------------- resize mode (SUPER+R)
hl.bind(mod .. " + R", hl.dsp.submap("resize"))
hl.define_submap("resize", "reset", function()
    hl.bind("left",  hl.dsp.window.resize({ x = -40, y = 0,  relative = true }), { repeating = true })
    hl.bind("right", hl.dsp.window.resize({ x = 40,  y = 0,  relative = true }), { repeating = true })
    hl.bind("up",    hl.dsp.window.resize({ x = 0,   y = -40, relative = true }), { repeating = true })
    hl.bind("down",  hl.dsp.window.resize({ x = 0,   y = 40,  relative = true }), { repeating = true })
    hl.bind("Return", hl.dsp.submap("reset"))
    hl.bind("Escape", hl.dsp.submap("reset"))
end)

---------------------------------------------------------------- session mode (SUPER+S)
hl.bind(mod .. " + S", hl.dsp.submap("session"))
hl.define_submap("session", "reset", function()
    hl.bind("L",       hl.dsp.exec_cmd(lock))
    hl.bind("E",       hl.dsp.exit())
    hl.bind("SHIFT + R", hl.dsp.exec_cmd("systemctl reboot"))
    hl.bind("SHIFT + S", hl.dsp.exec_cmd("systemctl poweroff -i"))
    hl.bind("Return",  hl.dsp.submap("reset"))
    hl.bind("Escape",  hl.dsp.submap("reset"))
end)

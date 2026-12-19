# hypr
Hyprland (Lua config, 0.57+) ported from an i3 config, with a Quickshell desktop UI and SUPER+A: describe a change, Claude applies it.
- `hypr/hyprland.lua` – the config. ~/.config/hypr is meant to symlink to `hypr/` in a checkout. Every bind goes through `bind(keys, dispatcher, description)`; the description is what the help overlay shows (a description starting with "." is hidden).
- `hypr/quickshell/` – the UI, as Quickshell QML: `Bar.qml`, `Notifications.qml` (notification daemon), `AiPrompt.qml` (SUPER+A), `Help.qml` (SUPER+CTRL+ALT+H), `Theme.qml` (palette). New components must be listed in `qmldir`. Overlays are toggled with `qs ipc call ai|help toggle`.
- `hypr/hypr-ai.conf` – settings of the SUPER+A prompt (fuzzel fallback).
- `hypr/waybar/` – the old bar, kept as a fallback.
- `scripts/hypr-ai` – SUPER+A: Quickshell prompt box (fuzzel when the shell is down) asks, then a tile in the user terminal (`$TERMINAL`, set once in hyprland.lua; also what SUPER+Return starts) runs headless `claude -p` turns in one session (`--session-id`/`--resume`); the tile's prompt stays open and Enter queues follow-ups that run automatically in order (Up edits pending ones or recalls history); after the first change the tile closes unless one is queued within HYPR_AI_WAIT (10s, hypr-ai.conf), and once continued it stays open (Ctrl-D closes). `hypr-apply` validates, reloads and rolls back after every turn.
- `scripts/hypr-apply` – `Hyprland --verify-config`, `hyprctl reload`, `hyprctl configerrors`, then restarts quickshell and checks it loaded (a failed hot reload stays broken). Restores the last good copy (in ~/.local/state/hypr-ai) and prints the error on failure.
- `scripts/hypr-help` – opens the Quickshell help overlay (fuzzel fallback).
- `flake.nix` – `packages.<system>.{hypr-ai,hypr-apply,hypr-help}`, `lib.packagesFor { pkgs; hyprland; quickshell; }`
Changes are left uncommitted in the working tree for review.

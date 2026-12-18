# hypr
Hyprland (Lua config, 0.57+) ported from an i3 config, plus SUPER+A: describe a change, Claude applies it.
- `hypr/hyprland.lua` – the config. ~/.config/hypr is meant to symlink to `hypr/` in a checkout.
- `scripts/hypr-ai` – prompt (fuzzel) → headless `claude -p` edits the config, runs `hypr-apply`
- `scripts/hypr-apply` – `Hyprland --verify-config`, `hyprctl reload`, `hyprctl configerrors`; restores the last good copy (in ~/.local/state/hypr-ai) and prints the error on failure
- `flake.nix` – `packages.<system>.{hypr-ai,hypr-apply}`, `lib.packagesFor { pkgs; hyprland; }`
Changes are left uncommitted in the working tree for review.

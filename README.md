# hypr

A Hyprland config (ported from an i3 setup) that you change by asking Claude.

Press **SUPER+A**, type what you want ("make the gaps bigger", "SUPER+B opens firefox"),
and a headless Claude Code edits `hypr/hyprland.lua`. Every change is validated with
`Hyprland --verify-config`, reloaded, and rolled back if it fails; the error is handed back
to Claude, which retries (3 attempts).

## Use (Nix)

```nix
inputs.hypr.url = "github:s41uc0/hypr";
# ...
environment.systemPackages =
  let p = inputs.hypr.lib.packagesFor { inherit pkgs; hyprland = config.programs.hyprland.package; };
  in [ p.hypr-ai p.hypr-apply ];
```

Then link the config so edits land in your checkout:

```sh
git clone https://github.com/s41uc0/hypr ~/Projects/hypr
ln -sfn ~/Projects/hypr/hypr ~/.config/hypr
```

Needs `claude` (Claude Code, logged in) and `quickshell`, which provides the bar, notifications, the SUPER+A prompt and the keybind help (`hypr/quickshell/`). `fuzzel` is the fallback prompt.
Requires Hyprland 0.57+, whose config is Lua.

<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="hypr: a Hyprland desktop with a per-app mixer, casting to TVs and speakers, and a prompt where Claude changes the config">
</p>

A [Hyprland](https://hypr.land) desktop (Lua config, ported from an i3 setup) with its own
[Quickshell](https://quickshell.org) UI. Two things make it worth a clone: a mixer that routes
and ducks every program, and casting of any output or screen to the TV.

<table>
  <tr>
    <td width="65%"><img src="./assets/readme/mixer.png" alt="The mixer panel: the system output with Firefox as a channel, ducking and a play-on menu"><br><sub><b>Mixer</b> (SUPER+M)</sub></td>
    <td width="35%"><img src="./assets/readme/cast.png" alt="The Cast tab listing Chromecast and AirPlay devices on the network"><br><sub><b>Cast</b> (SUPER+D)</sub></td>
  </tr>
</table>

## Install

```nix
inputs.hypr.url = "github:s41uc0/hypr";
# ...
environment.systemPackages =
  let p = inputs.hypr.lib.packagesFor { inherit pkgs; hyprland = config.programs.hyprland.package; };
  in [ p.hypr-session ];
```

`hypr-session` carries everything the config calls. Then link the config so edits land in your checkout:

```sh
git clone https://github.com/s41uc0/hypr ~/Projects/hypr
ln -sfn ~/Projects/hypr/hypr ~/.config/hypr
```

Requires Hyprland 0.57+ and `quickshell`. The SUPER+A prompt also needs `claude` (Claude Code, logged in); `fuzzel` is its fallback.
Quickshell 0.3.2 has no hot reload: run `hypr-apply` after editing QML.

## What you get

**A mixer that routes sound the way you think about it.** The System output plays on the device
you pick and programs join it on their own. Add virtual outputs, each a speaker and a mic with its
own name. Every output has channels (an app, a mic or another output) with volume, drag order and
ducking as a percentage of the volume. Also: Bluetooth card profiles (A2DP vs headset),
per-stream routing, peak meters and media controls per program.

**Casting from the same panel.** Send audio (the system output or any mixer output) or a screen,
real or virtual, to Chromecast (its own low-latency receiver page), AirPlay or DLNA. Audio casts
can show a spectrogram and what is playing. The stream is served on port 8080 and only the device
being cast to may fetch it.

**A desktop you change by asking.** Press SUPER+A, say "make the gaps bigger" or "SUPER+B opens
firefox", and an interactive Claude Code session edits `hypr/hyprland.lua`. When it stops, the
change is checked with `Hyprland --verify-config`, reloaded, and rolled back if it fails.

**The rest of the desktop.** A bar whose background follows the window below it and that shows a
spectrogram while music plays; notification daemon and centre; display, network, Bluetooth,
clipboard, calendar and progress panels; a lock screen in its own process; Top 2000 radio with
Last.fm scrobbling. SUPER+CTRL+ALT+H lists every keybinding; `CLAUDE.md` documents each component.

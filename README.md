<p align="center">
  <a href="./docs/media/hero-2560.webp"><img src="./docs/media/hero-1600.webp" width="100%" alt="The hypr desktop: the Hyprland wiki in Firefox, hyprland.lua in Neovim and a download in a terminal, tiled without gaps; the bar on top shows a spectrogram of the music that plays, the Top 2000 number and the download's progress"></a>
</p>

A [Hyprland](https://hypr.land) desktop (Lua config, ported from an i3 setup) with its own
[Quickshell](https://quickshell.org) UI: a mixer that routes and ducks every program, casting of any
output or screen to the TV, and SUPER+A, where you say what should change and Claude Code changes the config.
The page with the clips: **[s41uc0.github.io/hypr](https://s41uc0.github.io/hypr/)**.

<p align="center">
  <img src="./docs/media/duck.gif" width="760" alt="The mixer's System output: Discord on top starts talking, mpv under it is lowered by 50% while it talks, then comes back up">
</p>

<table>
  <tr>
    <td width="65%"><img src="./docs/media/mixer-1880.webp" alt="The mixer on its Stream output: Discord, a USB microphone, mpv, Firefox, Spotify, SuperTuxKart and the Music output as channels, each with a volume, a level and how much it is lowered while a channel above it plays"><br><sub><b>Mixer</b> (SUPER+M): outputs you add, each a speaker and a microphone; channels are apps, microphones or other outputs, in order of priority</sub></td>
    <td width="35%"><img src="./docs/media/cast-poster.webp" alt="The Cast tab with the Stream output being cast to a Chromecast, next to the TV showing the receiver page: the track with its cover and the spectrogram"><br><sub><b>Cast</b> (SUPER+C): audio, a screen or a new virtual screen to Chromecast, AirPlay or DLNA</sub></td>
  </tr>
</table>

## Things nobody else asked for

- The lock screen plays *Logistics*, a film of about 843 hours, from where it stopped last time, with
  an ETA worked out from how long you keep your screen locked per day. It runs in its own process.
- A Top 2000 button: NPO Radio 2's song on air with its number, the DJ and who is on next, the radio or
  the studio video, Last.fm scrobbling. The panel has falling snow.
- The bar turns into a spectrogram while music plays (a small Wayland client in C), and the TV gets the
  same spectrogram on the cast receiver page (numpy).
- Caps Lock opens the launcher, and its light stays on while the launcher is open.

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
Quickshell 0.3.2 has no hot reload: run `hypr-apply` after editing QML. SUPER+CTRL+ALT+H lists every keybinding;
`CLAUDE.md` documents each component.

## Captures

The screenshots and clips are made with `scripts/hypr-demo`: a nested demo session with its own home,
audio and D-Bus, and made-up networks, devices and apps (the mixer's Discord, Spotify and SuperTuxKart
are test streams with those names). Music: Kevin MacLeod (incompetech.com), CC BY 4.0. Wallpaper:
"Twilight December 30, 2016" by diego_torres, CC0.

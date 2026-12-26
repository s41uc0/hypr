# The programs of the demo session (scripts/hypr-demo), pinned to this flake's nixpkgs: the same
# Hyprland, mpv, kitty ... that hypr-session installs, plus the recorders and the tools that make the
# page's media. Quickshell is not in here: the demo runs the `qs` of your system, which has the
# QtMultimedia the lock screen needs.
{ flake }:
let
  pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
  hypr = flake.packages.x86_64-linux;
in
pkgs.buildEnv {
  name = "hypr-demo-tools";
  ignoreCollisions = true;
  paths = [ hypr.hypr-spectro hypr.hypr-cast-python hypr.hypr-progress ] ++ (with pkgs; [
    hyprland kitty neovim firefox mpv mpvScripts.mpris yt-dlp ffmpeg grim wl-clipboard jq curl swaybg
    libnotify pipewire wireplumber pulseaudio dbus wf-recorder wtype wlrctl gifski espeak-ng
    inotify-tools libwebp iproute2 util-linux procps coreutils gawk gnused gnugrep findutils git
    (python3.withPackages (ps: [ ps.fonttools ps.brotli ]))
    jetbrains-mono adwaita-fonts
  ]);
}

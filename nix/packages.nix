# The scripts, built against the hyprland, quickshell and claude-code of whoever uses them,
# plus `hypr-session`: everything else hyprland.lua and the Quickshell UI run.
{ pkgs, hyprland ? pkgs.hyprland, quickshell ? pkgs.quickshell }:
rec {
  hypr-apply = pkgs.writeShellApplication {
    name = "hypr-apply";
    runtimeInputs = with pkgs; [ hyprland quickshell git libnotify gnused gnugrep diffutils procps util-linux coreutils ];
    text = builtins.readFile ../scripts/hypr-apply;
  };

  hypr-ai = pkgs.writeShellApplication {
    name = "hypr-ai";
    runtimeInputs = with pkgs; [ bashInteractive hyprland quickshell hypr-apply fuzzel libnotify gawk jq coreutils claude-code ];   # bashInteractive: readline for the queue prompt
    text = builtins.readFile ../scripts/hypr-ai;
  };

  hypr-help = pkgs.writeShellApplication {
    name = "hypr-help";
    runtimeInputs = with pkgs; [ hyprland quickshell fuzzel jq libnotify coreutils ];
    text = builtins.readFile ../scripts/hypr-help;
  };

  # Install this one and nothing else is missing: it holds the programs that
  # hyprland.lua, the Quickshell UI and the scripts call (kitty, vicinae, grim,
  # wpctl, pw-loopback, nmcli, mullvad, tailscale ...), the three scripts above,
  # hyprland and quickshell, and the Papirus icons the bar and launcher use.
  # The daemons (NetworkManager, mullvad-daemon, tailscaled, pipewire) are system
  # services: this only puts their command-line tools on the PATH.
  hypr-session = pkgs.buildEnv {
    name = "hypr-session";
    paths = [ hypr-apply hypr-ai hypr-help hyprland quickshell ] ++ (with pkgs; [
      kitty fuzzel fzf vicinae hyprlauncher hyprlock swaybg waybar bitwarden-desktop
      grim slurp wl-clipboard brightnessctl libnotify dconf jq lm_sensors
      wireplumber pipewire networkmanager mullvad-vpn tailscale
      papirus-icon-theme coreutils gawk gnugrep gnused procps util-linux
      yt-dlp ffmpeg # lock-stream.sh fetches the lock screen movie
      networkmanagerapplet
    ]);
  };
}

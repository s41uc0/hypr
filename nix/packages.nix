# The scripts, built against the hyprland, quickshell and claude-code of whoever uses them,
# plus `hypr-session`: everything else hyprland.lua and the Quickshell UI run.
{ pkgs, hyprland ? pkgs.hyprland, quickshell ? pkgs.quickshell, vicinae ? pkgs.vicinae }:
rec {
  hypr-apply = pkgs.writeShellApplication {
    name = "hypr-apply";
    runtimeInputs = with pkgs; [ hyprland quickshell git libnotify gnused gnugrep diffutils procps util-linux coreutils ];
    text = builtins.readFile ../scripts/hypr-apply;
  };

  hypr-ai = pkgs.writeShellApplication {
    name = "hypr-ai";
    runtimeInputs = with pkgs; [ hyprland quickshell hypr-apply fuzzel libnotify gawk jq coreutils claude-code ];
    text = builtins.readFile ../scripts/hypr-ai;
  };

  hypr-help = pkgs.writeShellApplication {
    name = "hypr-help";
    runtimeInputs = with pkgs; [ hyprland quickshell fuzzel jq libnotify coreutils ];
    text = builtins.readFile ../scripts/hypr-help;
  };

  # progress of builds, downloads and other long tasks, shown in the bar; on the PATH for every
  # program and every Claude session (see the progress skill)
  hypr-progress = pkgs.writeShellApplication {
    name = "hypr-progress";
    runtimeInputs = with pkgs; [ jq gawk coreutils gnused inotify-tools ];
    text = builtins.readFile ../scripts/hypr-progress;
  };

  # The spectrogram of the bar while sound plays: a native Wayland client (layer-shell surface
  # behind the bar text) with its own FFT, so the shell does no work for it. pw-record for the audio.
  hypr-spectro = pkgs.stdenv.mkDerivation {
    name = "hypr-spectro";
    dontUnpack = true;
    nativeBuildInputs = with pkgs; [ makeWrapper pkg-config wayland-scanner ];
    buildInputs = [ pkgs.wayland ];
    buildPhase = ''
      protocols=${pkgs.wayland-protocols}/share/wayland-protocols
      wlr=${pkgs.wlr-protocols}/share/wlr-protocols
      for xml in $protocols/stable/xdg-shell/xdg-shell.xml \
                 $protocols/stable/viewporter/viewporter.xml \
                 $wlr/unstable/wlr-layer-shell-unstable-v1.xml; do
        name=$(basename $xml .xml)
        wayland-scanner client-header $xml $name-client-protocol.h
        wayland-scanner private-code $xml $name-protocol.c
      done
      $CC -O3 -Wall -I. -o hypr-spectro ${../scripts/hypr-spectro.c} \
        xdg-shell-protocol.c viewporter-protocol.c wlr-layer-shell-unstable-v1-protocol.c \
        $(pkg-config --cflags --libs wayland-client) -lm
    '';
    installPhase = ''
      install -Dm755 hypr-spectro $out/bin/hypr-spectro
      wrapProgram $out/bin/hypr-spectro --prefix PATH : ${pkgs.pipewire}/bin
    '';
  };


  # One-colour logos of applications (Simple Icons, CC0), installed as `<slug>-hyprmono` into the
  # hicolor theme so the bar finds them by icon name (MonoIcon.qml), ahead of the theme's own
  # symbolic icons; the odd suffix keeps them from clashing with other packages. A few desktop
  # icon names differ from the slugs, those get an alias.
  hypr-app-icons = pkgs.stdenvNoCC.mkDerivation {
    name = "hypr-app-icons";
    src = pkgs.fetchFromGitHub {
      owner = "simple-icons";
      repo = "simple-icons";
      rev = "16.41.0";
      hash = "sha256-wp4qMa26uW2MV4oO6FvwPNhvbZWh+LEzVD4B0PBGuqI=";
    };
    dontBuild = true;
    installPhase = ''
      dir=$out/share/icons/hicolor/symbolic/apps
      mkdir -p $dir
      for f in icons/*.svg; do
        cp "$f" "$dir/$(basename "$f" .svg)-hyprmono.svg"
      done
      alias() { [ -e "$dir/$1-hyprmono.svg" ] && ln -s "$1-hyprmono.svg" "$dir/$2-hyprmono.svg" || true; }
      alias googlechrome google-chrome
      alias visualstudiocode code
      alias visualstudiocode visual-studio-code
      alias visualstudiocode vscode
      alias discord vesktop
      alias discord discord-canary
      alias obsidian md.obsidian.Obsidian
      alias telegram org.telegram.desktop
      alias telegram telegram-desktop
      alias firefox firefox-esr
      alias torbrowser torbrowser-launcher
      alias spotify spotify-client
      alias spotify spotify-launcher
      alias steam steam-native
      alias signal signal-desktop
      alias slack slack-desktop
      alias zoom Zoom
      alias thunderbird thunderbird-esr
    '';
  };

  # Casting (the cast tab of the display panel and the mixer, hypr/quickshell/cast.py): Chromecast
  # (pychromecast), AirPlay (pyatv) and the spectrogram analysis (numpy) in one python. Only on the PATH as
  # hypr-cast-python, so it does not replace any python3 of yours. The rest cast.py calls is in hypr-session:
  # wf-recorder (screen), pw-record (pipewire), ffmpeg, avahi-browse, ip, setpriv; the GPU encoder
  # (VAAPI) needs the mesa video driver of your system (hardware.graphics), else it falls back to x264.
  hypr-cast-python = pkgs.writeShellScriptBin "hypr-cast-python" ''
    exec ${pkgs.python3.withPackages (ps: with ps; [ pychromecast pyatv numpy ])}/bin/python3 "$@"
  '';

  hypr-caps-led = pkgs.writeShellApplication {
    name = "hypr-caps-led";
    runtimeInputs = with pkgs; [ socat coreutils ];
    text = builtins.readFile ../scripts/hypr-caps-led;
  };

  # hypr-caps-led has to write the caps lock led, which is root-only by default.
  # NixOS loads this when the package is in services.udev.packages.
  hypr-udev = pkgs.writeTextDir "lib/udev/rules.d/70-hypr-caps-led.rules" ''
    SUBSYSTEM=="leds", KERNEL=="*::capslock", RUN+="${pkgs.coreutils}/bin/chgrp users /sys/class/leds/%k/brightness", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys/class/leds/%k/brightness"
  '';

  # The native messaging host of the Vicinae browser extension (browser tabs in the
  # launcher), pointing at this vicinae's store path so it never goes stale.
  # NixOS wires it into firefox when the package is in
  # programs.firefox.nativeMessagingHosts.packages.
  hypr-native-hosts = pkgs.writeTextDir "lib/mozilla/native-messaging-hosts/com.vicinae.vicinae.json" (
    builtins.toJSON {
      name = "com.vicinae.vicinae";
      description = "Vicinae Native Messaging Host";
      path = "${vicinae}/libexec/vicinae/vicinae-browser-link";
      type = "stdio";
      allowed_extensions = [ "firefox@vicinae.com" ];
    }
  );

  # Install this one and nothing else is missing: it holds the programs that
  # hyprland.lua, the Quickshell UI and the scripts call (kitty, vicinae, grim,
  # wpctl, pw-loopback, nmcli, mullvad, tailscale ...), the scripts above,
  # hyprland and quickshell, and the Papirus icons the bar and launcher use.
  # The daemons (NetworkManager, mullvad-daemon, tailscaled, pipewire) are system
  # services: this only puts their command-line tools on the PATH.
  hypr-session = pkgs.buildEnv {
    name = "hypr-session";
    paths = [ hypr-apply hypr-ai hypr-help hypr-progress hypr-spectro hypr-cast-python hypr-app-icons hypr-caps-led hypr-udev hypr-native-hosts hyprland quickshell vicinae ] ++ (with pkgs; [
      kitty fuzzel fzf hyprlauncher hyprlock swaybg waybar bitwarden-desktop
      grim slurp wl-clipboard brightnessctl libnotify dconf jq lm_sensors
      wireplumber pipewire networkmanager mullvad-vpn tailscale
      papirus-icon-theme coreutils gawk gnugrep gnused procps util-linux
      yt-dlp ffmpeg # lock-stream.sh fetches the lock screen movie; ffmpeg also encodes the casts
      wf-recorder avahi iproute2 curl xdg-utils # casting: screen capture, finding devices, routes; lastfm.sh
      networkmanagerapplet
    ]);
  };
}

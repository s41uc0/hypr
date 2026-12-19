# The scripts, built against the hyprland, quickshell and claude-code of whoever uses them.
{ pkgs, hyprland ? pkgs.hyprland, quickshell ? pkgs.quickshell }:
rec {
  hypr-apply = pkgs.writeShellApplication {
    name = "hypr-apply";
    runtimeInputs = with pkgs; [ hyprland quickshell git libnotify gnused gnugrep diffutils procps util-linux coreutils ];
    text = builtins.readFile ../scripts/hypr-apply;
  };

  hypr-ai = pkgs.writeShellApplication {
    name = "hypr-ai";
    runtimeShell = "${pkgs.bashInteractive}/bin/bash";   # readline: the queue prompt needs bind and set -o emacs
    runtimeInputs = with pkgs; [ hyprland quickshell hypr-apply fuzzel libnotify gawk jq coreutils claude-code ];
    text = builtins.readFile ../scripts/hypr-ai;
  };

  hypr-help = pkgs.writeShellApplication {
    name = "hypr-help";
    runtimeInputs = with pkgs; [ hyprland quickshell fuzzel jq libnotify coreutils ];
    text = builtins.readFile ../scripts/hypr-help;
  };
}

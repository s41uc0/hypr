# The scripts, built against the hyprland and claude-code of whoever uses them.
{ pkgs, hyprland ? pkgs.hyprland }:
rec {
  hypr-apply = pkgs.writeShellApplication {
    name = "hypr-apply";
    runtimeInputs = with pkgs; [ hyprland git libnotify gnused procps coreutils ];
    text = builtins.readFile ../scripts/hypr-apply;
  };

  hypr-ai = pkgs.writeShellApplication {
    name = "hypr-ai";
    runtimeInputs = with pkgs; [ hyprland hypr-apply fuzzel libnotify gawk jq coreutils claude-code ];
    text = builtins.readFile ../scripts/hypr-ai;
  };

  hypr-help = pkgs.writeShellApplication {
    name = "hypr-help";
    runtimeInputs = with pkgs; [ hyprland fuzzel jq libnotify coreutils ];
    text = builtins.readFile ../scripts/hypr-help;
  };
}

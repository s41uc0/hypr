# The two scripts, built against the hyprland and claude-code of whoever uses them.
{ pkgs, hyprland ? pkgs.hyprland }:
rec {
  hypr-apply = pkgs.writeShellApplication {
    name = "hypr-apply";
    runtimeInputs = with pkgs; [ hyprland git libnotify gnused coreutils ];
    text = builtins.readFile ../scripts/hypr-apply;
  };

  hypr-ai = pkgs.writeShellApplication {
    name = "hypr-ai";
    runtimeInputs = with pkgs; [ hyprland hypr-apply fuzzel libnotify gawk coreutils claude-code ];
    text = builtins.readFile ../scripts/hypr-ai;
  };
}

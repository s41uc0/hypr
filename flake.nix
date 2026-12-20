{
  description = "Hyprland config (ported from i3) you change by asking Claude: SUPER+A";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfreePredicate = p: nixpkgs.lib.getName p == "claude-code";
      };
    in
    {
      # use your own hyprland: (inputs.hypr.lib.packagesFor { inherit pkgs; hyprland = ...; }).hypr-ai
      lib.packagesFor = args: import ./nix/packages.nix args;

      packages.${system} =
        let p = import ./nix/packages.nix { inherit pkgs; };
        in p // { default = p.hypr-session; inherit (pkgs) vicinae; };

      # the config itself: link or copy this into ~/.config/hypr
      configDir = ./hypr;
    };
}

{
  description = "Claude Desktop for Linux, repackaged from Anthropic's official .deb";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      sources = builtins.fromJSON (builtins.readFile ./sources.json);
      systems = builtins.attrNames sources.systems;
      forAllSystems = nixpkgs.lib.genAttrs systems;

      sourceFor =
        system: sources.systems.${system} // { inherit (sources) version; };
    in
    {
      overlays.default = final: prev: {
        claude-desktop = final.callPackage ./package.nix {
          source = sourceFor final.stdenv.hostPlatform.system;
        };
      };

      packages = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        rec {
          claude-desktop = pkgs.callPackage ./package.nix { source = sourceFor system; };
          default = claude-desktop;
        }
      );

      apps = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        rec {
          claude-desktop = {
            type = "app";
            program = nixpkgs.lib.getExe self.packages.${system}.claude-desktop;
          };
          default = claude-desktop;

          # `nix run .#update` — repoints sources.json at the newest release.
          update = {
            type = "app";
            program = nixpkgs.lib.getExe (
              pkgs.writeShellApplication {
                name = "update-claude-desktop";
                runtimeInputs = with pkgs; [
                  curl
                  gawk
                  jq
                  nix
                ];
                text = builtins.readFile ./update.sh;
              }
            );
          };
        }
      );

      # Installs the app system-wide, including its .desktop entry, icons and
      # the claude:// URL handler.
      nixosModules.default =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          cfg = config.programs.claude-desktop;
        in
        {
          options.programs.claude-desktop = {
            enable = lib.mkEnableOption "Claude Desktop";
            package = lib.mkPackageOption self.packages.${pkgs.stdenv.hostPlatform.system} "claude-desktop" {
              default = [ "claude-desktop" ];
              pkgsText = "claude-desktop.packages.\${system}";
            };
          };

          config = lib.mkIf cfg.enable {
            environment.systemPackages = [ cfg.package ];

            # Chromium sandboxes renderers with an unprivileged user namespace;
            # without this the app refuses to start unless passed --no-sandbox.
            boot.kernel.sysctl."kernel.unprivileged_userns_clone" = lib.mkDefault 1;
          };
        };

      homeModules.default =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          cfg = config.programs.claude-desktop;
        in
        {
          options.programs.claude-desktop = {
            enable = lib.mkEnableOption "Claude Desktop";
            package = lib.mkPackageOption self.packages.${pkgs.stdenv.hostPlatform.system} "claude-desktop" {
              default = [ "claude-desktop" ];
              pkgsText = "claude-desktop.packages.\${system}";
            };
          };

          config = lib.mkIf cfg.enable { home.packages = [ cfg.package ]; };
        };

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}

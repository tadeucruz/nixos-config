{
  description = "NixOS config for my machines.";

  inputs = {
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    awcc = {
      url = "github:tr1xem/AWCC";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    jovian = {
      url = "github:Jovian-Experiments/Jovian-NixOS";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    laminix = {
      url = "github:jackboykin/laminix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-flatpak.url = "git+https://github.com/gmodena/nix-flatpak";

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    # Pinned taps for nix-homebrew (flake = false: repo contents, not a flake).
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };

    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };

    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    pi = {
      url = "github:lukasl-dev/pi.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.11";
    home-manager-stable = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

  };

  outputs =
    {
      home-manager,
      home-manager-stable,
      jovian,
      nix-darwin,
      nix-flatpak,
      nixpkgs,
      nixpkgs-stable,
      self,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      username = "tadeucruz";

      forAllSystems = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-darwin"
      ];

      hmModule = hmInput: hostname: {
        home-manager.useGlobalPkgs = true;
        home-manager.useUserPackages = true;
        home-manager.backupFileExtension = "backup";
        home-manager.extraSpecialArgs = { inherit inputs username hostname; };
        home-manager.users.${username} = import ./home/hosts/${hostname}.nix;
      };

      mkHost =
        nixpkgsSource: hostname: extraModules:
        nixpkgsSource.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs username hostname; };
          modules = [
            ./hosts/${hostname}/configuration.nix

            nix-flatpak.nixosModules.nix-flatpak
            inputs.agenix.nixosModules.default
            home-manager.nixosModules.home-manager
            (hmModule home-manager hostname)
          ]
          ++ extraModules;
        };

      mkDarwin =
        hostname:
        nix-darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = { inherit inputs username hostname; };
          modules = [
            ./hosts/${hostname}/configuration.nix

            inputs.agenix.darwinModules.default
            home-manager.darwinModules.home-manager
            (hmModule home-manager hostname)
          ];
        };

      mkServer =
        nixpkgsSource: hostname: extraModules:
        nixpkgsSource.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs username hostname; };
          modules = [
            ./hosts/${hostname}/configuration.nix

            inputs.agenix.nixosModules.default
            home-manager-stable.nixosModules.home-manager
            (hmModule home-manager-stable hostname)
          ]
          ++ extraModules;
        };

      # Bare `nix fmt` passes no files and nixfmt then reads (empty) stdin.
      # Default to git-tracked .nix files so the bare command works.
      formatter = forAllSystems (
        s:
        nixpkgs.legacyPackages.${s}.writeShellScriptBin "nixfmt-git" ''
          exec ${nixpkgs.legacyPackages.${s}.nixfmt}/bin/nixfmt "$@" \
            $(git ls-files '*.nix')
        ''
      );
    in
    {
      formatter = formatter;

      nixosConfigurations = {
        citadel = mkHost nixpkgs "citadel" [ jovian.nixosModules.default ];
        prothean = mkHost nixpkgs "prothean" [ ];
        legion = mkHost nixpkgs "legion" [ jovian.nixosModules.default ];
        omega = mkServer nixpkgs-stable "omega" [ ];
      };

      darwinConfigurations = {
        normandy = mkDarwin "normandy";
      };
    };
}

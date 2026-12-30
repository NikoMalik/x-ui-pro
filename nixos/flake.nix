{
  description = "x-ui-pro main server and relay on NixOS";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, disko, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      host = file: nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          disko.nixosModules.disko
          ./disk-config.nix
          self.nixosModules.default
          file
        ];
      };
    in
    {
      nixosModules.default = {
        imports = [
          ./modules/common.nix
          ./modules/main.nix
          ./modules/relay.nix
        ];
      };

      packages.${system} = {
        x-ui = pkgs.callPackage ./pkgs/3x-ui.nix { };
        sub2sing-box = pkgs.callPackage ./pkgs/sub2sing-box.nix { };
        xui-tools = pkgs.callPackage ./pkgs/xui-tools.nix { };
      };

      nixosConfigurations = {
        main = host ./hosts/main.nix;
        relay = host ./hosts/relay.nix;
      };
    };
}

# SPDX-License-Identifier: MIT
{
  description = "Formally verified A-Z Zsh pipeline composition bijection (7 starters + 19 global pipes)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      forAllSystems =
        f:
        nixpkgs.lib.genAttrs supportedSystems (
          system:
          f {
            inherit system;
            pkgs = import nixpkgs { inherit system; };
          }
        );
    in
    {
      packages = forAllSystems (
        { pkgs, ... }:
        let
          bundle = import ./nix/default.nix { inherit pkgs; };
        in
        {
          default = bundle.zsh-alias-bij;
          zsh-alias-bij = bundle.zsh-alias-bij;
          zsh-alias-bij-env = bundle.zsh-alias-bij-env;
        }
      );

      devShells = forAllSystems (
        { pkgs, ... }:
        let
          bundle = import ./nix/default.nix { inherit pkgs; };
        in
        {
          default = pkgs.mkShell {
            name = "zsh-alias-bij-dev";
            packages = [
              pkgs.zsh
              pkgs.bash
              pkgs.python3
              bundle.zsh-alias-bij
            ] ++ bundle.runtimePackages;
          };
        }
      );

      overlays.default = final: _prev: {
        zsh-alias-bij = final.callPackage ./nix/package.nix { };
      };
    };
}

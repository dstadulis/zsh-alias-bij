# SPDX-License-Identifier: MIT
{
  description = "Formally verified 26-letter uppercase A-Z Unix utility Oh My Zsh alias bijection";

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
          default = bundle.unix-aliases;
          unix-aliases = bundle.unix-aliases;
          unix-aliases-env = bundle.unix-aliases-env;
        }
      );

      devShells = forAllSystems (
        { pkgs, ... }:
        let
          bundle = import ./nix/default.nix { inherit pkgs; };
        in
        {
          default = pkgs.mkShell {
            name = "unix-aliases-dev";
            packages = [
              pkgs.zsh
              pkgs.bash
              pkgs.python3
              bundle.unix-aliases
            ] ++ bundle.runtimePackages;
          };
        }
      );

      overlays.default = final: _prev: {
        unix-aliases = final.callPackage ./nix/package.nix { };
      };
    };
}

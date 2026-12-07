# SPDX-License-Identifier: MIT
{ pkgs ? import <nixpkgs> { } }:

let
  inherit (pkgs) lib;

  unix-aliases = pkgs.callPackage ./package.nix { };

  # Complete 26-tool canonical Unix utility set for the A-Z bijection:
  #   A: gawk       (awk)
  #   B: bat        (bat)
  #   C, O:         macOS built-in pbcopy/pbpaste; Linux wl-clipboard/xclip/xsel
  #   D: fd         (fd)
  #   E: gnused     (sed -E)
  #   F: fzf        (fzf)
  #   G: pcre2      (pcre2grep) + gnugrep (grep fallback)
  #   H, K, N, S, T, U, W: coreutils (head, cut, nl, sort, tail, uniq, wc)
  #   I, Q, V: moreutils (ifne, chronic, vipe) at lowPrio to yield `parallel`
  #   J: jq         (jq)
  #   L: less       (less -FRX)
  #   M: miller     (mlr)
  #   P: parallel   (GNU parallel at hiPrio over moreutils)
  #   R: ripgrep    (rg)
  #   X: findutils  (xargs)
  #   Y: yq-go      (yq)
  #   Z: zoxide     (zoxide -> zi)
  runtimePackages =
    [
      pkgs.gawk
      pkgs.bat
      pkgs.fd
      pkgs.gnused
      pkgs.fzf
      pkgs.pcre2
      pkgs.gnugrep
      pkgs.coreutils
      (lib.lowPrio pkgs.moreutils)
      pkgs.jq
      pkgs.less
      pkgs.miller
      (lib.hiPrio pkgs.parallel)
      pkgs.ripgrep
      pkgs.findutils
      pkgs.yq-go
      pkgs.zoxide
    ]
    ++ lib.optionals pkgs.stdenv.isLinux [
      pkgs.wl-clipboard
      pkgs.xclip
      pkgs.xsel
    ];

  unix-aliases-env = pkgs.buildEnv {
    name = "unix-aliases-env-0.1.0";
    paths = [ unix-aliases ] ++ runtimePackages;
    ignoreCollisions = false;
  };
in
{
  inherit
    unix-aliases
    unix-aliases-env
    runtimePackages
    ;
  default = unix-aliases;
}

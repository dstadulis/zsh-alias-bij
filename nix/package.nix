# SPDX-License-Identifier: MIT
{ lib, stdenvNoCC }:

stdenvNoCC.mkDerivation {
  pname = "unix-aliases";
  version = "0.1.0";

  src = ../src/plugins/unix-aliases;

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share/zsh/plugins/unix-aliases"
    install -m 0644 unix-aliases.plugin.zsh "$out/share/zsh/plugins/unix-aliases/unix-aliases.plugin.zsh"
    install -m 0644 README.md "$out/share/zsh/plugins/unix-aliases/README.md"

    runHook postInstall
  '';

  meta = {
    description = "Formally verified A-Z Unix utility Oh My Zsh alias bijection plugin";
    license = lib.licenses.mit;
    platforms = lib.platforms.unix;
  };
}

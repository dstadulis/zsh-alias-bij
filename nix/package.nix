# SPDX-License-Identifier: MIT
{ lib, stdenvNoCC }:

stdenvNoCC.mkDerivation {
  pname = "zsh-alias-bij";
  version = "0.1.0";

  src = ../src/plugins/zsh-alias-bij;

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share/zsh/plugins/zsh-alias-bij"
    install -m 0644 zsh-alias-bij.plugin.zsh "$out/share/zsh/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh"
    install -m 0644 README.md "$out/share/zsh/plugins/zsh-alias-bij/README.md"

    runHook postInstall
  '';

  meta = {
    description = "Formally verified A-Z Zsh pipeline composition plugin (7 starters + 19 global pipes)";
    license = lib.licenses.mit;
    platforms = lib.platforms.unix;
  };
}

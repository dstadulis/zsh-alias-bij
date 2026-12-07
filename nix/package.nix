# SPDX-License-Identifier: MIT
{ lib, stdenvNoCC }:

stdenvNoCC.mkDerivation {
  pname = "zsh-alphabij";
  version = "0.1.0";

  src = ../src/plugins/zsh-alphabij;

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share/zsh/plugins/zsh-alphabij"
    install -m 0644 zsh-alphabij.plugin.zsh "$out/share/zsh/plugins/zsh-alphabij/zsh-alphabij.plugin.zsh"
    install -m 0644 README.md "$out/share/zsh/plugins/zsh-alphabij/README.md"

    runHook postInstall
  '';

  meta = {
    description = "Formally verified A-Z Unix utility Oh My Zsh alias bijection plugin";
    license = lib.licenses.mit;
    platforms = lib.platforms.unix;
  };
}

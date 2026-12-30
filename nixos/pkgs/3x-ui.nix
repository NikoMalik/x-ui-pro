{ lib, stdenvNoCC, fetchurl }:

stdenvNoCC.mkDerivation rec {
  pname = "3x-ui";
  version = "3.13.5";

  src = fetchurl {
    url = "https://github.com/MHSanaei/3x-ui/releases/download/v${version}/x-ui-linux-amd64.tar.gz";
    hash = "sha256-WAy378DpkktBeCFqrQQ6SRzD/WypAgzi+Ns48e6INUM=";
  };

  dontBuild = true;
  dontStrip = true;
  dontPatchELF = true;

  installPhase = ''
    install -Dm755 x-ui $out/bin/x-ui
    mkdir -p $out/share/x-ui
    cp -r bin $out/share/x-ui/bin
  '';

  meta = {
    description = "3x-ui panel release build with bundled xray";
    homepage = "https://github.com/MHSanaei/3x-ui";
    license = lib.licenses.gpl3Only;
    platforms = [ "x86_64-linux" ];
    mainProgram = "x-ui";
  };
}

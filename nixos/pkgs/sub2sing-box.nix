{ lib, stdenvNoCC, fetchurl }:

stdenvNoCC.mkDerivation rec {
  pname = "sub2sing-box";
  version = "0.0.9";

  src = fetchurl {
    url = "https://github.com/legiz-ru/sub2sing-box/releases/download/v${version}/sub2sing-box_${version}_linux_amd64.tar.gz";
    hash = "sha256-6FbKrB7EWl7LDFyJ1rnW9AMLHoMShas4pzHtWdw32VU=";
  };

  dontBuild = true;
  dontStrip = true;
  dontPatchELF = true;

  installPhase = ''
    install -Dm755 sub2sing-box $out/bin/sub2sing-box
  '';

  meta = {
    homepage = "https://github.com/legiz-ru/sub2sing-box";
    platforms = [ "x86_64-linux" ];
    mainProgram = "sub2sing-box";
  };
}

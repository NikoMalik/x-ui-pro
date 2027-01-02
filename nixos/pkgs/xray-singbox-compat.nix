{ stdenvNoCC, fetchurl, unzip }:

stdenvNoCC.mkDerivation rec {
  pname = "xray";
  version = "26.6.27";

  src = fetchurl {
    url = "https://github.com/XTLS/Xray-core/releases/download/v${version}/Xray-linux-64.zip";
    hash = "sha256-s+WQLQbWKC/lPPovxCYFi5rqpCmyyBLiCIfNR/JtCL8=";
  };

  nativeBuildInputs = [ unzip ];
  sourceRoot = ".";
  dontBuild = true;
  dontStrip = true;
  dontPatchELF = true;

  installPhase = ''
    install -Dm755 xray $out/bin/xray
  '';

  meta = {
    description = "Xray release that still accepts stock sing-box REALITY clients";
    platforms = [ "x86_64-linux" ];
    mainProgram = "xray";
  };
}

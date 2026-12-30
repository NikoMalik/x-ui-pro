{ runCommand, bash }:

runCommand "xui-tools" { meta.mainProgram = "xui-tools"; } ''
  install -Dm755 ${../../xui-tools.sh} $out/bin/xui-tools
  substituteInPlace $out/bin/xui-tools --replace-fail "#!/bin/bash" "#!${bash}/bin/bash"
''

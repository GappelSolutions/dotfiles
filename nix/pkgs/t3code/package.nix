# T3 Code desktop app (github.com/pingdotgg/t3code) from upstream's AppImage.
# Not in nixpkgs. Bump: set version, then hash from the release asset's digest:
#   gh api repos/pingdotgg/t3code/releases/latest --jq '.assets[] | select(.name|test("x86_64.AppImage")) | .digest'
#   nix hash convert --hash-algo sha256 --to sri <hex>
{
  lib,
  appimageTools,
  fetchurl,
}:
let
  pname = "t3code";
  version = "0.1.7";

  src = fetchurl {
    url = "https://github.com/pingdotgg/t3code/releases/download/v${version}/T3-Code-${version}-x86_64.AppImage";
    hash = "sha256-+q7kCU3KEnYFeEChpFprLQDXQYr79XNfdadQO3dOY9E=";
  };

  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    desktop=$(find ${contents} -maxdepth 1 -name '*.desktop' | head -1)
    if [ -n "$desktop" ]; then
      install -Dm644 "$desktop" $out/share/applications/t3code.desktop
      sed -i 's|^Exec=[^ ]*|Exec=t3code|' $out/share/applications/t3code.desktop
    fi
    if [ -d ${contents}/usr/share/icons ]; then
      cp -r ${contents}/usr/share/icons $out/share/
    fi
  '';

  meta = {
    description = "Minimal web GUI for coding agents (desktop app)";
    homepage = "https://github.com/pingdotgg/t3code";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "t3code";
  };
}

{
  pkgs,
  lib,
  ...
}:
let
  release = "0.5.1";
  pname = "nexus-launcher";

  src = pkgs.fetchurl {
    url = "https://github.com/domsvoboda/nexus-launcher/releases/download/v${release}/Nexus-Launcher-${release}-x86_64.AppImage";
    hash = "sha256-gsod5hcMZ6hSUT/DI8LMvNuBRiyrP8o/YUkEWUiMA8I=";
  };

  appimageContents = pkgs.appimageTools.extract {
    inherit pname src;
    version = "latest";
  };
in
pkgs.appimageTools.wrapType2 {
  inherit pname src;
  version = "latest";

  # Game launch needs the 32-bit loader in the FHS env (/lib/ld-linux.so.2).
  multiArch = true;

  extraPkgs =
    pkgs2: with pkgs2; [
      # The runtime's proton script is `#!/usr/bin/env python3`.
      python3
      webkitgtk_4_1 # Microsoft account sign-in
    ];

  extraInstallCommands = ''
    desktop="$(find ${appimageContents} -maxdepth 4 -name '*.desktop' ! -name 'AppRun' | head -n1)"
    if [ -z "$desktop" ]; then
      echo "nexus-launcher: no .desktop file found in the extracted AppImage" >&2
      exit 1
    fi
    install -Dm444 "$desktop" $out/share/applications/nexus-launcher.desktop
    sed -i 's|^Exec=.*|Exec=nexus-launcher|' $out/share/applications/nexus-launcher.desktop

    if [ -d ${appimageContents}/usr/share/icons ]; then
      mkdir -p $out/share
      cp -r ${appimageContents}/usr/share/icons $out/share/icons
      chmod -R u+w $out/share/icons
    fi
    if [ -d ${appimageContents}/usr/share/pixmaps ]; then
      mkdir -p $out/share
      cp -r ${appimageContents}/usr/share/pixmaps $out/share/pixmaps
      chmod -R u+w $out/share/pixmaps
    fi

    # Electron on NixOS: no setuid chrome-sandbox, keyring locked at gamescope
    # autologin; APPIMAGE is how the app derives Steam/desktop shortcuts; Steam
    # shortcut envs break the FHS env (LD_LIBRARY_PATH/LD_PRELOAD).
    mv $out/bin/nexus-launcher $out/bin/.nexus-launcher-wrapped
    cat > $out/bin/nexus-launcher <<EOF
    #!/bin/sh
    export APPIMAGE="$out/bin/nexus-launcher"
    unset LD_LIBRARY_PATH LD_PRELOAD
    exec $out/bin/.nexus-launcher-wrapped --no-sandbox --password-store=basic "\$@"
    EOF
    chmod 0755 $out/bin/nexus-launcher
  '';

  meta = {
    description = "Xbox-inspired launcher for Microsoft Store / Game Pass PC games on Linux";
    homepage = "https://github.com/domsvoboda/nexus-launcher";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
  };
}

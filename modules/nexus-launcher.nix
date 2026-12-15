{
  pkgs,
  lib,
  ...
}:
let
  release = "0.6.1";
  pname = "nexus-launcher";

  src = pkgs.fetchurl {
    url = "https://github.com/domsvoboda/nexus-launcher/releases/download/native-v${release}/Nexus-x86_64.AppImage";
    hash = "sha256-i1pS5PVxrI1EOqM09c6y3kquv3qwj3s1Q63Yzx22nOQ=";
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

  # 0.6.0 walks $XDG_DATA_HOME from / and rejects any ancestor that appears
  # unowned. Inside bwrap's user namespace only uid 1000 is mapped, so
  # root-owned /home shows as 65534 and fails. Shadow /home with a tmpfs
  # (owned by the mapped user in-namespace) and re-bind the real home dir.
  extraBwrapArgs = [
    "--tmpfs"
    "/home"
    "--bind"
    "$HOME"
    "$HOME"
  ];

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

    # APPIMAGE is how the app derives Steam/desktop shortcuts; Steam shortcut
    # envs break the FHS env (LD_LIBRARY_PATH/LD_PRELOAD). The launcher shim
    # must not forward Electron flags: 0.6.0 is native and rejects them.
    mv $out/bin/nexus-launcher $out/bin/.nexus-launcher-wrapped
    cat > $out/bin/nexus-launcher <<EOF
    #!/bin/sh
    export APPIMAGE="$out/bin/nexus-launcher"
    unset LD_LIBRARY_PATH LD_PRELOAD
    exec $out/bin/.nexus-launcher-wrapped "\$@"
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

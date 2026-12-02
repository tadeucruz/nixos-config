# KWin only starts an on-screen keyboard when kwinrc points at an input method;
# plasma-keyboard itself is installed by the nixpkgs plasma6 module. Written with
# kwriteconfig instead of plasma-manager, because owning kwinrc would wipe GUI
# keys (overrideConfig) — same reasoning as xwayland-input.nix.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.kdeVirtualKeyboard;

  kwriteconfig = lib.getExe' pkgs.kdePackages.kconfig "kwriteconfig6";
  busctl = lib.getExe' pkgs.systemd "busctl";

  keyboardDesktop = "/run/current-system/sw/share/applications/org.kde.plasma.keyboard.desktop";

  # KWin's InputMethod.VirtualKeyboardVisibility enum.
  modes = {
    never = 0;
    touch = 1;
    always = 2;
  };

  mode = modes.${cfg.mode};

  apply = pkgs.writeShellScript "kde-virtual-keyboard" ''
    ${kwriteconfig} --file kwinrc --group Wayland --key InputMethod ${keyboardDesktop}
    ${kwriteconfig} --file kwinrc --group Wayland --key VirtualKeyboardMode ${toString mode}
    # Apply live when KWin is already running; KWin persists the same value itself.
    ${busctl} --user set-property org.kde.KWin /VirtualKeyboard org.kde.kwin.VirtualKeyboard mode i ${toString mode} || true
  '';
in
{
  options.programs.kdeVirtualKeyboard.mode = lib.mkOption {
    type = lib.types.enum (lib.attrNames modes);
    default = "touch";
    description = ''
      When the on-screen keyboard opens automatically: "never", "touch"
      (touchscreen/stylus only) or "always" (touch, tablet, mouse and touchpad).
    '';
  };

  config = {
    systemd.user.services.kde-virtual-keyboard = {
      Unit.Description = "Configure KWin's on-screen keyboard";
      Service = {
        Type = "oneshot";
        ExecStart = apply;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}

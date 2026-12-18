{
  lib,
  hostname,
  pkgs,
  username,
  ...
}:
{
  nix.optimise = {
    automatic = true;
    dates = [ "weekly" ];
  };

  programs.nh = {
    enable = true;
    clean = {
      enable = true;
      extraArgs = "--keep-since 4d --keep 3";
    };
    flake = "/home/${username}/nixos-config";
  };

  # Each host builds its own attribute from main and stages a new boot entry;
  # activation waits for a manual reboot (`boot` never switches).
  system.autoUpgrade = {
    enable = true;
    flake = "git+https://git.tadeucruz.com/tadeucruz/nixos-config.git?ref=main#${hostname}";
    operation = "boot";
    allowReboot = false;
    dates = "07:00";
    randomizedDelaySec = "1h";
    fixedRandomDelay = true;
  };

  # Desktops may be in use at 07:00; the build must not fight a game for IO.
  #
  # Shared lock with the manual `rebuild` script. The lockfile lives in
  # world-writable /run/lock so the user-side script can open it too; a
  # tmpfile creates it at boot instead of waiting for the timer (which used
  # to leave `rebuild` looping on a lock it could never create).
  #
  # The flock runs inside the unit's `script`, not preStart: each unit
  # command is its own process, so a `exec 9>>` in preStart dies with it and
  # the ExecStart would run unlocked. `lib.mkBefore` keeps the lock ahead of
  # the generated nixos-rebuild body, and the fd stays open for the run.
  systemd.tmpfiles.rules = [
    "f /run/lock/nixos-config-rebuild.lock 0666 root root -"
  ];

  systemd.services.nixos-upgrade = {
    serviceConfig = {
      Nice = 10;
      IOSchedulingClass = "idle";
    };

    script = lib.mkBefore ''
      exec 9>>/run/lock/nixos-config-rebuild.lock
      if ! ${pkgs.util-linux}/bin/flock -n 9; then
        echo "nixos-config-rebuild.lock held by a manual rebuild; skipping this run" >&2
        exit 75
      fi
    '';
  };
}

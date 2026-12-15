{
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
    dates = "04:30";
    randomizedDelaySec = "1h";
    fixedRandomDelay = true;
  };

  # Desktops may be in use at 04:30; the build must not fight a game for IO.
  #
  # Shared lock with the manual `rebuild` script: preStart installs the
  # lockfile world-writable (so the user script can lock it too) and fails
  # fast if a manual rebuild holds it — the timer retries next cycle rather
  # than running two builds at once. Trade-off accepted in the plan.
  #
  # The lock is held for the whole run via fd 9 (inherited by `script`),
  # not by the `-` flock probe in preStart, which only tests it and exits
  # immediately. postStart closes fd 9 in the unit's shell — the script
  # itself never touches the lock.
  systemd.services.nixos-upgrade = {
    serviceConfig = {
      Nice = 10;
      IOSchedulingClass = "idle";
    };

    preStart = ''
      ${pkgs.coreutils}/bin/install -m 0666 /dev/null /run/lock/nixos-config-rebuild.lock
      exec 9>>/run/lock/nixos-config-rebuild.lock
      if ! ${pkgs.util-linux}/bin/flock -n 9; then
        echo "nixos-config-rebuild.lock held by a manual rebuild; skipping this run" >&2
        exec 9>&-
        exit 75
      fi
    '';

    postStart = ''
      exec 9>&-
    '';
  };
}

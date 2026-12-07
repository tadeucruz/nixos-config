{
  hostname,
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
  systemd.services.nixos-upgrade.serviceConfig = {
    Nice = 10;
    IOSchedulingClass = "idle";
  };
}

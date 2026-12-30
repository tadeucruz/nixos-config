{ pkgs, ... }:
{
  # The system line is a shell probe: /run/booted-system is still the system
  # that booted, so a reboot is pending while it differs from the active
  # generation (/run/current-system). darwin has no /run/booted-system, so
  # it shows only the active generation's hash.
  programs.fastfetch = {
    enable = true;
    settings = {
      logo.type = "auto";
      logo.padding.left = 2;
      logo.padding.top = 1;
      modules = [
        "os"
        "host"
        "kernel"
        "uptime"
        {
          type = "command";
          key = "Nix System";
          text =
            if pkgs.stdenv.hostPlatform.isDarwin then
              ''basename "$(readlink -f /run/current-system)" | cut -c1-7''
            else
              ''
                h() { basename "$(readlink -f "$1")" | cut -c1-7; }
                cur=$(h /run/booted-system)
                next=$(h /run/current-system)
                [ "$cur" = "$next" ] && echo "$cur" || printf '\033[31m%s -> %s (reboot to apply)\033[0m\n' "$cur" "$next"
              '';
        }
        "cpu"
        "memory"
        "disk"
        "shell"
      ];
    };
  };
}

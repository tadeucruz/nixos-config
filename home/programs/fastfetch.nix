{
  # The system line is a shell probe: autoUpgrade (operation = "boot") only
  # stages the newest profile generation, so a reboot is pending while it
  # differs from the running system.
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
          text = ''
            h() { basename "$(readlink -f "$1")" | cut -c1-7; }
            cur=$(h /run/current-system)
            next=$(h /nix/var/nix/profiles/system)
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

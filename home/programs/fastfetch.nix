{
  # The reboot line is a shell probe: autoUpgrade (operation = "boot") only
  # takes effect after a reboot, which is pending while the booted and current
  # system links differ. macOS has no /run/booted-system, so it always shows
  # "up to date".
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
          key = "System";
          text = ''[ -e /run/booted-system ] && [ "$(readlink /run/booted-system)" != "$(readlink /run/current-system)" ] && echo "reboot pending" || echo "up to date"'';
          parallel = false;
        }
        "cpu"
        "memory"
        "disk"
        "shell"
      ];
    };
  };
}

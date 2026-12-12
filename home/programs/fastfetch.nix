{
  # `title` prints the hostname; `uptime` is built-in. The reboot line is a
  # shell probe: autoUpgrade (operation = "boot") only takes effect after a
  # reboot, which is pending while the booted and current system links differ.
  # macOS has no /run/booted-system, so it always shows "updated".
  programs.fastfetch = {
    enable = true;
    settings = {
      logo = null;
      modules = [
        "title"
        "uptime"
        {
          type = "command";
          key = "Reboot";
          text = ''[ -e /run/booted-system ] && [ "$(readlink /run/booted-system)" != "$(readlink /run/current-system)" ] && echo pending || echo updated'';
          parallel = false;
        }
      ];
    };
  };
}

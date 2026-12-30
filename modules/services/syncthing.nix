{
  username,
  ...
}:
{
  services.syncthing = {
    enable = true;
    openDefaultPorts = true;
    user = username;
    dataDir = "/home/${username}";

    # Hub-and-spoke (omega only). `settings` is source of truth: hand-added
    # devices/folders are wiped on boot. Device IDs are public cert fingerprints.
    settings = {
      devices.omega = {
        id = "NM4A6PJ-U6D2TR3-EG4UGVS-KRGZSUF-KUWJ5AP-PWR4KV5-ODHV2M2-OT6SEAI";
        # Optional but useful off-LAN (laptop/handheld): talk to the hub
        # directly over tailscale instead of falling back to a relay.
        addresses = [
          "dynamic"
          "tcp://omega.tail0a0fce.ts.net:22000"
        ];
      };

      # Folder id must match the one already shared by the hub.
      folders.Wallpapers = {
        id = "xifdn-zyhbo";
        label = "Wallpapers";
        path = "/home/${username}/Pictures/Wallpapers";
        devices = [ "omega" ];
      };
    };
  };
}

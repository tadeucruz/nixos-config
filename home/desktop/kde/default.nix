{
  pkgs,
  lib,
  config,
  inputs,
  username,
  ...
}:
let
  # Folder synced from the hub — see modules/services/syncthing.nix.
  wallpapers = "/home/${username}/Pictures/Wallpapers";
  slideInterval = 1800; # seconds between slides
in
{
  imports = [
    inputs.plasma-manager.homeModules.plasma-manager
    ./kickoff-favorites.nix
    ./virtual-keyboard.nix
    ./xwayland-input.nix
  ];

  # Single source of truth for the menu favorites — the kickoff-favorites
  # module re-seeds the KActivities DB from this on every login.
  programs.kickoffFavorites.favorites = [
    "steam.desktop"
    "xodus-nexus.desktop"
    "net.retrodeck.retrodeck.desktop"
  ];

  programs.plasma = {
    enable = true;

    # Fully declarative: plasma-manager owns the config and resets anything not
    # declared here back to the Plasma default on rebuild (the GUI can't win) —
    # the same model as the GNOME dconf config. Applied identically on every
    # host that imports modules/desktop/kde.nix.
    overrideConfig = true;

    workspace.lookAndFeel = "org.kde.breezedark.desktop";

    # Not keyed by monitor name or index: plasma-manager's script loops over all
    # desktops (containments), so this follows whatever screens exist.
    workspace.wallpaperSlideShow = {
      path = wallpapers;
      interval = slideInterval;
    };
    workspace.wallpaperFillMode = "preserveAspectCrop";

    # plasma-manager desktop scripts run only once (tracked by content hash), so
    # a monitor plugged in later would sit on Plasma's default wallpaper. Re-apply
    # on every login so any screen converges, including ones added afterwards.
    startup.desktopScript."wallpaper_all_screens" = {
      priority = 4; # after plasma-manager's own wallpaper script (priority 3)
      runAlways = true;
      # NOTE: this is JavaScript, not Nix — comments are // (a # would be a
      # syntax error). Mirrors plasma-manager's own slideshow script.
      text = ''
        var allDesktops = desktops();
        for (var i = 0; i < allDesktops.length; i++) {
            var desktop = allDesktops[i];
            desktop.wallpaperPlugin = "org.kde.slideshow";
            desktop.currentConfigGroup = Array("Wallpaper", "org.kde.slideshow", "General");
            desktop.writeConfig("SlidePaths", "${wallpapers}");
            desktop.writeConfig("SlideInterval", "${toString slideInterval}");
            desktop.writeConfig("FillMode", "2"); // preserveAspectCrop
        }
      '';
    };

    # Same folder on the lockscreen. kscreenlockerrc is global, not per-screen.
    kscreenlocker.appearance.wallpaperSlideShow = {
      path = wallpapers;
      interval = slideInterval;
    };

    # Plasma 6.8.3 leaves KWin output dimming stuck at 30% after idle/suspend
    # (KDE bug 513809, fixed in 6.8.4). Drop this once nixpkgs ships 6.8.4.
    powerdevil = {
      AC = {
        powerProfile = "balanced";
        dimDisplay.enable = false;
      };
      battery = {
        powerProfile = "powerSaving";
        dimDisplay.enable = false;
      };
      lowBattery = {
        powerProfile = "powerSaving";
        dimDisplay.enable = false;
      };
    };

    # Declare `panels` here: `applications:` URIs survive GC, GUI-saved store
    # paths don't. Replaces existing panels on activation.
    panels = [
      {
        location = "bottom";
        floating = true;
        widgets = [
          {
            kickoff = {
              settings.General = {
                favorites = config.programs.kickoffFavorites.favorites;
                favoritesPortedToKAstats = false;
              };
            };
          }
          "org.kde.plasma.pager"
          {
            iconTasks = {
              launchers = [
                "applications:firefox.desktop"
                "applications:md.obsidian.Obsidian.desktop"
                "applications:org.kde.konsole.desktop"
                "applications:org.kde.dolphin.desktop"
                "applications:systemsettings.desktop"
              ];
            };
          }
          "org.kde.plasma.marginsseparator"
          "org.kde.plasma.systemtray"
          "org.kde.plasma.digitalclock"
          "org.kde.plasma.showdesktop"
        ];
      }
    ];
  };

  home.activation.rebuildKdeSycoca = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${lib.getExe' pkgs.kdePackages.kservice "kbuildsycoca6"} --noincremental || true
  '';
}

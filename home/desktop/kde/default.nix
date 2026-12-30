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
    ../../programs/kwi.nix
  ];

  # Menu favorites: kickoff-favorites re-seeds the KActivities DB from this.
  programs.kickoffFavorites.favorites = [
    "steam.desktop"
    "nexus-launcher.desktop"
    "net.retrodeck.retrodeck.desktop"
  ];

  programs.plasma = {
    enable = true;

    # plasma-manager resets anything undeclared to the Plasma default (GUI can't win).
    overrideConfig = true;

    workspace.lookAndFeel = "org.kde.breezedark.desktop";

    # Not keyed by monitor name or index: plasma-manager's script loops over all
    # desktops (containments), so this follows whatever screens exist.
    workspace.wallpaperSlideShow = {
      path = wallpapers;
      interval = slideInterval;
    };
    workspace.wallpaperFillMode = "preserveAspectCrop";

    # Scripts run once (content hash); re-apply on login so late-plugged monitors converge.
    startup.desktopScript."wallpaper_all_screens" = {
      priority = 4; # after plasma-manager's own wallpaper script (priority 3)
      runAlways = true;
      # JavaScript, not Nix: comments are //.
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

    powerdevil = {
      AC.powerProfile = "balanced";
      battery.powerProfile = "powerSaving";
      lowBattery.powerProfile = "powerSaving";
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
                "applications:org.kde.kwi.desktop"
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

  home.packages = with pkgs; [ wl-clipboard ];
}

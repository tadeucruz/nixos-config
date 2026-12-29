{
  hostname,
  pkgs,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/common/all.nix
    ../../modules/common/nix.nix
    ../../modules/common/locale.nix
    ../../modules/common/zsh.nix
    ../../modules/common/zram.nix
    ../../modules/boot/base.nix
    ../../modules/boot/eac-kexec.nix
    ../../modules/boot/eac-iommu.nix
    ../../modules/security/tpm2.nix
    ../../modules/users/base.nix
    ../../modules/users/server.nix
    ../../modules/networking/firewall.nix
    ../../modules/networking/dns.nix
    ../../modules/networking/ipv6.nix
    ../../modules/services/avahi.nix
    ../../modules/services/openssh.nix
    ../../modules/services/tailscale.nix
    ../../modules/services/samba.nix
    ../../modules/services/jellyfin.nix
    ../../modules/services/sonarr.nix
    ../../modules/services/qbittorrent.nix
    ../../modules/services/prowlarr.nix
    ../../modules/services/flaresolverr.nix
    ../../modules/services/radarr.nix
    ../../modules/services/bazarr.nix
    ../../modules/server/libvirt.nix
    ../../modules/server/podman.nix
    ../../modules/server/syncthing-server.nix
    ../../modules/server/watchdog.nix
    ../../modules/services/haos.nix
    ../../modules/services/hermes-agent.nix
    ../../modules/services/forgejo.nix
    ../../modules/services/forgejo-runner.nix
    ../../modules/services/omniroute.nix
    ../../modules/services/litellm.nix
    ../../modules/btrfs-tuning.nix
    ../../modules/storage-health.nix
    ../../modules/services/cloudflared.nix
    ../../modules/services/wake-on-lan.nix
    ../../modules/services/agenix.nix
  ];

  boot = {
    kernelPackages = pkgs.linuxPackages_latest;
    loader = {
      efi.canTouchEfiVariables = true;
      systemd-boot.enable = true;
    };
  };

  networking = {
    hostName = hostname;
    useDHCP = false;

    bridges.br0.interfaces = [ "enp1s0" ];

    interfaces = {
      enp1s0.useDHCP = false;
      br0.ipv4.addresses = [
        {
          address = "192.168.0.2";
          prefixLength = 24;
        }
      ];
    };

    defaultGateway = "192.168.0.1";
    nameservers = [ "1.1.1.1" ];
  };

  fileSystems."/mnt/data" = {
    device = "/dev/disk/by-uuid/f8034984-36e9-4a4a-8521-e0ffa3cda5b1";
    fsType = "btrfs";
    options = [
      "compress=zstd"
      "defaults"
      "discard=async"
      "noatime"
      "nofail"
      "space_cache=v2"
    ];
  };

  systemd.tmpfiles.rules = [ "d /mnt/data 2775 root media - -" ];

  security.polkit.enable = true;

  hardware.graphics.enable = true;

  system.stateVersion = "26.05";
}

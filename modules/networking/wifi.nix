{ config, ... }:
{
  # Secrets are env files consumed by NetworkManager-ensure-profiles (runs as
  # root), which envsubst's the PSK into the keyfile at activation.
  age.secrets."wifi-balrog".file = ../../secrets/wifi-balrog.age;
  age.secrets."wifi-gandalf".file = ../../secrets/wifi-gandalf.age;

  networking.networkmanager.ensureProfiles = {
    environmentFiles = [
      config.age.secrets."wifi-balrog".path
      config.age.secrets."wifi-gandalf".path
    ];

    profiles = {
      Balrog = {
        connection = {
          id = "Balrog";
          type = "wifi";
        };
        wifi = {
          mode = "infrastructure";
          ssid = "Balrog";
        };
        wifi-security = {
          key-mgmt = "sae";
          psk = "$BALROG_PSK";
        };
        ipv4.method = "auto";
        ipv6.method = "auto";
        ipv6.addr-gen-mode = "stable-privacy";
      };

      Gandalf = {
        connection = {
          id = "Gandalf";
          type = "wifi";
        };
        wifi = {
          mode = "infrastructure";
          ssid = "Gandalf";
        };
        wifi-security = {
          key-mgmt = "sae";
          psk = "$GANDALF_PSK";
        };
        ipv4.method = "auto";
        ipv6.method = "auto";
        ipv6.addr-gen-mode = "stable-privacy";
      };
    };
  };
}

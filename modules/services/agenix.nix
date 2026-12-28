{ config, username, ... }:
{
  # Single shared key at ~/.config/age/keys.txt on every OS. Decryption runs as
  # root (systemd on NixOS, launchd on Darwin), which reads the user's 0600 file;
  # the key stays user-owned and needs no sudo to manage.
  age.identityPaths = [
    "${config.home-manager.users.${username}.home.homeDirectory}/.config/age/keys.txt"
  ];

  age.secrets.openrouter-token = {
    file = ../../secrets/openrouter-token.age;
    owner = username;
    mode = "0400";
  };

  age.secrets.llama-api-key = {
    file = ../../secrets/llama-api-key.age;
    owner = username;
    mode = "0400";
  };

  age.secrets.hf-token = {
    file = ../../secrets/hf-token.age;
    owner = username;
    mode = "0400";
  };

  # Full nix.conf mounted into Forgejo job containers; GitHub API is rate
  # limited without a token and the container's own config has none.
  age.secrets.forgejo-nix-conf = {
    file = ../../secrets/forgejo-nix-conf.age;
    owner = "root";
    mode = "0400";
  };

  # INITIAL_PASSWORD=... for omniroute; root-readable only, systemd reads it
  # before dropping to DynamicUser.
  age.secrets.omniroute-password = {
    file = ../../secrets/omniroute-password.age;
    owner = "root";
    mode = "0400";
  };
}

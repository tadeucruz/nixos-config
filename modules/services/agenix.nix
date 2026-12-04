{ pkgs, username, ... }:
{
  # Single shared key: /etc/age/identity on NixOS, ~/.config/age/keys.txt on
  # Darwin (the launchd daemon runs as root and can read the user's key).
  age.identityPaths =
    if pkgs.stdenv.hostPlatform.isDarwin then
      [ "/Users/${username}/.config/age/keys.txt" ]
    else
      [ "/etc/age/identity" ];

  age.secrets.openrouter-token = {
    file = ../../secrets/openrouter-token.age;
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
}

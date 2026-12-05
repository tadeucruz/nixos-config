{
  pkgs,
  username,
  ...
}:
{
  imports = [ ./ssh-keys.nix ];

  users.users.${username} = {
    description = "Tadeu Cruz";
    isNormalUser = true;
    shell = pkgs.zsh;
  };
}

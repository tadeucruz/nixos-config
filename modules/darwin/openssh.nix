# nix-darwin has no `services.openssh.settings`; extraConfig lands in
# /etc/ssh/sshd_config.d/100-nix-darwin.conf, which Apple's sshd_config includes.
{ username, ... }:
{
  imports = [ ../users/ssh-keys.nix ];

  services.openssh = {
    enable = true;
    extraConfig = ''
      PasswordAuthentication no
      KbdInteractiveAuthentication no
    '';
  };
}

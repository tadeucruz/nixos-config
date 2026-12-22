# Home Manager config for the home server (omega) — CLI only.
{ ... }:
{
  imports = [
    ../common/base.nix
    ../common/packages.nix
    ../programs/git.nix
    ../programs/starship.nix
    ../programs/fzf.nix
    ../programs/fastfetch.nix
    ../programs/zsh.nix
    ../programs/rebuild
    ../programs/tmux.nix
    ../programs/home-manager.nix
    ../programs/ghostty.nix
    ../programs/pi
  ];

  # libvirt only reads the per-user file; /etc/libvirt/libvirt.conf is ignored
  xdg.configFile."libvirt/libvirt.conf".text = ''
    uri_default = "qemu:///system"
  '';

  home.stateVersion = "26.11";
}

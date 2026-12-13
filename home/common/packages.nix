{ pkgs, inputs, ... }:
{
  home.packages =
    with pkgs;
    [
      btop
      curl
      just
      ripgrep
      vim
      wget
    ]
    ++ [ inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default ];
}

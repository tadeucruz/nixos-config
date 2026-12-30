# Steam autostart (Steam itself: modules/gaming.nix). Gaming env vars live in
# jovian.steam.environment (citadel/legion) or environment.sessionVariables
# (prothean) — `home.sessionVariables` never reaches Steam's session.
{ ... }:
{
  xdg.configFile."autostart/steam.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Steam
    Exec=steam -silent -pipewire
    Icon=steam
    Terminal=false
  '';
}

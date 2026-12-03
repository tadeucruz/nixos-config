{
  ...
}:
{
  services.bazarr = {
    enable = true;
    openFirewall = true;
  };

  users.users.bazarr.extraGroups = [ "media" ];
}

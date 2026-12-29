{
  pkgs,
  ...
}:
{
  # HACK: prowlarr's global.json pins a .NET SDK version nixpkgs-stable does not
  # ship yet (3.2.1.5871 wants 10.0.405, stable has 10.0.404), so `dotnet restore`
  # fails. Rewrite the pin to the SDK we actually have.
  # TODO: remove once nixpkgs-stable's dotnet-sdk_10 >= the version prowlarr pins.
  services.prowlarr = {
    enable = true;
    openFirewall = true;
    package = pkgs.prowlarr.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        sed -i 's/"version": "[^"]*"/"version": "${pkgs.dotnet-sdk_10.version}"/' global.json
      '';
    });
  };
}

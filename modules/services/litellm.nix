{ ... }:
{
  services.litellm = {
    enable = true;
    host = "0.0.0.0";
    openFirewall = true;
    settings = {
      model_list = [ ];
    };
  };
}

{ config, ... }:
{
  services.litellm = {
    enable = true;
    host = "0.0.0.0";
    openFirewall = true;
    settings = {
      general_settings = {
        database_url = "sqlite:///${config.services.litellm.stateDir}/litellm.db";
      };
      model_list = [ ];
    };
  };
}

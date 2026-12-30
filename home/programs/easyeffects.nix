# PipeWire DSP for the Dell G15 speakers; app ships its own LV2/LADSPA plugins.
# prothean only.
{ pkgs, ... }:
{
  home.packages = [ pkgs.easyeffects ];
}

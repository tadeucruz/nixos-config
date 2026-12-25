{
  boot = {
    consoleLogLevel = 3;
    kernel.sysctl = {
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr";
    };
  };

  # enableAllFirmware puxa facetimehd-calibration (webcam de Mac), que arrasta
  # unar -> gnustep-base e quebra o build no nixpkgs unstable. Só redistribuíveis,
  # que também liga o updateMicrocode nos hardware-configuration.nix.
  hardware.enableRedistributableFirmware = true;
}

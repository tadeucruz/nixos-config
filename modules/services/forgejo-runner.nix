# Forgejo Actions runner (omega) — nixpkgs `services.forgejo-runner`.
{
  config,
  ...
}:
{
  # Must contain the runner token alone (no `TOKEN=` prefix); read via systemd
  # credentials and templated into `settings.server.connections.default.token_url`.
  age.secrets.forgejo-runner-token.file = ../../secrets/forgejo-runner-token.age;

  services.forgejo-runner.instances.default = {
    enable = true;
    settings = {
      server.connections.default = {
        url = "https://git.tadeucruz.com";
        uuid = "638bd0af-3f7b-4922-8918-2d5b61fac1a8";
      };
      runner = {
        capacity = 2;
        timeout = "3h";
        labels = [
          "nix:docker://git.tadeucruz.com/tadeucruz/nix-ci-builder:latest"
          "debian-latest:docker://docker.io/node:current-trixie"
          "buildah:docker://quay.io/containers/buildah:latest"
        ];
      };
      log.level = "info";
      # One-shot cache proxy for ephemeral job containers; keeps actions/cache
      # across runs. pin proxy_port — the host firewall allows it (5059 below);
      # a random value would drop every request.
      cache = {
        enabled = true;
        host = "192.168.0.2";
        proxy_port = 5059;
      };
      container = {
        # Always pull `:latest` before a job: the runner otherwise reuses the
        # already-downloaded image and never picks up rebuilt images (e.g. the
        # nix-ci-builder with make/python3).
        force_pull = true;
        # Job containers ship their own nix.conf, so mount ours (experimental
        # features + GitHub access-tokens) instead of configuring the host.
        # `valid_volumes` is not optional here: the runner drops every bind mount
        # when the list is empty (`sanitizeConfig` in act/container/docker/run.go).
        options = "--volume /run/agenix/forgejo-nix-conf:/etc/nix/nix.conf:ro";
        valid_volumes = [ "/run/agenix/forgejo-nix-conf" ];
      };
    };
    secrets.server.connections.default.token_url = config.age.secrets.forgejo-runner-token.path;
  };

  networking.firewall.allowedTCPPorts = [ 5059 ];
}

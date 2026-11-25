{
  description = "Send Determinate Nix OpenTelemetry traces to Grafana";

  inputs = {
    nixpkgs.url = "https://flakehub.com/f/DeterminateSystems/nixpkgs-weekly/0.1";
    up = {
      url = "https://flakehub.com/f/DeterminateSystems/up/0.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-schemas.follows = "up/flake-schemas";
  };

  outputs =
    inputs:
    let
      supportedSystems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];

      forEachSupportedSystem =
        f:
        inputs.nixpkgs.lib.genAttrs supportedSystems (
          system:
          f {
            inherit system;
            pkgs = import inputs.nixpkgs {
              inherit system;
              overlays = [ inputs.up.overlays.default ];
            };
          }
        );
    in
    {
      schemas = {
        inherit (inputs.flake-schemas.schemas)
          apps
          devShells
          formatter
          schemas
          ;
        inherit (inputs.up.exportedSchemas) processTrees;
      };

      devShells = forEachSupportedSystem (
        { pkgs, system }:
        {
          default = pkgs.mkShellNoCC {
            packages = with pkgs; [
              opentelemetry-collector
              tempo
              grafana

              inputs.self.processTrees.${system}.example
            ];
          };
        }
      );

      apps = forEachSupportedSystem (
        { system, ... }:
        {
          default = {
            type = "app";
            program = "${inputs.self.processTrees.${system}.example}/bin/run-example";
          };
        }
      );

      processTrees = forEachSupportedSystem (
        { pkgs, ... }:
        {
          example = pkgs.lib.mkProcessTree {
            name = "run-example";

            packages = [ pkgs.curl ];

            environment = {
              DATA_DIR = "$PWD/.data";
            };

            processes = {
              tempo = {
                packages = [ pkgs.tempo ];
                command = "tempo -config.file=${./config/tempo.yaml} -config.expand-env=true";
                readiness_probe = {
                  exec.command = "curl -fsS http://127.0.0.1:3200/ready";
                  initial_delay_seconds = 2;
                  period_seconds = 5;
                };
              };

              otelcol = {
                packages = [ pkgs.opentelemetry-collector ];
                command = "otelcol --config=${./config/otelcol.yaml}";
                depends_on.tempo.condition = "process_healthy";
                readiness_probe = {
                  exec.command = "curl -fsS http://127.0.0.1:13133/";
                  initial_delay_seconds = 2;
                  period_seconds = 5;
                };
              };

              grafana = {
                packages = [ pkgs.grafana ];
                command = "grafana server --homepath ${pkgs.grafana}/share/grafana --config ${./config/grafana/grafana.ini}";
                environment = {
                  GRAFANA_PROVISIONING_DIR = "${./config/grafana/provisioning}";
                };
                depends_on.tempo.condition = "process_healthy";
                readiness_probe = {
                  exec.command = "curl -fsS http://127.0.0.1:3000/api/health";
                  initial_delay_seconds = 5;
                  period_seconds = 5;
                };
              };
            };
          };
        }
      );

      formatter = forEachSupportedSystem ({ pkgs, ... }: pkgs.nixfmt);
    };
}

{
  description = "Send OpenTelemetry traces from Determinate Nix to Grafana Tempo";

  inputs.nixpkgs.url = "https://flakehub.com/f/NixOS/nixpkgs/0.1";

  outputs =
    inputs:
    let
      inherit (inputs.nixpkgs) lib;

      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      forEachSupportedSystem =
        f:
        lib.genAttrs supportedSystems (
          system:
          f {
            inherit system;
            pkgs = import inputs.nixpkgs { inherit system; };
          }
        );

      # Where Nix should send traces (Tempo's OTLP/HTTP receiver)
      otlpEndpoint = "http://localhost:4318";
    in
    {
      packages = forEachSupportedSystem (
        { pkgs, system }:
        {
          # Stands up the collector, Tempo, Prometheus, and Grafana with
          # process-compose. Config files are read from the flake source;
          # mutable state goes in ./.data.
          up = pkgs.writeShellApplication {
            name = "up";
            runtimeInputs = with pkgs; [
              process-compose
              tempo
              grafana
              prometheus
              opentelemetry-collector-contrib
              curl
            ];
            text = ''
              export CONFIG_DIR="${inputs.self}/config"
              export DATA_DIR="''${DATA_DIR:-$PWD/.data}"
              export GRAFANA_HOME="${pkgs.grafana}/share/grafana"
              mkdir -p "$DATA_DIR"
              exec process-compose up --config "${inputs.self}/process-compose.yaml" "$@"
            '';
          };

          # Runs any Nix command with tracing pointed at the local Tempo
          # instance, for example `trace build nixpkgs#cowsay`.
          trace = pkgs.writeShellApplication {
            name = "trace";
            text = ''
              export OTEL_EXPORTER_OTLP_ENDPOINT="''${OTEL_EXPORTER_OTLP_ENDPOINT:-${otlpEndpoint}}"
              exec nix "$@"
            '';
          };

          # Fills Tempo with a mix of traced Nix commands. Uses the `nix` on
          # your PATH, since tracing requires Determinate Nix.
          seed = pkgs.writeShellApplication {
            name = "seed";
            runtimeInputs = with pkgs; [ curl ];
            text = builtins.readFile ./seed.sh;
          };

          default = inputs.self.packages.${system}.up;
        }
      );

      devShells = forEachSupportedSystem (
        { pkgs, system }:
        {
          default = pkgs.mkShellNoCC {
            packages = with pkgs; [
              process-compose
              tempo
              grafana
              prometheus
              opentelemetry-collector-contrib
              curl
              inputs.self.packages.${system}.trace
              inputs.self.packages.${system}.seed
              inputs.self.formatter.${system}
            ];

            env.GRAFANA_HOME = "${pkgs.grafana}/share/grafana";

            shellHook = ''
              export CONFIG_DIR="$PWD/config"
              export DATA_DIR="$PWD/.data"
              mkdir -p "$DATA_DIR"
            '';
          };
        }
      );

      formatter = forEachSupportedSystem ({ pkgs, ... }: pkgs.nixfmt);
    };
}

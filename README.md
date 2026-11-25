# Determinate Nix OpenTelemetry tracing with Grafana

## Running the example

You need [Determinate Nix][determinate-nix] 3.23.0 or later.

To run the example using the flake published on [FlakeHub]:

```shell
nix run "https://flakehub.com/f/DeterminateSystems/determinate-nix-opentelemetry-grafana-example/0"
```

To run it from a local clone of this repo:

```shell
nix run
```

Either way, the example uses [process-compose] to start [Grafana Tempo][tempo], an [OpenTelemetry Collector][otel-collector], and [Grafana], generates some [Determinate Nix traces][determinate-nix-otel], and then serves a Grafana dashboard at http://127.0.0.1:3000.
It stores its data in a `.data` directory inside your current directory.

[determinate-nix]: https://docs.determinate.systems/determinate-nix
[determinate-nix-otel]: https://docs.determinate.systems/determinate-nix/opentelemetry
[flakehub]: https://flakehub.com
[grafana]: https://grafana.com/oss/grafana
[otel-collector]: https://opentelemetry.io/docs/collector
[process-compose]: https://f1bonacc1.github.io/process-compose
[tempo]: https://grafana.com/oss/tempo

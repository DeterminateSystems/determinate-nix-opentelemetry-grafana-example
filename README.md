# Determinate Nix OpenTelemetry tracing with Grafana

[![FlakeHub](https://img.shields.io/endpoint?url=https://flakehub.com/f/DeterminateSystems/determinate-nix-opentelemetry-grafana-example/badge)](https://flakehub.com/flake/DeterminateSystems/determinate-nix-opentelemetry-grafana-example)

This example project demonstrates what you can learn about your Nix builds from the [OpenTelemetry traces][determinate-nix-otel] that [Determinate Nix][determinate-nix] emits.
It runs a local tracing stack, generates realistic Nix traces in a loop, and presents the results in a [Grafana] dashboard.
That dashboard answers questions you'd ask about your own build setup, such as whether the binary cache is doing its job, what's failing, where the build time goes, and which packages are being rebuilt but shouldn't.

## Running the example

> [!IMPORTANT]
> To run the stack, you'll need [Determinate Nix][determinate-nix] 3.23.0 or later (otherwise you won't get any traces to visualize).

Run the example using the flake published on [FlakeHub]:

```shell
nix run "https://flakehub.com/f/DeterminateSystems/determinate-nix-opentelemetry-grafana-example/0"
```

Run it from a local clone of this repo:

```shell
nix run
```

Then open your browser to http://127.0.0.1:3000.

The example uses [process-compose] to start [Grafana Tempo][tempo], an [OpenTelemetry Collector][otel-collector], and [Grafana], generates some [Determinate Nix traces][determinate-nix-otel], and then serves a Grafana dashboard locally.
It stores its data in a `.data` directory inside your current directory, so if you're running from the flakeref, you may need to delete that later.

[determinate-nix]: https://docs.determinate.systems/determinate-nix
[determinate-nix-otel]: https://docs.determinate.systems/determinate-nix/opentelemetry
[flakehub]: https://flakehub.com
[grafana]: https://grafana.com/oss/grafana
[otel-collector]: https://opentelemetry.io/docs/collector
[process-compose]: https://f1bonacc1.github.io/process-compose
[tempo]: https://grafana.com/oss/tempo

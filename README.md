# Determinate Nix traces in Grafana Tempo

This repo provides an example project for sending [OpenTelemetry] traces from [Determinate Nix][det-nix] to a local [Grafana Tempo][tempo] instance and enables you to explore them in [Grafana].
Everything is open source and orchestrated by [process-compose].

> [!NOTE]
> You'll need Determinate Nix version 3.23.0 or later to run this example.
> You can check your current version by running `nix --version`.

## Start the stack

To run the service stack using [process-compose]:

```shell
nix run
```

Alternatively, run this from inside the development environment:

```shell
nix develop
process-compose up
```

That starts up these services:

| Service | Address                 | Purpose                    |
| ------- | ----------------------- | -------------------------- |
| Tempo   | `http://localhost:4318` | OTLP/HTTP trace receiver   |
| Tempo   | `http://localhost:3200` | Query API                  |
| Grafana | `http://localhost:3000` | Nix dashboard (no login)   |

Grafana is provisioned with Tempo as its default data source and opens on a ready-made **Where Nix spends its time** dashboard.
All state lives in `./.data`, so you can run `rm -rf .data` to get a clean slate.

## Send traces from Nix

Tracing in Determinate Nix is off by default.
Set `OTEL_EXPORTER_OTLP_ENDPOINT` to turn it on for a single command:

```shell
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318 \
  nix build --no-link "https://flakehub.com/f/NixOS/nixpkgs/0.1#cowsay"
```

The development environment includes a convenient `trace` wrapper script that sets the variable for you:

```shell
trace build --no-link "https://flakehub.com/f/NixOS/nixpkgs/0.1#cowsay"
trace flake check
```

Set `NIX_DEBUG_OTEL=1` to print the trace ID to stderr so you can look it up directly.

## Seed it with data

To provide some initial data for the dashboard without waiting for real work, run the seed script while the stack is running:

```shell
nix run .#seed       # or just `seed` inside `nix develop`
ROUNDS=5 seed        # specify a number of rounds to add more data
```

The script takes about a minute per round and runs a mix of traced commands: evaluations, substitutions of a handful of packages from binary caches, a few small builds (one of which fails on purpose), forced rebuilds with `--rebuild` (one of which fails the determinism check on purpose), and some errors.
Substitutions go into throwaway stores, so they always download something and need no daemon tracing.
Packages come from several Nixpkgs releases (unstable, 26.05, 25.11, and 25.05), with the pairing rotating each round.
Set `SEED_PACKAGES` to pick the packages and `NIXPKGS_INPUTS` to pick the flake references, both space-separated.

On Linux, the builds run in a throwaway store.
macOS can't build in a throwaway store, so the builds go through your Nix daemon and only appear as `Build` spans once daemon tracing is enabled (see below).

## Trace the Nix daemon

Environment variables only affect the Nix client.
The daemon ignores OTLP settings sent by clients, so builds and substitutions that run in the daemon appear only once you enable tracing in `/etc/nix/nix.custom.conf`:

```ini
otlp = true
otlp-endpoint = http://localhost:4318
```

Restart the daemon when you've updated the configuration.
Daemon spans show up under the client's `daemon connection` span with `service.name` set to `nix-daemon`.

## The dashboard

<http://localhost:3000> opens the **Where Nix spends its time** dashboard.
Every Nix command spends its time in three steps, one after another: evaluating, checking caches for what's missing, and fetching and building.
The dashboard shows how time divides between them and then drills into each one:

- **Headline:** number of runs, median and p95 run duration, total time in Nix
- **Where the time goes:** time per step, as a total and over time; run duration; busy time for substitutions vs builds; the longest runs (filter with the **Minimum run duration** variable)
- **Evaluating:** longest evaluations and flake input fetches
- **Checking caches:** time lost to cache misses, and cache lookup time for hits vs misses
- **Fetching and building:** longest builds and substitutions

The charts lag real time by about a minute.
The dashboard is a provisioned file at `config/grafana/dashboards/nix-time.json`.
You can edit the configuration in the UI, but those changes are ephemeral and thus lost on restart unless you export the JSON back to that file.

## Explore in Grafana

For ad hoc queries, open <http://localhost:3000/explore>, choose the **Tempo** data source, and use the **Search** tab or a TraceQL query like these:

```traceql
# Total time in each step of a Nix command
{ name =~ "EvaluateFlakeDerivationOutput|QueryMissing|Realise" } | sum_over_time(duration) by (name)

# Every substitution, with the package and the cache it came from
{ name = "Substitute" } | select(span.nix.store.name, span.nix.substituter)

# Failed HTTP requests
{ span.http.response.status_code >= 400 } | select(span.url.full, span.http.response.status_code)

# Downloads that took longer than a second
{ name = "FileTransfer" && duration > 1s }

# Average substitution time per binary cache, as a chart
{ name = "Substitute" } | avg_over_time(duration) by (span.nix.substituter)
```

See the [Determinate Nix OpenTelemetry docs][docs] for the full list of spans and attributes.

## Repo layout

```
flake.nix                                   # dev shell, `nix run` app, `trace` and `seed`
process-compose.yaml                        # Tempo + Grafana processes
seed.sh                                     # fills Tempo with sample traces
config/tempo.yaml                           # single-binary Tempo, local storage
config/grafana/dashboards/nix-time.json     # the Where Nix spends its time dashboard
config/grafana/provisioning/                # Tempo data source and dashboard provider
```

[det-nix]: https://docs.determinate.systems/determinate-nix
[docs]: https://docs.determinate.systems/determinate-nix/opentelemetry
[grafana]: https://grafana.com/oss/grafana
[opentelemetry]: https://opentelemetry.io
[process-compose]: https://github.com/F1bonacc1/process-compose
[tempo]: https://grafana.com/oss/tempo

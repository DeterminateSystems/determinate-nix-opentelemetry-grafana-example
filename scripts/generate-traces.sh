nixpkgs="https://flakehub.com/f/DeterminateSystems/nixpkgs-weekly/0.1"
packages=(hello cowsay figlet)
interval="${TRACE_INTERVAL:-30}"
ready_marker="$DATA_DIR/traces-ready"

rm -f "$ready_marker"

echo "Sending traces to $OTEL_EXPORTER_OTLP_ENDPOINT every ${interval}s"

round=1
while true; do
  echo "Round $round"
  seed="$(date +%s)"

  nix eval --refresh --no-eval-cache "$nixpkgs#hello.version"

  for package in "${packages[@]}"; do
    nix store delete "$nixpkgs#$package" >/dev/null 2>&1 || true
  done

  nix build --no-link "${packages[@]/#/$nixpkgs#}"

  nix build --no-link --file "$DEMO_DERIVATION" --argstr seed "$seed" fast medium slow

  echo "Running a build that fails on purpose"
  nix build --no-link --file "$DEMO_DERIVATION" --argstr seed "$seed" broken || true

  if [[ ! -e "$ready_marker" ]]; then
    mkdir -p "$DATA_DIR"
    touch "$ready_marker"
    echo "First round done. Grafana is starting at http://127.0.0.1:3000"
  fi

  round=$((round + 1))
  sleep "$interval"
done

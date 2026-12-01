nixpkgs="https://flakehub.com/f/DeterminateSystems/nixpkgs-weekly/0.1"
packages=(hello cowsay figlet)
interval="${TRACE_INTERVAL:-30}"
ready_marker="$DATA_DIR/traces-ready"
fix_marker="$DATA_DIR/fix-impurity"

rm -f "$ready_marker"

echo "Sending traces to $OTEL_EXPORTER_OTLP_ENDPOINT every ${interval}s"
echo "To fix the demo project's impure build, run: touch $fix_marker"

round=1
while true; do
  echo "Round $round"

  nix eval --no-eval-cache "$nixpkgs#hello.version" || true

  # Delete a few packages so that every round substitutes them from a cache,
  # like a fresh builder would.
  for package in "${packages[@]}"; do
    nix store delete "$nixpkgs#$package" >/dev/null 2>&1 || true
  done
  nix build --no-link "${packages[@]/#/$nixpkgs#}" || true

  fix_impurity=false
  if [[ -e "$fix_marker" ]]; then
    fix_impurity=true
  fi
  echo "Building the demo project (fixImpurity = $fix_impurity)"
  nix build --no-link --keep-going --file "$DEMO_DERIVATION" \
    --argstr coreutils "$COREUTILS" --arg fixImpurity "$fix_impurity" \
    build-info api-server api-server-tests docs || true

  if [[ ! -e "$ready_marker" ]]; then
    mkdir -p "$DATA_DIR"
    touch "$ready_marker"
    echo "First round done. Grafana is starting at http://127.0.0.1:3000"
  fi

  round=$((round + 1))
  sleep "$interval"
done

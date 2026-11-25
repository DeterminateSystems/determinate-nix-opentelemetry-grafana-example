nixpkgs="https://flakehub.com/f/DeterminateSystems/nixpkgs-weekly/0.1"

echo "Sending traces to $OTEL_EXPORTER_OTLP_ENDPOINT"

nix eval "$nixpkgs#hello.version"

nix build --no-link "$nixpkgs#hello" "$nixpkgs#cowsay"

nix build --no-link --file "$DEMO_DERIVATION" --argstr seed "$(date +%s)"

nix build --no-link --file "$DEMO_DERIVATION" --argstr seed "$(date +%s)" --arg fail true || true

echo "Done. Grafana is starting at http://127.0.0.1:3000/explore"

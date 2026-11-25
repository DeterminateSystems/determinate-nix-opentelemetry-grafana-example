nixpkgs="https://flakehub.com/f/DeterminateSystems/nixpkgs-weekly/0.1"
packages=(hello cowsay figlet lolcat)
seed="$(date +%s)"

echo "Sending traces to $OTEL_EXPORTER_OTLP_ENDPOINT"

nix eval --refresh --no-eval-cache "$nixpkgs#hello.version"

for package in "${packages[@]}"; do
  nix store delete "$nixpkgs#$package" >/dev/null 2>&1 || true
done

nix build --no-link "${packages[@]/#/$nixpkgs#}"

nix build --no-link --file "$DEMO_DERIVATION" --argstr seed "$seed" fast medium slow

echo "Running a build that fails on purpose"
nix build --no-link --file "$DEMO_DERIVATION" --argstr seed "$seed" broken || true

echo "Done. Grafana is starting at http://127.0.0.1:3000"

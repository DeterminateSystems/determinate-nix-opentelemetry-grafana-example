#!/usr/bin/env bash
#
# Fills Tempo with realistic Nix traces by running a mix of traced commands:
# evaluations, binary cache substitutions, builds, forced rebuilds, and a few
# failures.
#
# Substitutions go into throwaway stores so they always download something
# and run entirely in the client process (no daemon tracing needed).
#
# Environment:
#   ROUNDS            how many times to repeat the whole run (default 1)
#   SEED_PACKAGES     space-separated Nixpkgs attributes to substitute
#   NIXPKGS_INPUTS    space-separated Nixpkgs flake references; packages are
#                     spread across them, rotating each round

set -euo pipefail

export OTEL_EXPORTER_OTLP_ENDPOINT="${OTEL_EXPORTER_OTLP_ENDPOINT:-http://localhost:4318}"

rounds="${ROUNDS:-1}"
read -r -a inputs <<<"${NIXPKGS_INPUTS:-https://flakehub.com/f/NixOS/nixpkgs/0.1 https://flakehub.com/f/NixOS/nixpkgs/0.2605 https://flakehub.com/f/NixOS/nixpkgs/0.2511 https://flakehub.com/f/NixOS/nixpkgs/0.2505}"
read -r -a packages <<<"${SEED_PACKAGES:-hello jq ripgrep fd tree bat zstd htop}"

if ! curl --silent --fail --max-time 2 "http://localhost:13133/" >/dev/null; then
  echo "The OpenTelemetry Collector isn't running. Start the stack first with \`nix run .\` or \`process-compose up\`." >&2
  exit 1
fi

# Nix refuses store paths with symlinks in them, like macOS's /var
work="$(cd "$(mktemp -d)" && pwd -P)"
cleanup() {
  chmod -R u+w "$work" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

# Builders run with no PATH, so there's no `sleep`. Burn time with shell
# built-ins instead (roughly 500k iterations per second).
declare -A busy_loops=([fast]=0 [medium]=1000000 [slow]=3000000)
busy_loop() { echo "i=0; while [ \$i -lt $1 ]; do i=\$((i+1)); done"; }

# Prints a trivial derivation named seed-NAME whose builder runs SCRIPT
seed_drv() {
  printf 'derivation { name = "seed-%s"; system = builtins.currentSystem; builder = "/bin/sh"; args = [ "-c" "%s" ]; }' "$1" "$2"
}

step() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# Runs a traced Nix command, warning (but carrying on) if it fails
run() {
  if ! nix "$@" >/dev/null 2>&1; then
    printf '    warning: command failed: nix %s\n' "$(echo "$*" | tr -s ' \n' ' ' | cut -c1-120)" >&2
  fi
}

# Runs a traced Nix command that's supposed to fail, for error spans
expect_failure() {
  if nix "$@" >/dev/null 2>&1; then
    printf '    warning: command unexpectedly succeeded: nix %s\n' "$*" >&2
  fi
}

for round in $(seq 1 "$rounds"); do
  [[ "$rounds" -gt 1 ]] && step "Round $round of $rounds"

  # Pair each package with a Nixpkgs input, shifting the pairing every round
  # so repeated rounds fetch each package from several releases
  installables=()
  for i in "${!packages[@]}"; do
    installables+=("${inputs[$(((i + round - 1) % ${#inputs[@]}))]}#${packages[$i]}")
  done

  step "Evaluating packages"
  for installable in "${installables[@]}"; do
    run eval --raw "$installable.name"
  done

  step "Substituting packages from binary caches"
  for installable in "${installables[@]}"; do
    echo "    $installable"
    run build --no-link --store "$work/store-$round-${installable##*#}" "$installable"
  done

  step "Building derivations"
  # A diverted store can build in-process on Linux; macOS needs the daemon,
  # whose spans only appear when daemon tracing is enabled in nix.custom.conf
  build_store=()
  if [[ "$(uname -s)" == "Linux" ]]; then
    build_store=(--store "$work/store-$round-builds")
  fi
  # Unique per run, so these always build instead of hitting the store
  nonce="$(date +%s)-$RANDOM"
  for name in "${!busy_loops[@]}"; do
    run build --no-link "${build_store[@]}" --impure --expr \
      "$(seed_drv "$name" "$(busy_loop "${busy_loops[$name]}"); echo $nonce > \$out")"
  done
  run build --no-link "${build_store[@]}" --impure --expr \
    "$(seed_drv nondeterministic "echo \$RANDOM-$nonce > \$out")"
  expect_failure build --no-link "${build_store[@]}" --impure --expr \
    "$(seed_drv broken "echo $nonce; exit 1")"

  step "Forcing rebuilds"
  # --rebuild builds already-valid outputs again and compares the results.
  # The deterministic ones pass; the nondeterministic one fails the check.
  for name in "${!busy_loops[@]}"; do
    run build --no-link --rebuild "${build_store[@]}" --impure --expr \
      "$(seed_drv "$name" "$(busy_loop "${busy_loops[$name]}"); echo $nonce > \$out")"
  done
  expect_failure build --no-link --rebuild "${build_store[@]}" --impure --expr \
    "$(seed_drv nondeterministic "echo \$RANDOM-$nonce > \$out")"

  step "Producing a few errors"
  expect_failure eval --raw "${inputs[0]}#thisPackageDoesNotExist.name"
  expect_failure store prefetch-file "https://cache.nixos.org/this-file-does-not-exist"
done

if [[ "$(nix config show otlp 2>/dev/null)" != "true" ]]; then
  cat <<'EOF'

Note: daemon tracing is off, so builds that ran through the Nix daemon have no
Build spans. To capture them, add this to /etc/nix/nix.custom.conf and restart
the daemon:

  otlp = true
  otlp-endpoint = http://localhost:4318
EOF
fi

step "Done. Traces take up to a minute to show up in the dashboard charts: http://localhost:3000"

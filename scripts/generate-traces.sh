# Generates Nix traces that look like a CI system building a monorepo
# (scripts/demo.nix). Each round is a new commit that changes a few packages,
# and some commits break a package until a later commit fixes it.
#
# Written for bash 3.2 (macOS's /bin/bash), so no associative arrays.

nixpkgs="https://flakehub.com/f/DeterminateSystems/nixpkgs-weekly/0.1"
interval="${TRACE_INTERVAL:-15}"
fix_marker="$DATA_DIR/fix-impurity"
state_file="$DATA_DIR/demo-project.json"

# Small tools from Nixpkgs. Each round deletes a few of them and downloads them
# again, the way a fresh builder would.
tools=(hello cowsay figlet jq ripgrep fd tree htop bat hyperfine tokei fzf)

# Packages in scripts/demo.nix that a commit can change.
sources=(
  core-lib db-lib api-server worker web-frontend docs
  api-server-tests worker-tests integration-tests
)
# Index into `sources`, weighted so services, tests, and docs change more
# often than the shared libraries that most of the project depends on.
weighted=(0 1 2 2 2 3 3 4 4 4 5 5 6 6 7 8)

# Packages that CI builds. Their dependencies cover the rest of the project.
targets=(
  api-server-image web-frontend docs
  api-server-tests worker-tests integration-tests
)

# For each package in `sources`, the number of the last commit that changed it.
changed_at=()
for i in "${!sources[@]}"; do
  changed_at[i]=0
done

commit=0
broken=""   # The package a bad commit has broken, if any
fixed_at=0  # The commit that fixes it

# When process-compose stops this script, stop the command it's running too.
# Otherwise that command keeps running after the script exits, and
# process-compose waits for it before it can shut down.
stop() {
  trap - TERM INT
  # shellcheck disable=SC2046
  kill $(jobs -p) 2>/dev/null || true
  wait
  exit 0
}
trap stop TERM INT

# Runs a command in the background and waits for it. Bash runs a trap only
# after the current foreground command finishes, but it interrupts `wait`
# right away.
run() {
  "$@" &
  wait $!
}

# Sets `picked` to a random argument. It doesn't print it, because $RANDOM
# doesn't advance in a command substitution's subshell in older bash versions.
pick() {
  local items=("$@")
  picked=${items[RANDOM % ${#items[@]}]}
}

# Records that the current commit changes the package named $1.
change() {
  local i
  for i in "${!sources[@]}"; do
    if [[ "${sources[i]}" == "$1" ]]; then
      changed_at[i]=$commit
    fi
  done
}

# Writes the project state for scripts/demo.nix.
write_state() {
  local json="" i broken_json=""
  for i in "${!sources[@]}"; do
    json+="\"${sources[i]}\":${changed_at[i]},"
  done
  if [[ -n "$broken" ]]; then
    broken_json="\"$broken\""
  fi
  printf '{"changed":{%s},"broken":[%s]}\n' "${json%,}" "$broken_json" >"$state_file"
}

mkdir -p "$DATA_DIR"

echo "Sending traces to $OTEL_EXPORTER_OTLP_ENDPOINT about every ${interval}s"
echo "To fix the demo project's impure build, run: touch $fix_marker"

while true; do
  commit=$((commit + 1))

  # Each commit changes one to three packages.
  for ((i = 0; i < 1 + RANDOM % 3; i++)); do
    pick "${weighted[@]}"
    changed_at[picked]=$commit
  done

  # About one commit in eight breaks a package, and a commit two to four
  # rounds later fixes it.
  if [[ -n "$broken" && $commit -ge $fixed_at ]]; then
    echo "Commit $commit fixes $broken"
    change "$broken"
    broken=""
  elif [[ -z "$broken" ]] && ((RANDOM % 100 < 12)); then
    pick "${weighted[@]}"
    broken=${sources[picked]}
    fixed_at=$((commit + 2 + RANDOM % 3))
    echo "Commit $commit breaks $broken"
    change "$broken"
  fi

  fix_impurity=false
  if [[ -e "$fix_marker" ]]; then
    fix_impurity=true
  fi

  write_state
  echo "Building commit $commit"

  pick "${tools[@]}"
  run nix eval --no-eval-cache "$nixpkgs#$picked.version" >/dev/null || true

  downloads=()
  for ((i = 0; i < 2 + RANDOM % 3; i++)); do
    pick "${tools[@]}"
    downloads+=("$nixpkgs#$picked")
    nix store delete "$nixpkgs#$picked" >/dev/null 2>&1 || true
  done
  run nix build --no-link "${downloads[@]}" || true

  run nix build --no-link --keep-going --file "$DEMO_DERIVATION" \
    --argstr coreutils "$COREUTILS" --arg fixImpurity "$fix_impurity" \
    --argstr stateFile "$state_file" "${targets[@]}" || true

  # Wait between half and one and a half times the interval.
  run sleep $((interval / 2 + RANDOM % (interval + 1)))
done

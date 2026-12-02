# Generates Nix traces that look like a CI system building a busy monorepo
# (scripts/demo.nix). Each round is a new commit on main that changes a few
# packages. Some commits break a package until a later commit fixes it, some
# rounds also build a pull request at the same time, and the time between
# rounds varies, with the occasional quiet stretch.
#
# Written for bash 3.2 (macOS's /bin/bash), so no associative arrays.

nixpkgs="https://flakehub.com/f/DeterminateSystems/nixpkgs-weekly/0.1"
interval="${TRACE_INTERVAL:-30}"
ready_marker="$DATA_DIR/traces-ready"
fix_marker="$DATA_DIR/fix-impurity"
state_dir="$DATA_DIR/demo-project"

# Small tools from Nixpkgs. Each job deletes a few of them and downloads them
# again, the way a fresh builder would.
tools=(hello cowsay figlet jq ripgrep fd tree htop bat hyperfine tokei fzf)

# Packages in scripts/demo.nix that a commit can change.
sources=(
  proto core-lib auth-lib db-lib http-lib metrics-lib api-server worker cli
  web-frontend docs api-server-tests worker-tests cli-tests integration-tests
)
# Index into `sources`, weighted so services, tests, and docs change more
# often than the shared libraries that most of the project depends on.
weighted=(0 1 2 3 4 5 6 6 6 6 7 7 7 8 8 9 9 9 10 10 11 11 11 12 12 13 14 14)

# Packages that CI builds. Their dependencies cover the rest of the project.
targets=(
  api-server-image worker-image web-frontend docs
  api-server-tests worker-tests cli-tests integration-tests
)

# For each package in `sources`, the number of the last commit that changed it.
changed_at=()
for i in "${!sources[@]}"; do
  changed_at[i]=0
done

commit=0
broken=""     # The package a bad commit on main has broken, if any
fix_round=0   # The round in which a later commit fixes it

# Sets `picked` to a random argument. It doesn't print it, because $RANDOM
# doesn't advance in a command substitution's subshell in older bash versions.
pick() {
  local items=("$@")
  picked=${items[RANDOM % ${#items[@]}]}
}

# Writes the project state for scripts/demo.nix. The optional second and third
# arguments describe a pull request on top of main: a package it changes and
# whether that change breaks it.
write_state() {
  local file="$1" pr_change="${2:-}" pr_breaks="${3:-}" json="" i n broken_json=""
  for i in "${!sources[@]}"; do
    n=${changed_at[i]}
    if [[ "${sources[i]}" == "$pr_change" ]]; then
      n=$((100000 + commit))
    fi
    json+="\"${sources[i]}\":$n,"
  done
  if [[ -n "$broken" ]]; then
    broken_json="\"$broken\""
  fi
  if [[ "$pr_breaks" == true ]]; then
    broken_json+="${broken_json:+,}\"$pr_change\""
  fi
  printf '{"changed":{%s},"broken":[%s]}\n' "${json%,}" "$broken_json" >"$file"
}

# Runs one CI job: evaluates something from Nixpkgs, downloads a few tools,
# and builds the project as described by the state file in $2.
run_job() {
  local name="$1" state_file="$2" downloads=() i
  echo "[$name] Building commit $commit"

  pick "${tools[@]}"
  nix eval --no-eval-cache "$nixpkgs#$picked.version" >/dev/null || true

  for ((i = 0; i < 2 + RANDOM % 3; i++)); do
    pick "${tools[@]}"
    downloads+=("$nixpkgs#$picked")
    nix store delete "$nixpkgs#$picked" >/dev/null 2>&1 || true
  done
  nix build --no-link "${downloads[@]}" || true

  nix build --no-link --keep-going --option timeout 60 --file "$DEMO_DERIVATION" \
    --argstr coreutils "$COREUTILS" --arg fixImpurity "$fix_impurity" \
    --argstr stateFile "$state_file" "${targets[@]}" || true
  echo "[$name] Done"
}

rm -f "$ready_marker"
mkdir -p "$state_dir"

echo "Sending traces to $OTEL_EXPORTER_OTLP_ENDPOINT about every ${interval}s"
echo "To fix the demo project's impure build, run: touch $fix_marker"

round=1
while true; do
  commit=$((commit + 1))

  # A new commit on main changes one to three packages.
  for ((i = 0; i < 1 + RANDOM % 3; i++)); do
    pick "${weighted[@]}"
    changed_at[picked]=$commit
  done

  if [[ -n "$broken" && $round -ge $fix_round ]]; then
    echo "Commit $commit fixes $broken"
    for i in "${!sources[@]}"; do
      if [[ "${sources[i]}" == "$broken" ]]; then
        changed_at[i]=$commit
      fi
    done
    broken=""
  elif [[ -z "$broken" ]] && ((RANDOM % 100 < 12)); then
    pick "${weighted[@]}"
    broken=${sources[picked]}
    fix_round=$((round + 2 + RANDOM % 3))
    echo "Commit $commit breaks $broken"
    for i in "${!sources[@]}"; do
      if [[ "${sources[i]}" == "$broken" ]]; then
        changed_at[i]=$commit
      fi
    done
  fi

  fix_impurity=false
  if [[ -e "$fix_marker" ]]; then
    fix_impurity=true
  fi

  write_state "$state_dir/main.json"
  run_job main "$state_dir/main.json" &

  # About a quarter of the time, CI also builds a pull request. One in five
  # pull requests breaks the package it changes.
  if ((RANDOM % 100 < 25)); then
    pr_breaks=false
    if ((RANDOM % 100 < 20)); then
      pr_breaks=true
    fi
    pick "${weighted[@]}"
    write_state "$state_dir/pr.json" "${sources[picked]}" "$pr_breaks"
    run_job pull-request "$state_dir/pr.json" &
  fi

  wait

  if [[ ! -e "$ready_marker" ]]; then
    touch "$ready_marker"
    echo "First round done. Grafana is starting at http://127.0.0.1:3000"
  fi

  # Wait between a third and five thirds of the interval, and now and then go
  # quiet for a few minutes.
  if ((RANDOM % 100 < 8)); then
    pause=$((120 + RANDOM % 120))
    echo "Quiet for ${pause}s"
  else
    pause=$((interval / 3 + RANDOM % (interval * 4 / 3 + 1)))
  fi

  round=$((round + 1))
  sleep "$pause"
done

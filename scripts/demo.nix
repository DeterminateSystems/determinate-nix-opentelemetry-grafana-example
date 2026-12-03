# A small monorepo that the trace generator builds over and over, as if a CI
# system were building each new commit.
#
# The trace generator writes a state file that records, for each package, the
# number of the last commit that changed it, plus the package that a bad commit
# broke, if any. A package's version comes from the last commit that changed it
# or any of its dependencies, so a package version maps to exactly one
# derivation, unless something impure sneaks in.
#
# build-info is where something impure sneaks in, in a way that's common in
# real projects: it records the time of evaluation, so its derivation changes
# every time. Nix can never reuse it, and everything that depends on it gets
# rebuilt too. Pass `--arg fixImpurity true` to record the version instead.
{
  coreutils,
  fixImpurity ? false,
  stateFile ? null,
}:

let
  bin = "${builtins.storePath coreutils}/bin";

  state =
    if stateFile == null then
      {
        changed = { };
        broken = [ ];
      }
    else
      builtins.fromJSON (builtins.readFile stateFile);

  max = a: b: if a > b then a else b;

  shellQuote = s: "'" + builtins.replaceStrings [ "'" ] [ "'\\''" ] s + "'";

  # The number of the last commit that changed a package or its dependencies.
  lastChange =
    name: builtins.foldl' max (state.changed.${name} or 0) (map lastChange (specs.${name}.deps or [ ]));

  version =
    name:
    "1.4.0+g${
      builtins.substring 0 7 (builtins.hashString "sha1" "commit-${toString (lastChange name)}")
    }";

  # Each package's build takes `duration` seconds give or take 30%, and about
  # one build in 20 takes twice as long. The durations are short so that the
  # dashboard fills up quickly.
  #
  # error: what the build prints when a bad commit has broken it.
  # flaky: errors that a flaky test prints about 7% of the time.
  specs = {
    core-lib = {
      duration = 1;
      error = "error[E0308]: mismatched types\n  --> src/store/path.rs:88:22";
    };
    db-lib = {
      deps = [ "core-lib" ];
      duration = 2;
      error = "error[E0599]: no method named `fetch_optional` found for struct `QueryBuilder`\n  --> src/queries.rs:203:14";
    };
    build-info = {
      duration = 1;
      log = "Recording build metadata";
    };
    api-server = {
      deps = [
        "db-lib"
        "build-info"
      ];
      duration = 4;
      error = "error[E0061]: this function takes 3 arguments but 2 arguments were supplied\n  --> src/routes/upload.rs:142:17";
    };
    worker = {
      deps = [
        "db-lib"
        "build-info"
      ];
      duration = 3;
      error = "error[E0382]: borrow of moved value: `job`\n  --> src/queue.rs:76:31";
    };
    web-frontend = {
      duration = 4;
      log = "vite v6.2.0 building for production...";
      error = "src/components/BuildList.tsx(88,5): error TS2322: Type 'string | undefined' is not assignable to type 'string'.";
    };
    docs = {
      duration = 1;
      log = "Building the documentation site";
      error = "error: broken link in reference/auth.md: #token-scopes doesn't exist";
    };
    api-server-tests = {
      deps = [ "api-server" ];
      duration = 2;
      log = "running 148 tests";
      error = "FAIL test_upload_resume: assertion failed: `(left == right)`\n  left: `206`\n right: `200`";
      flaky = [
        "FAIL test_upload_artifact: connection reset by peer"
        "FAIL test_rate_limit_window: expected status 429, got 200"
      ];
    };
    worker-tests = {
      deps = [ "worker" ];
      duration = 2;
      log = "running 63 tests";
      error = "FAIL test_retry_backoff: expected 3 retries, got 2";
      flaky = [ "FAIL test_queue_drain: timed out after 30s waiting for job 1834" ];
    };
    integration-tests = {
      deps = [
        "api-server"
        "worker"
      ];
      duration = 3;
      log = "Starting api-server and worker for end-to-end tests";
      error = "FAIL test_end_to_end_upload: api-server returned 500: column \"priority\" does not exist";
      flaky = [ "FAIL test_end_to_end_upload: worker didn't pick up job within 10s" ];
    };
    api-server-image = {
      deps = [ "api-server" ];
      duration = 1;
      log = "Building OCI image api-server";
    };
  };

  # Prints one of `messages` to stderr and fails.
  failWithOneOf =
    messages:
    let
      count = builtins.length messages;
      cases = builtins.genList (
        i: "${toString i}) printf '%s\\n' ${shellQuote (builtins.elemAt messages i)} >&2 ;;"
      ) count;
    in
    ''
      case $(( $(rand) % ${toString count} )) in
      ${builtins.concatStringsSep "\n" cases}
      esac
      exit 1
    '';

  mkPackage =
    name: spec:
    let
      deps = spec.deps or [ ];
      broken = builtins.elem name state.broken;
      stamp =
        if fixImpurity then "version ${version name}" else "built at ${toString builtins.currentTime}";
    in
    derivation {
      name = "${name}-${version name}";
      system = builtins.currentSystem;
      builder = "/bin/sh";
      PATH = bin;
      args = [
        "-c"
        ''
          rand() { od -An -N2 -tu2 /dev/urandom | tr -d ' '; }

          echo ${shellQuote (spec.log or "Compiling ${name} v${version name}")}

          # Duration in tenths of a second.
          d=$(( ${toString (spec.duration * 10)} * (70 + $(rand) % 61) / 100 ))
          if [ $(( $(rand) % 100 )) -lt 5 ]; then
            d=$(( d * 2 ))
          fi
          sleep $(( d / 10 )).$(( d % 10 ))

          ${if broken then failWithOneOf [ spec.error ] else ""}
          ${
            if spec ? flaky then
              ''
                if [ $(( $(rand) % 100 )) -lt 7 ]; then
                  ${failWithOneOf spec.flaky}
                fi
              ''
            else
              ""
          }
          ${
            if name == "build-info" then
              "echo ${shellQuote stamp} > $out"
            else
              ''
                echo ${shellQuote "${name} ${version name}"} > $out
                ${builtins.concatStringsSep "\n" (map (dep: "echo ${packages.${dep}} >> $out") deps)}
              ''
          }
          echo "Finished ${name}"
        ''
      ];
    };

  packages = builtins.mapAttrs mkPackage specs;
in
packages

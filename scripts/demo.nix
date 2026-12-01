# A small "project" that the trace generator builds every round.
#
# build-info has a bug that's common in real projects: it records the time of
# evaluation, so its derivation hash changes every time. Nix can never reuse
# it, and everything that depends on it gets rebuilt too.
#
# Pass `--arg fixImpurity true` to record a fixed commit instead. Each package
# is then built once and reused after that.
{
  coreutils,
  fixImpurity ? false,
}:

let
  bin = "${builtins.storePath coreutils}/bin";

  mkPackage =
    pname: version: script:
    derivation {
      name = "${pname}-${version}";
      system = builtins.currentSystem;
      builder = "/bin/sh";
      args = [
        "-c"
        script
      ];
      PATH = bin;
    };

  stamp = if fixImpurity then "commit 3f9c2ab" else "built at ${toString builtins.currentTime}";

  build-info = mkPackage "build-info" "1.4.0" ''
    sleep 1
    echo "${stamp}" > $out
  '';

  api-server = mkPackage "api-server" "1.4.0" ''
    sleep 8
    cat ${build-info} > $out
  '';

  # Fails about one time in five, like a test that talks to the network.
  api-server-tests = mkPackage "api-server-tests" "1.4.0" ''
    sleep 4
    if [ "$(od -An -N1 -tu1 /dev/urandom | tr -d ' ')" -lt 51 ]; then
      echo "FAIL test_upload_artifact: connection reset by peer" >&2
      exit 1
    fi
    cat ${api-server} > $out
  '';

  # Doesn't depend on build-info, so it's built once and then reused.
  docs = mkPackage "docs" "1.4.0" ''
    sleep 3
    echo "API reference" > $out
  '';
in
{
  inherit
    build-info
    api-server
    api-server-tests
    docs
    ;
}

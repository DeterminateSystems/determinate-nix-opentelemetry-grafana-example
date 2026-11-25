{ seed }:

let
  mkDemo =
    name: script:
    derivation {
      inherit name;
      system = builtins.currentSystem;
      builder = "/bin/sh";
      args = [
        "-c"
        script
      ];
    };

  sleepFor = seconds: mkDemo "demo-${toString seconds}s" "sleep ${toString seconds}; echo ${seed} > $out";
in
{
  fast = sleepFor 1;
  medium = sleepFor 3;
  slow = sleepFor 6;
  broken = mkDemo "demo-broken" "echo ${seed}; echo 'intentional failure' >&2; exit 1";
}

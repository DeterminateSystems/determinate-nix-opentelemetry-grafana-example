{
  seed,
  fail ? false,
}:

derivation {
  name = "otel-demo";
  system = builtins.currentSystem;
  builder = "/bin/sh";
  args = [
    "-c"
    (if fail then "echo 'intentional failure' >&2; exit 1" else "sleep 2; echo ${seed} > $out")
  ];
}

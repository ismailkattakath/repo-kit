# lib.cliSpecDrift: the ONE home of the committed-CLI-reference drift check that scrape-harness
# (nix/consumer.nix checks.cli-spec-drift) and nix-apify (nix/consumer.nix checks.cli-spec-drift) each
# carried (fleet d3b-13). GOES RED WHEN the committed doc differs from the built CLI's
# `cli spec --format md`, or when a drifted copy passes `--check` (the proof that the check can fail).
#
#   checks.cli-spec-drift = repo-kit.lib.cliSpecDrift {
#     inherit pkgs;
#     cli = "${exe} --harness \"$h\"";       # the command `cli spec --format md --check FILE` follows
#     doc = ./docs/cli.md;
#     regenerate = "my-cli cli spec --format md > docs/cli.md";
#     setup = ''h=${root}/harness.toml'';    # optional: env the CLI needs, run first in $TMPDIR
#   };
_:
{
  pkgs,
  cli,
  doc,
  regenerate,
  setup ? "",
  name ? "cli-spec-drift",
}:
pkgs.runCommandLocal name { } ''
  export HOME="$TMPDIR"; cd "$TMPDIR"
  ${setup}
  [ -f ${doc} ] || { echo "${name}: no ${baseNameOf (toString doc)}: \`${regenerate}\`" >&2; exit 1; }
  ${cli} cli spec --format md --check ${doc} \
    || { echo "${name}: regenerate it with \`${regenerate}\`" >&2; exit 1; }
  { cat ${doc}; echo "drift"; } > mutated
  if ${cli} cli spec --format md --check mutated >/dev/null 2>&1; then
    echo "${name}: a drifted copy passed --check" >&2; exit 1
  fi
  touch "$out"
''

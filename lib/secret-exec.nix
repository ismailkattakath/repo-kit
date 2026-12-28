# lib.secretExec: the ONE home of the "read each needed secret from its Keychain item by NAME" step
# that scrape-harness (nix/consumer.nix refreshApp) and nix-apify (nix/consumer.nix refreshApp) each
# carried a copy of (fleet d3b-13). Same loop, same messages, same exit codes; only the hint differs.
#
#   text = lib.secretExec { secretItems = { APIFY_TOKEN = "apify:api.apify.com:token"; };
#                           hint = "mkConsumer"; } + ''
#     say() { echo "my-cli refresh: $*" >&2; }
#     secret_exec_run "$exe" APIFY_TOKEN   # sets the array `run`
#     exec "''${run[@]}" refresh "$@"
#   '';
#
# For each NAME: already set in the environment -> used as is (a CI, a parent `secret exec`);
# else the item is $<NAME>_ITEM, else secretItems.<NAME>; none -> exit 2 naming both ways to set it.
# Any item to read -> `run=(secret exec NAME=item ... -- EXE)`; `secret` comes from the host PATH (the
# operator's fleet tool), never the store, and its absence is exit 2. Item NAMES only, never values.
# The caller defines `say` (one line to stderr) before calling secret_exec_run.
{ lib }:
{
  secretItems ? { },
  # Where secretItems is passed, for the "has no Keychain item" message: "pass secretItems.$name to <hint>".
  hint,
}:
''
  secret_exec_run() { # $1 the executable; $2.. the env names it needs -> sets the array `run`
    local exe="$1"; shift
    local -A items=(${
      lib.concatStrings (lib.mapAttrsToList (n: v: "[${n}]=${lib.escapeShellArg v} ") secretItems)
    })
    local -a pairs=()
    local name over item
    for name in "$@"; do
      [ -n "''${!name:-}" ] && continue # already set (e.g. a CI or a parent `secret exec`)
      over="''${name}_ITEM"
      item="''${!over:-''${items[$name]:-}}"
      [ -n "$item" ] || { say "$name is needed and has no Keychain item: set $over, or pass secretItems.$name to ${hint}"; exit 2; }
      pairs+=("$name=$item")
    done
    run=("$exe")
    if [ "''${#pairs[@]}" -gt 0 ]; then
      command -v secret >/dev/null || { say "\`secret\` is not on PATH, so ''${pairs[*]%%=*} cannot be read"; exit 2; }
      run=(secret exec "''${pairs[@]}" -- "$exe")
    fi
  }
''

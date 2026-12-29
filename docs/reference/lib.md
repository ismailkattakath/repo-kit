# repo-kit lib

Functions a consumer calls as `inputs.repo-kit.lib.<name>`. Each has one home here, so a fix
reaches every repository on its next lock bump. Each is proved by `checks.lib-twins-cases`
(passes on a good fixture, fails on each bad one).

| Function | What it is | Was |
|---|---|---|
| `adultVocab` | the word-bounded denylist ERE for a public tree's text files | scrape-harness `lib.adultVocab` (byte-identical) |
| `namesGate { pkgs, src, privateNames ? null, planted ? [ ] }` | a check that fails on `adultVocab` or a `privateNames` match in `src`, printing file:line only, with planted-violation proofs | scrape-harness `lib.namesGate` |
| `secretExec { secretItems ? { }, hint }` | shell text defining `secret_exec_run EXE NAME...`: each name not already set is read by Keychain item NAME (`$<NAME>_ITEM`, else `secretItems`) through `secret exec`; sets the array `run` | the loop in scrape-harness's and nix-apify's `nix/consumer.nix` `refreshApp` |
| `cliSpecDrift { pkgs, cli, doc, regenerate, setup ? "", name ? "cli-spec-drift" }` | a check that fails when `doc` differs from `<cli> cli spec --format md`, or when a drifted copy passes `--check` | `checks.cli-spec-drift` in both `nix/consumer.nix` |
| `dependabot { ... }` | the fleet's Dependabot file, outside the module | see [generated-files.md](generated-files.md#dependabot) |
| `systems` | the systems list the module defaults to | |
| `treefmtBase` | a treefmt-nix module: nixfmt, deadnix, statix and their priorities, all `mkDefault` (the kit's `treefmt` imports it) | the same three declared in kit.nix and in kattakath/nix-config's treefmt.nix (d3a-13) |

`repoKit.namesGate.enable = true` adds `checks.no-consumer-names` (`namesGate` over the flake's
own source) to a consumer; set `privateNames` only from outside the tree.

## Switching a consumer

- **namesGate / adultVocab:** read `inputs.repo-kit.lib.*` instead of `inputs.scrape-harness.lib.*`;
  nix-apify can then drop its scrape-harness input (d3b-14).
- **secretExec:** replace the `declare -A items` … `run=(secret exec …)` block with
  `lib.secretExec { inherit secretItems; hint = "mkConsumer"; }` before the text, then
  `secret_exec_run "$exe" "''${names[@]}"`. The messages and exit codes are unchanged.
- **treefmtBase:** in a flake that does not import the kit, `imports = [ inputs.repo-kit.lib.treefmtBase ];`
  in its treefmt-nix config, then drop its own nixfmt/deadnix/statix lines; extra formatters stay.
- **cliSpecDrift:** replace the hand-written `cli-spec-drift` derivation; `setup` carries what the
  CLI needs (scrape-harness: `SCRAPE_HARNESS_PIPELINE`, the data and state env vars).

Not here yet: `clispec.py`, the Python renderer behind `cli spec`. The two copies have diverged
(scrape-harness joins pipeline.toml, nix-apify reads its exit codes), so a shared core needs
repo-kit to ship a Python package and both CLIs refactored together (operator, 2026-12-28).

# The `repo-shape` check: a consumer's repository is in the fleet's shape (fleet benchmark
# B10, cluster C1). It asserts, on the flake's own source (`self`):
#   - CLAUDE.md at the root, non-empty, within claudeMdMaxBytes;
#   - .claude/settings.json with the fleet's attribution block (repoKit.claude.enable);
#   - LICENSE at the root (repoKit.license);
#   - the shared CI jobs: gitleaks, no-ai-trailer, arm-dependabot, update-flake-lock (with a
#     heartbeat-slug) and status-labels, each a `uses:` of the kattakath/.github reusable;
#   - every kattakath/.github pin is `@<sha> # vX.Y.Z` and within sharedPinMaxBehind releases
#     of lib/shared-pins.nix's head, or was the newest within cooldownDays of it (a newer tag
#     than the head passes);
#   - no `| grep -q` in a shell context under pipefail (.nix builders, bash workflows, scripts
#     that set it): a match reads as a miss when the producer gets SIGPIPE;
#   - no fleet input locked twice in flake.lock (`<input>_N` for an owner in fleetOwners);
#   - each caller in `callers` equals the template's copy, pins and per-repo inputs aside.
# Opt-in (operator, 2026-12-28): consumers track repo-kit main, so a default-on check would turn
# each consumer's next lock bump red before it is fixed. The template turns it on.
{
  config,
  lib,
  self,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.repoKit.shape;
  jobNames = [
    "gitleaks"
    "no-ai-trailer"
    "arm-dependabot"
    "update-flake-lock"
    "status-labels"
  ];
  callerFiles = [
    "arm-dependabot.yml"
    "status-labels.yml"
    "update-flake-lock.yml"
  ];
in
{
  options.repoKit.shape = {
    enable = mkOption {
      type = types.bool;
      default = false;
      description = "Add the `repo-shape` flake check (CLAUDE.md, .claude/settings.json attribution, LICENSE, the shared CI jobs, current kattakath/.github pins). Opt-in, so a repo-kit bump never turns an existing repository red; the template turns it on.";
    };
    sharedPinMaxBehind = mkOption {
      type = types.ints.unsigned;
      default = 1;
      description = "How many kattakath/.github releases behind the newest one the kit knows a pin may be. 1 absorbs Dependabot's 7-day cooldown.";
    };
    cooldownDays = mkOption {
      type = types.ints.unsigned;
      default = 7;
      description = "Also pass a pin whose release was still the newest within this many days before the head release (lib/shared-pins.nix dates), so releases that cluster inside Dependabot's 7-day cooldown count as one step. 0 turns it off.";
    };
    claudeMdMaxBytes = mkOption {
      type = types.nullOr types.ints.positive;
      default = 40000;
      description = "CLAUDE.md size ceiling in bytes (the 40000 B context-lint ceiling kattakath/nix-config gates its own CLAUDE.md at), or null for none.";
    };
    fleetOwners = mkOption {
      type = types.listOf types.str;
      default = import ../lib/fleet-owners.nix;
      defaultText = lib.literalExpression "import repo-kit/lib/fleet-owners.nix";
      description = "GitHub owners whose flake inputs must appear once in flake.lock: a `<input>_N` node for one of them means a missing `follows` gave the repository two revs of a fleet input.";
    };
    jobs = mkOption {
      type = types.listOf (types.enum jobNames);
      default = jobNames;
      description = "The shared CI jobs required. Drop one only with a reason recorded beside the option.";
    };
    heartbeat = mkOption {
      type = types.bool;
      default = true;
      description = "Require update-flake-lock to pass a heartbeat-slug (a healthchecks.io dead man's switch). Set false only with the reason beside it, e.g. the registry is at its plan cap.";
    };
    callers = mkOption {
      type = types.listOf (types.enum callerFiles);
      default = [ ];
      example = callerFiles;
      description = "Thin caller workflows that must equal the template's copy, except comments, the kattakath/.github pin and the per-repo `with:` inputs (heartbeat-slug, inputs-exclude, pre-land-run, pre-land-commit-msg, runs-on). Permissions, triggers, concurrency, guards and secrets must match. Copied, not generated, so Dependabot keeps moving the pins. Empty (the default) checks none, so a lock bump never turns a repository red; the template sets all three.";
    };
  };

  config.perSystem =
    { pkgs, ... }:
    {
      checks = lib.optionalAttrs cfg.enable {
        repo-shape =
          let
            config' = pkgs.writeText "repo-shape.json" (
              builtins.toJSON {
                pins = import ../lib/shared-pins.nix;
                maxBehind = cfg.sharedPinMaxBehind;
                inherit (cfg)
                  claudeMdMaxBytes
                  cooldownDays
                  heartbeat
                  jobs
                  fleetOwners
                  ;
                callers =
                  if cfg.callers == [ ] then
                    null
                  else
                    {
                      canonDir = "${../template/.github/workflows}";
                      files = cfg.callers;
                    };
              }
            );
          in
          pkgs.runCommandLocal "repo-shape" { nativeBuildInputs = [ pkgs.python3 ]; } ''
            python3 -I ${../scripts/repo-shape.py} ${config'} ${self} > "$out"
          '';
      };
    };
}

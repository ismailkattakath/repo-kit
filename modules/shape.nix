# The `repo-shape` check: a consumer's repository is in the fleet's shape (fleet benchmark
# B10, cluster C1). It asserts, on the flake's own source (`self`):
#   - CLAUDE.md at the root, non-empty, within claudeMdMaxBytes;
#   - .claude/settings.json with the fleet's attribution block (repoKit.claude.enable);
#   - LICENSE at the root (repoKit.license);
#   - the shared CI jobs: gitleaks, no-ai-trailer, arm-dependabot, update-flake-lock (with a
#     heartbeat-slug) and status-labels, each a `uses:` of the kattakath/.github reusable;
#   - every kattakath/.github pin is `@<sha> # vX.Y.Z` and within sharedPinMaxBehind releases
#     of lib/shared-pins.nix's head (a newer tag than the head passes);
#   - no `| grep -q` in a shell context under pipefail (.nix builders, bash workflows, scripts
#     that set it): a match reads as a miss when the producer gets SIGPIPE;
#   - no fleet input locked twice in flake.lock (`<input>_N` for an owner in fleetOwners).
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
    claudeMdMaxBytes = mkOption {
      type = types.nullOr types.ints.positive;
      default = 40000;
      description = "CLAUDE.md size ceiling in bytes (the 40000 B context-lint ceiling kattakath/nix-config gates its own CLAUDE.md at), or null for none.";
    };
    fleetOwners = mkOption {
      type = types.listOf types.str;
      default = [
        "kattakath"
        "ismailkattakath"
      ];
      description = "GitHub owners whose flake inputs must appear once in flake.lock: a `<input>_N` node for one of them means a missing `follows` gave the repository two revs of a fleet input.";
    };
    jobs = mkOption {
      type = types.listOf (types.enum jobNames);
      default = jobNames;
      description = "The shared CI jobs required. Drop one only with a reason recorded beside the option.";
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
                inherit (cfg) claudeMdMaxBytes jobs fleetOwners;
              }
            );
          in
          pkgs.runCommandLocal "repo-shape" { nativeBuildInputs = [ pkgs.python3 ]; } ''
            python3 -I ${../scripts/repo-shape.py} ${config'} ${self} > "$out"
          '';
      };
    };
}

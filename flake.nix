# repo-kit — one repository shape for the fleet (kattakath/nix-config ADR-016).
#
# A consumer imports `flakeModules.default` and gets, from ONE source:
#   - a devShell and a `toolchain-complete` check from one package list
#   - treefmt (`nix fmt`) and its formatting check
#   - generated per-repo files (LICENSE, .envrc, .editorconfig, devcontainer.json,
#     .github/dependabot.yml),
#     each with a drift check, written by `nix run .#write-files`
#   - one nixpkgs, via `inputs.nixpkgs.follows = "repo-kit/nixpkgs"`
# This flake consumes its own module: its LICENSE, .envrc and friends are generated too.
{
  description = "One repository shape for a Nix fleet: shared devShell, formatting, checks and generated files with drift checks";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Only its flake-parts module is imported, so its own flake inputs and nixConfig
    # (pipe-operators, abort-on-warn) never reach a consumer's lock. THIRD-PARTY: pinned to
    # a reviewed rev (ADR-016 § 4), bumped by PR, never moved by a bare `nix flake update`.
    files = {
      url = "github:mightyiam/files/3c14e6fc4450ffa0ea73ef1ac1613cdc7c5e9d50";
      flake = false;
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } (
      { flake-parts-lib, ... }:
      let
        kit = flake-parts-lib.importApply ./modules/kit.nix { inherit inputs; };
        # Beyond "/": the template's workflows (see repoKit.dependabot below).
        kitActionDirs = [
          "/actions/no-ai-trailer"
          "/template/.github/workflows"
        ];
      in
      {
        imports = [ kit ];

        flake = {
          flakeModules.default = kit;
          # The same Dependabot generator the module uses, for a repo that renders its own
          # file without importing the module (kattakath/nix-config). See lib/dependabot.nix.
          lib.dependabot = import ./lib/dependabot.nix { inherit (inputs.nixpkgs) lib; };
          # The systems list the module defaults to, for a consumer's outer `let`.
          lib.systems = import ./lib/systems.nix;
          templates.default = {
            path = ./template;
            description = "A repository in the fleet's shape (repo-kit)";
          };
        };

        # Dogfood: the kit's own files come from the kit.
        repoKit = {
          name = "repo-kit";
          license = {
            spdx = "MIT";
            year = "2026";
            holder = "Ismail Kattakath";
          };
          # /template/.github/workflows: Dependabot scans a non-root directory's own YAML files
          # (dependabot-core github_actions file_fetcher.rb, workflow_files), so `/template`
          # alone would match nothing and the template's pins would only move by hand.
          dependabot.githubActions.directories = kitActionDirs;
          gitignore.enable = true;
          # .claude/settings.json: no AI attribution on commits or PRs (fleet audit A1).
          claude.enable = true;
          # The kit passes its own repo-shape check (CLAUDE.md, attribution, LICENSE, the
          # shared CI jobs, current kattakath/.github pins).
          shape.enable = true;
        };

        perSystem =
          {
            pkgs,
            config,
            lib,
            ...
          }:
          let
            mk = args: self'.lib.dependabot ({ inherit pkgs; } // args);
            self' = inputs.self;
            # The lib path in nix-config's shape: a composite action, an added key, an ecosystem.
            nixConfigShape = mk {
              directories = [
                "/"
                "/.github/actions/nix-setup"
              ];
              settings.commit-message.prefix = "ci";
              updates = [
                {
                  package-ecosystem = "npm";
                  directory = "/";
                  schedule.interval = "monthly";
                }
              ];
              src = ./tests/dependabot-fixture;
            };
            unlisted = mk { src = ./tests/dependabot-fixture; };
            clash = builtins.tryEval (mk { settings.schedule.interval = "monthly"; }).config;
          in
          {
            # Both paths through the ONE generator: the module (this repo's own file, checked by
            # the module's dependabot-schema/-directories) and lib.dependabot, here.
            checks = {
              lib-dependabot-schema = nixConfigShape.schemaCheck;
              lib-dependabot-directories = nixConfigShape.directoriesCheck;
              lib-dependabot-cases =
                assert lib.assertMsg (
                  unlisted.missingDirectories == [ "/.github/actions/nix-setup" ]
                ) "lib.dependabot: an unlisted composite action with uses: was not reported";
                assert lib.assertMsg (!clash.success) "lib.dependabot: overriding a shared key evaluated";
                assert lib.assertMsg (
                  (builtins.elemAt nixConfigShape.config.updates 1).cooldown.default-days == 7
                ) "lib.dependabot: an added ecosystem lacks the 7-day cooldown";
                pkgs.runCommandLocal "lib-dependabot-cases" { } ''
                  # The module renders through the same function: same options, same bytes.
                  cmp ${config.files.file.".github/dependabot.yml".source} ${
                    mk {
                      src = self';
                      directories = kitActionDirs;
                    }
                  }
                  echo "unlisted action reported; shared-key override rejected; cooldown added; module == lib" > "$out"
                '';

              # Every kattakath/.github pin in THIS repository, template included, equals the head
              # of lib/shared-pins.nix: the one place "current" is recorded. A Dependabot bump to a
              # newer release stays red here until that release is added to the list.
              shared-pins-current =
                let
                  cfg = pkgs.writeText "pins-current.json" (
                    builtins.toJSON {
                      pins = import ./lib/shared-pins.nix;
                      maxBehind = 0;
                      exact = true;
                      pinsOnly = true;
                    }
                  );
                in
                pkgs.runCommandLocal "shared-pins-current" { nativeBuildInputs = [ pkgs.python3 ]; } ''
                  python3 -I ${./scripts/repo-shape.py} ${cfg} ${self'} > "$out"
                  python3 -I ${./scripts/repo-shape.py} ${cfg} ${./template} >> "$out"
                '';

              # The repo-shape check fails on each thing it asserts: a passing fixture, then one
              # mutation per assertion, each required to fail with its own message.
              repo-shape-cases =
                let
                  cfg = pkgs.writeText "shape-cases.json" (
                    builtins.toJSON {
                      pins = import ./lib/shared-pins.nix;
                      maxBehind = 1;
                      claudeMdMaxBytes = 100;
                      fleetOwners = [ "kattakath" ];
                      jobs = [
                        "gitleaks"
                        "no-ai-trailer"
                        "arm-dependabot"
                        "update-flake-lock"
                        "status-labels"
                      ];
                    }
                  );
                in
                pkgs.runCommandLocal "repo-shape-cases" { nativeBuildInputs = [ pkgs.python3 ]; } ''
                  set -euo pipefail
                  check() { python3 -I ${./scripts/repo-shape.py} ${cfg} "$1"; }
                  fixture() {
                    rm -rf f; mkdir -p f/.claude f/.github
                    cp -R ${./template/.github/workflows} f/.github/workflows
                    chmod -R u+w f
                    echo "# CLAUDE.md" > f/CLAUDE.md
                    echo "MIT" > f/LICENSE
                    echo '{"attribution":{"commit":"","pr":"","sessionUrl":false}}' > f/.claude/settings.json
                  }
                  expect_fail() {  # $1 case name, $2 message substring; the mutation already applied to f
                    if check f 2>err; then echo "case '$1' passed but must fail" >&2; exit 1; fi
                    grep -qF -- "$2" err || { echo "case '$1' failed without '$2':" >&2; cat err >&2; exit 1; }
                    echo "fails as it must: $1"
                  }
                  ci=f/.github/workflows/ci.yml
                  fixture; check f
                  fixture; rm f/CLAUDE.md; expect_fail no-claude-md "CLAUDE.md missing"
                  fixture; head -c 200 /dev/zero | tr '\0' x > f/CLAUDE.md; expect_fail claude-md-budget "over the 100 B budget"
                  fixture; rm f/.claude/settings.json; expect_fail no-settings ".claude/settings.json missing"
                  fixture; echo '{"attribution":{"commit":""}}' > f/.claude/settings.json; expect_fail attribution "attribution is"
                  fixture; rm f/LICENSE; expect_fail no-license "LICENSE missing"
                  fixture; sed -i '/gitleaks.yml@/d' $ci; expect_fail no-gitleaks "calls gitleaks"
                  fixture; sed -i '/no-ai-trailer@/d' $ci; expect_fail no-trailer "calls no-ai-trailer"
                  fixture; rm f/.github/workflows/arm-dependabot.yml; expect_fail no-arm "calls arm-dependabot"
                  fixture; rm f/.github/workflows/status-labels.yml; expect_fail no-labels "calls status-labels"
                  fixture; rm f/.github/workflows/update-flake-lock.yml; expect_fail no-lock-bump "calls update-flake-lock"
                  fixture; sed -i '/heartbeat-slug:/d' f/.github/workflows/update-flake-lock.yml; expect_fail no-heartbeat "no heartbeat-slug"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@a902bd23874fac263d47e9dd2f70c96dd945ea61 # v1.2.0/' $ci; expect_fail two-behind "is stale"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@main/' $ci; expect_fail floating "must be"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@c3ee8525c92805251696f4c38c774cc3fc73054e # v1.2.3/' $ci; expect_fail lying-comment "names"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@4cc50a31fb54f0a73da2358e90730d3310450446 # v1.2.2/' $ci; check f >/dev/null
                  echo "one behind passes"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@0000000000000000000000000000000000000000 # v9.0.0/' $ci; check f >/dev/null
                  echo "newer than the kit passes"

                  # The bug the pipefail lint guards, measured: grep -q matches, exits, `yes` gets
                  # SIGPIPE, and pipefail turns the match into a failure.
                  # Each reader the lint flags, measured here (a Nix builder ignores SIGPIPE, so `yes`
                  # dies of EPIPE with exit 1 instead of 141: the false negative is the same).
                  if yes | grep -q y; then echo "expected SIGPIPE under pipefail" >&2; exit 1; fi # pipefail-ok
                  # grep -l to a file (to /dev/null, GNU grep 3.12 reads on: measured, rc 124 under timeout)
                  if yes | grep -l y > l.out; then echo "grep -l: expected SIGPIPE" >&2; exit 1; fi # pipefail-ok
                  if yes | grep -m1 y >/dev/null; then echo "grep -m: expected SIGPIPE" >&2; exit 1; fi # pipefail-ok
                  if yes | head -1 >/dev/null; then echo "head: expected SIGPIPE" >&2; exit 1; fi # pipefail-ok
                  if yes | sed 1q >/dev/null; then echo "sed q: expected SIGPIPE" >&2; exit 1; fi # pipefail-ok
                  seq 1 100000 | grep -c 5 >/dev/null # a reader that reads to the end passes
                  echo "measured: grep -q, -l, -m, head and sed q fail a matching pipe under pipefail; grep -c passes"
                  pipe="seq 1 9 | gr""ep -q 5"  # split, so this file never matches its own lint
                  for r in "gr""ep -l 5" "gr""ep -m 1 5" "gr""ep -m1 5" "he""ad -n 1" "he""ad -1" "s""ed -n '1p;q'" "s""ed 1q"; do
                    fixture; printf '{ x = "seq 1 9 | %s"; }\n' "$r" > f/x.nix; expect_fail "reader: $r" "under pipefail"
                  done
                  fixture; printf '{ x = "seq 1 9 | %s"; }\n' "gr""ep -c 5" > f/x.nix; check f >/dev/null
                  echo "grep -c (reads to the end) passes"
                  fixture; printf '{ x = "%s"; }\n' "$pipe" > f/x.nix; expect_fail pipefail-nix "under pipefail"
                  fixture; printf 'on: push\njobs:\n  a:\n    steps:\n      - shell: bash\n        run: %s\n' "$pipe" > f/.github/workflows/x.yml
                  expect_fail pipefail-workflow "x.yml:6"
                  fixture; printf '#!/usr/bin/env bash\nset -euo pipefail\n%s\n' "$pipe" > f/s.sh; expect_fail pipefail-script "s.sh:3"
                  fixture; printf '#!/bin/sh\n%s\n' "$pipe" > f/s.sh; check f >/dev/null
                  echo "a script without pipefail passes"
                  fixture; printf '{ x = "%s # pipefail-ok"; y = "%s"; }\n' "$pipe" "a || gr""ep -q b c" > f/x.nix; check f >/dev/null
                  echo "a marked line and an || passes"
                  lock() {  # $1 the duplicate node's owner
                    printf '{"nodes":{"kattakath-skills":{"locked":{"owner":"kattakath"}},"kattakath-skills_2":{"locked":{"owner":"%s"}},"nixpkgs":{"locked":{"owner":"NixOS"}},"nixpkgs_2":{"locked":{"owner":"NixOS"}}},"root":"root","version":7}\n' "$1" > f/flake.lock
                  }
                  fixture; lock kattakath; expect_fail duplicate-lock-node "kattakath-skills_2"
                  fixture; lock someone-else; check f >/dev/null
                  echo "a non-fleet _2 node (nixpkgs_2, a third party) passes"
                  touch "$out"
                '';
            };

            # `nix run github:ismailkattakath/repo-kit#init -- NAME YEAR HOLDER DESCRIPTION`:
            # copies the template into the current (empty) directory and fills its four
            # required fields. The ONE implementation of the fill: kattakath/.github's
            # new-repo.sh calls it, and this repo's CI instantiates the template with it.
            apps.init.meta.description = "Start a repository from the template in the current empty directory: init NAME YEAR HOLDER DESCRIPTION";
            apps.init.program = pkgs.writeShellApplication {
              name = "repo-kit-init";
              runtimeInputs = [ pkgs.python3 ];
              text = ''
                [ $# -eq 4 ] || { echo "usage: init NAME YEAR HOLDER DESCRIPTION" >&2; exit 2; }
                [ -e flake.nix ] && { echo "error: ./flake.nix exists; run init in an empty repository" >&2; exit 1; }
                # Validate BEFORE copying: a bad argument must not leave a half-made repository
                # that a re-run then refuses ("./flake.nix exists").
                python3 -I ${./scripts/fill-template.py} --check "$@"
                cp -R ${./template}/. .
                chmod -R u+w .
                python3 -I ${./scripts/fill-template.py} flake.nix "$@"
              '';
            };

            repoKit = {
              devPackages = [
                pkgs.git
                pkgs.gh
              ];
              requiredBins = [
                "git"
                "gh"
              ];
            };
          };
      }
    );
}

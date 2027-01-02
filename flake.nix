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
        namesGate = import ./lib/names-gate.nix { inherit (inputs.nixpkgs) lib; };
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
          # Fleet twins with one home here (d3b-13, d3b-14): the public-tree names gate, the
          # Keychain-by-name secret loader, and the committed CLI reference drift check.
          lib.adultVocab = namesGate.adultVocab;
          lib.namesGate = namesGate.namesGate;
          lib.secretExec = import ./lib/secret-exec.nix { inherit (inputs.nixpkgs) lib; };
          lib.cliSpecDrift = import ./lib/cli-spec-drift.nix { };
          # The fleet's Nix formatters, a treefmt-nix module (the kit imports it too).
          lib.treefmtBase = ./lib/treefmt-base.nix;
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
          # No heartbeat for repo-kit's own lock bump: the healthchecks registry is at its plan
          # cap (operator, 2026-12-28); a failed bump still shows as a red run.
          shape.heartbeat = false;
          # Its own callers match the template's, pins and the heartbeat slug aside.
          shape.callers = [
            "arm-dependabot.yml"
            "status-labels.yml"
            "update-flake-lock.yml"
          ];
          # repo-kit is public: its own source passes the names gate it now owns.
          namesGate.enable = true;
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

              # The routed twins (lib.namesGate, lib.secretExec, lib.cliSpecDrift), each proved to
              # pass on a good fixture and fail on each bad one. A failing derivation cannot be
              # asserted from inside another build, so each gate's buildCommand runs here directly.
              lib-twins-cases =
                let
                  gate = args: (self'.lib.namesGate ({ inherit pkgs; } // args)).buildCommand;
                  w = name: text: pkgs.writeTextDir "t/${name}" text;
                  clean = w "a.txt" "hello\n";
                  vocab = w "a.txt" ("an " + "ero" + "tic word\n");
                  named = w "a.txt" "see acme-widgets here\n";
                  sx = self'.lib.secretExec {
                    secretItems.TOKEN = "svc:example:token";
                    hint = "the test";
                  };
                  doc = pkgs.writeText "cli.md" "# cli\n";
                  # A CLI whose `cli spec --format md --check FILE` compares FILE with the doc above;
                  # `liar` passes every --check, so the check's own self-test must catch it.
                  fakeCli =
                    name: body:
                    pkgs.writeShellScript name ''
                      [ "$1 $2 $3 $4 $5" = "cli spec --format md --check" ] || exit 64
                      ${body}
                    '';
                  honest = fakeCli "honest" ''cmp -s "$6" ${doc}'';
                  liar = fakeCli "liar" "exit 0";
                  drift =
                    cli: d:
                    (self'.lib.cliSpecDrift {
                      inherit pkgs cli;
                      doc = d;
                      regenerate = "fake cli spec --format md > cli.md";
                    }).buildCommand;
                  cmds = {
                    gate-clean = gate { src = clean; };
                    gate-vocab = gate { src = vocab; };
                    gate-named = gate {
                      src = named;
                      privateNames = "acme-widgets";
                      planted = [ "acme-widgets" ];
                    };
                    gate-planted-miss = gate {
                      src = clean;
                      privateNames = "acme-widgets";
                      planted = [ "nothing-alike" ];
                    };
                    drift-ok = drift "${honest} " doc;
                    drift-stale = drift "${honest} " (pkgs.writeText "cli.md" "# old\n");
                    drift-liar = drift "${liar} " doc;
                  };
                  scripts = pkgs.linkFarm "twin-cmds" (
                    lib.mapAttrsToList (n: c: {
                      name = n;
                      path = pkgs.writeText n c;
                    }) cmds
                  );
                in
                pkgs.runCommandLocal "lib-twins-cases" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
                  set -uo pipefail
                  run() { (cd "$(mktemp -d)"; export out="$PWD/out"; bash -e ${scripts}/$1) 2>err; }
                  ok() { run "$1" || { echo "case $1 failed but must pass:" >&2; cat err >&2; exit 1; }; echo "passes: $1"; }
                  bad() {
                    if run "$1"; then echo "case $1 passed but must fail" >&2; exit 1; fi
                    grep -qF -- "$2" err || { echo "case $1 failed without '$2':" >&2; cat err >&2; exit 1; }
                    echo "fails as it must: $1"
                  }
                  ok gate-clean
                  bad gate-vocab "adult-domain vocabulary"
                  bad gate-named "a private consumer is named"
                  bad gate-planted-miss "a planted name was not found"
                  ok drift-ok
                  bad drift-stale "regenerate it with"
                  bad drift-liar "a drifted copy passed --check"

                  # lib.secretExec, with a stub `secret` that prints what it was asked to read.
                  mkdir bin; printf '#!/bin/sh\necho "secret $*"\n' > bin/secret; chmod +x bin/secret
                  cat > sx.sh <<'EOF'
                  say() { echo "test: $*" >&2; }
                  ${sx}
                  secret_exec_run /bin/tool TOKEN OTHER
                  printf '%s\n' "''${run[*]}"
                  EOF
                  bash=${pkgs.bash}/bin/bash
                  env -i PATH="$PWD/bin" OTHER=1 $bash sx.sh > got 2>err
                  grep -qxF "secret exec TOKEN=svc:example:token -- /bin/tool" got || { echo "secretItems: wrong run: $(cat got err)" >&2; exit 1; }
                  echo "passes: secretItems item read through secret exec; a set name is used as is"
                  env -i PATH="$PWD/bin" OTHER=1 TOKEN_ITEM=svc:override $bash sx.sh > got 2>err
                  grep -qxF "secret exec TOKEN=svc:override -- /bin/tool" got || { echo "TOKEN_ITEM did not override: $(cat got err)" >&2; exit 1; }
                  echo "passes: <NAME>_ITEM overrides secretItems"
                  env -i PATH="$PWD/bin" OTHER=1 TOKEN=already $bash sx.sh > got 2>err
                  grep -qxF "/bin/tool" got || { echo "a set TOKEN was re-read: $(cat got err)" >&2; exit 1; }
                  echo "passes: everything already set runs the tool bare"
                  rc=0; env -i PATH="$PWD/bin" $bash sx.sh > got 2>err || rc=$?
                  [ "$rc" = 2 ] && grep -qF "OTHER is needed and has no Keychain item: set OTHER_ITEM, or pass secretItems.OTHER to the test" err \
                    || { echo "an unmapped name gave rc=$rc: $(cat err)" >&2; exit 1; }
                  echo "fails as it must: a needed name with no item (exit 2)"
                  rc=0; env -i PATH=/nonexistent OTHER=1 $bash sx.sh > got 2>err || rc=$?
                  [ "$rc" = 2 ] && grep -qF "is not on PATH, so TOKEN cannot be read" err \
                    || { echo "no secret on PATH gave rc=$rc: $(cat err)" >&2; exit 1; }
                  echo "fails as it must: no \`secret\` on PATH (exit 2)"
                  touch "$out"
                '';

              # The repo-shape check fails on each thing it asserts: a passing fixture, then one
              # mutation per assertion, each required to fail with its own message.
              repo-shape-cases =
                let
                  cfg = pkgs.writeText "shape-cases.json" (
                    builtins.toJSON {
                      pins = import ./lib/shared-pins.nix;
                      maxBehind = 1;
                      cooldownDays = 7;
                      heartbeat = true;
                      claudeMdMaxBytes = 100;
                      fleetOwners = [ "kattakath" ];
                      jobs = [
                        "gitleaks"
                        "no-ai-trailer"
                        "arm-dependabot"
                        "update-flake-lock"
                        "status-labels"
                      ];
                      callers = {
                        canonDir = "${./template/.github/workflows}";
                        files = [
                          "arm-dependabot.yml"
                          "status-labels.yml"
                          "update-flake-lock.yml"
                        ];
                      };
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
                  fixture; sed -i '/heartbeat-slug:/d' f/.github/workflows/update-flake-lock.yml
                  sed 's/"heartbeat":true/"heartbeat":false/' ${cfg} > nohb.json
                  grep -qF '"heartbeat":false' nohb.json
                  python3 -I ${./scripts/repo-shape.py} nohb.json f >/dev/null
                  echo "no heartbeat-slug passes with heartbeat = false"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@a902bd23874fac263d47e9dd2f70c96dd945ea61 # v1.2.0/' $ci; expect_fail two-behind "is stale"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@main/' $ci; expect_fail floating "must be"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@c3ee8525c92805251696f4c38c774cc3fc73054e # v1.2.3/' $ci; expect_fail lying-comment "names"
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@838bb413555068e6a2bd0c7156b5c73eaa3927b9 # v1.8.1/' $ci; check f >/dev/null
                  echo "one behind passes"
                  # v1.2.3 is 14 releases behind the head (v1.9.0), but its successor (v1.2.4,
                  # 2026-12-28) came out within 7 days of the head (2027-01-02): a consumer in
                  # cooldown, so it passes. Moves with the head; re-check when the list grows.
                  fixture; sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@840fc2eb3b0fd704ce0ed50a8ff8a7643dafff3a # v1.2.3/' $ci; check f >/dev/null
                  echo "newest within the cooldown passes"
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
                  # callers: the template's copy is the canon; what may differ passes, the rest fails.
                  labels=f/.github/workflows/status-labels.yml bump=f/.github/workflows/update-flake-lock.yml
                  arm=f/.github/workflows/arm-dependabot.yml
                  fixture; sed -i -e 's/^# Thin.*/# reworded comment/' -e '/^$/d' $arm
                  sed -i -e 's/@NAME@/x/' -e 's|^\(      heartbeat-slug:.*\)|\1\n      inputs-exclude: "y"\n      pre-land-run: "nix run .#write-files"|' $bump
                  sed -i 's/@[0-9a-f]\{40\} # v[0-9.]*/@f56c639850e886603466e77e90d0fb28bc701ee8 # v1.2.4/' $labels
                  check f >/dev/null
                  echo "callers: comments, blank lines, pins and per-repo inputs pass"
                  fixture; sed -i 's/pull-requests: write/pull-requests: read/' $labels; expect_fail caller-permissions "status-labels.yml:18"
                  fixture; sed -i 's/, synchronize]/]/' $labels; expect_fail caller-trigger "differs from repo-kit's template"
                  fixture; sed -i '/^    if: /d' $arm; expect_fail caller-guard "arm-dependabot.yml"
                  # The old skip-when-unset guard (canon finding F51) is a drift, not a pass.
                  q=$(printf '\047\047')
                  fixture; sed -i "s/^    if: .*/    if: \''${{ vars.CI_BOT_CLIENT_ID != $q }}/" $bump
                  expect_fail caller-guard-unset "update-flake-lock.yml"
                  fixture; sed -i '$d' $bump; expect_fail caller-ends-early "ends early"
                  fixture; printf '      extra: 1\n' >> $bump; expect_fail caller-extra "is not in repo-kit's template"
                  fixture; rm $labels; expect_fail caller-missing "status-labels.yml: missing"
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

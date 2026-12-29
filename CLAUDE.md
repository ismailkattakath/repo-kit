# CLAUDE.md — repo-kit

repo-kit is the fleet's ONE repository shape (kattakath/nix-config ADR-016): a flake-parts
module (`flakeModules.default`), a template, and the shared `no-ai-trailer` action. Changes
here reach every consumer on its next lock bump, so treat each default as a fleet-wide change.

## Layout

- `modules/kit.nix`: the options and the generated files; `modules/shape.nix`: the
  `repo-shape` check. `lib/`: what consumers call is in
  `docs/reference/lib.md`; `lib/shared-pins.nix` is the kit's own release list (below).
- `template/`: what `nix run .#init` copies into a new repository. The `template` workflow
  instantiates it and runs its flake check.
- `docs/reference/generated-files.md`: every generated file and its option.

## Rules

- **Byte-stable defaults.** A new option's default renders exactly today's file, or every
  consumer's `files:*` drift check turns red on its next lock bump. A new check is opt-in
  (the template turns it on), for the same reason.
- **Shared pins.** `lib/shared-pins.nix` lists kattakath/.github releases, newest first; the
  `shared-pins-current` check fails until every pin here equals its head. Never edit it by
  hand: on a Dependabot bump PR, the `shared-pins-sync` workflow adds the new releases'
  {tag, rev, date} from the Releases API (`scripts/shared-pins-sync.py --write`; run it
  locally with `gh` for a hand bump), and ci's gate fails when a listed rev or date differs
  from the API.
- **Template callers are a canon.** `repoKit.shape.callers` compares a consumer's
  arm-dependabot, status-labels and update-flake-lock workflows with `template/`'s copies, so
  any change there except comments turns every opted-in repository red on its next lock bump.
- **Releases.** `VERSION` holds the version; `release` tags `v<VERSION>` after ci passes on
  main. Bump it in the commit that changes what consumers get.
- `nix flake check` before landing; `nix run .#write-files` after changing a `repoKit` option.

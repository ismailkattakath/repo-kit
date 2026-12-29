# Generated files

Each file `repo-kit` generates, and the option that switches it. `nix run .#write-files`
writes them; `nix flake check` has one `files:<path>` drift check per file.

| File | Option | Content |
|---|---|---|
| `LICENSE` | `repoKit.license.spdx` (`MIT`, `CC-BY-4.0`, or `null`) | SPDX licence text |
| `.envrc` | `repoKit.envrc.enable`, `.dotenvFiles` (default `[ ".env" ]`), `.localEnvrc` (`first` or `last`) | `.envrc.local` (if present), then `use flake`, then each dotenv file in order; with `localEnvrc = "last"`, `.envrc.local` comes after the dotenv files instead |
| `.editorconfig` | `repoKit.editorconfig.enable`, `.settings` | one editor baseline; `settings` adds or overrides sections (home-manager's `editorconfig.settings` shape) |
| `.gitignore` | `repoKit.gitignore.enable` (off by default; the template turns it on), `.extra` | the fleet's baseline ([`gitignore/default`](../../gitignore/default)): Nix `result` links, `.direnv/`, `.envrc.local`, `.env`, `.DS_Store`; `extra` appends this repository's own lines |
| `.devcontainer/devcontainer.json` | `repoKit.devcontainer.enable`, `.image`, `.extensions`, `.claudeShell` | the fleet's shared, public image (`:1`); the `claude` terminal runs `nix develop <claudeShell> -c claude` (default `github:kattakath/nix-config#fleet`; `.` for this repository's own shell; `null` for none) |
| `.github/dependabot.yml` | `repoKit.dependabot.enable` (on by default), `.githubActions.directories`, `.githubActions.settings`, `.updates` | the fleet's github-actions entry (weekly, one group, 7-day cooldown except for the fleet's own owners in [`lib/fleet-owners.nix`](../../lib/fleet-owners.nix)); see below |
| `.claude/settings.json` | `repoKit.claude.enable` (off by default; the template turns it on), `.settings` | this repository's Claude Code settings (`settings`, written as-is) plus the fleet's `attribution` block: no Co-Authored-By trailer, no PR footer, no session link. Move a hand-written file's keys into `settings` before `write-files` |
| `.github/` community files | `repoKit.community.enable` (off by default; set `owner` and `conductContact`) | Code of Conduct (Contributor Covenant 3.0), CONTRIBUTING, SECURITY, SUPPORT, issue forms and `config.yml`, PR template |

Turn `community` on **only in an owner's public `.github` repository**. GitHub serves those
files as defaults to every public repository of that owner that has no copy of its own, so
one text covers the whole owner. A local copy anywhere else would shadow the default.

## The `repo-shape` check

`repoKit.shape.enable = true` (off by default; the template turns it on) adds a
`repo-shape` flake check. It reads the repository's own source and fails, naming each gap, unless:

| Asserts | Option |
|---|---|
| `CLAUDE.md` at the root, non-empty, at most `claudeMdMaxBytes` (default 40000) | `repoKit.shape.claudeMdMaxBytes` (`null`: no ceiling) |
| `.claude/settings.json` carries the fleet's `attribution` block | `repoKit.claude.enable` writes it |
| `LICENSE` at the root | `repoKit.license` writes it |
| a workflow `uses:` each shared job: `gitleaks`, `no-ai-trailer`, `arm-dependabot`, `update-flake-lock` (with a `heartbeat-slug`), `status-labels` | `repoKit.shape.jobs` (the template's workflows carry all five) |
| every `kattakath/.github` pin is `@<sha> # vX.Y.Z`, the comment matches the sha, and the tag is at most `sharedPinMaxBehind` (default 1) releases behind [`lib/shared-pins.nix`](../../lib/shared-pins.nix)'s head, or was still the newest release within `cooldownDays` (default 7) of the head's date; a newer tag passes | `repoKit.shape.sharedPinMaxBehind`, `repoKit.shape.cooldownDays` |
| each workflow in `callers` (opt-in; the template sets `arm-dependabot.yml`, `status-labels.yml`, `update-flake-lock.yml`) equals the template's copy, except comments, blank lines, the pin and the per-repo `with:` inputs (`heartbeat-slug`, `inputs-exclude`, `pre-land-run`, `pre-land-commit-msg`, `runs-on`). Copied, not generated, so Dependabot keeps moving the pins | `repoKit.shape.callers` |

It is opt-in because consumers track repo-kit's `main`: a default-on check would turn each
consumer's next lock bump red before the repository is fixed.

## Dependabot

GitHub reads only a repository's own `.github/dependabot.yml`; nothing is inherited from
the owner. So the fleet's entry is generated here, and a repository **adds** to it rather than
copying it.

### Adopting it

The file is **on by default**, so every consumer's action pins move. A repo-kit lock bump that
brings this default turns the `files:.github/dependabot.yml` drift check red until the
repository regenerates the file (or sets `repoKit.dependabot.enable = false;` to keep a
hand-written one).

1. Bump `repo-kit` in `flake.lock`.
2. Set **every option your current file needs** (the
   table below). Do this **before** `write-files`: the written file holds only what the
   options say, so a hand-written npm entry or commit prefix that is not an option yet is lost.
3. `git add -A && nix run .#write-files`, then `nix flake check`.
4. Diff the new `.github/dependabot.yml` against the old one. Every difference should be one
   you meant, such as gaining the cooldown.

| Need | Option | Example |
|---|---|---|
| a composite action with its own `uses:` | `githubActions.directories` | `[ "/.github/actions/nix-setup" ]` |
| another key on the github-actions entry | `githubActions.settings` | `{ commit-message.prefix = "ci"; }` |
| another ecosystem | `updates` (each gets the 7-day cooldown unless it sets one) | `[ { package-ecosystem = "npm"; directory = "/"; schedule.interval = "monthly"; } ]` |

Three checks guard it:

- `githubActions.settings` cannot set a shared key (`package-ecosystem`, `directories`,
  `schedule`, `cooldown`, `groups`). Evaluation fails and names the key.
- `dependabot-directories` fails when a composite action with its own `uses:` (one level under
  `.github/actions/` or `actions/`) is not listed. Dependabot treats `/` as `.github/workflows`
  only, so an unlisted action's pins never move.
- `dependabot-schema` validates the file with `check-jsonschema --builtin-schema
  vendor.dependabot`. It also runs the same generator with one bad value and requires that
  copy to fail.

### Without the module: `lib.dependabot`

A repository that does not import the flakeModule renders the same file through the same
function, [`lib/dependabot.nix`](../../lib/dependabot.nix):

```nix
dependabot = inputs.repo-kit.lib.dependabot {
  inherit pkgs;                                  # rendering YAML needs remarshal
  directories = [ "/" "/.github/actions/nix-setup" ];  # "/" is always included
  settings = { };                                # keys added to the github-actions entry
  updates = [ ];                                 # more ecosystems
  src = self;                                    # optional: enables directoriesCheck
};
# the file: dependabot (a derivation)
# checks:   dependabot.schemaCheck, dependabot.directoriesCheck
```

The option definitions live in [`modules/kit.nix`](../../modules/kit.nix).

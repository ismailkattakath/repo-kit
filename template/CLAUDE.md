# CLAUDE.md

Project instructions for Claude Code in this repository. Keep it short: what a new session
cannot learn from the code. README.md says what the repository is.

## Commands

- `nix develop` (or direnv): the dev shell.
- `nix flake check`: every check, including the drift checks on the files repo-kit generates
  and the `repo-shape` check.
- `nix run .#write-files`: regenerate LICENSE, .envrc, .editorconfig, .gitignore,
  .devcontainer/devcontainer.json, .github/dependabot.yml and .claude/settings.json from the
  `repoKit` options in flake.nix. Edit the options, never those files.
- `nix fmt`: format.

## Conventions

- `.claude/rules/` files carry only this repository's delta plus a pointer to the global rule
  they refine (`.claude/rules/repo-rules.md`).
- Commits and PRs carry no AI attribution (.claude/settings.json sets it; CI's no-ai-trailer
  step enforces it).

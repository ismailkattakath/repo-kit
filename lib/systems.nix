# The fleet's systems list: the ONE copy. The module sets it as `systems`' default, and the flake
# exports it as `repo-kit.lib.systems` for a consumer that needs the list outside flake-parts (an
# outer `let` cannot read `config.systems`), so a change here reaches every consumer at its bump.
[
  "aarch64-darwin"
  "aarch64-linux"
  "x86_64-linux"
]

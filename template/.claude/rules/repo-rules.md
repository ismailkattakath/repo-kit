# Rule files in this repository: the delta only

A file under `.claude/rules/` carries **only what is specific to this repository**, plus a
pointer to the global rule it refines. It never restates that global rule.

- **Why:** the global instructions (`~/.claude/CLAUDE.md`, and the plugins' rules) load in every
  session. A restated copy loads the same text twice, and it drifts silently when the global
  rule changes: a second copy is a bug with a delayed fuse.
- **Shape of a rule file:**
  1. one line naming the global section it refines, e.g. `Refines: ~/.claude/CLAUDE.md
     § No data in any repository`;
  2. the delta: which sources are untrusted *here*, where *this* repository's data lives, which
     command *this* repository runs. Nothing a different repository would read the same way.
- **When a rule has no delta,** delete the file: the global rule already applies.

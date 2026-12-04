#!/usr/bin/env bash
# The no-ai-trailer check (action.yml). Reads the event from the environment, so it also runs
# by hand: EVENT=push BEFORE=<sha> SHA=<sha> bash check.sh. Exit 1 names each offending commit.
set -euo pipefail

# Anchored at line start (after optional leading space or an emoji), so a message that only
# MENTIONS these strings mid-sentence passes.
pattern='^[[:space:]]*(co-authored-by:.*(claude|anthropic)|claude-session:)|^[^[:alnum:]]*generated with \[?claude code'
zero=0000000000000000000000000000000000000000

case "${EVENT:-}" in
  pull_request | pull_request_target) range="$PR_BASE..$PR_HEAD" ;;
  merge_group) range="$MQ_BASE..$MQ_HEAD" ;;
  push)
    if [ -n "${BEFORE:-}" ] && [ "$BEFORE" != "$zero" ] && git cat-file -e "$BEFORE^{commit}" 2>/dev/null; then
      range="$BEFORE..$SHA"
    else
      range="$SHA^!" # a new branch or a rewritten one: the pushed commit itself
    fi
    ;;
  *) range="$SHA^!" ;;
esac

commits=$(git rev-list "$range")
n=0
bad=0
for c in $commits; do
  n=$((n + 1))
  if hits=$(git log -1 --format=%B "$c" | grep -inE "$pattern"); then
    bad=$((bad + 1))
    echo "::error::$(git log -1 --format='%h %s' "$c" | cut -c1-120): AI attribution in the message:"
    printf '%s\n' "$hits" | sed 's/^/    /'
  fi
done

if [ "$bad" -gt 0 ]; then
  echo "$bad of $n commit(s) in $range carry AI attribution. Reword them (or, if already on the default branch, fix the setting that added it: .claude/settings.json attribution)." >&2
  exit 1
fi
echo "no AI attribution in $n commit(s) ($range)"

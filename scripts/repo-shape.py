"""repo-shape.py CONFIG_JSON SRC_DIR: assert a repository is in the fleet's shape.

Run by the `repo-shape` flake check (modules/shape.nix), which writes CONFIG_JSON from the
repoKit.shape options and lib/shared-pins.nix. Prints every failure, then exits 1 if any.

Config keys:
  pins          kattakath/.github releases, newest first: [{"tag", "rev", "date"}]
  maxBehind     how many releases behind the head a pin may be
  cooldownDays  also allow a release that was the newest within this many days of the head
  exact         true: every pin must equal the head (repo-kit's own shared-pins-current)
  pinsOnly      true: check only the pins (shared-pins-current)
  claudeMdMaxBytes  CLAUDE.md size ceiling, or null for none
  jobs          the shared CI jobs required, by name (see JOBS)
  heartbeat     false: update-flake-lock need not pass a heartbeat-slug (default true)
  fleetOwners   GitHub owners whose flake inputs must be locked once (no `<input>_N` node)
  callers       absent, or {"canonDir", "files"}: each caller equals canonDir's copy, after
                normalising comments, pins and per-repo inputs (check_callers)
Also, always: no early-closing reader (`| grep -q/-l/-m`, `| head`, `| sed …q`) in a shell
context that runs under pipefail (READERS).
"""

import datetime
import json
import pathlib
import re
import sys

# A job is present when some workflow has a `uses:` line naming it: the kattakath/.github
# reusable by full path, or by local path inside kattakath/.github itself.
JOBS = {
    "gitleaks": r"\.github/workflows/gitleaks\.yml",
    "no-ai-trailer": r"actions/no-ai-trailer",
    "arm-dependabot": r"\.github/workflows/arm-dependabot\.yml",
    "update-flake-lock": r"\.github/workflows/update-flake-lock\.yml",
    "status-labels": r"\.github/workflows/status-labels\.yml",
}
USES = re.compile(r"^\s*(?:-\s*)?uses:\s*(\S+)(.*)$")
SHARED = re.compile(r"^kattakath/\.github/[^@]+@(.+)$")
PIN = re.compile(r"^([0-9a-f]{40})$")
TAG_COMMENT = re.compile(r"^\s*#\s*(v\d+\.\d+\.\d+)\b")
ATTRIBUTION = {"commit": "", "pr": "", "sessionUrl": False}


def when(iso):
    return datetime.datetime.fromisoformat(iso.replace("Z", "+00:00"))


def semver(tag):
    return tuple(int(x) for x in tag.lstrip("v").split("."))


def workflow_files(src):
    gh = src / ".github"
    if not gh.is_dir():
        return []
    return sorted(
        p for p in gh.rglob("*") if p.is_file() and p.suffix in (".yml", ".yaml") and "ISSUE_TEMPLATE" not in p.parts
    )


def check_pins(src, cfg, errors):
    pins = cfg["pins"]
    head = pins[0]
    allowed = pins[: 1 if cfg.get("exact") else cfg["maxBehind"] + 1]
    if not cfg.get("exact") and cfg.get("cooldownDays"):
        # Releases cluster (two in one evening, 2026-12-28), and Dependabot's cooldown holds a
        # consumer back by days, not by releases. So a release also passes while it was the
        # newest at some moment in the cooldown before the head: its successor came out no
        # earlier than head.date - cooldownDays. Same-day releases then count as one step.
        cutoff = when(head["date"]) - datetime.timedelta(days=cfg["cooldownDays"])
        for newer, p in zip(pins, pins[1:]):
            if when(newer["date"]) >= cutoff and p not in allowed:
                allowed.append(p)
    by_tag = {p["tag"]: p["rev"] for p in pins}
    seen = 0
    for f in workflow_files(src):
        rel = f.relative_to(src)
        for n, line in enumerate(f.read_text().splitlines(), 1):
            m = USES.match(line)
            if not m:
                continue
            s = SHARED.match(m.group(1))
            if not s:
                continue
            seen += 1
            where = f"{rel}:{n}"
            ref = s.group(1)
            t = TAG_COMMENT.match(m.group(2))
            if not PIN.match(ref) or not t:
                errors.append(f"{where}: kattakath/.github pin must be `@<40-hex sha> # vX.Y.Z` (Dependabot moves only that form), got `@{ref}{m.group(2)}`")
                continue
            tag = t.group(1)
            if tag in by_tag and by_tag[tag] != ref:
                errors.append(f"{where}: `# {tag}` names {by_tag[tag][:12]}, but the pin is {ref[:12]}")
            elif any(p["tag"] == tag for p in allowed):
                pass
            elif not cfg.get("exact") and tag not in by_tag and semver(tag) > semver(head["tag"]):
                pass  # newer than the kit knows: the repo's Dependabot ran ahead
            else:
                want = head["tag"] if cfg.get("exact") else f"{allowed[-1]['tag']} or newer"
                errors.append(f"{where}: kattakath/.github pin {tag} is stale; want {want} (head {head['tag']} @{head['rev'][:12]})")
    return seen


def check_jobs(src, cfg, errors):
    files = {f: f.read_text() for f in workflow_files(src)}
    uses = {f: [m.group(1) for l in t.splitlines() if (m := USES.match(l))] for f, t in files.items()}
    for job in cfg["jobs"]:
        hits = [f for f, us in uses.items() if any(re.search(JOBS[job], u) for u in us)]
        if not hits:
            errors.append(f"CI job missing: no workflow under .github/ calls {job} (`uses: ...{JOBS[job]}`)")
        elif job == "update-flake-lock" and cfg.get("heartbeat", True) and not any(re.search(r"^\s*heartbeat-slug:\s*\S", files[f], re.M) for f in hits):
            errors.append("CI job update-flake-lock passes no heartbeat-slug: a weekly bump that silently stops goes unnoticed")


def check_files(src, cfg, errors):
    claude_md = src / "CLAUDE.md"
    if not claude_md.is_file() or not claude_md.read_text().strip():
        errors.append("CLAUDE.md missing or empty at the repository root")
    elif cfg.get("claudeMdMaxBytes") is not None and claude_md.stat().st_size > cfg["claudeMdMaxBytes"]:
        errors.append(f"CLAUDE.md is {claude_md.stat().st_size} B, over the {cfg['claudeMdMaxBytes']} B budget (repoKit.shape.claudeMdMaxBytes)")
    settings = src / ".claude" / "settings.json"
    if not settings.is_file():
        errors.append(".claude/settings.json missing (repoKit.claude.enable generates it)")
    else:
        try:
            got = json.loads(settings.read_text()).get("attribution")
        except (ValueError, AttributeError) as e:
            errors.append(f".claude/settings.json does not parse as a JSON object: {e}")
        else:
            if got != ATTRIBUTION:
                errors.append(f".claude/settings.json attribution is {json.dumps(got)}, want {json.dumps(ATTRIBUTION)} (repoKit.claude.enable)")
    lic = src / "LICENSE"
    if not lic.is_file() or not lic.read_text().strip():
        errors.append("LICENSE missing or empty at the repository root (repoKit.license)")


# An early-closing reader after a pipe, under pipefail: the reader exits once it has what it needs,
# the producer's next write gets SIGPIPE (exit 141; EPIPE and exit 1 in a Nix builder, which ignores
# SIGPIPE), and pipefail fails the whole pipeline, so a MATCH reads as a miss. It flips with output
# size and timing. Measured (GNU grep 3.12, coreutils, sed; Darwin and aarch64-linux): each reader
# below fails `yes | <reader>`. `grep -c` and a plain `grep` read to the end and pass.
# Out of scope, measured: `grep PAT >/dev/null` did NOT exit early on either platform (rc 124 under
# `timeout 5` = it read on), so it is not flagged; `awk '... exit'` is not covered (rare in the fleet).
# `grep -l` closes early when it writes its file name, and reads on with stdout on /dev/null: it is
# flagged either way (a redirect may change), the same fail-closed choice as for the rest.
# Fix: read everything (`grep -c PAT >/dev/null`), or capture first (`grep -q PAT <<<"$(producer)"`).
PIPE = r"(?<!\|)\|(?!\|)\s*"
READERS = {
    "grep -q": re.compile(PIPE + r"grep\b[^|;&)]*?\s(-[A-Za-z]*q[A-Za-z]*|--quiet|--silent)\b"),
    "grep -l": re.compile(PIPE + r"grep\b[^|;&)]*?\s(-[A-Za-z]*l[A-Za-z]*|--files-with-matches)\b"),
    "grep -m": re.compile(PIPE + r"grep\b[^|;&)]*?\s(-[A-Za-z]*m\s*\d+|--max-count)"),
    "head": re.compile(PIPE + r"head\b"),
    "sed q": re.compile(PIPE + r"sed\b[^|;&)]*?(\d+q\b|;\s*q\b)"),
}
SHELL_SUFFIXES = (".sh", ".bash")
SKIP_DIRS = {".git", ".direnv", "node_modules", "result"}


def pipefail_on(path, text):
    """Is this file's shell run under pipefail?"""
    if path.suffix == ".nix":
        return True  # stdenv's setup.sh and writeShellApplication both `set -o pipefail`
    if path.suffix in (".yml", ".yaml") and ".github" in path.parts:
        # `shell: bash` runs `bash --noprofile --norc -eo pipefail {0}` (GitHub Actions docs)
        return "pipefail" in text or re.search(r"^\s*(?:-\s*)?shell:\s*bash\s*$", text, re.M) is not None
    if path.suffix in SHELL_SUFFIXES or text.startswith("#!") and "bash" in text.split("\n", 1)[0]:
        return "pipefail" in text
    return False


def check_pipefail_grep(src, errors):
    for p in sorted(src.rglob("*")):
        if not p.is_file() or SKIP_DIRS & set(p.relative_to(src).parts):
            continue
        if p.suffix not in (".nix", ".yml", ".yaml", *SHELL_SUFFIXES) and p.suffix:
            continue
        try:
            text = p.read_text()
        except (UnicodeDecodeError, OSError):
            continue
        if not pipefail_on(p, text):
            continue
        for n, line in enumerate(text.splitlines(), 1):
            if line.lstrip().startswith("#") or "pipefail-ok" in line:
                continue
            hit = next((name for name, rx in READERS.items() if rx.search(line)), None)
            if hit:
                errors.append(f"{p.relative_to(src)}:{n}: `| {hit}` under pipefail reads a match as a miss (the producer gets SIGPIPE when the reader closes early); read all input (`grep -c ... >/dev/null`), capture first (`... <<<\"$(...)\"`), or mark a deliberate case `# pipefail-ok`")


def check_lock(src, cfg, errors):
    """A fleet input locked twice (`<input>_N`): a missing `follows` gives the repo two revs of it."""
    lock = src / "flake.lock"
    if not lock.is_file():
        return
    nodes = json.loads(lock.read_text()).get("nodes", {})
    owners = {o.lower() for o in cfg.get("fleetOwners", [])}
    for name, node in sorted(nodes.items()):
        m = re.fullmatch(r"(.+)_(\d+)", name)
        owner = str(node.get("locked", {}).get("owner", "")).lower()
        if m and m.group(1) in nodes and owner in owners:
            errors.append(f"flake.lock: fleet input `{m.group(1)}` is locked twice (`{name}`, {owner}); add a `follows` so the repository has one rev of it")


# The thin callers are copied by `init`, not generated: a generated file would fight every
# Dependabot pin bump (files:<path> compares exact bytes; operator, 2026-12-28). So each is
# compared with the template's copy, the canonical text, after normalising what may differ:
# comments, blank lines, the `@<sha> # vX.Y.Z` pin and the per-repo `with:` inputs below.
# Permissions, triggers, concurrency, guards and secrets must match.
CALLER_INPUTS = re.compile(r"^\s*(heartbeat-slug|inputs-exclude|pre-land-run|pre-land-commit-msg|runs-on):")
CALLER_PIN = re.compile(r"(kattakath/\.github/\S+)@[0-9a-f]{40}")


def caller_lines(text):
    out = []
    for n, line in enumerate(text.splitlines(), 1):
        if re.match(r"^\s*#", line) or not line.strip():
            continue
        line = re.sub(r"\s+#\s.*$", "", line).rstrip()
        if CALLER_INPUTS.match(line):
            continue
        out.append((n, CALLER_PIN.sub(r"\1@PIN", line)))
    return out


def check_callers(src, cfg, errors):
    callers = cfg.get("callers")
    if not callers:
        return
    canon_dir = pathlib.Path(callers["canonDir"])
    for name in callers["files"]:
        rel = f".github/workflows/{name}"
        mine = src / rel
        if not mine.is_file():
            errors.append(f"{rel}: missing; copy it from repo-kit's template (repoKit.shape.callers)")
            continue
        want = [line for _, line in caller_lines((canon_dir / name).read_text())]
        have = caller_lines(mine.read_text())
        for i, w in enumerate(want):
            if i >= len(have):
                errors.append(f"{rel}: ends early; repo-kit's template continues with `{w.strip()}`")
                break
            n, h = have[i]
            if h != w:
                errors.append(f"{rel}:{n}: `{h.strip()}` differs from repo-kit's template `{w.strip()}`")
                break
        else:
            if len(have) > len(want):
                n, h = have[len(want)]
                errors.append(f"{rel}:{n}: `{h.strip()}` is not in repo-kit's template")


def main():
    cfg = json.loads(pathlib.Path(sys.argv[1]).read_text())
    src = pathlib.Path(sys.argv[2])
    errors = []
    seen = check_pins(src, cfg, errors)
    if not cfg.get("pinsOnly"):
        check_files(src, cfg, errors)
        check_jobs(src, cfg, errors)
        check_pipefail_grep(src, errors)
        check_lock(src, cfg, errors)
        check_callers(src, cfg, errors)
    for e in errors:
        print(f"repo-shape: {e}", file=sys.stderr)
    if errors:
        sys.exit(1)
    print(f"repo-shape: ok ({seen} kattakath/.github pins checked)")


main()

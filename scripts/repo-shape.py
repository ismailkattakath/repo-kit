"""repo-shape.py CONFIG_JSON SRC_DIR: assert a repository is in the fleet's shape.

Run by the `repo-shape` flake check (modules/shape.nix), which writes CONFIG_JSON from the
repoKit.shape options and lib/shared-pins.nix. Prints every failure, then exits 1 if any.

Config keys:
  pins          kattakath/.github releases, newest first: [{"tag", "rev"}]
  maxBehind     how many releases behind the head a pin may be
  exact         true: every pin must equal the head (repo-kit's own shared-pins-current)
  pinsOnly      true: check only the pins (shared-pins-current)
  claudeMdMaxBytes  CLAUDE.md size ceiling, or null for none
  jobs          the shared CI jobs required, by name (see JOBS)
"""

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
        elif job == "update-flake-lock" and not any(re.search(r"^\s*heartbeat-slug:\s*\S", files[f], re.M) for f in hits):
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


def main():
    cfg = json.loads(pathlib.Path(sys.argv[1]).read_text())
    src = pathlib.Path(sys.argv[2])
    errors = []
    seen = check_pins(src, cfg, errors)
    if not cfg.get("pinsOnly"):
        check_files(src, cfg, errors)
        check_jobs(src, cfg, errors)
    for e in errors:
        print(f"repo-shape: {e}", file=sys.stderr)
    if errors:
        sys.exit(1)
    print(f"repo-shape: ok ({seen} kattakath/.github pins checked)")


main()

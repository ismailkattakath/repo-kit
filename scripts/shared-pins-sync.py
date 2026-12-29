"""shared-pins-sync.py --write | --check [ROOT]: keep lib/shared-pins.nix equal to the Releases API.

lib/shared-pins.nix lists kattakath/.github releases, newest first, each {tag, rev, date}:
`rev` the commit the tag points at, `date` the GitHub Release's publishedAt (repo-shape's
cooldown window reads it). A flake check has no network, so the kit carries these values;
this script is the one writer and the one check, so no person copies them by hand.

  --write  add every release newer than the list's head, up to the newest tag any workflow
           here pins (`kattakath/.github/...@<sha> # vX.Y.Z`, template included). Run on a
           Dependabot bump branch by .github/workflows/shared-pins-sync.yml.
  --check  fail when a listed rev or date differs from the API, or a published release
           between the list's tail and head is missing (the pin window counts entries).
Reads the API through `gh` (GH_TOKEN; a read-only token is enough). Drafts and prereleases
are not releases here.
"""

import json
import pathlib
import re
import subprocess
import sys

REPO = "kattakath/.github"
ENTRY = re.compile(r'\{\s*tag = "(v[\d.]+)";\s*rev = "([0-9a-f]{40})";\s*date = "([^"]+)";\s*\}')
PIN = re.compile(r"kattakath/\.github/\S+@[0-9a-f]{40}\s+#\s*(v\d+\.\d+\.\d+)\b")


def semver(tag):
    return tuple(int(x) for x in tag.lstrip("v").split("."))


def gh(*args):
    return json.loads(subprocess.run(["gh", "api", *args], check=True, capture_output=True, text=True).stdout)


def releases():
    rels = gh("--paginate", "--slurp", f"repos/{REPO}/releases?per_page=100")
    rels = [r for page in rels for r in page]
    return {r["tag_name"]: r["published_at"] for r in rels if not r["draft"] and not r["prerelease"]}


def tag_sha(tag):
    obj = gh(f"repos/{REPO}/git/ref/tags/{tag}")["object"]
    while obj["type"] == "tag":  # an annotated tag: follow it to the commit
        obj = gh(f"repos/{REPO}/git/tags/{obj['sha']}")["object"]
    return obj["sha"]


def entries(text):
    return [{"tag": t, "rev": r, "date": d} for t, r, d in ENTRY.findall(text)]


def newest_pin(root):
    tags = []
    for d in (root / ".github" / "workflows", root / "template" / ".github" / "workflows"):
        for f in sorted(d.glob("*.y*ml")):
            tags += PIN.findall(f.read_text())
    return max(tags, key=semver) if tags else None


def render(e):
    return f'  {{\n    tag = "{e["tag"]}";\n    rev = "{e["rev"]}";\n    date = "{e["date"]}";\n  }}\n'


def write(root, path, text, listed):
    want = newest_pin(root)
    head = listed[0]["tag"]
    if want is None or semver(want) <= semver(head):
        print(f"shared-pins: head {head} already covers the newest pin ({want}); nothing to add")
        return 0
    rels = releases()
    if want not in rels:
        print(f"shared-pins: workflows pin {want}, which is not a published release of {REPO}", file=sys.stderr)
        return 1
    new = sorted((t for t in rels if semver(head) < semver(t) <= semver(want)), key=semver, reverse=True)
    block = "".join(render({"tag": t, "rev": tag_sha(t), "date": rels[t]}) for t in new)
    at = text.index("[\n") + 2
    path.write_text(text[:at] + block + text[at:])
    print(f"shared-pins: added {', '.join(new)} (Releases API)")
    return 0


def check(listed):
    rels = releases()
    bad = []
    for e in listed:
        if e["tag"] not in rels:
            bad.append(f"{e['tag']}: not a published release of {REPO}")
            continue
        if e["date"] != rels[e["tag"]]:
            bad.append(f"{e['tag']}: date {e['date']}, but the release was published {rels[e['tag']]}")
        sha = tag_sha(e["tag"])
        if e["rev"] != sha:
            bad.append(f"{e['tag']}: rev {e['rev'][:12]}, but the tag points at {sha[:12]}")
    lo, hi = semver(listed[-1]["tag"]), semver(listed[0]["tag"])
    have = {e["tag"] for e in listed}
    for t in sorted(rels, key=semver, reverse=True):
        if lo <= semver(t) <= hi and t not in have:
            bad.append(f"{t}: published, but missing between {listed[-1]['tag']} and {listed[0]['tag']}")
    for b in bad:
        print(f"shared-pins: {b}", file=sys.stderr)
    if bad:
        print("shared-pins: fix with `python3 -I scripts/shared-pins-sync.py --write` or by hand from the API", file=sys.stderr)
        return 1
    print(f"shared-pins: {len(listed)} releases match the Releases API ({listed[-1]['tag']}..{listed[0]['tag']})")
    return 0


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("--write", "--check"):
        print(__doc__, file=sys.stderr)
        return 64
    root = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else ".")
    path = root / "lib" / "shared-pins.nix"
    text = path.read_text()
    listed = entries(text)
    if not listed:
        print(f"shared-pins: no {{tag, rev, date}} entries parsed from {path}", file=sys.stderr)
        return 1
    return write(root, path, text, listed) if sys.argv[1] == "--write" else check(listed)


sys.exit(main())

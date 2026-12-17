#!/usr/bin/env python3
"""Patch notes writer: drafts player-facing notes from merged pull requests.

    python3 tools/patch_notes.py                 # since the newest PATCH_NOTES entry in index.html
    python3 tools/patch_notes.py --since 2026-12-01 [--until 2026-12-17]
    python3 tools/patch_notes.py --json prs.json # offline: a saved list of PRs (for tests)

Reads PRs with GITHUB_TOKEN (or the `gh` CLI). Writes a DRAFT to
docs/patch-notes/draft-<until>.md with a ready-to-paste PATCH_NOTES entry.
It never edits index.html: a person checks the wording and pastes it.
"""
import argparse, datetime as dt, json, os, re, subprocess, sys, urllib.request

REPO = os.environ.get("GITHUB_REPOSITORY", "Meridian-tycoon/Meridian")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Files players can feel. PRs touching only other paths (agents, docs, tools, CI, desk) are left out.
PLAYER = (re.compile(r"^(index\.html|parts/|data/|vendor/|desktop-signin\.html)"), "web")
ROBLOX = (re.compile(r"^roblox/"), "roblox")
DESKTOP = (re.compile(r"^desktop/"), "desktop")
FIX = re.compile(r"^(fix|fixes|fixed|bug|hotfix|repair)\b|\b(fix|bug|crash|broken|glitch)", re.I)
NEW = re.compile(r"^(add|adds|added|new|introduce|create|launch|build)\b", re.I)
SKIP_TITLE = re.compile(r"^(revert\b|merge\b|chore\b|ci\b|test\b|docs?\b|refactor\b|wip\b)|\[skip notes\]|patch notes", re.I)


def api(path):
    tok = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if tok:
        req = urllib.request.Request("https://api.github.com/" + path,
                                     headers={"Authorization": "Bearer " + tok, "Accept": "application/vnd.github+json"})
        with urllib.request.urlopen(req) as r:
            return json.load(r)
    return json.loads(subprocess.check_output(["gh", "api", path]))


def fetch(since, until):
    prs, page = [], 1
    while True:
        batch = api(f"repos/{REPO}/pulls?state=closed&base=main&sort=updated&direction=desc&per_page=100&page={page}")
        if not batch:
            break
        for p in batch:
            m = p.get("merged_at")
            if m and since <= m[:10] <= until:
                files = []
                fp = 1
                while True:
                    f = api(f"repos/{REPO}/pulls/{p['number']}/files?per_page=100&page={fp}")
                    files += [x["filename"] for x in f]
                    if len(f) < 100:
                        break
                    fp += 1
                prs.append({"number": p["number"], "title": p["title"], "merged_at": m,
                            "body": p.get("body") or "", "files": files})
        if batch[-1]["updated_at"][:10] < since:
            break  # sorted by update time: older pages can't hold PRs merged in the window
        page += 1
    return prs


def clean(title):
    t = re.sub(r"\s*\(#\d+\)\s*$", "", title).strip()
    t = re.sub(r"^\[[^\]]*\]\s*", "", t)                     # [tag] prefixes
    t = re.sub(r"^(feat|fix|feature)(\([^)]*\))?:\s*", "", t, flags=re.I)
    t = re.sub(r"^roblox:\s*", "", t, flags=re.I)
    return t[:1].upper() + t[1:]


def kind(title):
    if FIX.search(title):
        return "Fixed"
    if NEW.search(title):
        return "New"
    return "Changed"


def note_line(pr):
    # A PR body may carry its own player wording:  Patch note: <text>
    m = re.search(r"^\s*patch[- ]note:\s*(.+)$", pr["body"], re.I | re.M)
    return m.group(1).strip() if m else clean(pr["title"])


def build(prs):
    reverted = {re.sub(r'^Revert\s+"(.*)"(\s*\(#\d+\))?$', r"\1", p["title"]).strip()
                for p in prs if p["title"].lower().startswith("revert")}
    reverted_nums = {int(n) for p in prs if p["title"].lower().startswith("revert")
                     for n in re.findall(r"#(\d+)", p["title"] + " " + p["body"][:300])}
    out = {"web": {"New": [], "Changed": [], "Fixed": []}, "roblox": [], "desktop": [], "skipped": []}
    for p in sorted(prs, key=lambda x: x["merged_at"]):
        t = p["title"]
        if p["number"] in reverted_nums or SKIP_TITLE.search(t) or t in reverted or re.sub(r"\s*\(#\d+\)$", "", t) in reverted \
                or re.search(r"\[skip notes\]", p["body"], re.I):
            out["skipped"].append((p, "revert, chore or opted out"))
            continue
        files = p["files"]
        k = kind(t)
        text = note_line(p)
        if k == "New" and text == clean(t):  # "Add Mars weather" -> "Mars weather"
            text = re.sub(r"^(add|adds|added|new|introduce|create|launch|build)\s+", "", text, flags=re.I)
            text = text[:1].upper() + text[1:]
        line = (text, p["number"])
        if any(PLAYER[0].match(f) for f in files):
            out["web"][k].append(line)
        elif any(ROBLOX[0].match(f) for f in files):
            out["roblox"].append(line)
        elif any(DESKTOP[0].match(f) for f in files):
            out["desktop"].append(line)
        else:
            out["skipped"].append((p, "no player-facing files"))
    return out


def newest_version():
    try:
        h = open(os.path.join(ROOT, "index.html"), encoding="utf-8").read()
        m = re.search(r'const PATCH_NOTES=\[\s*\{v:"(\d{4})\.(\d{2})\.(\d{2})"', h)
        if m:
            d = dt.date(*map(int, m.groups())) + dt.timedelta(days=1)
            return d.isoformat()
    except OSError:
        pass
    return (dt.date.today() - dt.timedelta(days=7)).isoformat()


def render(out, since, until):
    js_items = [f"{k}: {t}" for k in ("New", "Changed", "Fixed") for t, _ in out["web"][k]]
    js = "{v:%s,title:\"What's new\",items:[\n%s]}," % (
        json.dumps(until.replace("-", ".")), ",\n".join("  " + json.dumps(i, ensure_ascii=False) for i in js_items))
    md = [f"# Patch notes DRAFT: {since} to {until}", "",
          "Drafted by `tools/patch_notes.py` from merged PRs. Check every line reads like a player would say it,",
          "remove anything secret (dev or mod only), then paste the entry at the TOP of `PATCH_NOTES` in index.html.", ""]
    for k in ("New", "Changed", "Fixed"):
        if out["web"][k]:
            md += [f"## {k}"] + [f"- {t} (#{n})" for t, n in out["web"][k]] + [""]
    if out["roblox"]:
        md += ["## Meridia on Roblox"] + [f"- {t} (#{n})" for t, n in out["roblox"]] + [""]
    if out["desktop"]:
        md += ["## Desktop app"] + [f"- {t} (#{n})" for t, n in out["desktop"]] + [""]
    if not js_items:
        md += ["_No player-facing web changes in this window._", ""]
    md += ["## Paste into index.html (web game)", "```js", js, "```", "",
           "## Left out", *[f"- #{p['number']} {p['title']} ({why})" for p, why in out["skipped"]], ""]
    return "\n".join(md)


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--since"), a.add_argument("--until"), a.add_argument("--json"), a.add_argument("--out")
    o = a.parse_args()
    since = o.since or newest_version()
    until = o.until or dt.date.today().isoformat()
    prs = json.load(open(o.json)) if o.json else fetch(since, until)
    prs = [p for p in prs if since <= p["merged_at"][:10] <= until]
    text = render(build(prs), since, until)
    path = o.out or os.path.join(ROOT, "docs", "patch-notes", f"draft-{until}.md")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w", encoding="utf-8").write(text)
    print(text)
    print(f"\nDraft written to {os.path.relpath(path, ROOT)} ({len(prs)} merged PRs read)", file=sys.stderr)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Build the release-notes body for a RemoteKey versioned release.

Usage:
    build-release-notes.py --repo OWNER/REPO --version X.Y.Z \
        --template .github/release-notes-template.md --out body.md

What it does:
  1. Finds the previous version tag (highest vX.Y.Z tag other than this
     version) via the GitHub API (needs GH_TOKEN in the environment,
     used by the `gh` CLI).
  2. Lists the commits between that tag and HEAD via the compare API.
     This repo has no pull requests, so `gh release --generate-notes`
     would always come back empty — the changelog comes from commits.
  3. Sorts each commit into What's New / Improvements / Bug Fixes by
     keyword rules (see CATEGORY_RULES). Every entry links to its
     commit, so the categorisation is checkable.
  4. Fills the template and writes the body to --out. Sections with no
     entries are removed, so the format stays clean.

If there is no previous version tag (first versioned release), the
changelog section points at CHANGELOG.md instead of a commit list, and
the Full Changelog section is dropped (there is no previous version
tag to compare against).

For local testing, --prev-tag and --commits-json skip the API calls:
    build-release-notes.py --repo OWNER/REPO --version 1.6.7 \
        --template .github/release-notes-template.md --out body.md \
        --prev-tag v1.6.6 --commits-json commits.json
where commits.json is a list of {"sha", "html_url", "message"} objects.
"""

import argparse
import json
import re
import subprocess
import sys

# (section, [regexes]) — first match wins; anything else is Improvements.
CATEGORY_RULES = [
    ("Bug Fixes", [r"\bfix(es|ed)?\b", r"\bbug\b", r"\bperbaiki\b",
                    r"\bbetulkan\b", r"\bbaiki\b"]),
    ("What's New", [r"\badd(s|ed)?\b", r"\bnew\b", r"\bfeature\b",
                     r"\bfitur\b", r"\btambah\b", r"\bbaru\b"]),
]

SECTION_ORDER = ["What's New", "Improvements", "Bug Fixes"]


def run_gh(*args):
    out = subprocess.run(["gh", "api", *args], capture_output=True,
                         text=True, check=True)
    return json.loads(out.stdout)


def parse_semver(tag):
    m = re.match(r"^v(\d+)\.(\d+)\.(\d+)$", tag)
    return tuple(int(x) for x in m.groups()) if m else None


def find_prev_tag(repo, version):
    tags = run_gh(f"repos/{repo}/tags?per_page=100")
    current = f"v{version}"
    candidates = []
    for t in tags:
        name = t["name"]
        v = parse_semver(name)
        if v is not None and name != current:
            candidates.append((v, name))
    if not candidates:
        return None
    return max(candidates)[1]


def fetch_commits(repo, prev_tag, head):
    data = run_gh(f"repos/{repo}/compare/{prev_tag}...{head}")
    commits = []
    for c in data.get("commits", []):
        subject = c["commit"]["message"].split("\n", 1)[0].strip()
        commits.append({
            "sha": c["sha"],
            "html_url": c["html_url"],
            "message": subject,
        })
    return commits


def categorize(subject):
    text = subject.lower()
    for section, patterns in CATEGORY_RULES:
        if any(re.search(p, text) for p in patterns):
            return section
    return "Improvements"


def build_body(template, repo, version, prev_tag, commits):
    sections = {name: [] for name in SECTION_ORDER}
    for c in commits:
        section = categorize(c["message"])
        short = c["sha"][:7]
        sections[section].append(
            f"- {c['message']} ([{short}]({c['html_url']}))")

    if prev_tag is None:
        summary = ("First versioned release — see CHANGELOG.md for the "
                   "full version history.")
    elif not commits:
        summary = (f"No code changes since {prev_tag} — rebuilt from "
                   "the same source.")
    else:
        n = len(commits)
        summary = f"{n} change{'s' if n != 1 else ''} since {prev_tag}."

    changelog_url = (f"https://github.com/{repo}/compare/"
                     f"{prev_tag}...v{version}") if prev_tag else ""

    body = template
    body = body.replace("{{VERSION}}", version)
    body = body.replace("{{REPO}}", repo)
    body = body.replace("{{SUMMARY}}", summary)
    for name in SECTION_ORDER:
        key = "{{" + name.upper().replace(" ", "_").replace("'", "") + "}}"
        body = body.replace(key, "\n".join(sections[name]))
    body = body.replace("{{CHANGELOG_URL}}", changelog_url)

    # Drop sections that ended up empty (header + blank placeholder).
    lines = body.split("\n")
    out = []
    i = 0
    while i < len(lines):
        line = lines[i]
        header = re.match(r"^## (.+)$", line)
        if header and header.group(1) in SECTION_ORDER + ["Full Changelog"]:
            # Peek at the section content: empty if the next non-blank
            # line is another header or end of file.
            j = i + 1
            while j < len(lines) and lines[j].strip() == "":
                j += 1
            if j >= len(lines) or lines[j].startswith("## "):
                # Skip this header and its blank lines.
                i = j
                continue
        out.append(line)
        i += 1
    return "\n".join(out).strip() + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True)
    ap.add_argument("--version", required=True)
    ap.add_argument("--template", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--prev-tag", default=None)
    ap.add_argument("--commits-json", default=None)
    ap.add_argument("--head", default="HEAD")
    args = ap.parse_args()

    with open(args.template, encoding="utf-8") as f:
        template = f.read()

    if args.commits_json is not None:
        with open(args.commits_json, encoding="utf-8") as f:
            commits = json.load(f)
        prev_tag = args.prev_tag
    else:
        prev_tag = args.prev_tag or find_prev_tag(args.repo, args.version)
        commits = (fetch_commits(args.repo, prev_tag, args.head)
                   if prev_tag else [])

    body = build_body(template, args.repo, args.version, prev_tag, commits)
    with open(args.out, "w", encoding="utf-8") as f:
        f.write(body)
    print(f"prev_tag={prev_tag or '(none)'} commits={len(commits)}")


if __name__ == "__main__":
    main()

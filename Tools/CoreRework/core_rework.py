#!/usr/bin/env python3
"""How much of each merged PR's core change extends the code and how much reworks it.

Usage, from anywhere in the repository: python3 -I Tools/CoreRework/core_rework.py [N]
N is the number of first-parent merges on origin/main to inspect (default 20).
Read-only: it runs only git rev-parse, diff, log, show and blame.

Feature reviews (docs: .agents/skills/agent-phase-accounting/SKILL.md, "Feature review"):
  --merge SHA      inspect this merge instead of the last N (repeat for several; not
                   with N). The commit must be a merge.
  --path PATH      inspect PATH, from the repository root, instead of the core sources
                   (repeat for several)
  --categories     whole repository (or the --path list), tests included, one row per
                   category. Rules, in this order: files under .github/, Tools/, .agents/
                   or .claude/ other than Markdown, .sh files and codecov.yml are ci_tools
                   (so evaluation harnesses under Tools/ never count as production);
                   anything under Tests/, a Packages/*/Tests/ folder or
                   WeeklyHealthReportTests/ is tests; anything under Packages/*/Sources/ or
                   the app folder WeeklyHealthReport/ is production (resources such as
                   prompts and schemas included), except its .plist and .entitlements
                   files, which are config; .md files and docs/ are docs; .pbxproj,
                   .plist, .entitlements, .xcconfig(.example), .xcscheme, Package.swift and
                   Package.resolved are config; any other .swift is production; the rest is
                   other.
  --details        with --categories: list each existing file changed and the largest
                   new files, per category
In --merge and --categories modes a merge with nothing in scope says so.
Without these options the output is exactly the core table below.

For each merge, diff merge^1..merge over the core sources (tests excluded), with
rename detection off so a moved file reads as a removal plus an addition:
- added in new files: lines added in files that did not exist at merge^1
- added in existing files: lines added in files that already existed
- removed from existing files: lines removed from existing files
- of which settled: removed lines whose author time is more than SETTLED_DAYS before
  the merge (author time survives rebases; committer time does not)
- settled files modified: existing files whose last change before the merge is more
  than SETTLED_DAYS old
extension share = added in new files / all added lines
rework ratio    = removed from existing files / all added lines
Line counts are a proxy and describe how a change landed, not whether it was good.
"""
import datetime
import os
import re
import subprocess
import sys

CORE = ["Packages/FoodLedgerKit/Sources/FoodLedgerDomain", "Packages/FoodLedgerKit/Sources/FoodLedgerApplication"]
SETTLED_DAYS = 30


TOP = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip()


def git(*args):
    """Run git at the repository root with literal pathspecs, so paths never act as patterns."""
    return subprocess.run(["git", "-C", TOP, "--literal-pathspecs", *args], capture_output=True, text=True,
                          errors="replace", check=True).stdout


def numstat(base, head, paths=None):
    """Yield (added, removed, path) per text file, parsed from -z output so any path is safe."""
    for field in git("diff", "--no-renames", "--numstat", "-z", base, head, "--", *(paths or CORE)).split("\0"):
        if not field:
            continue
        added, removed, path = field.split("\t", 2)
        if added == "-":  # binary file
            continue
        yield int(added), int(removed), path


def removed_ranges(base, head, path):
    out = git("diff", "--no-renames", "-U0", base, head, "--", path)
    for match in re.finditer(r"^@@ -(\d+)(?:,(\d+))? ", out, re.M):
        start, count = int(match.group(1)), int(match.group(2) or 1)
        if count:
            yield start, count


def days_before(when, timestamp):
    return (when - datetime.datetime.fromtimestamp(int(timestamp))).days


CONFIG_SUFFIXES = (".pbxproj", ".plist", ".entitlements", ".xcconfig", ".xcconfig.example", ".xcscheme",
                   "Package.swift", "Package.resolved")


def category(path):
    """The review category of a changed path (feature reviews only); rules in the docstring."""
    tooling = path.startswith((".github/", "Tools/", ".agents/", ".claude/"))
    if (tooling and not path.endswith(".md")) or path.endswith(".sh") or path == "codecov.yml":
        return "ci_tools"
    package = path.startswith("Packages/")
    if path.startswith(("WeeklyHealthReportTests/", "Tests/")) or (package and "/Tests/" in path):
        return "tests"
    if (package and "/Sources/" in path) or path.startswith("WeeklyHealthReport/"):
        return "config" if path.endswith((".plist", ".entitlements")) else "production"
    if path.endswith(".md") or path.startswith("docs/"):
        return "docs"
    if path.endswith(CONFIG_SUFFIXES):
        return "config"
    if path.endswith(".swift"):
        return "production"
    return "other"


CATEGORIES = ["production", "tests", "config", "ci_tools", "docs", "other"]


def file_changes(merge, paths=None):
    """Yield one record per changed text file of merge^1..merge, with the core table's counts."""
    base = merge + "^1"
    when = datetime.datetime.fromtimestamp(int(git("show", "-s", "--format=%ct", merge)))
    new_files = set(git("diff", "--no-renames", "--name-only", "-z", "--diff-filter=A", base, merge, "--",
                        *(paths or CORE)).split("\0"))
    for added, removed, path in numstat(base, merge, paths):
        record = {"path": path, "new": path in new_files, "added": added, "removed": removed,
                  "removed_settled": 0, "settled_file": False}
        if not record["new"]:
            last = git("log", "-1", "--format=%at", base, "--", path).strip()
            record["settled_file"] = bool(last) and days_before(when, last) > SETTLED_DAYS
            for start, count in removed_ranges(base, merge, path):
                blame = git("blame", "--line-porcelain", "-L", f"{start},+{count}", base, "--", path)
                record["removed_settled"] += sum(1 for t in re.findall(r"^author-time (\d+)", blame, re.M)
                                                 if days_before(when, t) > SETTLED_DAYS)
        yield record


def totals(records):
    added_new = sum(r["added"] for r in records if r["new"])
    added_old = sum(r["added"] for r in records if not r["new"])
    removed_old = sum(r["removed"] for r in records if not r["new"])
    removed_settled = sum(r["removed_settled"] for r in records)
    settled_files = sum(1 for r in records if r["settled_file"])
    return added_new, added_old, removed_old, removed_settled, settled_files


def analyse(merge, paths=None):
    title = git("show", "-s", "--format=%s", merge).strip()
    added_new, added_old, removed_old, removed_settled, settled_files = totals(list(file_changes(merge, paths)))
    if added_new + added_old == 0 and removed_old == 0:
        return None
    return title, added_new, added_old, removed_old, removed_settled, settled_files


def parse(argv):
    """The original positional N, plus the feature review options."""
    options = {"count": 20, "merges": [], "paths": [], "categories": False, "details": False}
    args = list(argv)
    positional = []
    while args:
        arg = args.pop(0)
        if arg in ("--merge", "--path"):
            if not args or args[0].startswith("--"):
                sys.exit(f"{arg} needs a value")
            options["merges" if arg == "--merge" else "paths"].append(args.pop(0))
        elif arg == "--categories":
            options["categories"] = True
        elif arg == "--details":
            options["details"] = True
        elif arg.startswith("--"):
            sys.exit(f"unknown option {arg}")
        else:
            positional.append(arg)
    if len(positional) > 1:
        sys.exit("N must be a positive whole number")
    if positional:
        try:
            options["count"] = int(positional[0])
        except ValueError:
            sys.exit("N must be a positive whole number")
    if options["count"] <= 0:
        sys.exit("N must be a positive whole number")
    if positional and options["merges"]:
        sys.exit("give either N or --merge, not both")
    if options["details"] and not options["categories"]:
        sys.exit("--details needs --categories")
    return options


def main():
    options = parse(sys.argv[1:])
    if not TOP or not all(os.path.isdir(os.path.join(TOP, path)) for path in CORE):
        sys.exit("Run this inside the WeeklyHealthReport repository")
    try:
        merges = [merge_commit(m) for m in options["merges"]] or \
            git("log", "--first-parent", "--merges", "--format=%H", f"--max-count={options['count']}", "origin/main").split()
        if options["categories"]:
            report_categories(merges, options["paths"] or ["."], options["details"])
        else:
            report(merges, options["paths"] or None, say_empty=bool(options["merges"]))
    except subprocess.CalledProcessError as error:
        sys.exit(f"git failed: {' '.join(error.cmd[4:6])}: {error.stderr.strip().splitlines()[-1] if error.stderr.strip() else 'no message'}")


def merge_commit(name):
    """The full SHA of a merge commit; anything else stops with a clear message."""
    sha = git("rev-parse", "--verify", f"{name}^{{commit}}").strip()
    if len(git("show", "-s", "--format=%P", sha).split()) < 2:
        sys.exit(f"{name} is not a merge commit")
    return sha


def label(merge):
    title = git("show", "-s", "--format=%s", merge).strip()
    found = re.search(r"#(\d+)", title)
    return found.group(1) if found else merge[:8]


def ratios(added_new, added_old, removed_old):
    added = added_new + added_old
    return f"{added_new / added:.0%} | {removed_old / added:.0%}" if added else "n/a | n/a"


def report_categories(merges, paths, details):
    print("pr | category | new files | added in new files | existing files | added in existing files | removed from existing files | of which settled | settled files modified | extension share | rework ratio")
    for merge in merges:
        records = list(file_changes(merge, paths))
        if not records:
            print(f"{label(merge)} | no changes in scope")
            continue
        for name in CATEGORIES:
            rows = [r for r in records if category(r["path"]) == name]
            if not rows:
                continue
            added_new, added_old, removed_old, removed_settled, settled_files = totals(rows)
            new_count = sum(1 for r in rows if r["new"])
            print(f"{label(merge)} | {name} | {new_count} | {added_new} | {len(rows) - new_count} | {added_old} | "
                  f"{removed_old} | {removed_settled} | {settled_files} | {ratios(added_new, added_old, removed_old)}")
        if details:
            for name in CATEGORIES:
                rows = [r for r in records if category(r["path"]) == name]
                for r in sorted((r for r in rows if not r["new"]), key=lambda r: -(r["added"] + r["removed"])):
                    settled = " (settled file)" if r["settled_file"] else ""
                    print(f"  {name} existing: {r['path']} +{r['added']} -{r['removed']}, settled lines removed {r['removed_settled']}{settled}")
                for r in sorted((r for r in rows if r["new"]), key=lambda r: -r["added"])[:5]:
                    print(f"  {name} new: {r['path']} +{r['added']}")


def report(merges, paths=None, say_empty=False):
    print("pr | added in new files | added in existing files | removed from existing files | of which settled | settled files modified | extension share | rework ratio")
    for merge in merges:
        result = analyse(merge, paths)
        if not result:
            if say_empty:
                print(f"{label(merge)} | no changes in scope")
            continue
        title, added_new, added_old, removed_old, removed_settled, settled_files = result
        found = re.search(r"#(\d+)", title)
        pr = found.group(1) if found else merge[:8]
        added = added_new + added_old
        share = f"{added_new / added:.0%} | {removed_old / added:.0%}" if added else "n/a | n/a"
        print(f"{pr} | {added_new} | {added_old} | {removed_old} | {removed_settled} | {settled_files} | {share}")


if __name__ == "__main__":
    main()

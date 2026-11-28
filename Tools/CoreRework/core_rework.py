#!/usr/bin/env python3
"""How much of each merged PR's core change extends the code and how much reworks it.

Usage, from anywhere in the repository: python3 -I Tools/CoreRework/core_rework.py [N]
N is the number of first-parent merges on origin/main to inspect (default 20).
Read-only: it runs only git rev-parse, diff, log, show and blame.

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


def numstat(base, head):
    """Yield (added, removed, path) per text file, parsed from -z output so any path is safe."""
    for field in git("diff", "--no-renames", "--numstat", "-z", base, head, "--", *CORE).split("\0"):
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


def analyse(merge):
    base = merge + "^1"
    when = datetime.datetime.fromtimestamp(int(git("show", "-s", "--format=%ct", merge)))
    title = git("show", "-s", "--format=%s", merge).strip()
    new_files = set(git("diff", "--no-renames", "--name-only", "-z", "--diff-filter=A", base, merge, "--", *CORE).split("\0"))
    added_new = added_old = removed_old = removed_settled = settled_files = 0
    for added, removed, path in numstat(base, merge):
        if path in new_files:
            added_new += added
            continue
        added_old += added
        removed_old += removed
        last = git("log", "-1", "--format=%at", base, "--", path).strip()
        if last and days_before(when, last) > SETTLED_DAYS:
            settled_files += 1
        for start, count in removed_ranges(base, merge, path):
            blame = git("blame", "--line-porcelain", "-L", f"{start},+{count}", base, "--", path)
            removed_settled += sum(1 for t in re.findall(r"^author-time (\d+)", blame, re.M) if days_before(when, t) > SETTLED_DAYS)
    if added_new + added_old == 0 and removed_old == 0:
        return None
    return title, added_new, added_old, removed_old, removed_settled, settled_files


def main():
    try:
        count = int(sys.argv[1]) if len(sys.argv) > 1 else 20
    except ValueError:
        sys.exit("N must be a positive whole number")
    if count <= 0:
        sys.exit("N must be a positive whole number")
    if not TOP or not all(os.path.isdir(os.path.join(TOP, path)) for path in CORE):
        sys.exit("Run this inside the WeeklyHealthReport repository")
    try:
        report(count)
    except subprocess.CalledProcessError as error:
        sys.exit(f"git failed: {' '.join(error.cmd[4:6])}: {error.stderr.strip().splitlines()[-1] if error.stderr.strip() else 'no message'}")


def report(count):
    merges = git("log", "--first-parent", "--merges", "--format=%H", f"--max-count={count}", "origin/main").split()
    print("pr | added in new files | added in existing files | removed from existing files | of which settled | settled files modified | extension share | rework ratio")
    for merge in merges:
        result = analyse(merge)
        if not result:
            continue
        title, added_new, added_old, removed_old, removed_settled, settled_files = result
        found = re.search(r"#(\d+)", title)
        pr = found.group(1) if found else merge[:8]
        added = added_new + added_old
        share = f"{added_new / added:.0%} | {removed_old / added:.0%}" if added else "n/a | n/a"
        print(f"{pr} | {added_new} | {added_old} | {removed_old} | {removed_settled} | {settled_files} | {share}")


if __name__ == "__main__":
    main()

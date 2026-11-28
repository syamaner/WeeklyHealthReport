#!/usr/bin/env python3
"""Prototype: how much of a merged PR's core change extends vs reworks existing code.

For each first-parent merge on main, diff merge^1..merge restricted to core paths.
- added_new_files: lines added in files that did not exist at merge^1
- added_existing: lines added in files that already existed
- removed_existing: lines removed from existing files (rewritten or deleted code)
- removed_settled: removed lines whose blame at merge^1 is older than SETTLED_DAYS
  (rework of settled code, as opposed to touching code written days before)
extension_share = added_new_files / all added lines
rework_ratio    = removed_existing / all added lines
"""
import subprocess, sys, re, datetime
CORE = ["Packages/FoodLedgerKit/Sources/FoodLedgerDomain", "Packages/FoodLedgerKit/Sources/FoodLedgerApplication"]
SETTLED_DAYS = 30
def git(*a): return subprocess.run(["git", *a], capture_output=True, text=True, check=True).stdout
def removed_ranges(base, head, path):
    out = git("diff", "-U0", base, head, "--", path)
    for m in re.finditer(r"^@@ -(\d+)(?:,(\d+))? ", out, re.M):
        start, n = int(m.group(1)), int(m.group(2) or 1)
        if n: yield start, n
def analyse(merge):
    base = merge + "^1"
    when = datetime.datetime.fromtimestamp(int(git("show", "-s", "--format=%ct", merge)))
    title = git("show", "-s", "--format=%s", merge).strip()
    new_files = set(git("diff", "--name-only", "--diff-filter=A", base, merge, "--", *CORE).split())
    a_new = a_old = r_old = r_settled = settled_files = 0
    for line in git("diff", "--numstat", base, merge, "--", *CORE).splitlines():
        add, rem, path = line.split("\t")
        if add == "-": continue
        add, rem = int(add), int(rem)
        if path in new_files: a_new += add; continue
        a_old += add; r_old += rem
        last = int(git("log", "-1", "--format=%ct", base, "--", path).strip() or 0)
        if last and (when - datetime.datetime.fromtimestamp(last)).days > SETTLED_DAYS: settled_files += 1
        for start, n in removed_ranges(base, merge, path):
            blame = git("blame", "--line-porcelain", "-L", f"{start},+{n}", base, "--", path)
            for t in re.findall(r"^committer-time (\d+)", blame, re.M):
                if (when - datetime.datetime.fromtimestamp(int(t))).days > SETTLED_DAYS: r_settled += 1
    added = a_new + a_old
    if added == 0 and r_old == 0: return None
    return title, a_new, a_old, r_old, r_settled, added, settled_files
print("pr | added new files | added existing | removed existing | of which settled (>30d) | settled files modified | extension share | rework ratio")
for merge in git("log", "--first-parent", "--merges", "--format=%H", f"-{sys.argv[1] if len(sys.argv)>1 else 20}", "origin/main").split():
    r = analyse(merge)
    if not r: continue
    title, a_new, a_old, r_old, r_set, added, sf = r
    pr = re.search(r"#(\d+)", title); pr = pr.group(1) if pr else merge[:8]
    print(f"{pr} | {a_new} | {a_old} | {r_old} | {r_set} | {sf} | {a_new/added:.0%} | {r_old/added:.0%}" if added else f"{pr} | 0 | 0 | {r_old} | {r_set} | {sf} | n/a | n/a")

#!/usr/bin/env python3
"""Decide whether a change needs the code CI jobs, failing closed to a full run.

Only an explicit, fully classified documentation-only change sets ``code=false``.
Any error, unknown path, missing revision or unexpected event sets ``code=true``.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

SHA_PATTERN = re.compile(r"^[0-9a-f]{40}$")
ZERO_SHA = "0" * 40

# Files that only people and agents read. Keep this list narrow: Markdown under
# Tools/ or Packages/ can be test data or checked inventory, so it is not here.
DOCUMENTATION_FILES = {
    "AGENTS.md",
    "CLAUDE.md",
    "DEVELOPMENT_NOTES.md",
    "LICENSE",
    "README.md",
}
DOCUMENTATION_PREFIXES = ("docs/",)
# Agent configuration: only Markdown (role and skill files) is documentation.
# Scripts and other configuration under these folders need a full run.
AGENT_MARKDOWN_PREFIXES = (".agents/", ".claude/")
# Paths under docs/ that code, tests or CI read. They always need a full run.
CODE_READ_DOCS = {
    # Cited by the background export domain, diagnostic, app root and their tests (#560).
    "docs/background-export-v1.md",
    "docs/background-export-v1-p1.md",
    "docs/background-export-v1-p2.md",
    "docs/background-export-v1-p3.md",
    # Cited by the sign-in classifier, retry recovery, alerts and their tests.
    "docs/export-reliability.md",
    # Cited by the Confirm column choice P1 application, presentation and contract tests (#502).
    "docs/confirm-column-choice-v1.md",
    # Cited by the recipes v1 domain, application, store and archive code and tests (#572).
    "docs/recipes-v1-contract.md",
    "docs/recipes-v1-phase-1.md",
    "docs/recipes-v1-phase-2.md",
    "docs/recipes-v1-phase-3.md",
    "docs/recipes-v1-phase-4.md",
    # Cited by the Japan food catalogue adapter, regional order policy, enrichment policy,
    # composition root and their tests (#590).
    "docs/japan-food-catalogue-v1.md",
    # Cited by the Japanese label photo wire, mapping, gate, records, request, attempt, the E13
    # tool, the OFF Japan acquisition and report scripts and their tests (#593).
    "docs/label-photo-ai-japan-v1.md",
    # Metric semantics cited by model and presentation doc comments (#402).
    "docs/app-reference.md",
    "docs/food-healthkit-write-plan.md",
    "docs/privacy-policy.txt",
    # Cited by the food daily export builder, Drive policy and their tests (#287).
    "docs/food-daily-export-contract-v1.md",
    "docs/food-daily-export-contract-v2.md",
    # Cited by the food intake summary, the export shape rule, recipe parity and their tests (#344).
    "docs/food-intake-summary-v8.md",
    # Cited by contract tests and fixtures; edits run full CI.
    "docs/generic-food-review-manifest-v2.md",
    # Cited by the estimates v2 codec, importer, Confirm and export code, their tests, the
    # catalogue skill's checker and the shared fixtures (#511).
    "docs/personal-food-catalogue-estimates-v2-proposal.md",
    # Cited by the Confirm enrichment formats, export 7, their tests and fixtures (#549).
    "docs/confirm-enrichment-openrouter-v1.md",
    "docs/confirm-enrichment-openrouter-v1-phase.md",
    # Read word for word by the Confirm enrichment evaluation's 11.1a preflight and its test (#549 PR 3).
    "docs/privacy-and-egress.md",
    "docs/personal-food-catalogue-estimates-v2-phase.md",
    # Cited by the label photo estimates codec, export, store and skill code and their tests (#518).
    "docs/personal-food-catalogue-off-estimates-v1-proposal.md",
    "docs/personal-food-catalogue-off-estimates-v1-phase.md",
    # Cited by the gap estimates amendment code, tests and the catalogue skill (#524).
    "docs/personal-food-catalogue-gap-estimates-v1-amendment.md",
    # Cited by the own merge amendment code and tests (#526).
    "docs/personal-food-catalogue-own-merge-amendment-v1.md",
    # Cited by the composite web amendment code and tests (#528).
    "docs/personal-food-catalogue-composite-web-amendment-v1.md",
    # Cited by the G7 and G8 amendment code and tests (#532).
    "docs/personal-food-catalogue-tables-composites-amendment-v1.md",
    # Cited by the identity facts amendment code, tests, fixtures and the catalogue skill (#546).
    "docs/personal-food-catalogue-identity-facts-v1-amendment.md",
    # Cited by the manifest v3 contract tests (#508).
    "docs/web-lookup-part-read-pages-v1-proposal.md",
    "docs/web-lookup-larger-pages-phase1-gate.md",
    "docs/web-lookup-panel-choice-phase2-gate.md",
    # Cited by the part-read selection, its tests and the capture port contract (#508 phase 3).
    "docs/web-lookup-part-read-phase3-gate.md",
    # Cited by the today-so-far projection, its tests and Developer tools.
    "docs/today-so-far-projection-v1.md",
    # Cited by the list grammars (food-list-lexical-v4 to v7) and their golden-table tests.
    "docs/food-list-lexical-v4.md",
    "docs/food-list-lexical-v5.md",
    "docs/food-list-lexical-v6.md",
    "docs/food-list-lexical-v7.md",
    # Cited by the shared household container rule (food-list-lexical-v6 and v7,
    # interpretation v3 and v4) and FoodQueryInterpretation.
    "docs/food-query-parser-v10.md",
    "docs/food-query-interpretation-v4.md",
    # Cited by the shared lexical policy (food-lexical-terms-v9), its tests and CI.
    "docs/food-lexical-terms-v9.md",
    # Cited by the personal food database evaluation tool and its tests.
    "docs/personal-food-database-evaluation-v1.md",
    "docs/personal-food-database-review-v2-design.md",
    "docs/personal-food-database-r2-builder-v1.md",
    # Cited by the Health follow-ups (#214 to #217), their tests and Developer tools.
    "docs/health-report-section-groups-v1.md",
    "docs/health-steps-trend-v1.md",
    "docs/health-food-and-water-v1.md",
    "docs/daily-export-included-summary-v1.md",
    # Cited by the label-capture evaluation harness, its contract and CI.
    "docs/nutrition-label-capture-evaluation-v1.md",
    # Cited by the pasted-label parsing package, its parity tests and the day-bucketing code.
    "docs/pasted-nutrition-label-v1.md",
    # Cited by parser v3, the serving v3 policy and their tests (reader v3, #93).
    "docs/pasted-nutrition-label-reader-v3.md",
    "docs/healthkit-day-bucketing-v1.md",
    # Cited by the Nutrition label entry, its composition root and tests (#454).
    "docs/nutrition-label-entry-v1.md",
    # Cited by the pasted-label fortification policy, Confirm copy and their tests (#306).
    "docs/pasted-label-confirm-v1.md",
    # Cited by the Copy all renderer and its golden tests (#308).
    "docs/health-copy-all-v2.md",
    # Cited by the count portion guides, the estimate and method rules and their tests (#307).
    "docs/count-portion-estimate-v1.md",
    # Cited by the label photo L0 locate tooling and, from L1, the photo route code (#316).
    "docs/label-photo-ai-prefill-v1.md",
    # Cited by the Japanese label photo reader, records, verifier and tests (#593).
    "docs/label-photo-ai-japan-v1.md",
    # Cited by the UK English label photo wire, mapping, records, verifier, request, attempt,
    # read session and their tests (#632).
    "docs/label-photo-ai-uk-v1.md",
    # Cited by the Japanese label range grammar, mapping v2, manifest v3, replay, verifier, Confirm
    # copy and their tests (#636).
    "docs/label-photo-ai-japan-ranges-v1.md",
    # Cited by the OpenRouter consent gate, its request sites, the Settings section and tests (#551).
    "docs/openrouter-single-consent-v1-amendment.md",
    # Cited by the shared first-use key step, the journeys that call it and their tests (#586).
    "docs/openrouter-key-first-use-v1-amendment.md",
    # Cited by the UK English development harness and, from P2, the UK reader code (#371).
    "docs/pasted-nutrition-label-uk-english-v1.md",
    # Cited by the UK reader target, its adapter and tests (#371 P2a).
    "docs/pasted-nutrition-label-uk-english-v1-p2.md",
    # Cited by the reading policy seam and its tests (#371 P2b).
    "docs/pasted-nutrition-label-uk-english-v1-p2b.md",
    # Cited by the cocoa percent policy, the generic search rankers and their tests (#382).
    "docs/cocoa-aware-search-v1.md",
    # Cited by the UK freeze, the UK fresh-set harness and scorer and their tests (#371 P3).
    "docs/pasted-nutrition-label-uk-english-v1-p3.md",
    # Cited by the UK reader v2 region rules, guard, identity v3 and their tests (#371 v2 P2).
    "docs/pasted-nutrition-label-uk-english-v2-p1.md",
    # Cited by the UK freeze re-pin 2, scorer v2 and the UK fresh-set harness and tests (#371 v2 P3).
    "docs/pasted-nutrition-label-uk-english-v2-p3.md",
    # Cited by the label estimate compatibility and merge policies and their tests (#383).
    "docs/label-estimate-merge-v1.md",
    # Cited by the Ciqual projector, audit and tests and, from C2, the Ciqual searcher (#384).
    "docs/ciqual-2025-admission-v1.md",
    # Cited by the pasted label AI text checks, the evaluation tool, its bar and their tests (#416).
    "docs/pasted-label-ai-text-v1.md",
    # Cited by the personal-food-catalogue skill's export and fixtures, and later the importer (#419).
    "docs/personal-food-catalogue-import-v1.md",
    # Cited by the import v2 codec, the skill's port and export check, and their tests.
    "docs/personal-food-catalogue-import-v2.md",
    # Cited by the cocoa percent policy v3, the search view model and their tests (#462).
    "docs/cocoa-exact-match-v1.md",
    # Cited by the Open Food Facts estimate predicate, store, archive, copy and their tests (#464).
    "docs/off-label-estimate-v1.md",
    # Cited by the import v1 codec, its tests and the fixture generator (#424 phase 1).
    "docs/personal-food-database-import-v1-phase-1.md",
    # Cited by the food details fill policy, the Confirm sheet and their tests (#470).
    "docs/confirm-rules-review-v1.md",
    # Cited by the glucose readings projection, the Daily JSON builder and admission (#469).
    "docs/glucose-readings-export-contract-v1.md",
    # Cited by the Open Food Facts values predicate, the row and saved-entry labels and their tests.
    "docs/off-values-label-v1.md",
    # Cited by the Open Food Facts parity tests for the v6 projection difference.
    "docs/off-barcode-candidate-plan-v1.md",
    # Cited by the web lookup model-call retry policy, its adapter and tests (#500).
    "docs/generic-food-proposal-integration-v1.md",
}
CODE_READ_DOC_PREFIXES = ("docs/fixtures/",)
# Never documentation, whatever the lists above say: CI, its scripts and this
# classifier must always be validated by a full run.
NEVER_DOCUMENTATION_PREFIXES = (".github/",)


def is_documentation(path: str) -> bool:
    if path.startswith(NEVER_DOCUMENTATION_PREFIXES):
        return False
    if path in CODE_READ_DOCS or path.startswith(CODE_READ_DOC_PREFIXES):
        return False
    if path.startswith(AGENT_MARKDOWN_PREFIXES):
        return path.endswith(".md")
    return path in DOCUMENTATION_FILES or path.startswith(DOCUMENTATION_PREFIXES)


def needs_code_ci(paths: list[str]) -> tuple[bool, str]:
    if not paths:
        return True, "no changed paths were found"
    code = sorted(p for p in paths if not is_documentation(p))
    if code:
        sample = ", ".join(code[:5]) + (" …" if len(code) > 5 else "")
        return True, f"{len(code)} non-documentation path(s): {sample}"
    return False, f"{len(paths)} documentation-only path(s)"


def changed_paths(base: str, head: str, three_dot: bool) -> list[str]:
    spec = f"{base}...{head}" if three_dot else f"{base}..{head}"
    output = subprocess.run(
        ["git", "diff", "--no-renames", "--name-only", spec],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return [line for line in output.splitlines() if line]


# A merge queue entry (merge_group) is compared like its pull request: from its
# parent (main, or the entry ahead of it in the queue) to the queue commit (#479).
THREE_DOT_EVENTS = {"pull_request", "merge_group"}
SUPPORTED_EVENTS = THREE_DOT_EVENTS | {"push"}


def decide(event_name: str, base: str, head: str) -> tuple[bool, str]:
    if event_name not in SUPPORTED_EVENTS:
        return True, f"unsupported event {event_name!r}"
    if not SHA_PATTERN.match(base) or not SHA_PATTERN.match(head) or base == ZERO_SHA:
        return True, "missing or invalid comparison revisions"
    try:
        paths = changed_paths(base, head, three_dot=event_name in THREE_DOT_EVENTS)
    except (OSError, subprocess.CalledProcessError) as error:
        return True, f"git diff failed: {error}"
    return needs_code_ci(paths)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--event-name", required=True)
    parser.add_argument("--base", default="")
    parser.add_argument("--head", default="")
    parser.add_argument("--github-output", type=Path)
    args = parser.parse_args()
    try:
        code, reason = decide(args.event_name, args.base, args.head)
    except Exception as error:  # noqa: BLE001 - any failure must run full CI
        code, reason = True, f"classifier error: {error}"
    line = f"code={'true' if code else 'false'}"
    print(f"{line} ({reason})")
    if args.github_output:
        with args.github_output.open("a", encoding="utf-8") as handle:
            handle.write(line + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())

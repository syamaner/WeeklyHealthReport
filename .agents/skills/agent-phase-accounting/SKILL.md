---
name: agent-phase-accounting
description: Measure a bounded Codex or Claude Code work phase from local session transcripts, calculate an explicitly assumed API-equivalent cost, and update the DEVELOPMENT_NOTES.md usage ledger. Use for every phase PR and whenever the user asks for token or cost accounting; never use totals as productivity benchmarks or infer missing usage.
---

# Agent Phase Accounting

Produce reproducible token and comparison-cost figures for either agent without pretending that an unobserved boundary or execution channel was measured.

## Locate the session

- **Codex:** the active top-level rollout JSONL under the Codex sessions directory.
- **Claude Code:** `~/.claude/projects/<project-path-with-dashes>/<session-id>.jsonl`. Subagent transcripts sit in `<session-id>/subagents/`.

`scripts/phase_usage.py` detects the format; pass `--format codex|claude` if detection fails.

## Establish the boundary

At the start of a phase that will be measured:

- **Codex:** run `scripts/phase_usage.py <session>` and keep its input, cached-input and output counters as the baseline.
- **Claude Code:** record the UTC start time. Claude logs usage per message, so the boundary is a time window (`--since`, optionally `--until`), not a counter subtraction.

State whether subagents, reused threads, hosted review, discussion or other channels are inside the measured boundary. If no boundary was captured, use only a defensible earlier snapshot or label the result as whole-session usage. Never reconstruct or estimate a missing boundary.

## Measure and calculate

Read the target ledger before editing. Use its documented per-million rates and terminology; do not silently substitute current public pricing.

```bash
# Codex phase
python3 scripts/phase_usage.py SESSION \
  --baseline INPUT CACHED_INPUT OUTPUT \
  --uncached-input-rate RATE --cached-input-rate RATE --output-rate RATE

# Claude Code phase, including its subagents
python3 scripts/phase_usage.py SESSION --since 2026-10-11T09:00:00Z --include-subagents \
  --uncached-input-rate RATE --cached-input-rate RATE --cache-write-rate RATE --cache-write-5m-rate RATE --output-rate RATE
```

Compatibility with the former `codex-phase-accounting` script: Codex counting, baseline subtraction, pricing and exit statuses are unchanged. The output adds `format` and `cache_write_input_tokens` (always 0 for Codex) and some error messages differ, so update any tooling that parses the exact output.

Claude reports cache writes separately from cache reads, and splits them into 5-minute and 1-hour writes, which are priced differently (subagents often use 5-minute writes while the main session uses 1-hour). The script requires `--cache-write-rate` (1-hour) and `--cache-write-5m-rate` whenever the matching writes are present, rather than pricing them as ordinary input or at one rate. The script validates counters and performs decimal arithmetic. It does not edit any ledger.

## Update the ledger

- Preserve the ledger's columns, rounding, subtotals and rate explanation. Add an agent column or note when the ledger mixes agents.
- Identify the phase honestly; mention included design or review discussion when it was measured together.
- Recalculate subtotals from the recorded rows, not from a later session counter.
- Exclude the accounting edit itself unless the ledger defines another boundary.
- Label results API-equivalent or comparative when the work ran under a subscription. Keep actual billing, subscription limits and comparison pricing distinct.
- Do not claim that token totals measure quality, productivity, causation or provider efficiency, and do not compare agents on totals alone.
- State any unmeasured agents, reviews, threads or tools instead of estimating them.

Check the arithmetic and diff; commit or push only when requested.

## Feature review

The owner asked on 29 November 2026 for every feature to get a short review once it ships (or once a phase ships): what it would cost on API billing, and how much it reworked the codebase. Write it for the owner, not as a productivity claim.

**Cost.** Measure every window the feature used, not only the phase rows: specification, implementation, each review round, delivery (merging `main`, the PR, reviews at the PR head, gates, the merge) and release (builds, TestFlight, portal checks). `phase_usage.py` reads one session per run, so measure per session, per window:

- **Claude Code:** `--since`/`--until` per window with `--include-subagents`; once over the session's whole span; and once over that span without `--include-subagents` to split the main session from subagents.
- **Codex:** `--baseline` counters captured at each window boundary (Codex has no time windows or subagent flag).
- **Several sessions:** the feature's whole span is the sum of the sessions' spans; say which sessions are included.

Report:

- a table of windows that sums to the whole-span figure; any window found only by subtraction is labelled "derived";
- the split by component: uncached input (`uncached_input_tokens`), cache reads, cache writes (5-minute as `cache_write_5m_input_tokens`; 1-hour (or unclassified) derived as `cache_write_input_tokens` minus that) and output, at the stated rates;
- where the cost went (long sessions re-reading context, review rounds with diminishing findings) and what was not measured (device runs, hosted CI, later phases).

**Rework.** Run the rework tool on each merge of the feature, over the whole repository by category:

```bash
python3 -I Tools/CoreRework/core_rework.py --merge MERGE_SHA --categories --details
```

Run it from the repository root (unlike `scripts/phase_usage.py` above, whose path is relative to this skill's folder). It applies the core table's definitions (extension share, rework ratio, settled lines and files at 30 days) to production, tests, config, CI and tools, docs and other; the category rules are in the script's docstring (location first, so prompt and schema resources under `Packages/*/Sources/` count as production and evaluation harnesses under `Tools/` count as tooling). It lists each existing file changed and the largest new files. Use `--path`, from the repository root, to focus on a feature's own folders. Then report:

- how easy it was to add: which existing files changed and why (a moved block reads as settled lines removed; say so rather than calling it rework), and any structural friction found (missing seams, hard-coded scripts, private dependencies);
- how maintainable the result is: test lines per production line, the largest new files and functions, boundary enforcement, persisted formats and their versions, and which new code is phase scaffolding that a later phase replaces versus code that carries forward.

Line counts and token totals describe how a change landed and what it cost; they never show whether it was good. Record the review in the issue's handover or the phase PR, and keep the ledger rows as the cost source of truth.

## Failure conditions

Stop and report the limitation when the session cannot be identified, no usage exists in the window, counters decrease relative to a baseline, or the ledger has no defensible rate assumption. A bounded unknown is preferable to an invented number.

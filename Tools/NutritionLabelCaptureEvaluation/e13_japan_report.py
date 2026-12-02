#!/usr/bin/env python3
"""The J4 development check report (docs/label-photo-ai-japan-v1.md J4, section 11 J2).

Turns the records `Tools/LabelPhotoE13 --format japan` writes (`e13-japan-records.jsonl`) into a
case-by-case markdown table and totals: usable and declined readings (by decline code), failed
reads (by failure), the median reported cost, the 90th percentile latency and the total charged.
There is no pass bar: J2 makes the person check every value. Standard library only; it reads the
records and never the photos or the model's answers beyond what the records hold.

    python3 Tools/NutritionLabelCaptureEvaluation/e13_japan_report.py --records <out>/e13-japan-records.jsonl --out <report.md>
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys
from collections import Counter
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import acquire_off_japan  # noqa: E402


def load(path: Path) -> list[dict[str, Any]]:
    records = []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip():
            continue
        record = json.loads(line)
        if record.get("format") != "japan":
            raise SystemExit(f"line {number}: not a Japan record (format {record.get('format')!r})")
        records.append(record)
    return records


PLAIN_DECIMAL = re.compile(r"[0-9]+(?:\.[0-9]+)?")


def decimal(text: Any) -> Decimal | None:
    """A charge or cost, or None (unknown): the runner's rule, a whole plain non-negative decimal
    (ASCII digits, at most one decimal part, no sign, exponent or other text)."""
    if text is None or isinstance(text, bool) or not PLAIN_DECIMAL.fullmatch(str(text)):
        return None
    try:
        value = Decimal(str(text))
    except InvalidOperation:
        return None
    return value if value.is_finite() and value >= 0 else None


def median(values: list[Decimal]) -> Decimal | None:
    if not values:
        return None
    ordered = sorted(values)
    middle = len(ordered) // 2
    return ordered[middle] if len(ordered) % 2 else (ordered[middle - 1] + ordered[middle]) / 2


def percentile(values: list[float], fraction: float) -> float | None:
    """Nearest-rank percentile: the smallest value with at least `fraction` of the values at or below it."""
    if not values:
        return None
    ordered = sorted(values)
    return ordered[max(0, math.ceil(fraction * len(ordered)) - 1)]


def status(record: dict[str, Any]) -> str:
    if record.get("prepareError"):
        return "not_prepared"
    if record.get("outcome") != "answered":
        return f"failed: {record.get('failure') or record.get('outcome')}"
    return (record.get("japan") or {}).get("reading", "unreadable")


def cell(text: Any) -> str:
    return str(text).replace("|", "\\|").replace("\n", " ") if text not in (None, "") else "-"


def row(record: dict[str, Any]) -> list[str]:
    japan = record.get("japan") or {}
    estimate = japan.get("estimateScope")
    if estimate == "rows":
        estimate = "rows " + ", ".join(japan.get("estimateRows") or [])
    tap = record.get("tapSeconds")
    return [
        cell(record["id"]),
        cell(status(record)),
        cell(", ".join(japan.get("declineCodes") or [])),
        cell(japan.get("storedCells") if japan else None),
        cell(len(japan.get("unreadCells") or []) if japan else None),
        cell(len(japan.get("attentionItems") or []) if japan else None),
        cell("; ".join(japan.get("conversions") or [])),
        cell(estimate),
        cell(record.get("costUSD")),
        cell(f"{tap:.1f}" if isinstance(tap, int | float) else None),
        cell(record.get("model")),
        cell(record.get("provider")),
    ]


HEADER = [
    "Case",
    "Reading",
    "Decline codes",
    "Stored cells",
    "Unread cells",
    "Attention items",
    "Conversions",
    "Estimate statement",
    "Cost (USD)",
    "Latency (s)",
    "Model",
    "Provider",
]


def report(records: list[dict[str, Any]]) -> str:
    lines = [
        "# Japanese label photo J4 development check",
        "",
        "Case by case. No pass bar: every stored value is checked by the person (J2).",
        "",
        "| " + " | ".join(HEADER) + " |",
        "|" + "---|" * len(HEADER),
    ]
    lines += ["| " + " | ".join(row(record)) + " |" for record in records]
    statuses = Counter(status(record) for record in records)
    declines = Counter(
        code for record in records if status(record) == "declined" for code in (record.get("japan") or {}).get("declineCodes") or []
    )
    costs = [value for record in records if record.get("outcome") == "answered" if (value := decimal(record.get("costUSD"))) is not None]
    latencies = [float(record["tapSeconds"]) for record in records if isinstance(record.get("tapSeconds"), int | float)]
    # A missing, malformed or non-finite charge is unknown, never zero; a reported 0 is a charge.
    charges = [decimal(record.get("chargedUSD")) for record in records]
    unknown_charges = sum(charge is None for charge in charges)
    charged = sum((charge for charge in charges if charge is not None), Decimal(0))
    cost_median = median(costs)
    latency_p90 = percentile(latencies, 0.9)
    lines += [
        "",
        "## Totals",
        "",
        f"- Cases: {len(records)}",
        f"- Usable: {statuses.get('usable', 0)}",
        f"- Declined: {statuses.get('declined', 0)}"
        + (f" ({', '.join(f'{c} {n}' for c, n in sorted(declines.items()))})" if declines else ""),
        f"- Unreadable answers: {statuses.get('unreadable', 0)}",
    ]
    others = sorted((key, count) for key, count in statuses.items() if key not in ("usable", "declined", "unreadable"))
    lines += [f"- {key}: {count}" for key, count in others]
    lines += [
        f"- Median reported cost: {cost_median if cost_median is not None else 'unknown'} USD"
        + ("" if len(costs) == sum(r.get("outcome") == "answered" for r in records) else " (answers without a reported cost left out)"),
        f"- 90th percentile latency: {f'{latency_p90:.1f} s' if latency_p90 is not None else 'unknown'}",
        (
            f"- Total charged: {charged} USD (an attempt without a reported cost is charged at the worst case)"
            if unknown_charges == 0
            else f"- Total charged: incomplete ({unknown_charges} record(s) with an unknown charge; known charges sum to {charged} USD)"
        ),
    ]
    return "\n".join(lines) + "\n"


def same_file(first: Path, second: Path) -> bool:
    """Whether two paths may name one file: resolved paths equal ignoring case (as the default
    macOS volume compares them), or, when both exist, the same file by identity (a hard or symbolic
    link). Fails closed: a path that cannot be compared counts as the same file."""
    a, b = first.expanduser().resolve(), second.expanduser().resolve()
    if str(a).casefold() == str(b).casefold():
        return True
    if a.exists() and b.exists():
        try:
            return os.path.samefile(a, b)
        except OSError:
            return True
    return False


def looks_like_records(path: Path) -> bool:
    """Whether an existing file's first line is a records line (a JSON object with an `id` and a
    charge or outcome). Fails closed: a file that cannot be read counts as records."""
    try:
        with path.open("r", encoding="utf-8") as handle:
            first = handle.readline()
    except (OSError, UnicodeDecodeError):
        return True
    try:
        value = json.loads(first)
    except json.JSONDecodeError:
        return False
    return isinstance(value, dict) and "id" in value and ("chargedUSD" in value or "outcome" in value)


def refuse_destination(out: Path, inputs: list[Path], force: bool) -> str | None:
    """Why the report may not be written to `out`, or None. Every check fails closed: never an
    input (by resolved path ignoring case, or by file identity, so a hard link or a case-only alias
    is refused), never inside a git checkout (or when git cannot tell), never a directory, never a
    `.jsonl` file or an existing file whose first line is a records line (whatever `--force` says),
    and never over an existing file unless `force` and it is a `.md` report."""
    target = out.expanduser().resolve()
    for path in inputs:
        if same_file(target, path):
            return f"refusing --out {out}: it is an input ({path})"
    checkout = acquire_off_japan.git_checkout_containing(target)
    if checkout is not None:
        return f"refusing --out inside a git checkout or where git cannot tell: {checkout}"
    if target.is_dir():
        return f"refusing --out {out}: it is a directory"
    if out.suffix.casefold() == ".jsonl" or target.suffix.casefold() == ".jsonl":
        return f"refusing --out {out}: a .jsonl file may be a records file"
    if target.exists() or os.path.lexists(target):
        if looks_like_records(target):
            return f"refusing --out {out}: it holds records"
        if target.suffix.casefold() != ".md":
            return f"refusing to overwrite {out}: --force replaces only an existing .md report"
        if not force:
            return f"refusing to overwrite {out}; pass --force to replace it"
    return None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--records", type=Path, required=True)
    parser.add_argument("--out", type=Path, help="write the markdown here (outside any git checkout) instead of standard output")
    parser.add_argument("--force", action="store_true", help="replace an existing --out file")
    args = parser.parse_args(argv)
    if args.out:
        refusal = refuse_destination(args.out, [args.records], args.force)
        if refusal:
            print(refusal, file=sys.stderr)
            return 2
    text = report(load(args.records))
    if args.out:
        args.out.expanduser().resolve().write_text(text, encoding="utf-8")
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

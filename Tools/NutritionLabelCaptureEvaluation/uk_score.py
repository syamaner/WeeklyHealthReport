#!/usr/bin/env python3
"""Score the one sealed UK run (T4) against its bars (docs/label-photo-ai-uk-v1.md 11.5, U9, 12.6).

Offline and frozen: 11.4 records this file's SHA-256 and the bars before any sealed photo is opened.
It reads the runner's private records (`e13-uk-records.jsonl`) and the private truth, and writes only
counts, case IDs, nutrient names and bar results, never a printed value, a reply or a path.

What a person would do on Confirm is counted from the app's own reading (`uk.read` in each record)
against `uk_truth.py`'s own parse of the owner-checked text. In scope, as in U2: the recognised
nutrients in every as-sold amount column, a per-portion column's printed weight, and the serving lines.
Unrecognised rows, %RI and as-prepared columns are shown but never stored, so they are not scored.

- Edit: a wrong, missing, unread or invented value, weight or serving line. A no-edit table has none.
- Silent error: a wrong or invented one, or a printed value shown as not declared. Gate flags mark what
  is missing, never a wrong value, so none excuses one, and neither does a failed arithmetic check.
  `unevaluated_locale` marks every value today; a pass may remove it, so it does not count.
- A stored conversion whose own row is printed (sodium worked out from salt beside a printed sodium
  row) is a silent error in that row.
- Reading a table from a photo that must be declined is a silent-error table.
- A declined or failed read of a usable photo is typed by hand: not a no-edit table, not a silent error.
- A printed row the app left out with nothing marking it is a silent omission: an edit, listed apart.

The last record of a case counts; a second finished record, a missing case or a case with another
image is refused. An adequacy shortfall in the truth makes the result a diagnostic, never a pass.

    python3 Tools/NutritionLabelCaptureEvaluation/uk_score.py --records <run>/e13-uk-records.jsonl \\
        --truth <private truth file> --out <result.json>
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import statistics
import sys
from decimal import Decimal
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import uk_freeze  # noqa: E402
import uk_truth  # noqa: E402

# U9, as the freeze record holds them. Changing one is a new freeze.
BARS = {
    "identity_mismatches_maximum": "0",
    "no_edit_share_minimum": "0.80",
    "silent_error_tables_maximum": "2",
    "energy_salt_sodium_silent_errors_maximum": "0",
    "median_cost_usd_maximum": "0.04",
    "p90_tap_seconds_maximum": "20",
}
PROVIDER = "google"
SENSITIVE = {"energy_kj", "energy_kcal", "salt", "sodium"}
FLAG_CODES = {"required_row_missing", "column_count_mismatch"}
SENT_LIMIT = 3  # as `E13Freeze.sentLimit`
NO_MODEL = (401, 402, 404)  # as `E13Freeze.noModel`: refused before any model
NEVER_READ = {"routeUnavailable", "keyMissing", "keyRejected", "offline", "interrupted"}
WORD = re.compile(r"\d+(?:[./]\d+)?|[^\W\d_]+")


class ScoreRefusal(RuntimeError):
    """The inputs are not one whole sealed run and its pinned truth."""


# ---------------------------------------------------------------- one table


def _match_columns(truth: list[dict[str, Any]], read: list[dict[str, Any]], agreement: Any) -> dict[str, str]:
    """Read column to truth column of the same basis: the same printed heading first, then the same
    weights, the most shared words and numbers, then the most equal values, so one missed column does not shift the others."""

    def closeness(pair: tuple[dict[str, Any], dict[str, Any]]) -> tuple[bool, int, int]:
        left, right = pair[0]["printed_text"], pair[1]["printed_text"]
        weights = uk_truth.masses(left)
        words = len(set(WORD.findall(uk_truth.squash(left))) & set(WORD.findall(uk_truth.squash(right))))
        return bool(weights) and weights == uk_truth.masses(right), words, agreement(pair[0]["header_id"], pair[1]["header_id"])

    matched: dict[str, str] = {}
    for basis in uk_truth.BASES:
        expected = [h for h in truth if h["basis"] == basis]
        found = [h for h in read if h["basis"] == basis]
        for header in list(found):
            text = uk_truth.squash(header["printed_text"])
            pair = next((t for t in expected if uk_truth.squash(t["printed_text"]) == text), None)
            if pair is not None:
                matched[header["header_id"]] = pair["header_id"]
                expected.remove(pair)
                found.remove(header)
        while expected and found:
            header, pair = max(((h, t) for h in found for t in expected), key=closeness)
            matched[header["header_id"]] = pair["header_id"]
            expected.remove(pair)
            found.remove(header)
    return matched


def _cell_outcome(expected: uk_truth.Value | None, found: dict[str, Any] | None) -> str:
    """`ok`, `wrong` (a value the person would have to notice) or `fill` (a gap they can see)."""
    kind = found["kind"] if found else None
    if expected is None:
        return {"read": "wrong", "unread": "fill"}.get(kind or "", "ok")
    if expected.kind == "illegible":
        return "ok"
    if expected.kind == "not_declared":
        return {"read": "wrong", "unread": "fill"}.get(kind or "", "ok")
    if found is None or kind == "unread":
        return "fill"
    if kind == "not_declared" or expected.kind == "text":
        return "wrong"
    equal = (found["comparator"], Decimal(found["decimal_text"]), found["unit"]) == (expected.comparator, expected.number, expected.unit)
    return "ok" if equal else "wrong"


def _occurrence(row_id: str) -> int:
    """The app names a nutrient's second row `fat_2`, its third `fat_3`; the first has no number."""
    _, _, number = row_id.rpartition("_")
    return int(number) if number.isdigit() else 1


def _weight_outcome(expected: str, weight: tuple[Decimal, str] | None) -> str:
    """A portion weight the app parsed, against the printed text. A printed weight with none parsed is
    a gap, also where the text is not exact (`approx. 30g`): the person types it."""
    if uk_truth.squash(expected) == uk_truth.UNKNOWN:
        return "ok"
    if weight is None:
        return "fill" if uk_truth.masses(expected) else "ok"
    return "ok" if weight == uk_truth.exact_mass(expected) else "wrong"


def _serving_outcome(name: str, expected: str, line: dict[str, Any] | None, portions: list[str]) -> str:
    if uk_truth.squash(expected) == uk_truth.UNKNOWN:
        return "ok"
    if name == "serving_size" and not expected.strip() and line is not None:
        # The app copied a printed portion heading into the line: the same fact, not an invented one.
        expected = next((p for p in portions if uk_truth.squash(p) == uk_truth.squash(line["printed_text"])), "")
    printed = uk_truth.numbers(expected)
    if line is None:
        return "fill" if printed else "ok"
    same = bool(expected.strip()) and uk_truth.numbers(line["printed_text"]) == printed
    if line["decimal_text"] is None:  # shown with no amount read
        return "fill" if line["unread"] or not same or (name == "serving_size" and uk_truth.masses(expected)) else "ok"
    if not same:
        return "wrong"
    if name == "serving_size":
        return _weight_outcome(expected, (Decimal(line["decimal_text"]), line["unit"]))
    return "ok" if line["decimal_text"] in printed else "wrong"


def score_table(read: dict[str, Any], flags: list[str], conversions: list[str], truth: dict[str, Any]) -> dict[str, Any]:
    """The edits one reading needs against its truth, and the rows of its silent errors. Pure."""
    expected_columns = uk_truth.sold_columns(truth["headers"])
    read_columns = uk_truth.sold_columns(read["headers"])
    expected: dict[tuple[str, str], list[uk_truth.Value]] = {}
    sold = {h["header_id"] for h in expected_columns}
    for row in truth["rows"]:
        for cell in row["values"]:
            if row["nutrient"] != "unrecognised" and cell["header_id"] in sold:
                parsed = uk_truth.value(cell["printed_text"], row["printed_label"], row["nutrient"])
                expected.setdefault((cell["header_id"], row["nutrient"]), []).append(parsed)
    raw: dict[tuple[str, str], list[dict[str, Any]]] = {}
    read_ids = {h["header_id"] for h in read_columns}
    for cell in sorted(read["cells"], key=lambda c: _occurrence(c["row_id"])):
        if cell["nutrient"] != "unrecognised" and cell["header_id"] in read_ids:
            raw.setdefault((cell["header_id"], cell["nutrient"]), []).append(cell)

    def agreement(read_id: str, truth_id: str) -> int:
        pairs = [(expected.get((truth_id, n), []), cells) for (column, n), cells in raw.items() if column == read_id]
        return sum(c["kind"] == "read" and _cell_outcome(e, c) == "ok" for left, cells in pairs for e, c in zip(left, cells, strict=False))

    matched = _match_columns(expected_columns, read_columns, agreement)
    found = {(matched.get(column) or "extra " + column, nutrient): cells for (column, nutrient), cells in raw.items()}

    flagged = {concerns.split("@")[0] for code, _, concerns in (flag.partition(" ") for flag in flags) if code in FLAG_CODES}
    counts = {"wrong": 0, "fill": 0}
    silent: set[str] = set()

    def count(outcome: str, row: str) -> None:
        if outcome == "ok":
            return
        counts[outcome] += 1
        if outcome == "wrong":
            silent.add(row)

    for key in sorted(expected.keys() | found.keys()):
        left, right = expected.get(key, []), found.get(key, [])
        for index in range(max(len(left), len(right))):
            count(_cell_outcome(left[index] if index < len(left) else None, right[index] if index < len(right) else None), key[1])
    headings = {h["header_id"]: h["printed_text"] for h in expected_columns}
    for header in read_columns:
        pair = matched.get(header["header_id"])
        if pair and header["basis"] == "per_serving":
            weight = next(iter(uk_truth.masses(header.get("weight") or "")), None)
            count(_weight_outcome(headings[pair], weight), "portion_weight")
    portions = [h["printed_text"] for h in expected_columns if h["basis"] == "per_serving"]
    for name in ("serving_size", "servings_per_pack"):
        count(_serving_outcome(name, truth[f"{name}_text"], read[name], portions), name)
    printed = {nutrient for (_, nutrient), values in expected.items() if any(v.kind != "illegible" for v in values)}
    for conversion in conversions:
        if conversion.split(" ")[0] in printed:
            count("wrong", conversion.split(" ")[0])
    amounts = {n for (_, n), values in expected.items() if any(v.kind in ("amount", "text") for v in values)}
    omitted = amounts - {nutrient for _, nutrient in found} - flagged
    return {"edits": counts["wrong"] + counts["fill"], **counts, "silent_rows": sorted(silent), "omitted_rows": sorted(omitted)}


# ---------------------------------------------------------------- the run


def may_have_been_sent(record: dict[str, Any]) -> bool:
    """As `E13Freeze.mayHaveBeenSent`: a model may have got the photo in one of the record's attempts."""
    return any(a.get("status") not in NO_MODEL and a.get("error") != "offline" for a in record.get("attempts") or [])


def never_read(record: dict[str, Any], earlier: int = 0) -> bool:
    """As `E13Freeze.isFinished`: route (HTTP 404), key, connection, credit (402) or a kill stopped the read. `earlier`
    counts the case's earlier records that may have been sent; the third one stands."""
    failure, statuses = record.get("failure"), [a.get("status") for a in record.get("attempts") or []]
    unread = failure in NEVER_READ or (failure == "failed" and statuses[-1:] in ([402], [404]))
    unread = unread or (failure == "timedOut" and not statuses)  # the catalogue check timed out: nothing was sent
    unread = unread or (failure == "providerUnavailable" and all(status is None for status in statuses))
    return unread and not (may_have_been_sent(record) and earlier + 1 >= SENT_LIMIT)


def last_records(records: list[dict[str, Any]], sealed: dict[str, str]) -> tuple[dict[str, dict[str, Any]], dict[str, Decimal]]:
    """The last record of every sealed case, and its cost over all its records."""
    last: dict[str, dict[str, Any]] = {}
    cost: dict[str, Decimal] = {}
    sent: dict[str, int] = {}
    unread: set[str] = set()
    for record in records:
        case = record.get("id")
        if record.get("format") != "uk" or case not in sealed or record.get("sourceSHA256") != sealed[case]:
            raise ScoreRefusal("a record is not of this sealed set")
        if case in last and case not in unread:
            raise ScoreRefusal(f"{case} was read twice")
        last[case] = record
        (unread.add if never_read(record, sent.get(case, 0)) else unread.discard)(case)
        sent[case] = sent.get(case, 0) + may_have_been_sent(record)
        cost[case] = cost.get(case, Decimal(0)) + Decimal(record["chargedUSD"])
    if last.keys() != sealed.keys() or unread:
        raise ScoreRefusal("the run is not complete: resume it before scoring")
    return last, cost


def identity_mismatches(records: list[dict[str, Any]], model: str) -> list[str]:
    """Cases where any reply named another model or provider than the frozen route's."""

    def differs(reply: dict[str, Any]) -> bool:
        name, provider = reply.get("model"), reply.get("provider")
        if name is None and provider is None:
            return False
        return name != model or str(provider or "").strip().lower().replace(" ", "-") != PROVIDER

    return sorted(
        {r["id"] for r in records if r.get("failure") in ("wrongModel", "wrongProvider") or any(map(differs, [r, *r.get("attempts", [])]))}
    )


def nearest_rank(values: list[float], share: float) -> float | None:
    return sorted(values)[max(0, math.ceil(share * len(values)) - 1)] if values else None


def score(
    records: list[dict[str, Any]], truths: list[dict[str, Any]], sealed: dict[str, str], model: str, bars: dict[str, str]
) -> dict[str, Any]:
    """The whole result. Pure."""
    last, cost = last_records(records, sealed)
    outcomes: dict[str, list[str]] = {"no_edit": [], "edited": [], "by_hand": [], "declined_as_required": [], "excluded": []}
    silent: dict[str, list[str]] = {}
    omissions: dict[str, list[str]] = {}
    edits: dict[str, int] = {}
    for truth in truths:
        case, record = truth["id"], last[truth["id"]]
        summary = record.get("uk") or {}
        usable = record.get("outcome") == "answered" and summary.get("reading") == "usable"
        if truth["status"] == "excluded":
            outcomes["excluded"].append(case)
            continue
        if not usable:
            outcomes["declined_as_required" if truth["status"] == "required_decline" else "by_hand"].append(case)
            continue
        table = score_table(summary["read"], summary["gateFlags"], summary["conversions"], truth)
        if truth["status"] == "required_decline":
            silent[case] = sorted({*table["silent_rows"], "read_but_must_decline"})
            continue
        outcomes["edited" if table["edits"] else "no_edit"].append(case)
        edits[case] = table["edits"]
        if table["silent_rows"]:
            silent[case] = table["silent_rows"]
        if table["omitted_rows"]:
            omissions[case] = table["omitted_rows"]
    usable_tables = sum(t["status"] == "usable" for t in truths)
    # A photo that failed before anything was sent has no cost or tap; it stays in the counts above.
    sent = [r for r in last.values() if r.get("attempts")]
    median = statistics.median(cost[r["id"]] for r in sent) if sent else None
    p90 = nearest_rank(
        [float(r["tapSeconds"]) for r in sent if r.get("failure") != "interrupted"],  # a killed read has no time
        0.9,
    )
    mismatches = identity_mismatches(records, model)
    sensitive = sorted(case for case, rows in silent.items() if SENSITIVE & set(rows))
    share = Decimal(len(outcomes["no_edit"])) / usable_tables if usable_tables else Decimal(0)
    held = {
        "identity": len(mismatches) <= int(bars["identity_mismatches_maximum"]),
        "no_edit_share": usable_tables > 0 and share >= Decimal(bars["no_edit_share_minimum"]),
        "silent_error_tables": len(silent) <= int(bars["silent_error_tables_maximum"]),
        "energy_salt_sodium": len(sensitive) <= int(bars["energy_salt_sodium_silent_errors_maximum"]),
        "median_cost": median is not None and median <= Decimal(bars["median_cost_usd_maximum"]),
        "p90_tap": p90 is not None and p90 <= float(bars["p90_tap_seconds_maximum"]),
    }
    adequacy = uk_truth.adequacy([{"status": t["status"], "tags": uk_truth.tags(t)} for t in truths])
    return {
        "verdict": "diagnostic" if adequacy["short"] else "pass" if all(held.values()) else "miss",
        "bars": held,
        "adequacy": adequacy,
        "usable_tables": usable_tables,
        "no_edit_share": str(round(share, 4)),
        "outcomes": {name: sorted(cases) for name, cases in outcomes.items()},
        "edits": dict(sorted(edits.items())),
        "silent_errors": dict(sorted(silent.items())),
        "energy_salt_sodium_silent_errors": sensitive,
        "silent_omissions": dict(sorted(omissions.items())),
        "identity_mismatches": mismatches,
        "median_cost_usd": None if median is None else str(median),
        "total_cost_usd": str(sum(cost.values(), Decimal(0))),
        "p90_tap_seconds": p90,
    }


def load_truth(path: Path, index: dict[str, Any]) -> list[dict[str, Any]]:
    """The private truth the pinned fixture names, or a refusal."""
    data = path.expanduser().read_bytes()
    if hashlib.sha256(data).hexdigest() != index["truth_sha256"]:
        raise ScoreRefusal("the truth file is not the one the pinned fixture names")
    cases = json.loads(data)["cases"]
    summary = [{"id": c["id"], "image_sha256": c["image_sha256"], "status": c["status"], "tags": uk_truth.tags(c)} for c in cases]
    if any(uk_truth.problems(c) for c in cases) or summary != index["cases"]:
        raise ScoreRefusal("the truth file does not match its fixture")
    return cases


def main(argv: list[str] | None = None, repository: Path = uk_freeze.REPOSITORY) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--records", type=Path, required=True)
    parser.add_argument("--truth", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True, help="counts, case ids and bar results only")
    args = parser.parse_args(argv)
    try:
        record = uk_freeze.verify(repository)
        if (repository / record["scorer"]["path"]).resolve() != Path(__file__).resolve() or record["bars"] != BARS:
            raise ScoreRefusal("this is not the frozen scorer with the frozen bars")
        index = uk_freeze.truth_index(repository)
        truths = load_truth(args.truth, index)
        lines = args.records.expanduser().read_text(encoding="utf-8").split("\n")  # a value may hold U+2028
        records = [json.loads(line) for line in lines if line.strip()]
        result = score(records, truths, uk_freeze.sealed_cases(repository), record["route"]["model"], record["bars"])
    except (uk_freeze.FreezeRefusal, ScoreRefusal) as refusal:
        print(refusal, file=sys.stderr)
        return 1
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"not scored ({type(error).__name__})", file=sys.stderr)
        return 1
    args.out.write_text(json.dumps(result, indent=1) + "\n", encoding="utf-8")
    print(result["verdict"], json.dumps(result["bars"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())

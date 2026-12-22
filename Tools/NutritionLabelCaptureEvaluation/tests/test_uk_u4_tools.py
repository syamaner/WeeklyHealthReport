"""The UK sealed truth, freeze, refill, drafting, review and scoring tools (#632, docs/label-photo-ai-uk-v1.md
12.6): synthetic photos, texts and replies only, offline. No real photo or private folder is touched."""

from __future__ import annotations

import contextlib
import copy
import hashlib
import io
import json
import re
import shutil
import subprocess
import tempfile
import unittest
import urllib.error
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from email.message import Message
from pathlib import Path
from typing import Any

from helpers import HERE  # puts the harness folder on sys.path

import openrouter_client
import uk_draft_truth
import uk_freeze
import uk_freeze_record
import uk_refills
import uk_review
import uk_score
import uk_set
import uk_truth

ROUTE = {"model": "google/gemini-4-argon", "endpoint": "e", "max_tokens": 2400, "reasoning_limit": 500}


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def header(ident: str, text: str, basis: str = "per_100g", state: str = "unstated") -> dict[str, str]:
    return {"header_id": ident, "printed_text": text, "basis": basis, "state": state}


def row(label: str, nutrient: str, **values: str) -> dict[str, Any]:
    return {"printed_label": label, "nutrient": nutrient, "values": [{"header_id": h, "printed_text": t} for h, t in values.items()]}


def truth_case(case: str = "uk-021", image: str = "0" * 64, **changes: Any) -> dict[str, Any]:
    return {
        "id": case,
        "image_sha256": image,
        "status": "usable",
        "reason": "",
        "serving_size_text": "Serving size 30g",
        "servings_per_pack_text": "4 servings",
        "headers": [
            header("a", "Per 100g"),
            header("b", "Per 30g serving", "per_serving"),
            header("c", "%RI*", "reference_intake"),
            header("d", "Per 100g as prepared", state="as_prepared"),
        ],
        "rows": [
            row("Energy", "energy_kj", a="1046kJ", b="314 kJ", d="90kJ"),
            row("Energy", "energy_kcal", a="250kcal", b="75kcal", c="4%"),
            row("Fat (g)", "fat", a="2.5", b="0.8"),
            row("of which mono-unsaturates", "unrecognised", a="1g"),
            row("Fibre", "fibre", a="<0.5g", b="Trace"),
            row("Salt", "salt", a="0.50g", b="0.15g"),
        ],
    } | changes


def weight(head: dict[str, str]) -> str | None:
    mass = uk_truth.exact_mass(head["printed_text"]) if head["basis"] == "per_serving" else None
    return f"{mass[0]}{mass[1]}" if mass else None


def reading(case: dict[str, Any]) -> dict[str, Any]:
    """What the runner records for an app that read this table perfectly."""
    cells, seen = [], {}
    for r in case["rows"]:
        seen[r["nutrient"]] = seen.get(r["nutrient"], 0) + 1
        ident = r["nutrient"] + (f"_{seen[r['nutrient']]}" if seen[r["nutrient"]] > 1 else "")
        for v in r["values"]:
            got = uk_truth.value(v["printed_text"], r["printed_label"], r["nutrient"])
            cell: dict[str, Any] = {"row_id": ident, "header_id": v["header_id"], "nutrient": r["nutrient"], "kind": "not_declared"}
            if got.kind == "amount":
                cell |= {"kind": "read", "comparator": got.comparator, "decimal_text": str(got.number), "unit": got.unit}
            elif got.kind == "text":
                cell["kind"] = "unread"
            cells.append(cell)
    line = {"printed_text": case["serving_size_text"], "decimal_text": "30", "unit": "g", "unread": False}
    pack = {"printed_text": case["servings_per_pack_text"], "decimal_text": "4", "unit": None, "unread": False}
    return {
        "headers": [h | {"weight": weight(h)} for h in case["headers"]],
        "cells": cells,
        "serving_size": line,
        "servings_per_pack": pack,
    }


def record(case: dict[str, Any], **changes: Any) -> dict[str, Any]:
    reply = {"model": ROUTE["model"], "provider": "Google"}
    uk = {"reading": "usable", "gateFlags": [], "conversions": [], "read": reading(case) if case["status"] == "usable" else None}
    base = {"id": case["id"], "format": "uk", "sourceSHA256": case["image_sha256"], "outcome": "answered", "uk": uk}
    return base | reply | {"attempts": [reply], "chargedUSD": "0.03", "tapSeconds": 15.0} | changes


class TruthTests(unittest.TestCase):
    def test_values_follow_the_uk_whitelist(self) -> None:
        amount = uk_truth.Value
        for printed, label, nutrient, expected in [
            ("2.5 g", "Fat", "fat", amount("amount", "=", Decimal("2.5"), "g")),
            ("less than 0.1g", "Salt", "salt", amount("amount", "<", Decimal("0.1"), "g")),
            ("≤0.5g", "Fat", "fat", amount("amount", "<=", Decimal("0.5"), "g")),
            ("5\u00b5g", "x", "unrecognised", amount("amount", "=", Decimal(5), "µg")),
            ("10", "Fat (g)", "fat", amount("amount", "=", Decimal(10), "g")),
            ("250", "Energy kcal", "energy_kcal", amount("amount", "=", Decimal(250), "kcal")),
            ("10", "Fat", "fat", amount("text")),
            ("0,5g", "Fat", "fat", amount("text")),
            ("1-2g", "Fat", "fat", amount("text")),
            ("approx 5g", "Fat", "fat", amount("text")),
            ("٣g", "Fat", "fat", amount("text")),
            ("1,046kJ", "Energy", "energy_kj", amount("amount", "=", Decimal(1046), "kJ")),
            ("1,046g", "Fat", "fat", amount("text")),
            ("1046", "Energy (kJ/kcal)", "energy_kj", amount("amount", "=", Decimal(1046), "kJ")),
            ("250", "Energy (kJ/kcal)", "energy_kcal", amount("amount", "=", Decimal(250), "kcal")),
            ("250", "Energy (kcal)", "energy_kj", amount("text")),
            ("Negligible amounts", "Salt", "salt", amount("not_declared")),
            ("Trace", "Fat", "fat", amount("not_declared")),
            ("–", "Fat", "fat", amount("not_declared")),
            ("Unknown", "Fat", "fat", amount("illegible")),
        ]:
            with self.subTest(printed=printed):
                self.assertEqual(uk_truth.value(printed, label, nutrient), expected)

    def test_a_malformed_case_is_named_without_its_values(self) -> None:
        self.assertEqual(uk_truth.problems(truth_case()), [])
        empty: dict[str, Any] = {"serving_size_text": "", "servings_per_pack_text": "", "headers": [], "rows": []}
        self.assertEqual(uk_truth.problems(truth_case(status="excluded", reason="unreadable", **empty)), [])
        only_prepared = [header("a", "Per 100g made up", state="as_prepared")]
        bad: list[dict[str, Any]] = [
            {"status": "excluded", "reason": "unreadable"},
            {"status": "excluded", "reason": "too hard", **empty},
            {"status": "required_decline", "reason": "", **empty},
            {"reason": "unreadable"},
            {"id": "5000000000000"},
            {"headers": [header("a", "x"), header("a", "y")]},
            {"rows": [row("Fat", "fat", z="SECRET")]},
            {"rows": [row("Fat", "fat", a=" ")]},
            {"rows": [row("", "fat", a="1g")]},
            {"headers": only_prepared, "rows": [row("Fat", "fat", a="1g")]},
            {"rows": 3},
        ]
        for changes in bad:
            with self.subTest(changes=changes):
                found = uk_truth.problems(truth_case(**changes))
                self.assertTrue(found)
                self.assertNotIn("SECRET", " ".join(found))

    def test_adequacy_counts_usable_tables_only(self) -> None:
        self.assertEqual(uk_truth.tags(truth_case()), ["per_portion", "reference_intake", "zero_bound_or_trace"])
        plain = truth_case(headers=[header("a", "Per 100g")], rows=[row("Fat", "fat", a="1g")])
        self.assertEqual(uk_truth.tags(plain), [])
        cases = [{"status": "usable", "tags": ["per_portion", "reference_intake"]}] * 30 + [{"status": "excluded", "tags": []}]
        self.assertEqual(uk_truth.adequacy(cases)["short"], ["zero_bound_or_trace"])
        self.assertEqual(uk_truth.adequacy(cases)["counts"]["excluded"], 1)


class ScoreTests(unittest.TestCase):
    def table(
        self, change: Any = None, flags: list[str] | None = None, conversions: list[str] | None = None, **truth: Any
    ) -> dict[str, Any]:
        case = truth_case(**truth)
        read = reading(case)
        if change:
            change(read)
        return uk_score.score_table(read, flags or [], conversions or [], case)

    def cell(self, read: dict[str, Any], nutrient: str, column: str = "a") -> dict[str, Any]:
        return next(c for c in read["cells"] if c["nutrient"] == nutrient and c["header_id"] == column)

    def test_a_perfect_reading_needs_no_edit(self) -> None:
        self.assertEqual(self.table(), {"edits": 0, "wrong": 0, "fill": 0, "silent_rows": [], "omitted_rows": []})

        def renamed(read: dict[str, Any]) -> None:  # other column names, and 0.5 for a printed 0.50
            for item in [*read["headers"], *read["cells"]]:
                item["header_id"] = "x" + item["header_id"]
            self.cell(read, "salt", "xa")["decimal_text"] = "0.5"

        self.assertEqual(self.table(renamed)["edits"], 0)

    def test_a_wrong_value_is_a_silent_error_whatever_flag_its_row_has(self) -> None:
        for key, wrong in [("decimal_text", "25"), ("comparator", "<"), ("unit", "mg")]:
            with self.subTest(key=key):
                found = self.table(lambda read, key=key, wrong=wrong: self.cell(read, "fat").update({key: wrong}))
                self.assertEqual((found["edits"], found["silent_rows"]), (1, ["fat"]))
        flagged = self.table(lambda read: self.cell(read, "fat").update(decimal_text="25"), flags=["column_count_mismatch fat@b"])
        self.assertEqual((flagged["edits"], flagged["silent_rows"]), (1, ["fat"]))

    def test_trace_read_as_zero_and_a_value_shown_as_not_declared_are_silent(self) -> None:
        zero = {"kind": "read", "comparator": "=", "decimal_text": "0", "unit": "g"}
        self.assertEqual(self.table(lambda read: self.cell(read, "fibre", "b").update(zero))["silent_rows"], ["fibre"])
        self.assertEqual(self.table(lambda read: self.cell(read, "salt").update(kind="not_declared"))["silent_rows"], ["salt"])

    def test_an_unread_value_is_an_edit_but_not_silent(self) -> None:
        found = self.table(lambda read: self.cell(read, "salt").update(kind="unread"))
        self.assertEqual((found["fill"], found["silent_rows"], found["omitted_rows"]), (1, [], []))

    def test_a_row_left_out_is_a_silent_omission(self) -> None:
        def drop(read: dict[str, Any]) -> None:
            read["cells"] = [c for c in read["cells"] if c["nutrient"] != "fibre"]

        found = self.table(drop)
        self.assertEqual((found["fill"], found["silent_rows"], found["omitted_rows"]), (1, [], ["fibre"]))
        self.assertEqual(self.table(drop, flags=["required_row_missing fibre"])["omitted_rows"], [])

    def test_a_prepared_column_offered_as_sold_and_a_wrong_basis_are_silent(self) -> None:
        self.assertEqual(self.table(lambda read: read["headers"][3].update(state="unstated"))["silent_rows"], ["energy_kj"])
        found = self.table(lambda read: read["headers"][0].update(basis="per_100ml"))
        self.assertIn("salt", found["silent_rows"])

    def test_a_portion_weight_and_the_serving_lines_are_scored(self) -> None:
        self.assertEqual(self.table(lambda read: read["headers"][1].update(weight="40g"))["silent_rows"], ["portion_weight"])
        self.assertEqual(
            self.table(lambda read: read["serving_size"].update(printed_text="Serving size 80g"))["silent_rows"], ["serving_size"]
        )
        self.assertEqual(self.table(lambda read: read["serving_size"].update(decimal_text="3"))["silent_rows"], ["serving_size"])
        self.assertEqual(self.table(lambda read: read.update(servings_per_pack=None))["fill"], 1)
        self.assertEqual(self.table(serving_size_text="")["silent_rows"], ["serving_size"])
        copied = self.table(lambda read: read["serving_size"].update(printed_text="Per 30g serving"), serving_size_text="")
        self.assertEqual(copied["edits"], 0, "a copied portion heading is printed on the pack")
        self.assertEqual(self.table(lambda read: read["serving_size"].update(unit="ml"))["silent_rows"], ["serving_size"])
        self.assertEqual(self.table(serving_size_text="unknown")["edits"], 0)

    def test_a_portion_weight_the_app_did_not_parse_is_a_gap(self) -> None:
        for text in ("Per serving (approx. 30g)", "Per 2 x 30g serving", "Per 30g serving (1/10 of a 300g pack)", "Per 25-30g"):
            headers = truth_case()["headers"]
            headers[1]["printed_text"] = text
            found = self.table(headers=headers)
            self.assertEqual((found["fill"], found["silent_rows"]), (1, []), text)
        self.assertEqual(self.table(lambda read: read["headers"][1].update(weight=None))["fill"], 1)

    def test_equal_serving_lines_in_other_glyphs_are_equal(self) -> None:
        for truth, app in [("\u00bd pack (30g)", "1/2 pack (30g)"), ("1\u00bd biscuits (30g)", "1 1/2 biscuits (30g)")]:
            found = self.table(lambda read, app=app: read["serving_size"].update(printed_text=app), serving_size_text=truth)
            self.assertEqual(found["edits"], 0, truth)

        def unread(read: dict[str, Any]) -> None:
            read["servings_per_pack"] = {"printed_text": "Makes 2-4 servings", "decimal_text": None, "unit": None, "unread": True}

        self.assertEqual(self.table(unread, servings_per_pack_text="Makes 2-3 servings")["silent_rows"], [])

    def test_one_missed_column_does_not_shift_the_others(self) -> None:
        headers = [header("a", "Per biscuit (12.5g)", "per_serving"), header("b", "Per 2 biscuits (25g)", "per_serving")]
        rows = [row("Fat", "fat", a="1g", b="2g"), row("Salt", "salt", a="0.1g", b="0.2g")]
        for heading in ("2 biscuits (25g)", "Per pair"):

            def one(read: dict[str, Any], heading: str = heading) -> None:
                read["headers"] = [read["headers"][1] | {"printed_text": heading}]
                read["cells"] = [c for c in read["cells"] if c["header_id"] == "b"]

            found = self.table(one, headers=headers, rows=rows)
            self.assertEqual((found["fill"], found["silent_rows"]), (2, []), heading)

    def test_two_columns_of_one_weight_pair_by_their_values(self) -> None:
        headers = [header("a", "Per 100g plain"), header("b", "Per 100g salted")]
        rows = [row("Fat", "fat", a="1g", b="2g"), row("Salt", "salt", a="0.1g", b="0.2g")]

        def one(read: dict[str, Any]) -> None:
            read["headers"] = [read["headers"][1] | {"printed_text": "Salted per 100g"}]
            read["cells"] = [c for c in read["cells"] if c["header_id"] == "b"]

        found = self.table(one, headers=headers, rows=rows)
        self.assertEqual((found["fill"], found["silent_rows"]), (2, []))

    def test_swapped_columns_under_reworded_headings_are_silent_errors(self) -> None:
        headers = [header("a", "Per 100g plain"), header("b", "Per 100g salted")]
        rows = [row("Fat", "fat", a="1g", b="2g"), row("Salt", "salt", a="0.1g", b="0.2g")]

        def swap(read: dict[str, Any]) -> None:
            read["headers"][0]["printed_text"], read["headers"][1]["printed_text"] = "Salted, per 100g", "Plain, per 100g"

        self.assertEqual(self.table(swap, headers=headers, rows=rows)["silent_rows"], ["fat", "salt"])

    def test_columns_that_differ_only_in_a_number_pair_by_it(self) -> None:
        rows = [row("Fat", "fat", a="1g", b="2g"), row("Salt", "salt", a="0.1g", b="0.2g")]

        def second_only(read: dict[str, Any]) -> None:
            read["headers"] = [read["headers"][1] | {"printed_text": "Per 2 biscuit"}]
            read["cells"] = [c for c in read["cells"] if c["header_id"] == "b"]

        def swap(read: dict[str, Any]) -> None:
            read["headers"][0]["printed_text"], read["headers"][1]["printed_text"] = "1/2 pizza", "1/4 pizza"

        biscuits = [header("a", "Per biscuit", "per_serving"), header("b", "Per 2 biscuits", "per_serving")]
        missed = self.table(second_only, headers=biscuits, rows=rows)
        self.assertEqual((missed["fill"], missed["wrong"], missed["silent_rows"]), (2, 0, []))
        pizza = [header("a", "Per ¼ pizza", "per_serving"), header("b", "Per ½ pizza", "per_serving")]
        self.assertEqual(self.table(swap, headers=pizza, rows=rows)["silent_rows"], ["fat", "salt"])

    def test_an_illegible_portion_heading_is_not_scored(self) -> None:
        headers = truth_case()["headers"]
        headers[1]["printed_text"] = "unknown"

        def read_it(read: dict[str, Any]) -> None:
            read["headers"][1].update(printed_text="Per 30g serving", weight="30g")

        self.assertEqual(self.table(read_it, headers=headers)["edits"], 0)

    def test_an_illegible_energy_row_does_not_condemn_its_conversion(self) -> None:
        rows = [row("Energy", "energy_kj", a="1046kJ"), row("Energy", "energy_kcal", a="unknown"), row("Fat", "fat", a="1g")]
        self.assertEqual(self.table(conversions=["energy_kcal <- kj_to_kcal: 250"], rows=rows)["edits"], 0)

    def test_a_conversion_beside_its_printed_row_is_silent(self) -> None:
        rows = [*truth_case()["rows"], row("Sodium", "sodium", a="0.2g")]

        def drop(read: dict[str, Any]) -> None:
            read["cells"] = [c for c in read["cells"] if c["nutrient"] != "sodium"]

        found = self.table(drop, conversions=["sodium <- salt_to_sodium_v1: 0.2"], rows=rows)
        self.assertEqual(found["silent_rows"], ["sodium"])
        self.assertEqual(self.table(conversions=["sodium <- salt_to_sodium_v1: 0.2"])["edits"], 0)

    def test_repeated_rows_keep_their_order_and_an_illegible_cell_is_not_scored(self) -> None:
        rows = [row("Fat", "fat", a="1g"), row("Fat", "fat", a="unknown"), row("Fat", "fat", a="3g")]

        def unread_first(read: dict[str, Any]) -> None:
            read["cells"] = [c | ({"kind": "unread"} if c["row_id"] == "fat" else {}) for c in reversed(read["cells"])]

        self.assertEqual(self.table(rows=rows)["edits"], 0)
        self.assertEqual(self.table(unread_first, rows=rows), {"edits": 1, "wrong": 0, "fill": 1, "silent_rows": [], "omitted_rows": []})

    def run_of(self, count: int = 40) -> tuple[list[dict[str, Any]], list[dict[str, Any]], dict[str, str]]:
        truths = [truth_case(f"uk-{n:03d}", sha(str(n).encode())) for n in range(21, 21 + count)]
        return [record(t) for t in truths], truths, {t["id"]: t["image_sha256"] for t in truths}

    def score(self, records: list[dict[str, Any]], truths: list[dict[str, Any]], sealed: dict[str, str]) -> dict[str, Any]:
        return uk_score.score(records, truths, sealed, str(ROUTE["model"]), uk_score.BARS)

    def test_each_bar_can_miss_and_a_short_truth_is_only_a_diagnostic(self) -> None:
        records, truths, sealed = self.run_of()
        self.assertEqual(self.score(records, truths, sealed)["verdict"], "pass")

        def wrong(nutrient: str, cases: int) -> list[dict[str, Any]]:
            out = copy.deepcopy(records)
            for r in out[:cases]:
                self.cell(r["uk"]["read"], nutrient)["decimal_text"] = "99"
            return out

        self.assertEqual(self.score(wrong("fat", 2), truths, sealed)["verdict"], "pass")
        failing = {
            "silent_error_tables": wrong("fat", 3),
            "energy_salt_sodium": wrong("salt", 1),
            "no_edit_share": [
                r | ({"outcome": "failed", "failure": "truncated", "uk": None} if i < 9 else {}) for i, r in enumerate(records)
            ],
            "identity": [records[0] | {"provider": "Google AI Studio"}, *records[1:]],
            "median_cost": [r | {"chargedUSD": "0.05"} for r in records],
            "p90_tap": [r | ({"tapSeconds": 21.0} if i < 5 else {}) for i, r in enumerate(records)],
        }
        for bar, changed in failing.items():
            with self.subTest(bar=bar):
                result = self.score(changed, truths, sealed)
                self.assertEqual(result["verdict"], "miss")
                self.assertEqual([name for name, held in result["bars"].items() if not held], [bar])
        short = self.run_of(29)
        self.assertEqual(self.score(*short)["verdict"], "diagnostic")

    def test_a_table_read_where_a_decline_is_required_is_a_silent_error_table(self) -> None:
        records, truths, sealed = self.run_of()
        empty: dict[str, Any] = {"serving_size_text": "", "servings_per_pack_text": "", "headers": [], "rows": []}
        truths[0] |= {"status": "required_decline", "reason": "no_nutrition_table", **empty}
        result = self.score(records, truths, sealed)
        self.assertIn("read_but_must_decline", result["silent_errors"]["uk-021"])
        self.assertEqual(result["energy_salt_sodium_silent_errors"], ["uk-021"])
        records[0]["uk"] = {"reading": "declined"}
        self.assertEqual(self.score(records, truths, sealed)["outcomes"]["declined_as_required"], ["uk-021"])
        truths[0] |= {"status": "excluded", "reason": "unreadable"}
        self.assertEqual(self.score(records, truths, sealed)["usable_tables"], 39)

    def test_the_run_must_be_whole_and_the_last_record_counts(self) -> None:
        records, truths, sealed = self.run_of()
        unread = records[0] | {"outcome": "failed", "failure": "routeUnavailable", "uk": None, "attempts": [], "chargedUSD": "0"}
        self.assertEqual(self.score([unread, *records], truths, sealed)["verdict"], "pass")
        offline = [records[0] | {"outcome": "failed", "failure": "offline", "uk": None}, *records]
        broke = [records[0] | {"outcome": "failed", "failure": "failed", "uk": None, "attempts": [{"status": 402}]}, *records]
        dropped = [records[0] | {"outcome": "failed", "failure": "providerUnavailable", "uk": None, "attempts": [{}, {}]}, *records]
        for stopped in (offline, broke, dropped):
            self.assertEqual(self.score(stopped, truths, sealed)["verdict"], "pass")
        self.assertEqual(self.score([*[dropped[0]] * 3, *records[1:]], truths, sealed)["outcomes"]["by_hand"], ["uk-021"])
        killed = records[0] | {"outcome": "failed", "failure": "interrupted", "uk": None, "attempts": [{"error": "interrupted"}]}
        killed.pop("tapSeconds", None)
        self.assertEqual(self.score([killed, killed, *records], truths, sealed)["verdict"], "pass")
        self.assertEqual(self.score([*[killed] * 3, *records[1:]], truths, sealed)["outcomes"]["by_hand"], ["uk-021"])
        no_route = [r | {"outcome": "failed", "failure": "failed", "uk": None, "attempts": [{"status": 404}]} for r in records]
        checked = records[0] | {"outcome": "failed", "failure": "timedOut", "uk": None, "attempts": []}
        for unread_run in (no_route, [checked, *records[1:]]):
            with self.assertRaises(uk_score.ScoreRefusal):
                self.score(unread_run, truths, sealed)
        nothing_sent = [*[offline[0] | {"attempts": [{"error": "offline"}]}] * 4, *records]
        self.assertEqual(self.score(nothing_sent, truths, sealed)["verdict"], "pass")
        for changed in (
            [offline[0], *records[1:]],
            [broke[0], *records[1:]],
            [dropped[0] | {"attempts": [{"status": 503}, {}]}, *records],
            [dropped[0], dropped[0], *records[1:]],
            [*[dropped[0] | {"attempts": []}] * 3, *records[1:]],
            [*[offline[0] | {"attempts": [{"error": "offline"}]}] * 3, *records[1:]],
            [*[dropped[0] | {"failure": "failed", "attempts": [{}, {"status": 402}]}] * 3, *records],
            [*[dropped[0]] * 3, *records],
            records[1:],
            [unread, *records[1:]],
            [*records, records[0]],
            [records[0] | {"sourceSHA256": "f" * 64}, *records[1:]],
            [records[0] | {"format": "japan"}, *records[1:]],
        ):
            with self.assertRaises(uk_score.ScoreRefusal):
                self.score(changed, truths, sealed)


class PrivateSet:
    """A synthetic repository and `off-uk-v1` folder, outside any checkout."""

    def __init__(self, folder: Path) -> None:
        self.repository, self.set, self.log = folder / "repository", folder / "off-uk-v1", folder / "log.jsonl"
        for path in (*uk_freeze.REQUIRED_FILES, uk_freeze_record.SCORER):
            self.write(path, (HERE / "uk_score.py").read_text(encoding="utf-8") if path == uk_freeze_record.SCORER else path)
        for path in (uk_freeze_record.ROUTE_SOURCE, uk_freeze_record.SPEND_SOURCE):
            self.write(path, (uk_freeze.REPOSITORY / path).read_text(encoding="utf-8"))
        self.pins = {uk_freeze.PIN_PREFIX: "", uk_freeze.REFILL_PIN_PREFIX: "", uk_freeze.TRUTH_PIN_PREFIX: ""}
        self.contract()
        (self.repository / uk_freeze.TRUTH_PATH).parent.mkdir(parents=True)
        (self.set / "sealed").mkdir(parents=True)
        self.photos = {n: b"\xff\xd8\xff" + str(n).encode() for n in range(21, 101)}
        seals = []
        for n in uk_set.SEALED_ORDERS:
            name = f"{n}-{n:013d}-nutrition_en.7.jpg"
            (self.set / "sealed" / name).write_bytes(self.photos[n])
            seals.append(f"{sha(self.photos[n])}  sealed/{name}")
        (self.set / "seals.txt").write_text("\n".join(seals) + "\n", encoding="utf-8")
        pool = [{"order": n, "barcode": str(n), "revision": 7, "url": f"https://{uk_set.IMAGE_HOST}/{n}.jpg"} for n in range(61, 101)]
        self.manifest = json.dumps({"photos": [], "refill_pool": pool}).encode()
        (self.set / "manifest-v1.json").write_bytes(self.manifest)
        subprocess.run(["git", "init", "-q", str(self.repository)], check=True)
        subprocess.run(["git", "-C", str(self.repository), "add", "."], check=True)
        identity = ["-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false"]
        subprocess.run(["git", "-C", str(self.repository), *identity, "commit", "-qm", "x"], check=True)

    def write(self, path: str, text: str) -> None:
        file = self.repository / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf-8")

    def contract(self) -> None:
        lines = [f"{prefix} {f'`{pin}`' if pin else 'not recorded'}" for prefix, pin in self.pins.items()]
        self.write(uk_freeze.CONTRACT_PATH, "\n\n".join(["# Contract", *lines, ""]))

    def pin(self, prefix: str, path: str) -> None:
        """What the owner does by hand."""
        self.pins[prefix] = sha((self.repository / path).read_bytes())
        self.contract()


class SequenceTests(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name).resolve()
        self.private = PrivateSet(self.folder)
        original = uk_set.MANIFEST_SHA256_PREFIX
        uk_set.MANIFEST_SHA256_PREFIX = sha(self.private.manifest)[:8]
        self.addCleanup(setattr, uk_set, "MANIFEST_SHA256_PREFIX", original)
        self.common = ["--set", str(self.private.set), "--log", str(self.private.log), "--by", "test"]

    def call(self, main: Any, *args: Any, code: int = 0, **options: Any) -> str:
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            found = main([str(a) for a in args], repository=self.private.repository, **options)
        self.assertEqual(found, code, out.getvalue())
        self.assertIsNone(
            re.search(r"(?<![0-9a-f])\d{13}(?![0-9a-f])|nutrition_en|Per 100g", out.getvalue()), "output names a photo or a value"
        )
        return out.getvalue()

    def freeze(self) -> None:
        self.call(uk_freeze_record.main, *self.common)
        self.private.pin(uk_freeze.PIN_PREFIX, uk_freeze.RECORD_PATH)

    def answers(self, excluded: tuple[str, ...] = (), **changes: Any) -> Path:
        cases = {}
        for case, image in uk_freeze.sealed_cases(self.private.repository).items():
            truth = truth_case(case, image) | ({"status": "excluded", "reason": "unreadable"} if case in excluded else {})
            cases[case] = {
                "case": truth,
                "ticks": uk_review.places(truth),
                "edited_at": "",
                "checked_at": "2026-01-02T00:00:00.000Z",
            } | changes
        document = {"schema_version": uk_review.ANSWERS_SCHEMA, "freeze_sha256": self.private.pins[uk_freeze.PIN_PREFIX], "cases": cases}
        file = self.folder / "answers.json"
        file.write_text(json.dumps(document), encoding="utf-8")
        return file

    def truth(self, answers: Path, code: int = 0) -> str:
        return self.call(
            uk_review.main,
            "truth",
            "--answers",
            answers,
            "--out",
            self.folder / "truth.json",
            "--log",
            self.private.log,
            "--by",
            "test",
            code=code,
        )

    def test_the_whole_sequence(self) -> None:
        private = self.private
        self.assertIn("40 sealed photos with seals, 40 refill entries", self.call(uk_set.main, "--set", private.set))
        refill = [*self.common, "--truth", self.folder / "truth.json"]
        self.assertIn("no freeze SHA-256", self.call(uk_refills.main, *refill, code=1))
        self.freeze()
        self.assertIn("a freeze record exists", self.call(uk_freeze_record.main, *self.common, code=1))

        # The owner excludes two; the first refill is gone from the server, so the next in order is used.
        self.assertIn("2 exclusion(s) need a refill", self.truth(self.answers(excluded=("uk-030", "uk-045"))))
        self.assertFalse((private.repository / uk_freeze.TRUTH_PATH).exists())

        def fetch(url: str, limit: int, count: Any) -> bytes:
            order = int(url.rsplit("/", 1)[1].removesuffix(".jpg"))
            if order == 61:
                raise uk_refills.Unavailable
            count(len(private.photos[order]))
            return private.photos[order]

        self.assertIn("2 refills downloaded, 1 unavailable or repeated", self.call(uk_refills.main, *refill, fetch=fetch, pause=0))
        with self.assertRaisesRegex(uk_freeze.FreezeRefusal, "records no refill SHA-256"):
            uk_freeze.sealed_cases(private.repository)
        private.pin(uk_freeze.REFILL_PIN_PREFIX, uk_freeze.REFILL_PATH)
        photo = uk_set.photos(private.set)["uk-062"]
        self.assertEqual(photo.stat().st_mode & 0o777, 0o444)
        self.assertEqual(uk_freeze.read_sealed("uk-062", photo, private.repository), private.photos[62])

        self.assertIn("record this in section 11.3", self.truth(self.answers(excluded=("uk-030", "uk-045"))))
        fixture = (private.repository / uk_freeze.TRUTH_PATH).read_text(encoding="utf-8")
        self.assertNotIn("kJ", fixture)
        cases = self.folder / "cases.json"
        self.assertIn("no truth fixture SHA-256", self.call(uk_set.main, "--set", private.set, "--write-cases", cases, code=1))
        private.pin(uk_freeze.TRUTH_PIN_PREFIX, uk_freeze.TRUTH_PATH)
        self.assertIn("42 cases written", self.call(uk_set.main, "--set", private.set, "--write-cases", cases))
        for item in json.loads(cases.read_text(encoding="utf-8")):
            self.assertEqual(sha(Path(item["path"]).read_bytes()), item["sha256"])

        truths = json.loads((self.folder / "truth.json").read_text(encoding="utf-8"))["cases"]
        usable = [record(t) if t["status"] == "usable" else record(truth_case(t["id"], t["image_sha256"])) for t in truths]
        records, result = self.folder / "records.jsonl", self.folder / "result.json"
        records.write_text("\n".join(map(json.dumps, usable)), encoding="utf-8")
        score = ["--records", records, "--truth", self.folder / "truth.json", "--out", result]
        # Only the frozen scorer file itself may score.
        self.assertIn("not the frozen scorer", self.call(uk_score.main, *score, code=1))
        own = uk_score.__file__
        self.addCleanup(setattr, uk_score, "__file__", own)
        uk_score.__file__ = str(private.repository / uk_freeze_record.SCORER)
        self.assertIn("pass", self.call(uk_score.main, *score))
        self.assertEqual(json.loads(result.read_text(encoding="utf-8"))["usable_tables"], 40)
        self.assertNotIn("1046", result.read_text(encoding="utf-8"))
        text = (self.folder / "truth.json").read_text(encoding="utf-8")
        (self.folder / "truth.json").write_text(text.replace("250kcal", "251kcal", 1), encoding="utf-8")
        self.assertIn("not the one the pinned fixture names", self.call(uk_score.main, *score, code=1))
        steps = [json.loads(line)["step"] for line in private.log.read_text(encoding="utf-8").splitlines()]
        self.assertEqual(steps, ["freeze", "pass 2 truth", "T2 start", "T2 refills", "pass 2 truth"])

    def test_nothing_is_frozen_over_a_changed_file_or_a_missing_seal(self) -> None:
        self.private.write(uk_freeze.REQUIRED_FILES[0], "changed")
        self.assertIn("uncommitted changes", self.call(uk_freeze_record.main, *self.common, code=1))
        self.private.write(uk_freeze.REQUIRED_FILES[0], uk_freeze.REQUIRED_FILES[0])
        seals = self.private.set / "seals.txt"
        seals.write_text("\n".join(seals.read_text(encoding="utf-8").splitlines()[1:]), encoding="utf-8")
        self.assertIn("found 39", self.call(uk_freeze_record.main, *self.common, code=1))
        self.assertFalse((self.private.repository / uk_freeze.RECORD_PATH).exists())

    def test_truth_needs_every_place_ticked_a_day_after_the_last_change(self) -> None:
        self.freeze()
        for changes, reason in [
            ({"ticks": ["decision"]}, "not every place is ticked"),
            ({"checked_at": ""}, "not every place is ticked"),
            ({"edited_at": "2026-01-01T00:00:01.000Z"}, "24 hours"),
            ({"checked_at": "2999-01-01T00:00:00Z"}, "24 hours"),
            ({"case": truth_case("uk-021", "0" * 64)}, "another photo"),
        ]:
            with self.subTest(reason=reason, changes=changes):
                self.assertIn(reason, self.truth(self.answers(**changes), code=1))
                self.assertFalse((self.folder / "truth.json").exists())
        self.truth(self.answers(edited_at="2026-01-01T00:00:00.000Z"))

    def test_a_refill_repeating_a_sealed_photo_is_passed_over(self) -> None:
        self.freeze()
        self.truth(self.answers(excluded=("uk-030", "uk-045")))
        refill = [*self.common, "--truth", self.folder / "truth.json"]
        photos = {61: self.private.photos[61], 62: self.private.photos[21], 63: self.private.photos[63]}

        def fetch(url: str, limit: int, count: Any) -> bytes:
            return photos[int(url.rsplit("/", 1)[1].removesuffix(".jpg"))]

        self.assertIn("2 refills downloaded, 1 unavailable or repeated", self.call(uk_refills.main, *refill, fetch=fetch, pause=0))
        self.private.pin(uk_freeze.REFILL_PIN_PREFIX, uk_freeze.REFILL_PATH)
        self.assertEqual([c for c in uk_freeze.sealed_cases(self.private.repository) if c > "uk-060"], ["uk-061", "uk-063"])

    def test_the_refills_so_far_are_kept_and_every_byte_counts_over_all_rounds(self) -> None:
        self.freeze()
        self.truth(self.answers(excluded=("uk-030", "uk-045")))
        refill = [*self.common, "--truth", self.folder / "truth.json"]
        limits: list[int] = []

        def fetch(url: str, limit: int, count: Any) -> bytes:
            limits.append(limit)
            count(6_000_000)
            if url.endswith("/61.jpg"):
                return self.private.photos[61]
            raise uk_set.SetProblem("a refill download kept failing") if len(limits) == 2 else uk_refills.OverLimit

        self.assertIn("1 exclusion(s) still have no refill", self.call(uk_refills.main, *refill, fetch=fetch, pause=0))
        self.private.pin(uk_freeze.REFILL_PIN_PREFIX, uk_freeze.REFILL_PATH)
        self.truth(self.answers(excluded=("uk-030", "uk-045")))
        self.assertIn("nothing changed", self.call(uk_refills.main, *refill, fetch=fetch, pause=0, code=1))
        self.assertEqual(limits, [15_000_000, 9_000_000, 3_000_000])
        # The bytes are used up: only the owner's logged decision closes the set with an exclusion open.
        answers = self.answers(excluded=("uk-030", "uk-045"))
        self.assertIn("need a refill", self.truth(answers))
        args = ["truth", "--answers", answers, "--out", self.folder / "truth.json", "--log", self.private.log, "--by", "test"]
        self.assertIn("record this in section 11.3", self.call(uk_review.main, *args, "--no-more-refills"))
        self.assertIn("no more refills", self.private.log.read_text(encoding="utf-8"))

    def test_a_run_stopped_between_photo_and_record_can_be_repeated(self) -> None:
        self.freeze()
        self.truth(self.answers(excluded=("uk-030",)))
        photo = self.private.set / "refills" / f"061-{61:013d}-nutrition_en.7.jpg"
        photo.parent.mkdir()
        photo.write_bytes(self.private.photos[61])
        refill = [*self.common, "--truth", self.folder / "truth.json"]
        self.assertIn("1 refills downloaded", self.call(uk_refills.main, *refill, fetch=lambda *_: self.private.photos[61], pause=0))

    def test_a_pinned_truth_is_not_written_again_and_a_typing_slip_is_named(self) -> None:
        self.freeze()
        answers = self.answers()
        document = json.loads(answers.read_text(encoding="utf-8"))
        document["cases"]["uk-021"]["case"]["rows"][2]["values"][0]["printed_text"] = "2,5"
        answers.write_text(json.dumps(document), encoding="utf-8")
        self.assertIn("check uk-021, row 3", self.truth(answers))
        first = (self.folder / "truth.json").read_bytes()
        self.truth(answers)
        self.assertEqual((self.folder / "truth.json").read_bytes(), first)
        self.private.pin(uk_freeze.TRUTH_PIN_PREFIX, uk_freeze.TRUTH_PATH)
        self.assertIn("the truth is fixed", self.truth(answers, code=1))

    def test_a_refill_record_out_of_order_or_repeating_a_photo_is_refused(self) -> None:
        self.freeze()
        good = {"id": "uk-061", "image_sha256": "a" * 64, "replaces": "uk-030"}
        for cases, missing in [
            ([good | {"id": "uk-062"}], []),
            ([good | {"image_sha256": sha(self.private.photos[21])}], []),
            ([good | {"replaces": "uk-061"}], []),
            ([good, good | {"id": "uk-062", "image_sha256": "b" * 64}], []),
            ([good], ["uk-061"]),
            ([good | {"order": "61"}], []),
        ]:
            with self.subTest(cases=cases, missing=missing):
                refills = {"schema_version": uk_freeze.REFILL_SCHEMA_VERSION, "cases": cases, "unavailable": missing}
                refills["freeze_sha256"] = self.private.pins[uk_freeze.PIN_PREFIX]
                (self.private.repository / uk_freeze.REFILL_PATH).write_bytes(uk_freeze.canonical(refills))
                self.private.pin(uk_freeze.REFILL_PIN_PREFIX, uk_freeze.REFILL_PATH)
                with self.assertRaisesRegex(uk_freeze.FreezeRefusal, "refill record is malformed"):
                    uk_freeze.sealed_cases(self.private.repository)

    # ------------------------------------------------------------ T3

    def wire(self, **changes: Any) -> dict[str, Any]:
        case = truth_case()
        rows = [
            r | {"label_uncertain": False, "values": [v | {"uncertain": v["header_id"] == "b"} for v in r["values"]]} for r in case["rows"]
        ]
        return {
            "table_found": "uk_nutrition_table",
            "serving_size_text": "",
            "serving_size_uncertain": False,
            "servings_per_pack_text": "4 servings",
            "servings_per_pack_uncertain": True,
            "headers": [h | {"uncertain": False} for h in case["headers"]],
            "rows": rows,
        } | changes

    def reply(self, content: Any) -> dict[str, Any]:
        choice = {"finish_reason": "stop", "message": {"content": content}}
        return {"id": "g", "model": uk_draft_truth.MODEL.model, "provider": "DeepInfra", "usage": {"cost": 0.01}, "choices": [choice]}

    def draft(self, answer: Any) -> tuple[dict[str, int], str]:
        def post(body: dict[str, Any], timeout: float) -> tuple[int, dict[str, Any] | None, dict[str, str], float]:
            self.sent.append(body)
            status, response = answer(len(self.sent))
            return status, response, {}, 0.1

        def no_wait(body: Any, post: Any, on_attempt: Any) -> openrouter_client.CallResult:
            return openrouter_client.call_with_retry(body, post, on_attempt=on_attempt, sleep=lambda _: None)

        out = self.folder / "t3"
        out.mkdir(exist_ok=True)
        cases = uk_freeze.sealed_cases(self.private.repository)
        return uk_draft_truth.run(cases, uk_set.photos(self.private.set), out, post, self.private.repository, call=no_wait)

    def test_drafting_sends_each_photo_for_one_answer_and_the_page_shows_it(self) -> None:
        self.freeze()
        self.sent: list[dict[str, Any]] = []
        hostile = "</script><img src=x onerror=alert(1)>"

        def answer(call: int) -> tuple[int, dict[str, Any]]:
            if call == 1:
                return 503, {"error": {"message": "busy"}}
            if call == 3:
                return 200, self.reply("not json")
            return 200, self.reply(json.dumps(self.wire(serving_size_text=hostile)))

        self.assertEqual(self.draft(answer), ({"drafted": 39, "unusable_answer": 1}, "complete"))
        self.assertEqual(len(self.sent), 41)
        body = self.sent[0]
        self.assertEqual(body["model"], "qwen/qwen3.5-397b-a17b")
        block = {"only": ["deepinfra/fp8"], "order": ["deepinfra/fp8"], "allow_fallbacks": False, "require_parameters": True}
        self.assertEqual(body["provider"], block | {"data_collection": "deny", "zdr": True})
        self.assertNotIn("$comment", json.dumps(body))
        self.assertEqual(self.draft(answer)[1], "complete")
        self.assertEqual(len(self.sent), 41, "no photo is sent again")

        page = self.folder / "review.html"
        self.call(
            uk_review.main,
            "page",
            "--set",
            self.private.set,
            "--drafts",
            self.folder / "t3",
            "--out",
            page,
            "--log",
            self.private.log,
            "--by",
            "test",
        )
        html = page.read_text(encoding="utf-8")
        self.assertNotIn(hostile, html)
        self.assertNotIn("@DATA@", html)
        data = json.loads(html.split('id="data"', 1)[1].split(">", 1)[1].split("</script>", 1)[0])
        self.assertEqual(data["cases"][0]["draft"]["serving_size_text"], hostile)
        self.assertIn("cell:0:b", data["cases"][0]["uncertain"])
        self.assertEqual([c["found"] for c in data["cases"]].count(""), 1)

    def test_drafting_stops_at_three_dollars_or_a_refused_key_and_never_resends_a_lost_call(self) -> None:
        self.freeze()
        self.sent = []
        self.assertEqual(self.draft(lambda _: (401, {"error": {"message": "no"}})), ({}, "HTTP 401"))
        journal = self.folder / "t3" / "journal.jsonl"
        with journal.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps({"event": "request", "case_id": "uk-021"}) + "\n")
        ledger = self.folder / "t3" / "ledger.json"
        spent = json.loads(ledger.read_text(encoding="utf-8"))
        spent["entries"].append({"cost_usd": "2.94", "model": "x"})
        ledger.write_text(json.dumps(spent), encoding="utf-8")
        self.sent = []
        counts, why = self.draft(lambda _: (200, self.reply(json.dumps(self.wire()))))
        self.assertEqual((counts, why), ({"drafted": 2, "interrupted": 1}, "spend stop"))
        self.assertEqual(len(self.sent), 2)

    def test_a_refusal_stops_the_run_and_only_a_photo_no_model_saw_is_tried_again(self) -> None:
        self.freeze()
        for status, counts in [(402, {}), (404, {}), (403, {"refused": 1}), (400, {"refused": 2})]:
            self.sent = []
            found = self.draft(lambda _, status=status: (status, {"error": {"message": "no"}}))
            self.assertEqual((found, len(self.sent)), ((counts, f"HTTP {status}"), 1))

    def test_an_outage_stops_drafting_and_costs_no_photo(self) -> None:
        self.freeze()
        cut = {openrouter_client.CUT_MARKER: openrouter_client.CUT_AFTER_SEND}
        for replies, counts, why in [
            ([(0, None)], {}, "no connection"),
            ([(502, {"id": "g", "error": {"message": "bad gateway"}})], {}, "HTTP 502"),
            ([(0, cut), (402, {"error": {"message": "no credit"}})], {"refused": 1}, "HTTP 402"),
        ]:
            self.sent = []
            found = self.draft(lambda n, replies=replies: replies[min(n, len(replies)) - 1])
            self.assertEqual(found, (counts, why))
            self.assertLess(len(self.sent), 6, "one photo only")
        self.sent = []
        counts, why = self.draft(lambda _: (200, self.reply(json.dumps(self.wire()))))
        self.assertEqual((counts, why), ({"drafted": 39, "refused": 1}, "complete"))

    def test_a_photo_that_never_gets_an_answer_is_tried_in_three_runs_at_most(self) -> None:
        self.freeze()
        body = {"error": {"code": 502, "message": "bad"}, "usage": {"cost": 0.001}}
        for status, reply in [(503, None), (0, None), (200, body), (524, None), (302, None)]:
            shutil.rmtree(self.folder / "t3", ignore_errors=True)
            for run in (1, 2, 3):
                self.sent = []
                first: list[Any] = []

                def answer(_: int, status: int = status, reply: Any = reply, first: list[Any] = first) -> tuple[int, Any]:
                    first.append(self.sent[-1]) if not first else None
                    return (status, reply) if self.sent[-1] == first[0] else (200, self.reply(json.dumps(self.wire())))

                counts, why = self.draft(answer)
                with self.subTest(status=status, run=run):
                    if run < 3:
                        self.assertEqual(counts, {})
                        self.assertNotEqual(why, "complete")
                        self.assertLessEqual(len(self.sent), 5)
                    else:
                        self.assertEqual((counts, why), ({"drafted": 39, "request_failed": 1}, "complete"))
        shutil.rmtree(self.folder / "t3")
        for _ in range(4):
            self.sent = []
            self.assertEqual(self.draft(lambda _: (402, None)), ({}, "HTTP 402"), "no model got the photo, so no limit")

    def test_a_draft_value_the_page_could_not_show_marks_its_row(self) -> None:
        wire = self.wire()
        wire["rows"][2]["values"] += [
            {"header_id": "z", "printed_text": "9g", "uncertain": False},
            {"header_id": "a", "printed_text": "8g", "uncertain": False},
        ]
        made = uk_draft_truth.draft(json.dumps(wire), "uk-021", "0" * 64)
        assert made is not None
        self.assertEqual(uk_truth.problems(made["case"]), [])
        twice = self.wire()
        twice["headers"][1]["header_id"] = "a"
        self.assertIsNone(uk_draft_truth.draft(json.dumps(twice), "uk-021", "0" * 64))
        self.assertEqual([v["printed_text"] for v in made["case"]["rows"][2]["values"]], ["2.5", "0.8"])
        self.assertIn("row:2", made["uncertain"])
        self.assertNotIn("row:1", made["uncertain"])

    def test_nothing_is_drafted_before_the_freeze_or_off_the_listing(self) -> None:
        args = [*self.common, "--out", self.folder / "t3", "--env-file", self.folder / "none"]
        self.assertIn("records no freeze SHA-256", self.call(uk_draft_truth.main, *args, code=1))
        endpoint = {"tag": "deepinfra/fp8"}
        model = {
            "data": {"id": uk_draft_truth.MODEL.model, "architecture": {"input_modalities": ["text", "image"]}, "endpoints": [endpoint]}
        }
        zdr = {"data": [endpoint | {"model_id": uk_draft_truth.MODEL.model}]}
        self.assertTrue(uk_draft_truth.is_listed(model, zdr))
        text_only = copy.deepcopy(model)
        text_only["data"]["architecture"]["input_modalities"] = ["text"]
        for listing, retention in [
            (text_only, zdr),
            (model, {"data": []}),
            (model, {"data": [zdr["data"][0] | {"safety_retention": True}]}),
            ({}, zdr),
        ]:
            self.assertFalse(uk_draft_truth.is_listed(listing, retention))

    def test_a_private_file_is_never_inside_a_checkout(self) -> None:
        self.freeze()
        for path in (self.private.repository / "x.json", HERE / "x.json"):
            args = ["truth", "--answers", self.answers(), "--out", path, "--log", self.private.log, "--by", "test"]
            self.assertIn("outside every git checkout", self.call(uk_review.main, *args, code=1))
            self.assertFalse(path.exists())


class DownloadTests(unittest.TestCase):
    def test_a_refill_is_retried_bounded_and_a_jpeg(self) -> None:
        class Opener:
            def __init__(self, *answers: Any) -> None:
                self.answers = list(answers)
                self.declared = 0

            def open(self, request: Any, timeout: float) -> Any:
                assert request.get_header("Authorization") is None
                answer = self.answers.pop(0)
                if isinstance(answer, int):
                    headers = Message()
                    headers["Retry-After"] = "7"
                    raise urllib.error.HTTPError("u", answer, "x", headers, None)
                body = io.BytesIO(answer)
                body.headers = Message()  # type: ignore[attr-defined]
                body.headers["Content-Length"] = str(self.declared or len(answer))  # type: ignore[attr-defined]
                return body

        waits: list[float] = []
        photo = b"\xff\xd8\xffphoto\xff\xd9"
        bytes_in: list[int] = []
        self.assertEqual(uk_refills.download("https://x", 100, bytes_in.append, waits.append, Opener(503, photo)), photo)
        self.assertEqual(waits, [7.0])
        with self.assertRaises(uk_refills.Unavailable):
            uk_refills.download("https://x", 100, bytes_in.append, waits.append, Opener(404))
        with self.assertRaises(uk_refills.Unavailable):
            uk_refills.download("https://x", 100, [].append, waits.append, Opener(b"GIF"))
        with self.assertRaises(uk_refills.OverLimit):
            uk_refills.download("https://x", 5, bytes_in.append, waits.append, Opener(photo))
        self.assertEqual(bytes_in, [10, 6], "one byte past the limit is enough to know")
        with self.assertRaises(uk_refills.OverLimit):
            uk_refills.download("https://x", 0, bytes_in.append, waits.append, Opener())
        cut = Opener(*[photo] * 4)
        cut.declared = 1000
        for opener, reason in [
            (cut, "kept failing"),
            (Opener(*[photo[:-2]] * 4), "kept failing"),
            (Opener(302), "HTTP 302"),
            (Opener(*[503] * 4), "kept failing"),
        ]:
            with self.subTest(reason=reason), self.assertRaisesRegex(uk_set.SetProblem, reason):
                uk_refills.download("https://x", 100, bytes_in.append, waits.append, opener)


class RepositoryTests(unittest.TestCase):
    def test_the_bars_are_the_contract_s(self) -> None:
        contract = (uk_freeze.REPOSITORY / uk_freeze.CONTRACT_PATH).read_text(encoding="utf-8")
        for text in (
            "at least 80% of usable sealed tables",
            "at most 2 silent-error tables",
            "median cost at most $0.04",
            "p90 tap latency at most 20 s",
        ):
            self.assertIn(text, contract)
        for prefix in (uk_freeze.REFILL_PIN_PREFIX, uk_freeze.TRUTH_PIN_PREFIX):
            self.assertEqual(sum(line.startswith(prefix) for line in contract.splitlines()), 1)

    def test_a_freeze_record_can_be_built_from_the_real_sources(self) -> None:
        built = uk_freeze.parse(uk_freeze_record.build(uk_freeze.REPOSITORY, {"uk-021": "0" * 64}))
        self.assertEqual(built["bars"], uk_score.BARS)
        self.assertEqual(
            built["route"],
            {"model": "google/gemini-4-argon", "endpoint": "google-vertex/global", "max_tokens": 2400, "reasoning_limit": 500},
        )

    def test_the_drafting_schema_and_the_truth_share_their_lists(self) -> None:
        schema = json.loads(uk_draft_truth.WIRE_SCHEMA.read_text(encoding="utf-8"))["properties"]
        head, line = schema["headers"]["items"]["properties"], schema["rows"]["items"]["properties"]
        self.assertEqual(tuple(schema["table_found"]["enum"]), uk_draft_truth.FOUND)
        self.assertEqual(tuple(head["basis"]["enum"]), uk_truth.BASES)
        self.assertEqual(tuple(head["state"]["enum"]), uk_truth.STATES)
        self.assertEqual(tuple(line["nutrient"]["enum"]), uk_truth.NUTRIENTS)

    def test_the_runner_records_the_members_the_scorer_reads(self) -> None:
        swift = (uk_freeze.REPOSITORY / "Tools/LabelPhotoE13/Sources/label-photo-e13/main.swift").read_text(encoding="utf-8")
        self.assertIn("weight: $0.servingConversion", swift)
        block = swift.split("struct UKRead", 1)[1].split("func ukSummary", 1)[0]
        for name in (
            "row_id",
            "header_id",
            "printed_text",
            "basis",
            "state",
            "nutrient",
            "kind",
            "comparator",
            "decimal_text",
            "unit",
            "unread",
        ):
            self.assertRegex(block, rf"\b{name}\b")

    def test_the_app_and_the_truth_share_the_not_declared_forms(self) -> None:
        path = "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKManifest.swift"
        swift = (uk_freeze.REPOSITORY / path).read_text(encoding="utf-8").split("notDeclaredForms: Set<String> = [", 1)[1].split("]", 1)[0]
        self.assertEqual(set(re.findall(r'"([^"]+)"', swift)), uk_truth.NOT_DECLARED)

    def test_the_runner_and_the_scorer_share_the_sent_limit(self) -> None:
        swift = (uk_freeze.REPOSITORY / "Tools/LabelPhotoE13/Sources/LabelPhotoE13Support/E13Freeze.swift").read_text(encoding="utf-8")
        self.assertIn(f"sentLimit = {uk_score.SENT_LIMIT}\n", swift)
        self.assertIn(f"noModel: Set<Int> = {list(uk_score.NO_MODEL)}\n", swift)

    def test_the_wait_is_a_whole_day(self) -> None:
        self.assertEqual(uk_review.WAIT, timedelta(hours=24))
        self.assertIn("DAY = 86400000", uk_review.TEMPLATE.read_text(encoding="utf-8"))
        self.assertLess(datetime(2026, 1, 1, tzinfo=UTC), datetime.now(UTC))


if __name__ == "__main__":
    unittest.main()

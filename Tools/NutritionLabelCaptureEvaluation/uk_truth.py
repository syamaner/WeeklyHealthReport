"""The UK sealed truth (docs/label-photo-ai-uk-v1.md 11.3, 12.6): its format, its value grammar and
the adequacy counts. Pure; no file, photo or network access.

A truth case is what the owner confirmed as printed, as text, never as the app read it. This module
parses that text on its own, so `uk_score.py` compares the app's reading with an independent one and
a parsing fault in the app cannot hide on both sides. Frozen with the scorer.

Case: `id`, `image_sha256`, `status`, `reason`, `serving_size_text`, `servings_per_pack_text`,
`headers` (`header_id`, `printed_text`, `basis`, `state`) and `rows` (`printed_label`, `nutrient`,
`values` of `header_id`, `printed_text`). An empty text means not printed; `unknown` means printed but not legible.
"""

from __future__ import annotations

import re
import unicodedata
from decimal import Decimal
from typing import Any, NamedTuple

SCHEMA_VERSION = "label-photo-uk-truth-v1"
NUTRIENTS = (
    "energy_kj", "energy_kcal", "fat", "saturates", "trans_fat", "carbohydrate", "sugars",
    "added_sugars", "fibre", "protein", "salt", "sodium", "unrecognised",
)  # fmt: skip
BASES = ("per_100g", "per_100ml", "per_serving", "reference_intake")
STATES = ("as_sold", "as_prepared", "unstated")
EXCLUSIONS = ("not_uk_panel", "unreadable", "multiple_panels", "as_prepared_only")
STATUSES = ("usable", "excluded", "required_decline")
UNKNOWN = "unknown"
ADEQUACY = {"usable": 30, "per_portion": 10, "reference_intake": 10, "zero_bound_or_trace": 5}
CASE_KEYS = {"id", "image_sha256", "status", "reason", "serving_size_text", "servings_per_pack_text", "headers", "rows"}

UNITS = {"g": "g", "mg": "mg", "μg": "µg", "mcg": "µg", "kcal": "kcal", "kj": "kJ", "ml": "ml", "%": "%"}
AMOUNT = re.compile(r"(<=|<|≤|lessthan)?([0-9]+(?:\.[0-9]+)?)(g|mg|μg|mcg|kcal|kj|ml|%)?")
NOT_DECLARED = {"trace", "traces", "tr", "tr.", "-", "–", "—", "−", "negligible", "negligible amount", "negligible amounts"}
MASS = re.compile(r"(?<![0-9.,/])([0-9]+(?:\.[0-9]+)?)\s*(g|ml)(?![a-z0-9])")
NUMBER = re.compile(r"[0-9]+(?:[.,/][0-9]+)?")
FRACTION = re.compile(r"(?<=[0-9])(?=[\u00bc-\u00be\u2150-\u215e])")
THOUSANDS = re.compile(r"(?<![0-9.,])([1-9][0-9]{0,2}),([0-9]{3})(?![0-9.,])")
# As the app's reader: such a heading or line states no one exact portion weight.
INEXACT = re.compile(r"approx|about|around|~|circa|typically|[0-9]\s*(?:-|–|—|to|x|×)\s*[0-9]")


class Value(NamedTuple):
    """`kind` is `amount`, `not_declared`, `text` (printed, but no exact amount) or `illegible`."""

    kind: str
    comparator: str = ""
    number: Decimal = Decimal(0)
    unit: str = ""


def squash(text: str) -> str:
    spaced = FRACTION.sub(" ", text)  # `1½` is one and a half, not `11/2`
    return " ".join(unicodedata.normalize("NFKC", spaced).replace("\u2044", "/").lower().split())


def _label_unit(label: str, nutrient: str) -> str | None:
    text = squash(label)
    if nutrient in ("energy_kj", "energy_kcal"):
        # A label shared by both rows (`Energy (kJ/kcal)`) gives each row its own unit.
        own = nutrient.removeprefix("energy_")
        found = [t for t in re.findall(r"(?<![a-z])(kj|kcal)(?![a-z])", text) if t == own]
    else:
        found = [t.strip() for t in re.findall(r"[(\[]([^()\[\]]*)[)\]]", text)]
    units = {UNITS[t] for t in found if t in UNITS and t != "%"}
    return units.pop() if len(units) == 1 else None


def value(printed: str, label: str, nutrient: str) -> Value:
    text = squash(printed)
    if text == UNKNOWN:
        return Value("illegible")
    if text in NOT_DECLARED:
        return Value("not_declared")
    if nutrient in ("energy_kj", "energy_kcal"):
        text = THOUSANDS.sub(r"\1\2", text)  # `1,046kJ`; elsewhere a comma may be a decimal, so it stays text
    match = AMOUNT.fullmatch(text.replace(" ", ""))
    if match is None:
        return Value("text")
    unit = UNITS[match[3]] if match[3] else _label_unit(label, nutrient)
    if unit is None:
        return Value("text")
    comparator = {"": "=", "<": "<", "lessthan": "<", "<=": "<=", "≤": "<="}[match[1] or ""]
    return Value("amount", comparator, Decimal(match[2]), unit)


def masses(text: str) -> list[tuple[Decimal, str]]:
    """Every mass or volume a header prints, in order."""
    return [(Decimal(number), unit) for number, unit in MASS.findall(squash(text))]


def exact_mass(text: str) -> tuple[Decimal, str] | None:
    """The one exact portion weight a heading or serving line states, or None."""
    found = masses(text)
    return found[0] if len(found) == 1 and found[0][0] > 0 and INEXACT.search(squash(text)) is None else None


def numbers(text: str) -> list[str]:
    """Every number a serving line prints, in order (`1/2` is one token)."""
    return NUMBER.findall(squash(text))


def sold_columns(headers: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The columns the app may store: amounts, not as prepared (U4, U5)."""
    return [h for h in headers if h["basis"] != "reference_intake" and h["state"] != "as_prepared"]


def unparsed(case: dict[str, Any]) -> list[int]:
    """Row numbers (from 1) whose scored value is no amount, trace, dash or `unknown`: often a typing slip."""
    sold = {h["header_id"] for h in sold_columns(case["headers"])}
    return [
        number
        for number, row in enumerate(case["rows"], 1)
        if row["nutrient"] != "unrecognised"
        and any(
            v["header_id"] in sold and value(v["printed_text"], row["printed_label"], row["nutrient"]).kind == "text" for v in row["values"]
        )
    ]


def problems(case: Any) -> list[str]:
    """Why a case is not a well-formed truth case; empty when it is. Names fields, never values."""
    if not isinstance(case, dict) or case.keys() != CASE_KEYS:
        return ["the case has other members"]
    out = [f"{key} is not text" for key in CASE_KEYS - {"headers", "rows"} if not isinstance(case[key], str)]
    if out:
        return sorted(out)
    if re.fullmatch(r"uk-\d{3}", case["id"]) is None or re.fullmatch(r"[0-9a-f]{64}", case["image_sha256"]) is None:
        out.append("the id or image SHA-256 is malformed")
    if case["status"] not in STATUSES:
        out.append("the status is unknown")
    if (case["status"] == "excluded") != (case["reason"] in EXCLUSIONS) or (case["status"] == "usable" and case["reason"]):
        out.append("the reason does not fit the status")
    if case["status"] == "required_decline" and not case["reason"].strip():
        out.append("a required decline needs a reason")
    headers, rows = case["headers"], case["rows"]
    texts = {"header_id", "printed_text", "basis", "state"}
    if not isinstance(headers, list) or not all(_texts(h, texts) for h in headers):
        return [*out, "a header is malformed"]
    if not isinstance(rows, list) or not all(isinstance(r, dict) and r.keys() == {"printed_label", "nutrient", "values"} for r in rows):
        return [*out, "a row is malformed"]
    ids = [h["header_id"] for h in headers]
    if len(set(ids)) != len(ids) or not all(ids):
        out.append("a header id is empty or repeated")
    if any(h["basis"] not in BASES or h["state"] not in STATES or not h["printed_text"].strip() for h in headers):
        out.append("a header has no text, basis or state")
    for row in rows:
        values = row["values"]
        if not isinstance(row["printed_label"], str) or row["nutrient"] not in NUTRIENTS or not isinstance(values, list):
            return [*out, "a row is malformed"]
        if not all(_texts(v, {"header_id", "printed_text"}) for v in values):
            return [*out, "a value is malformed"]
        used = [v["header_id"] for v in values]
        if not row["printed_label"].strip() or len(set(used)) != len(used) or not set(used) <= set(ids):
            out.append("a row has no label, or a value without one column of its own")
        if any(not v["printed_text"].strip() for v in values):
            out.append("a value is empty (leave out a cell that prints nothing)")
    if case["status"] != "usable":
        if headers or rows or case["serving_size_text"] or case["servings_per_pack_text"]:
            out.append("only a usable case holds a table")
    elif not out:
        sold = {h["header_id"] for h in sold_columns(headers)}
        if not any(r["nutrient"] != "unrecognised" and v["header_id"] in sold for r in rows for v in r["values"]):
            out.append("a usable case needs an as-sold column with a recognised row")
    return sorted(set(out))


def _texts(item: Any, keys: set[str]) -> bool:
    return isinstance(item, dict) and item.keys() == keys and all(isinstance(v, str) for v in item.values())


def tags(case: dict[str, Any]) -> list[str]:
    """The coverage tags of a usable case (11.3 item 5)."""
    if case["status"] != "usable":
        return []
    sold = {h["header_id"]: h["basis"] for h in sold_columns(case["headers"])}
    out = []
    if "per_serving" in sold.values():
        out.append("per_portion")
    if any(h["basis"] == "reference_intake" for h in case["headers"]):
        out.append("reference_intake")
    cells = [
        value(v["printed_text"], r["printed_label"], r["nutrient"]) for r in case["rows"] for v in r["values"] if v["header_id"] in sold
    ]
    if any(c.kind == "not_declared" or (c.kind == "amount" and (c.comparator != "=" or c.number == 0)) for c in cells):
        out.append("zero_bound_or_trace")
    return out


def adequacy(cases: list[dict[str, Any]]) -> dict[str, Any]:
    """The pre-registered counts from `status` and `tags` alone (11.3 item 5)."""
    usable = [c for c in cases if c["status"] == "usable"]
    counts = {"usable": len(usable)} | {tag: sum(tag in c["tags"] for c in usable) for tag in ADEQUACY if tag != "usable"}
    return {
        "counts": counts | {status: sum(c["status"] == status for c in cases) for status in STATUSES[1:]},
        "short": sorted(name for name, least in ADEQUACY.items() if counts[name] < least),
    }

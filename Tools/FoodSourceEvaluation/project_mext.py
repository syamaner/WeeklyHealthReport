#!/usr/bin/env python3
"""Project reviewed MEXT records from a pinned local public workbook. No network or private inputs.

Source: 日本食品標準成分表（八訂）増補2023年, main table (第2章 データ), updated 2026-03-27,
https://www.mext.go.jp/a_menu/syokuhinseibun/mext_00001.html . The workbook is read with the
standard library only (zip and XML), never with a spreadsheet engine that could recalculate.
"""

import argparse
from decimal import Decimal
import hashlib
import json
import math
from pathlib import Path
import re
import xml.etree.ElementTree as ET
from zipfile import ZipFile

WORKBOOK_SHA256 = "0d5a77077dd6cd91cbc2e6e317b8b218a38728c409eed452f1c10635a0d3099c"
SOURCE_URL = "https://www.mext.go.jp/content/20260327-mxt_kagsei-mext-000029402_02.xlsx"
SNAPSHOT_DATE = "2026-03-27"
SHEET = "表全体"
VERSION = "mext-projection-v1"
IDENTIFIER_ROW = 12
UNIT_ROW = 11
FIRST_DATA_ROW = 13
NOTES_COLUMN = 61  # 備考; checked against the header row in columns()
# Ledger key: (MEXT component identifier, unit). Identifiers are INFOODS tagnames as printed in
# the identifier row; columns are found by identifier, never by position.
MAPPING = {
    "energy_consumed": ("ENERC_KCAL", "kcal"),
    "protein": ("PROT-", "g"),
    "fat_total": ("FAT-", "g"),
    "carbohydrates": ("CHOCDF-", "g"),
    "fiber": ("FIB-", "g"),
    "cholesterol": ("CHOLE", "mg"),
    "sodium": ("NA", "mg"),
    "potassium": ("K", "mg"),
    "calcium": ("CA", "mg"),
    "magnesium": ("MG", "mg"),
    "phosphorus": ("P", "mg"),
    "iron": ("FE", "mg"),
    "zinc": ("ZN", "mg"),
    "copper": ("CU", "mg"),
    "manganese": ("MN", "mg"),
    "thiamin_b1": ("THIA", "mg"),
    "riboflavin_b2": ("RIBF", "mg"),
    "vitamin_b6": ("VITB6A", "mg"),
    "vitamin_c": ("VITC", "mg"),
}
REQUIRED = ["energy_consumed", "protein", "fat_total", "carbohydrates"]
RAW_TOKEN = "生"
COOKED_STEMS = ("揚げ", "焼", "ゆで", "蒸し")
COOKED_TOKENS = {
    "ゆで",
    "焼き",
    "蒸し",
    "水煮",
    "油いため",
    "ソテー",
    "天ぷら",
    "フライ",
    "電子レンジ調理",
    "揚げ",
}
NS = {
    "m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main",
    "r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships",
}
DECIMAL = re.compile(r"\d+(?:\.\d+)?(?:[eE][-+]?\d+)?")


def column_index(reference):
    number = 0
    match = re.match(r"[A-Z]+", reference)
    if match is None:
        raise ValueError("cell reference")
    for character in match.group():
        number = number * 26 + ord(character) - 64
    return number - 1


def column_letters(index):
    letters, index = "", index + 1
    while index:
        index, remainder = divmod(index - 1, 26)
        letters = chr(65 + remainder) + letters
    return letters


def required(value, what):
    if value is None:
        raise ValueError("workbook lacks " + what)
    return value


def read_sheet(workbook, name):
    """Rows of one sheet as {row: {column: (kind, text)}}; kind is 'n' for a stored number, else 's'."""
    with ZipFile(workbook) as source:
        shared = []
        if "xl/sharedStrings.xml" in source.namelist():
            for item in ET.fromstring(source.read("xl/sharedStrings.xml")).findall(
                "m:si", NS
            ):
                # Phonetic runs (rPh) are furigana for the cell, not cell text.
                texts = [t.text or "" for t in item.findall("m:t", NS)]
                texts += [
                    t.text or ""
                    for r in item.findall("m:r", NS)
                    for t in r.findall("m:t", NS)
                ]
                shared.append("".join(texts))
        book = ET.fromstring(source.read("xl/workbook.xml"))
        relations = {
            r.get("Id"): r.get("Target")
            for r in ET.fromstring(source.read("xl/_rels/workbook.xml.rels"))
        }
        matches = [
            s
            for s in required(book.find("m:sheets", NS), "sheets")
            if s.get("name") == name
        ]
        if len(matches) != 1:
            raise ValueError("sheet not found once")
        target = required(
            relations.get(matches[0].get("{%s}id" % NS["r"])), "sheet relation"
        ).lstrip("/")
        target = target if target.startswith("xl/") else "xl/" + target
        sheet_bytes = source.read(target)
    rows = {}
    for row in ET.fromstring(sheet_bytes).iter("{%s}row" % NS["m"]):
        cells = {}
        for cell in row.findall("m:c", NS):
            kind, value = cell.get("t"), cell.find("m:v", NS)
            reference = required(cell.get("r"), "cell reference")
            if kind == "inlineStr":
                cells[column_index(reference)] = (
                    "s",
                    # Only the cell's own text runs, never its phonetic (rPh) furigana.
                    "".join(
                        t.text or ""
                        for t in cell.findall("m:is/m:t", NS)
                        + cell.findall("m:is/m:r/m:t", NS)
                    ),
                )
            elif value is None:
                continue
            elif kind == "s":
                cells[column_index(reference)] = (
                    "s",
                    shared[int(required(value.text, "shared string index"))],
                )
            elif kind in (None, "n"):
                cells[column_index(reference)] = ("n", required(value.text, "number"))
            else:
                raise ValueError("unexpected cell type")
        rows[int(required(row.get("r"), "row number"))] = cells
    return rows, hashlib.sha256(sheet_bytes).hexdigest()


def text(cells, column):
    return cells.get(column, ("s", ""))[1]


def columns(rows):
    """Each mapped identifier's column, checked once, with the unit its unit-row group prints."""
    if "備" not in text(rows[2], NOTES_COLUMN):
        raise ValueError("notes column moved")
    identifiers = rows[IDENTIFIER_ROW]
    found = {}
    for key, (identifier, unit) in MAPPING.items():
        hits = [
            c for c, (_, value) in identifiers.items() if value.strip() == identifier
        ]
        if len(hits) != 1:
            raise ValueError("identifier not found once: " + identifier)
        column = hits[0]
        # A unit cell names the unit for its column and the columns after it, up to the next unit cell.
        groups = sorted(
            (c, value) for c, (_, value) in rows[UNIT_ROW].items() if value.strip()
        )
        printed = [value for c, value in groups if c <= column][-1]
        if not re.search(
            r"(?<![a-zA-Zμ])" + re.escape(unit) + r"(?![a-zA-Z])",
            printed.replace("µ", "μ"),
        ):
            raise ValueError("unexpected unit for " + identifier)
        found[key] = column
    return found


def literal(kind, raw):
    """(decimal text, estimated) for one cell, 'trace' for Tr or (Tr), or None when not determined.

    A bare number is an analysed value; a number in brackets is a MEXT estimate (推定値), kept
    and labelled as one; (0) is an estimated zero. Tr and (Tr) (trace, below half the smallest
    printed unit) stay unknown, as do -, * and blanks. Nothing is ever inferred or converted."""
    raw = raw.strip()
    if raw in ("", "-", "*"):
        return None
    estimated = raw.startswith("(") and raw.endswith(")")
    inner = raw[1:-1].strip() if estimated else raw
    if inner == "Tr":
        return "trace"
    # Anything else must be one printed number; an unexpected marker stops the projection.
    if not DECIMAL.fullmatch(inner):
        raise ValueError("unexpected value: " + raw)
    value = float(inner)
    if not math.isfinite(value) or value < 0:
        raise ValueError("invalid nutrient value")
    # A stored binary double (64.900000000000006) is the decimal Excel shows (64.9).
    text_value = (
        format(Decimal(repr(value)).normalize(), "f")
        if kind == "n" and not estimated
        else inner
    )
    if "." in text_value and kind == "n" and not estimated:
        text_value = text_value.rstrip("0").rstrip(".") or "0"
    return text_value, estimated


def preparation(source_name, reviewed):
    tokens = source_name.split()
    if reviewed not in ("raw", "cooked", "unknown"):
        raise ValueError("preparation value")
    if reviewed == "raw" and RAW_TOKEN not in tokens:
        raise ValueError("raw without 生")
    # Compound cooking words (油揚げ, かば焼, 焼き竹輪, 蒸しかまぼこ) are never raw.
    if reviewed == "raw" and any(
        word in token for token in tokens for word in COOKED_STEMS
    ):
        raise ValueError("raw with a cooking word")
    if any(token in COOKED_TOKENS for token in tokens) and reviewed != "cooked":
        raise ValueError("cooking method not cooked")
    return reviewed


def check_energy(selected, nutrients):
    """MEXT energy against an Atwater estimate (4 protein, 9 fat, 4 available and 2 fibre
    carbohydrate). A record that disagrees by more than 20 % (and 15 kcal) is refused unless its
    review entry says why (alcohol and organic acids carry energy this estimate leaves out)."""
    energy = nutrients["energy_consumed"]["amount"]
    amount = {
        k: nutrients[k]["amount"] if k in nutrients else 0.0
        for k in ["protein", "fat_total", "carbohydrates", "fiber"]
    }
    fibre = min(amount["fiber"], amount["carbohydrates"])
    estimate = (
        4 * amount["protein"]
        + 9 * amount["fat_total"]
        + 4 * (amount["carbohydrates"] - fibre)
        + 2 * fibre
    )
    exempt = selected.get("energyCheckExempt", "").strip()
    if abs(energy - estimate) > max(0.2 * energy, 15) and not exempt:
        raise ValueError("energy disagrees with macronutrients: " + selected["id"])


def normalise_name(name):
    return " ".join(name.replace("　", " ").split())


def project(rows, review):
    if review["schema"] != "mext-reviewed-foods-v1":
        raise ValueError("review schema")
    wanted = review["records"]
    if len({x["id"] for x in wanted}) != len(wanted):
        raise ValueError("duplicate reviewed ID")
    mapped = columns(rows)
    by_id = {}
    for number, cells in rows.items():
        if number < FIRST_DATA_ROW:
            continue
        food = text(cells, 1).strip()
        if not food:
            continue
        if food in by_id:
            raise ValueError("duplicate source food number")
        by_id[food] = (number, cells)
    records = []
    for selected in wanted:
        if selected["id"] not in by_id:
            raise ValueError("missing source record")
        number, cells = by_id[selected["id"]]
        source_name = normalise_name(text(cells, 3))
        if source_name != selected["sourceName"]:
            raise ValueError("source identity drift")
        nutrients = {}
        assessed = set()
        for key, column in mapped.items():
            kind, raw = cells.get(column, ("s", ""))
            value = literal(kind, raw)
            if value is None:
                continue
            assessed.add(key)
            if value == "trace":
                continue
            decimal_text, estimated = value
            # `literal` is the value as MEXT prints it (brackets mark an estimate); `cell` is the
            # stored cell text, which for a number is the binary double Excel wrote.
            nutrients[key] = dict(
                amount=float(decimal_text),
                unit=MAPPING[key][1],
                sourceField=MAPPING[key][0],
                sourceRow=number,
                sourceColumn=column_letters(column),
                literal="(" + decimal_text + ")" if estimated else decimal_text,
                cell=raw.strip(),
                estimated=estimated,
            )
        # Energy must be a value; the other three macros must have been assessed (a value or Tr).
        if "energy_consumed" not in nutrients or not all(
            k in assessed for k in REQUIRED
        ):
            raise ValueError("reviewed record lacks assessed macros: " + selected["id"])
        # A value the source note qualifies (for example iron "Tr であるが…記載") is set back to
        # unknown by a reviewed, reasoned override; an override must name a projected value.
        overrides = selected.get("unknownOverrides", {})
        for identifier, reason in overrides.items():
            keys = [k for k, (i, _) in MAPPING.items() if i == identifier]
            if len(keys) != 1 or keys[0] not in nutrients or not reason.strip():
                raise ValueError("override names no projected value: " + identifier)
            del nutrients[keys[0]]
        check_energy(selected, nutrients)
        notes = normalise_name(text(cells, NOTES_COLUMN))
        aliases = list(
            dict.fromkeys(selected["aliases"] + [selected["name"], source_name])
        )
        records.append(
            dict(
                id=selected["id"],
                name=selected["name"],
                sourceName=source_name,
                group=text(cells, 0).strip(),
                refusePercent=text(cells, 4).strip(),
                notes=notes,
                preparation=preparation(source_name, selected["preparation"]),
                aliases=aliases,
                nutrients=nutrients,
                unknownOverrides=sorted(overrides),
            )
        )
    return records, len(by_id)


def build(workbook, review_path):
    if hashlib.sha256(workbook.read_bytes()).hexdigest() != WORKBOOK_SHA256:
        raise ValueError("MEXT workbook hash mismatch")
    review_bytes = review_path.read_bytes()
    rows, sheet_sha = read_sheet(workbook, SHEET)
    records, source_records = project(rows, json.loads(review_bytes))
    return dict(
        schema="mext-generic-v1",
        projectionVersion=VERSION,
        aliasPolicy=json.loads(review_bytes)["aliasPolicy"],
        sourceURL=SOURCE_URL,
        snapshotDate=SNAPSHOT_DATE,
        workbookSHA256=WORKBOOK_SHA256,
        sheet=SHEET,
        sheetXMLSHA256=sheet_sha,
        reviewSHA256=hashlib.sha256(review_bytes).hexdigest(),
        sourceRecords=source_records,
        records=records,
    )


def encode(result):
    return (
        json.dumps(result, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        + "\n"
    ).encode()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("review", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = build(args.workbook, args.review)
    data = encode(result)
    args.output.write_bytes(data)
    print(
        json.dumps(
            dict(
                records=len(result["records"]),
                sourceRecords=result["sourceRecords"],
                bytes=len(data),
                sha256=hashlib.sha256(data).hexdigest(),
            )
        )
    )

#!/usr/bin/env python3
"""The UK freeze guard for the truth scripts (docs/label-photo-ai-uk-v1.md 11.2 c, 11.4, 12.5, test 13).

How the UK truth scripts read a sealed `off-uk-v1` photo: T2 and T3 scripts call `verify()`
before they download or send anything, and `read_sealed()` for each photo. A read is refused unless
the freeze record exists, its SHA-256 is the one the contract records, every file it names still has
its recorded bytes, and the photo is one of its cases, or one of the pinned refill record's, with the
recorded image SHA-256. `truth_index()` is the pinned truth fixture the sealed run and its score need.
`Tools/LabelPhotoE13` (`E13Freeze.swift`) is the same rule for the sealed run (T4);
`tests/test_uk_freeze.py` keeps the shared constants equal. Refusals name no photo path.

Run directly it reports whether the guard is open, and reads no photo:

    python3 Tools/NutritionLabelCaptureEvaluation/uk_freeze.py
"""

from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path
from typing import Any

REPOSITORY = Path(__file__).resolve().parents[2]
SCHEMA_VERSION = "label-photo-uk-freeze-v1"
RECORD_PATH = "Tools/NutritionLabelCaptureEvaluation/frozen-contract-uk-v1.json"
CONTRACT_PATH = "docs/label-photo-ai-uk-v1.md"
PIN_PREFIX = "**Freeze record SHA-256 (recorded by the owner):**"
# Refills (T2) are not known at the freeze, so their hashes have a record and a pin of their own (12.6).
REFILL_SCHEMA_VERSION = "label-photo-uk-refills-v1"
REFILL_PATH = "Tools/NutritionLabelCaptureEvaluation/uk-refills-v1.json"
REFILL_PIN_PREFIX = "**Refill record SHA-256 (recorded by the owner):**"
# The committed form of the truth: hashes, coverage tags and counts (11.3 item 6). T4 needs its pin.
TRUTH_SCHEMA_VERSION = "label-photo-uk-truth-index-v1"
TRUTH_PATH = "Tools/NutritionLabelCaptureEvaluation/fixtures/ground-truth-uk-sealed-v1.json"
TRUTH_PIN_PREFIX = "**Truth fixture SHA-256 (recorded by the owner):**"
UNPINNED = " not recorded"
REFILL_ORDERS = range(61, 101)
REQUIRED_FILES = (
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/ImageIOLabelImagePreparer.swift",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/OpenRouterLabelPhotoRequest.swift",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoReader.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKSource.swift",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/Resources/label-photo-instruction-uk-v1.txt",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/Resources/label-photo-wire-schema-uk-v1.json",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoWireUK.swift",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoWireMappingUK.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKManifest.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKManifestV2.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoAttentionUK.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoServingPolicyUK.swift",
    "Packages/FoodLedgerKit/Sources/NutritionLabelParsing/LabelArithmeticChecksV2.swift",
    "Packages/FoodLedgerKit/Sources/NutritionLabelParsing/LabelDeclineGate.swift",
    "Packages/FoodLedgerKit/Sources/NutritionLabelParsing/PastedLabelConversions.swift",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/OpenRouterLabelPhotoAttempt.swift",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoWireMapping.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoJapanManifest.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoReadSession.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoReading.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoRetryPolicy.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoSpendPolicy.swift",
    "Tools/LabelPhotoE13/Sources/LabelPhotoE13Support/E13Safety.swift",
    "Tools/LabelPhotoE13/Sources/label-photo-e13/main.swift",
    "Tools/NutritionLabelCaptureEvaluation/uk_truth.py",
)
DIGEST = re.compile(r"[0-9a-f]{64}")
ROUTE_TYPES = {"model": str, "endpoint": str, "max_tokens": int, "reasoning_limit": int}


class FreezeRefusal(RuntimeError):
    """The guard is closed."""

    def __init__(self, reason: str) -> None:
        super().__init__(f"UK freeze guard: {reason}; no sealed photo is read")


def _digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _bytes(path: str, repository: Path) -> bytes:
    root = repository.resolve()
    try:
        file = (root / path).resolve()
    except ValueError:  # a path no file can have
        raise FreezeRefusal("a frozen file path leaves the repository") from None
    if path.startswith("/") or any(part in ("", ".", "..") for part in path.split("/")) or root not in file.parents:
        raise FreezeRefusal("a frozen file path leaves the repository")
    try:
        return file.read_bytes()
    except OSError:
        raise FreezeRefusal(f"{path} cannot be read") from None


def _pin_text(contract: bytes, prefix: str, name: str) -> bytes:
    lines = [line for line in contract.split(b"\n") if line.startswith(prefix.encode())]
    if len(lines) != 1:
        raise FreezeRefusal(f"the contract needs exactly one {name} line, found {len(lines)}")
    return lines[0][len(prefix.encode()) :]


def recorded_pin(contract: bytes, prefix: str = PIN_PREFIX, name: str = "freeze") -> str:
    """The SHA-256 the contract records. Compared as bytes, so Python and Swift read the same lines."""
    match = re.fullmatch(rb" `([0-9a-f]{64})`", _pin_text(contract, prefix, f"{name} record"))
    if match is None:
        raise FreezeRefusal(f"the contract records no {name} SHA-256")
    return match.group(1).decode()


def is_pinned(repository: Path, prefix: str, name: str) -> bool:
    return _pin_text(_bytes(CONTRACT_PATH, repository), prefix, f"{name} record").decode(errors="replace") != UNPINNED


def _text_map(value: Any, keys: set[str] | None = None) -> bool:
    return isinstance(value, dict) and all(isinstance(v, str) for v in value.values()) and (keys is None or value.keys() == keys)


def _well_formed(record: dict[str, Any]) -> bool:
    if record.keys() != {"schema_version", "files", "scorer", "route", "bars", "cases"}:
        return False
    route, cases = record["route"], record["cases"]
    return (
        isinstance(record["schema_version"], str)
        and _text_map(record["files"])
        and _text_map(record["bars"])
        and _text_map(record["scorer"], {"path", "sha256"})
        and isinstance(route, dict)
        and route.keys() == ROUTE_TYPES.keys()
        and all(type(route[key]) is kind for key, kind in ROUTE_TYPES.items())
        and isinstance(cases, list)
        and all(_text_map(case, {"id", "image_sha256"}) for case in cases)
    )


def canonical(record: Any) -> bytes:
    """The one byte form a record may have, the same as `E13Freeze.canonical`: sorted keys, no
    spaces, printable ASCII text with no quote or backslash (checked in `load`), a final newline."""
    return (json.dumps(record, sort_keys=True, separators=(",", ":")) + "\n").encode()


def _written(data: bytes) -> dict[str, Any] | None:
    """The object these bytes hold when they are its one written form, else None."""
    try:
        record = json.loads(data)
    except (ValueError, RecursionError):
        return None
    plain = re.fullmatch(rb"[\x20-\x5b\x5d-\x7e]+\n", data) is not None
    return record if plain and isinstance(record, dict) and canonical(record) == data else None


def load(repository: Path = REPOSITORY) -> dict[str, Any]:
    """The recorded, well-formed freeze record, without checking the files it names."""
    pin = recorded_pin(_bytes(CONTRACT_PATH, repository))
    data = _bytes(RECORD_PATH, repository)
    if _digest(data) != pin:
        raise FreezeRefusal("the freeze record is not the one the contract records")
    return parse(data)


def parse(data: bytes) -> dict[str, Any]:
    """The freeze record these bytes hold, or a refusal. `uk_freeze_record.py` checks its own output with it."""
    record = _written(data)
    if record is None or not _well_formed(record):
        raise FreezeRefusal("the freeze record is not in its one written form")
    if record.get("schema_version") != SCHEMA_VERSION:
        raise FreezeRefusal("the freeze record has another schema version")
    if not set(REQUIRED_FILES) <= record["files"].keys():
        raise FreezeRefusal("the freeze record leaves out a required file")
    if not (1 <= record["route"]["max_tokens"] <= 1_000_000 and 0 <= record["route"]["reasoning_limit"] <= 1_000_000):
        raise FreezeRefusal("the freeze record's route limits are out of range")
    if not record["bars"]:
        raise FreezeRefusal("the freeze record has no bars")
    ids = [case["id"] for case in record["cases"]]
    images = [case["image_sha256"] for case in record["cases"]]
    if (
        not ids
        or not all(ids)
        or not all(DIGEST.fullmatch(image) for image in images)
        or len(set(ids)) != len(ids)
        or len(set(images)) != len(images)
    ):
        raise FreezeRefusal("the freeze record's case list is empty, repeated or malformed")
    return record


def verify(repository: Path = REPOSITORY) -> dict[str, Any]:
    """The freeze record with every file it names unchanged; raises `FreezeRefusal` while the guard is closed."""
    record = load(repository)
    for path, expected in [*sorted(record["files"].items()), (record["scorer"]["path"], record["scorer"]["sha256"])]:
        if _digest(_bytes(path, repository)) != expected:
            raise FreezeRefusal(f"{path} has changed since the freeze")
    return record


def _images(cases: list[dict[str, Any]]) -> dict[str, str]:
    return {case["id"]: case["image_sha256"] for case in cases}


def refills(repository: Path = REPOSITORY) -> dict[str, Any]:
    """The pinned refill record, or an empty one while neither the record nor its pin exists.

    Orders are used from 61 upwards with none passed over: each is a refill or listed as unavailable.
    """
    frozen = _images(verify(repository)["cases"])
    contract = _bytes(CONTRACT_PATH, repository)
    unpinned = _pin_text(contract, REFILL_PIN_PREFIX, "refill record") == UNPINNED.encode()
    if unpinned and not (repository / REFILL_PATH).exists():
        return {"cases": [], "unavailable": []}
    data = _bytes(REFILL_PATH, repository)
    if _digest(data) != recorded_pin(contract, REFILL_PIN_PREFIX, "refill"):
        raise FreezeRefusal("the refill record is not the one the contract records")
    record = _written(data)
    if record is None or not _refills_hold(record, frozen, recorded_pin(contract)):
        raise FreezeRefusal("the refill record is malformed or belongs to another freeze")
    return record


def _refills_hold(record: dict[str, Any], frozen: dict[str, str], freeze: str) -> bool:
    if record.keys() != {"schema_version", "freeze_sha256", "cases", "unavailable"} or record["freeze_sha256"] != freeze:
        return False
    cases, missing = record["cases"], record["unavailable"]
    if record["schema_version"] != REFILL_SCHEMA_VERSION or not isinstance(cases, list) or not isinstance(missing, list):
        return False
    if not all(_text_map(c, {"id", "image_sha256", "replaces"}) for c in cases) or not all(isinstance(m, str) for m in missing):
        return False
    ids = [c["id"] for c in cases]
    images = [c["image_sha256"] for c in cases]
    replaced = [c["replaces"] for c in cases]
    used = sorted([*ids, *missing])
    return (
        ids == sorted(ids)
        and used == [f"uk-{order:03d}" for order in REFILL_ORDERS][: len(used)]
        and all(DIGEST.fullmatch(image) for image in images)
        and len({*images, *frozen.values()}) == len(images) + len(frozen)
        and len(set(replaced)) == len(replaced)
        # A refill replaces a frozen case or an earlier refill.
        and all(old in frozen or old in ids[:index] for index, old in enumerate(replaced))
    )


def sealed_cases(repository: Path = REPOSITORY) -> dict[str, str]:
    """Every sealed case, frozen or refill, with its pinned image SHA-256."""
    return _images(verify(repository)["cases"]) | _images(refills(repository)["cases"])


def truth_index(repository: Path = REPOSITORY) -> dict[str, Any]:
    """The pinned truth fixture, over exactly the sealed cases of this freeze (11.3 item 6)."""
    contract = _bytes(CONTRACT_PATH, repository)
    sealed = sealed_cases(repository)
    pin = recorded_pin(contract, TRUTH_PIN_PREFIX, "truth fixture")
    data = _bytes(TRUTH_PATH, repository)
    if _digest(data) != pin:
        raise FreezeRefusal("the truth fixture is not the one the contract records")
    index = _written(data)
    if index is None or index.keys() != {"schema_version", "freeze_sha256", "truth_sha256", "cases"}:
        raise FreezeRefusal("the truth fixture is not in its one written form")
    if index["schema_version"] != TRUTH_SCHEMA_VERSION or index["freeze_sha256"] != recorded_pin(contract):
        raise FreezeRefusal("the truth fixture belongs to another freeze")
    cases = index["cases"]
    if (
        not isinstance(cases, list)
        or not all(isinstance(c, dict) and c.keys() == {"id", "image_sha256", "status", "tags"} for c in cases)
        or len(cases) != len(sealed)
        or _images(cases) != sealed
    ):
        raise FreezeRefusal("the truth fixture does not cover exactly the sealed cases")
    return index


def read_sealed(case_id: str, path: Path, repository: Path = REPOSITORY) -> bytes:
    """One sealed photo's bytes, verified against the freeze or refill record before and after the read."""
    frozen = _images(verify(repository)["cases"])
    if case_id not in frozen:
        frozen = _images(refills(repository)["cases"])
    if case_id not in frozen:
        raise FreezeRefusal("the case is not in the freeze record")
    try:
        data = path.read_bytes()
    except OSError:
        raise FreezeRefusal("the photo cannot be read") from None
    if _digest(data) != frozen[case_id]:
        raise FreezeRefusal("the photo does not have its frozen SHA-256")
    return data


def main() -> int:
    try:
        record = verify()
    except FreezeRefusal as refusal:
        print(refusal)
        return 1
    print(f"UK freeze guard: open for {len(record['cases'])} frozen cases")
    return 0


if __name__ == "__main__":
    sys.exit(main())

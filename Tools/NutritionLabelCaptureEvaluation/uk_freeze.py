#!/usr/bin/env python3
"""The UK freeze guard for the truth scripts (docs/label-photo-ai-uk-v1.md 11.2 c, 11.4, 12.5, test 13).

The only way a Python tool may read a sealed `off-uk-v1` photo: T2 and T3 scripts call `verify()`
before they download or send anything, and `read_sealed()` for each photo. A read is refused unless
the freeze record exists, its SHA-256 is the one the contract records, every file it names still has
its recorded bytes, and the photo is one of its cases with the recorded image SHA-256.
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
REQUIRED_FILES = (
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/Resources/label-photo-instruction-uk-v1.txt",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/Resources/label-photo-wire-schema-uk-v1.json",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoWireUK.swift",
    "Packages/FoodLedgerKit/Sources/FoodLabelPhotoReading/LabelPhotoWireMappingUK.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKManifest.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoUKManifestV2.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoAttentionUK.swift",
    "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoServingPolicyUK.swift",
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
    file = (root / path).resolve()
    if path.startswith("/") or any(part in ("", ".", "..") for part in path.split("/")) or root not in file.parents:
        raise FreezeRefusal("a frozen file path leaves the repository")
    try:
        return file.read_bytes()
    except OSError:
        raise FreezeRefusal(f"{path} cannot be read") from None


def recorded_pin(contract: str) -> str:
    lines = [line for line in contract.splitlines() if line.startswith(PIN_PREFIX)]
    if len(lines) != 1:
        raise FreezeRefusal(f"the contract needs exactly one freeze record line, found {len(lines)}")
    match = re.fullmatch(r"`([0-9a-f]{64})`", lines[0][len(PIN_PREFIX) :].strip())
    if match is None:
        raise FreezeRefusal("the contract records no freeze SHA-256")
    return match.group(1)


def _text_map(value: Any) -> bool:
    return isinstance(value, dict) and all(isinstance(v, str) for v in value.values())


def _well_formed(record: Any) -> bool:
    if not isinstance(record, dict) or not _text_map(record.get("files")) or not _text_map(record.get("bars")):
        return False
    scorer, route, cases = record.get("scorer"), record.get("route"), record.get("cases")
    return (
        isinstance(scorer, dict)
        and _text_map(scorer)
        and {"path", "sha256"} <= scorer.keys()
        and isinstance(route, dict)
        and all(type(route.get(key)) is kind for key, kind in ROUTE_TYPES.items())
        and isinstance(cases, list)
        and all(_text_map(case) and {"id", "image_sha256"} <= case.keys() for case in cases)
    )


def verify(repository: Path = REPOSITORY) -> dict[str, Any]:
    """The verified freeze record; raises `FreezeRefusal` while the guard is closed."""
    pin = recorded_pin(_bytes(CONTRACT_PATH, repository).decode("utf-8", errors="replace"))
    data = _bytes(RECORD_PATH, repository)
    if _digest(data) != pin:
        raise FreezeRefusal("the freeze record is not the one the contract records")
    try:
        record = json.loads(data)
    except ValueError:
        record = None
    if not _well_formed(record):
        raise FreezeRefusal("the freeze record cannot be decoded")
    assert isinstance(record, dict)
    if record.get("schema_version") != SCHEMA_VERSION:
        raise FreezeRefusal("the freeze record has another schema version")
    if not set(REQUIRED_FILES) <= record["files"].keys():
        raise FreezeRefusal("the freeze record leaves out a required file")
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
    for path, expected in [*sorted(record["files"].items()), (record["scorer"]["path"], record["scorer"]["sha256"])]:
        if _digest(_bytes(path, repository)) != expected:
            raise FreezeRefusal(f"{path} has changed since the freeze")
    return record


def read_sealed(case_id: str, path: Path, repository: Path = REPOSITORY) -> bytes:
    """One sealed photo's bytes, verified against the freeze record before and after the read."""
    frozen = {case["id"]: case["image_sha256"] for case in verify(repository)["cases"]}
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

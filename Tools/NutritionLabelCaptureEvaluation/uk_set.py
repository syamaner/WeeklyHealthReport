#!/usr/bin/env python3
"""Where the private `off-uk-v1` photos are, for the UK truth scripts (docs/label-photo-ai-uk-v1.md 12.6).

Lists names, seals and the manifest's refill pool; opens no photo. Errors and output hold counts and
field names only, because the file names and the manifest hold barcodes. Run directly it checks the
layout the scripts expect, before the freeze or any download:

    python3 Tools/NutritionLabelCaptureEvaluation/uk_set.py --set <off-uk-v1>
    python3 Tools/NutritionLabelCaptureEvaluation/uk_set.py --set <off-uk-v1> --write-cases <private cases.json>

`--write-cases` writes the T4 case list for `Tools/LabelPhotoE13`, once the truth fixture is pinned.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import urllib.parse
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import uk_freeze  # noqa: E402
from acquire_off_japan import git_checkout_containing  # noqa: E402

SET_NAME = "off-uk-v1"
SEALED_ORDERS = range(21, 61)
MANIFEST_SHA256_PREFIX = "2075e4e0"  # as section 11.1 records it
IMAGE_HOST = "images.openfoodfacts.org"
PHOTO = re.compile(r"^0*(\d{1,3})-\d+-nutrition_en\.\d+\.jpg$")


class SetProblem(RuntimeError):
    """The set does not have the expected layout, or a path is not private. Names no photo."""


def case_id(order: int) -> str:
    return f"uk-{order:03d}"


def root(path: Path) -> Path:
    folder = path.expanduser().resolve()
    if folder.name != SET_NAME or not folder.is_dir():
        raise SetProblem(f"--set must be the {SET_NAME} folder")
    return folder


def private(path: Path) -> Path:
    """A path outside every git checkout, so nothing private can be committed."""
    resolved = path.expanduser().resolve()
    if git_checkout_containing(resolved) is not None:
        raise SetProblem("a private file must be outside every git checkout")
    return resolved


def photos(folder: Path) -> dict[str, Path]:
    """Case ID to photo path for the sealed photos and any downloaded refills."""
    found: dict[str, Path] = {}
    for name, orders in (("sealed", SEALED_ORDERS), ("refills", uk_freeze.REFILL_ORDERS)):
        for path in sorted((folder / name).glob("*")):
            match = PHOTO.match(path.name)
            if match is None or int(match[1]) not in orders or case_id(int(match[1])) in found or path.is_symlink():
                raise SetProblem(f"a file in {name}/ is not one expected photo")
            found[case_id(int(match[1]))] = path
    return found


def sealed_hashes(folder: Path) -> dict[str, str]:
    """Case ID to image SHA-256 for orders 21 to 60, from `seals.txt` alone: no photo is opened."""
    paths = {path.name: case for case, path in photos(folder).items() if path.parent.name == "sealed"}
    found: dict[str, str] = {}
    for line in (folder / "seals.txt").read_text(encoding="utf-8").splitlines():
        match = re.fullmatch(r"([0-9a-f]{64}) [ *](.+)", line)
        case = paths.get(Path(match[2]).name) if match else None
        if match and case:
            if case in found:
                raise SetProblem("seals.txt lists a sealed photo twice")
            found[case] = match[1]
    if set(found) != {case_id(order) for order in SEALED_ORDERS}:
        raise SetProblem(f"expected {len(SEALED_ORDERS)} sealed photos with a seal each, found {len(found)}")
    return dict(sorted(found.items()))


def manifest(folder: Path) -> tuple[dict[str, Any], str]:
    data = (folder / "manifest-v1.json").read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    if not digest.startswith(MANIFEST_SHA256_PREFIX):
        raise SetProblem("the manifest is not the one section 11.1 records")
    return json.loads(data), digest


def refill_pool(document: dict[str, Any]) -> dict[int, dict[str, str]]:
    """Orders 61 to 100 with the `url` and `file` of each, from any of the manifest's lists."""
    entries = [e for value in document.values() if isinstance(value, list) for e in value if isinstance(e, dict)]
    pool: dict[int, dict[str, str]] = {}
    for entry in entries:
        order = entry.get("order")
        if not isinstance(order, int) or order not in uk_freeze.REFILL_ORDERS:
            continue
        parts = urllib.parse.urlsplit(str(entry.get("url")))
        barcode = str(entry.get("barcode13") or entry.get("barcode") or "")
        name = f"{order:03d}-{barcode.zfill(13)}-nutrition_en.{entry.get('revision')}.jpg"
        if parts.scheme != "https" or parts.netloc != IMAGE_HOST or PHOTO.match(name) is None or order in pool:
            fields = sorted(k for k in entry if re.fullmatch(r"[A-Za-z_][A-Za-z_0-9]*", k))
            raise SetProblem(f"a refill entry has no usable url, barcode and revision (its fields: {', '.join(fields)})")
        pool[order] = {"url": str(entry["url"]), "file": name}
    if set(pool) != set(uk_freeze.REFILL_ORDERS):
        raise SetProblem(f"expected {len(uk_freeze.REFILL_ORDERS)} refill entries in the manifest, found {len(pool)}")
    return pool


def now() -> str:
    return datetime.now(UTC).isoformat(timespec="seconds")


def log_step(log: Path, step: str, by: str, **facts: Any) -> None:
    """Appends who ran a step, and when, to the private collection log (11.2 e)."""
    with private(log).open("a", encoding="utf-8") as handle:
        handle.write(json.dumps({"at": now(), "step": step, "by": by, **facts}, sort_keys=True) + "\n")


def main(argv: list[str] | None = None, repository: Path = uk_freeze.REPOSITORY) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--set", type=Path, required=True)
    parser.add_argument("--write-cases", type=Path, help="a new private file for the T4 case list")
    args = parser.parse_args(argv)
    try:
        folder = root(args.set)
        if args.write_cases is None:
            document, _ = manifest(folder)
            print(f"{len(sealed_hashes(folder))} sealed photos with seals, {len(refill_pool(document))} refill entries; no photo opened")
            return 0
        cases, paths = uk_freeze.truth_index(repository)["cases"], photos(folder)
        if {c["id"] for c in cases} != set(paths):
            raise SetProblem("the photos on disk are not exactly the pinned cases")
        rows = [{"id": c["id"], "split": "sealed", "path": str(paths[c["id"]]), "sha256": c["image_sha256"]} for c in cases]
        with private(args.write_cases).open("x", encoding="utf-8") as handle:
            handle.write(json.dumps(rows, indent=1) + "\n")
        print(f"{len(rows)} cases written")
        return 0
    except (SetProblem, uk_freeze.FreezeRefusal) as problem:
        print(problem, file=sys.stderr)
    except (OSError, ValueError) as error:
        print(f"the set could not be read ({type(error).__name__})", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Select, pin and download Open Food Facts Japan `nutrition_ja` photos for the J4 development check.

docs/label-photo-ai-japan-v1.md J4 and section 11 (J2): about 20 public Open Food Facts Japan
label photos read through the approved route with the Japan instruction, reported case by case
with no pass bar. Downloading them needs the owner's yes; this script makes no request until it
is run. The selection rule mirrors `acquire_off_taiwan.py` and is covered by unit tests:

1. Search-a-licious query `countries:"en:japan"` (the index renamed `countries_tags`; checked
   2 December 2026), every page up to the index's 10,000-hit window (100 pages of 100).
2. Keep products whose `images` include the key `nutrition_ja`.
3. Sort by SHA-256 of the UTF-8 13-digit barcode (`code.zfill(13)`).
4. Take the first 20, all development. There is no sealed set in J2.

Downloads go to a new, empty directory outside any git checkout. Every photo is held in memory
until the whole batch is known to be within the 15,000,000 byte bound; past it nothing is
written. Image bytes are untrusted data: they are hashed and written, never decoded, opened or
executed here. The manifest holds identities, hashes, source URLs and attribution (CC BY-SA 3.0),
never image bytes; the case list is the one `Tools/LabelPhotoE13 --format japan` reads.

    python3 Tools/NutritionLabelCaptureEvaluation/acquire_off_japan.py --out <new empty dir outside any checkout>
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.parse
from collections.abc import Callable, Iterable
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import acquire_off_taiwan as off  # noqa: E402

SEARCH_URL = off.SEARCH_URL
QUERY = 'countries:"en:japan"'
MAX_PAGES = 100  # Search-a-licious returns at most 10,000 hits; page 101 of 100 is a 422.
IMAGE_KEY = "nutrition_ja"
IMAGE_BASE = off.IMAGE_BASE
USER_AGENT = off.USER_AGENT
PAGE_SIZE = off.PAGE_SIZE
SELECTED = 20
APPROVED_MAX_BYTES = 15_000_000
LICENCE = off.LICENCE
LICENCE_URL = off.LICENCE_URL
SOURCE_TERMS_URL = off.SOURCE_TERMS_URL
SPLIT = "development"
MANIFEST_NAME = "off-japan-manifest-v1.json"
CASES_NAME = "e13-japan-cases.json"
PHOTO_FOLDER = "development"


def candidate_from_hit(hit: dict[str, Any]) -> dict[str, Any] | None:
    images = hit.get("images") or {}
    selected = images.get(IMAGE_KEY)
    uploaded = images
    # Search-a-licious (checked 2 December 2026) nests selections as
    # images.selected.nutrition.ja and raw uploads as images.uploaded[imgid].
    nested = images.get("selected")
    if not isinstance(selected, dict) and isinstance(nested, dict):
        nutrition = nested.get("nutrition")
        selected = nutrition.get("ja") if isinstance(nutrition, dict) else None
        raw_uploads = images.get("uploaded")
        uploaded = raw_uploads if isinstance(raw_uploads, dict) else {}
    if not isinstance(selected, dict) or "rev" not in selected:
        return None
    code = str(hit.get("code", ""))
    if not code.isdigit() or len(code) > 13:
        return None
    rev = str(selected["rev"])
    if not rev.isdigit():
        return None
    imgid = str(selected.get("imgid", ""))
    raw = uploaded.get(imgid) if imgid else None
    uploader = raw.get("uploader") if isinstance(raw, dict) else None
    return {
        "barcode": code,
        "barcode13": off.barcode13(code),
        "order_key_sha256": off.order_key(code),
        "image_key": IMAGE_KEY,
        "revision": rev,
        "raw_image_id": imgid or None,
        "uploader": uploader or "unknown",
        "url": f"{IMAGE_BASE}{off.image_path(code)}/{IMAGE_KEY}.{rev}.full.jpg",
    }


def rank(hits: Iterable[dict[str, Any]]) -> list[dict[str, Any]]:
    """Every eligible product once, in hash order, numbered from 1."""
    seen: dict[str, dict[str, Any]] = {}
    for hit in hits:
        candidate = candidate_from_hit(hit)
        if candidate and candidate["barcode13"] not in seen:
            seen[candidate["barcode13"]] = candidate
    ordered = sorted(seen.values(), key=lambda item: item["order_key_sha256"])
    for index, item in enumerate(ordered):
        item["order"] = index + 1
    return ordered


def select(hits: Iterable[dict[str, Any]], count: int = SELECTED) -> list[dict[str, Any]]:
    chosen = rank(hits)[:count]
    for item in chosen:
        item["split"] = SPLIT
    return chosen


def file_name(item: dict[str, Any]) -> str:
    return f"{item['order']:02d}-{item['barcode13']}-{IMAGE_KEY}.{item['revision']}.jpg"


def attribution(item: dict[str, Any]) -> str:
    return (
        f"Nutrition label photo of product {item['barcode']} by Open Food Facts contributor "
        f"{item['uploader']}, {LICENCE} ({LICENCE_URL}), from Open Food Facts ({item['url']})."
    )


class SizeRefused(Exception):
    """The batch would exceed the approved byte bound; nothing has been written."""


def fetch_batch(
    chosen: list[dict[str, Any]], download: Callable[[str], bytes], max_bytes: int = APPROVED_MAX_BYTES, pause: float = 0.5
) -> list[bytes]:
    """Every photo's bytes, in order, held in memory. Raises `SizeRefused` as soon as the running
    total passes `max_bytes`, before anything is written."""
    total = 0
    batch: list[bytes] = []
    for item in chosen:
        data = download(item["url"])
        total += len(data)
        if total > max_bytes:
            raise SizeRefused(f"cumulative size {total} exceeds the approved {max_bytes} bytes at order {item['order']}; nothing written")
        batch.append(data)
        time.sleep(pause)
    return batch


def write_batch(out: Path, chosen: list[dict[str, Any]], batch: list[bytes]) -> list[dict[str, Any]]:
    """Writes the photos and returns the E13 case list. Never decodes the bytes."""
    folder = out / PHOTO_FOLDER
    folder.mkdir(parents=True)
    cases: list[dict[str, Any]] = []
    for item, data in zip(chosen, batch, strict=True):
        item["bytes"] = len(data)
        item["sha256"] = hashlib.sha256(data).hexdigest()
        item["attribution"] = attribution(item)
        target = folder / file_name(item)
        target.write_bytes(data)
        cases.append(
            {
                "id": f"off-japan:{item['barcode13']}:{IMAGE_KEY}.{item['revision']}",
                "split": item["split"],
                "path": str(target),
                "sha256": item["sha256"],
            }
        )
    return cases


def manifest(chosen: list[dict[str, Any]], eligible: int, search_count: Any, acquired_at: str) -> dict[str, Any]:
    return {
        "schema_version": "off-japan-photo-manifest-v1",
        "acquired_at": acquired_at,
        "purpose": "docs/label-photo-ai-japan-v1.md J4 development check (no pass bar, no sealed set).",
        "selection_rule": {
            "query": QUERY,
            "endpoint": SEARCH_URL,
            "image_key": IMAGE_KEY,
            "order": "ascending SHA-256 of the UTF-8 13-digit barcode (code zero-padded to 13)",
            "selected": SELECTED,
            "development": f"orders 1 to {SELECTED}",
            "eligible_products_on_day": eligible,
            "search_result_count_on_day": search_count,
        },
        "licence": LICENCE,
        "licence_url": LICENCE_URL,
        "source_terms_url": SOURCE_TERMS_URL,
        "storage": "Image bytes are kept outside the repository; none are committed.",
        "approved_max_bytes": APPROVED_MAX_BYTES,
        "total_bytes": sum(int(item["bytes"]) for item in chosen),
        "photos": chosen,
    }


def git_checkout_containing(path: Path) -> str | None:
    """Why `path` may be inside a git checkout, or None only when all three checks say it is not.

    Starts at the nearest existing directory (the path itself when it is one, else its parent,
    walking up past parts that do not exist yet). Three independent checks, any of which refuses:
    a walk up from there looking for a `.git` entry (file or folder); `git rev-parse` with the
    caller's environment unchanged (so an exported GIT_DIR with `core.worktree` is honoured); and
    `git rev-parse` with every `GIT_*` variable removed (so a bogus GIT_DIR cannot hide the
    checkout). Both probes run in the C locale. Fails closed: the checkout's top when one is found,
    and a description of the error when git cannot be run or fails for any reason other than "not
    a git repository"."""
    probe_at = path
    while not probe_at.exists() and probe_at != probe_at.parent:
        probe_at = probe_at.parent
    if not probe_at.is_dir():
        probe_at = probe_at.parent
    for folder in [probe_at, *probe_at.parents]:
        if os.path.lexists(folder / ".git"):
            return str(folder)
    unchanged = {**os.environ, "LC_ALL": "C"}
    stripped = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")} | {"LC_ALL": "C"}
    for name, environment in [("the caller's environment", unchanged), ("an environment without GIT_* variables", stripped)]:
        try:
            probe = subprocess.run(
                ["git", "-C", str(probe_at), "rev-parse", "--show-toplevel"], capture_output=True, text=True, env=environment
            )
        except OSError as error:
            return f"git could not be run to check {probe_at}: {error}"
        if probe.returncode == 0:
            return probe.stdout.strip() or f"git reported a checkout at {probe_at} with {name}"
        if "not a git repository" not in probe.stderr:
            return f"git could not check {probe_at} with {name}: {probe.stderr.strip() or f'exit {probe.returncode}'}"
    return None


def fetch_all_hits(
    fetch: Callable[[str], dict[str, Any]] = off.fetch_json, pause: float = 2.0
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    hits: list[dict[str, Any]] = []
    pages: list[dict[str, Any]] = []
    page = 1
    while True:
        query = urllib.parse.urlencode({"q": QUERY, "page": page, "page_size": PAGE_SIZE, "fields": "code,images"})
        url = f"{SEARCH_URL}?{query}"
        payload = fetch(url)
        page_hits = payload.get("hits") or []
        hits.extend(page_hits)
        pages.append({"page": page, "url": url, "hits": len(page_hits), "count": payload.get("count")})
        if page >= min(int(payload.get("page_count") or 0), MAX_PAGES) or not page_hits:
            return hits, pages
        page += 1
        time.sleep(pause)


def acquire(
    out: Path,
    fetch: Callable[[str], dict[str, Any]] = off.fetch_json,
    download: Callable[[str], bytes] = off.download,
    max_bytes: int = APPROVED_MAX_BYTES,
    pause: float = 2.0,
    now: Callable[[], str] = lambda: datetime.now(UTC).replace(microsecond=0).isoformat(),
) -> int:
    out = out.expanduser().resolve()
    if out.exists() and any(out.iterdir()):
        print(f"refusing non-empty output directory {out}", file=sys.stderr)
        return 2
    checkout = git_checkout_containing(out)
    if checkout is not None:
        print(f"refusing output inside a git checkout: {checkout}", file=sys.stderr)
        return 2
    hits, pages = fetch_all_hits(fetch, pause=pause)
    chosen = select(hits)
    if len(chosen) != SELECTED:
        print(f"only {len(chosen)} eligible products; nothing downloaded", file=sys.stderr)
        return 3
    try:
        batch = fetch_batch(chosen, download, max_bytes=max_bytes, pause=pause / 4)
    except SizeRefused as refused:
        print(str(refused), file=sys.stderr)
        return 5
    out.mkdir(parents=True, exist_ok=True)
    cases = write_batch(out, chosen, batch)
    eligible = len(rank(hits))
    record = manifest(chosen, eligible, pages[0]["count"] if pages else None, now())
    (out / MANIFEST_NAME).write_text(json.dumps(record, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    (out / CASES_NAME).write_text(json.dumps(cases, indent=1) + "\n", encoding="utf-8")
    (out / "search-pages.json").write_text(json.dumps(pages, indent=2) + "\n", encoding="utf-8")
    print(f"downloaded {len(chosen)} photos, {record['total_bytes']} bytes; cases in {out / CASES_NAME}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, required=True, help="new, empty directory outside any git checkout")
    args = parser.parse_args(argv)
    return acquire(args.out)


if __name__ == "__main__":
    sys.exit(main())

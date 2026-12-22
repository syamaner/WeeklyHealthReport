#!/usr/bin/env python3
"""Download the UK refill photos (T2, docs/label-photo-ai-uk-v1.md sections 8, 11.3 item 4 and 12.6).

Run only on the owner's yes for T2. It replaces the exclusions the private truth records, never one
seen in a route output, with orders 61 to 100 in order, from images.openfoodfacts.org: plain keyless
GETs that follow no redirect, at most 15,000,000 bytes over all rounds. Photos go read-only into the
set's `refills/` folder and are never opened here beyond the JPEG header; the committed
`uk-refills-v1.json` holds case IDs and image SHA-256 values. The owner then records that file's
SHA-256 in section 11.4, and until then the guard refuses the refills. Prints counts only.

    python3 Tools/NutritionLabelCaptureEvaluation/uk_refills.py --set <off-uk-v1> --truth <private truth> \\
        --log <private log> --by owner
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
import time
import urllib.error
import urllib.request
from collections.abc import Callable
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import uk_freeze  # noqa: E402
import uk_set  # noqa: E402
import uk_truth  # noqa: E402
from openrouter_client import OPENER, RETRYABLE_STATUSES, parse_retry_after  # noqa: E402

MAX_BYTES = 15_000_000
USER_AGENT = "WeeklyHealthReport-label-evaluation/1.0"
ATTEMPTS = 4
MAX_WAIT = 120.0


class Unavailable(RuntimeError):
    """Open Food Facts no longer serves this photo (404 or 410)."""


def download(url: str, limit: int, sleep: Callable[[float], None] = time.sleep, opener: Any = OPENER) -> bytes:
    """One photo of at most `limit` bytes, retried on a transient failure with backoff and `Retry-After`."""
    for attempt in range(1, ATTEMPTS + 1):
        wait = 0.0
        try:
            with opener.open(urllib.request.Request(url, headers={"User-Agent": USER_AGENT}), timeout=60) as response:
                data = response.read(limit + 1)
            if len(data) > limit:
                raise uk_set.SetProblem("the refills would pass the approved 15,000,000 bytes; nothing kept")
            if not data.startswith(b"\xff\xd8\xff"):
                raise uk_set.SetProblem("a refill is not a JPEG; nothing kept")
            return data
        except urllib.error.HTTPError as error:
            if error.code in (404, 410):
                raise Unavailable from None
            if error.code not in RETRYABLE_STATUSES:
                raise uk_set.SetProblem(f"a refill download failed (HTTP {error.code}); nothing kept") from None
            wait = parse_retry_after(error.headers.get("Retry-After"), datetime.now(UTC)) or 0.0
        except (urllib.error.URLError, TimeoutError, OSError):
            pass
        wait = max(wait, 2.0**attempt)
        if attempt == ATTEMPTS or wait > MAX_WAIT:
            break
        sleep(wait)
    raise uk_set.SetProblem("a refill download kept failing; nothing kept")


def to_replace(cases: list[dict[str, Any]], sealed: dict[str, str], refills: list[dict[str, str]]) -> list[str]:
    """The excluded cases with no refill yet, in order. The truth must cover every sealed case so far."""
    if any(uk_truth.problems(c) for c in cases) or {c["id"]: c["image_sha256"] for c in cases} != sealed or len(cases) != len(sealed):
        raise uk_set.SetProblem("the truth does not cover exactly the sealed cases")
    done = {c["replaces"] for c in refills}
    return sorted(c["id"] for c in cases if c["status"] == "excluded" and c["id"] not in done)


def main(
    argv: list[str] | None = None,
    repository: Path = uk_freeze.REPOSITORY,
    fetch: Callable[[str, int], bytes] = download,
    pause: float = 1.0,
) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--set", type=Path, required=True)
    parser.add_argument("--truth", type=Path, required=True, help="the private truth file uk_review.py wrote")
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--by", required=True, help="who runs this step: owner, or which agent session")
    args = parser.parse_args(argv)
    try:
        uk_freeze.verify(repository)
        record = uk_freeze.refills(repository)
        folder = uk_set.root(args.set)
        uk_set.private(args.log)
        truth = json.loads(uk_set.private(args.truth).read_bytes())
        freeze = uk_freeze.recorded_pin((repository / uk_freeze.CONTRACT_PATH).read_bytes())
        if truth.get("schema_version") != uk_truth.SCHEMA_VERSION or truth.get("freeze_sha256") != freeze:
            raise uk_set.SetProblem("the truth belongs to another freeze")
        wanted = to_replace(truth["cases"], uk_freeze.sealed_cases(repository), record["cases"])
        if not wanted:
            print("no exclusion needs a refill; nothing downloaded")
            return 0
        document, manifest = uk_set.manifest(folder)
        pool = uk_set.refill_pool(document)
        spent = sum(path.stat().st_size for path in (folder / "refills").glob("*"))
        seen = set(uk_freeze.sealed_cases(repository).values())
        cases, missing = list(record["cases"]), list(record["unavailable"])
        orders = iter(range(uk_freeze.REFILL_ORDERS.start + len(cases) + len(missing), uk_freeze.REFILL_ORDERS.stop))
        kept: list[tuple[str, bytes]] = []
        for old in wanted:
            for order in orders:
                try:
                    data = fetch(pool[order]["url"], MAX_BYTES - spent)
                except Unavailable:
                    missing.append(uk_set.case_id(order))
                    continue
                digest = hashlib.sha256(data).hexdigest()
                if digest in seen:
                    raise uk_set.SetProblem("a refill repeats a sealed photo; nothing kept")
                seen.add(digest)
                spent += len(data)
                kept.append((pool[order]["file"], data))
                cases.append({"id": uk_set.case_id(order), "image_sha256": digest, "replaces": old})
                time.sleep(pause)
                break
            else:
                raise uk_set.SetProblem("the refill pool is used up; nothing kept")
        written = uk_freeze.canonical(
            {"schema_version": uk_freeze.REFILL_SCHEMA_VERSION, "freeze_sha256": freeze, "cases": cases, "unavailable": missing}
        )
        target = folder / "refills"
        target.mkdir(exist_ok=True)
        target.chmod(0o755)
        for name, data in kept:
            with (target / name).open("xb") as handle:
                handle.write(data)
            (target / name).chmod(0o444)
        target.chmod(0o555)
        (repository / uk_freeze.REFILL_PATH).write_bytes(written)
        digest = hashlib.sha256(written).hexdigest()
        uk_set.log_step(args.log, "T2 refills", args.by, downloaded=len(kept), refills_sha256=digest, manifest_sha256=manifest)
    except (uk_set.SetProblem, uk_freeze.FreezeRefusal) as problem:
        print(problem, file=sys.stderr)
        return 1
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        print(f"T2 stopped ({type(error).__name__})", file=sys.stderr)
        return 1
    print(f"{len(kept)} refills downloaded, {len(missing)} unavailable, {spent} bytes in all")
    print(f"owner: record this as the refill record in section 11.4: `{digest}`")
    return 0


if __name__ == "__main__":
    sys.exit(main())

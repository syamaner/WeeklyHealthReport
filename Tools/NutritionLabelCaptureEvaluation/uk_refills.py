#!/usr/bin/env python3
"""Download the UK refill photos (T2, docs/label-photo-ai-uk-v1.md sections 8, 11.3 item 4 and 12.6).

Run only on the owner's yes for T2. It replaces the exclusions the private truth records, never one
seen in a route output, with orders 61 to 100 in order, from images.openfoodfacts.org: plain keyless
GETs that follow no redirect, at most 15,000,000 bytes over all rounds, failed attempts included
(counted in the set's `refill-bytes.jsonl`). When a download fails, or the pool or the bytes run out,
the refills so far are kept. Photos go read-only into the set's `refills/` folder and are never opened
here beyond the JPEG markers; the committed
`uk-refills-v1.json` holds case IDs and image SHA-256 values. The owner then records that file's
SHA-256 in section 11.4, and until then the guard refuses the refills. Prints counts only.

    python3 Tools/NutritionLabelCaptureEvaluation/uk_refills.py --set <off-uk-v1> --truth <private truth> \\
        --log <private log> --by owner
"""

from __future__ import annotations

import argparse
import hashlib
import http.client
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
JPEG, END = b"\xff\xd8\xff", b"\xff\xd9"
BYTES = "refill-bytes.jsonl"


class Unavailable(RuntimeError):
    """Open Food Facts no longer serves this photo (404 or 410), or serves no JPEG."""


class OverLimit(RuntimeError):
    """The next photo would pass the approved bytes."""


def _read(response: Any, limit: int, count: Callable[[int], None]) -> bytes:
    """The body, at most one chunk past `limit`; every byte received is counted, also when it breaks off."""
    data = b""
    try:
        while len(data) <= limit and (chunk := response.read(min(65_536, limit + 1 - len(data)))):
            data += chunk
    finally:
        count(len(data))
    if len(data) > limit:
        raise OverLimit
    declared = response.headers.get("Content-Length")
    if (declared is not None and len(data) != int(declared)) or (data.startswith(JPEG) and END not in data):
        raise OSError("cut short")  # http.client returns a short body without an error
    return data


def download(
    url: str, limit: int, count: Callable[[int], None], sleep: Callable[[float], None] = time.sleep, opener: Any = OPENER
) -> bytes:
    """One photo of at most `limit` bytes, retried on a transient failure with backoff and `Retry-After`."""
    left = limit

    def counted(size: int) -> None:
        nonlocal left
        left -= size
        count(size)

    for attempt in range(1, ATTEMPTS + 1):
        if left <= 0:
            raise OverLimit
        wait = 0.0
        try:
            with opener.open(urllib.request.Request(url, headers={"User-Agent": USER_AGENT}), timeout=60) as response:
                data = _read(response, left, counted)
            if not data.startswith(JPEG):
                raise Unavailable
            return data
        except urllib.error.HTTPError as error:
            if error.code in (404, 410):
                raise Unavailable from None
            if error.code not in RETRYABLE_STATUSES:
                raise uk_set.SetProblem(f"a refill download failed (HTTP {error.code})") from None
            wait = parse_retry_after(error.headers.get("Retry-After"), datetime.now(UTC)) or 0.0
        except (OSError, http.client.HTTPException):
            pass
        wait = max(wait, 2.0**attempt)
        if attempt == ATTEMPTS or wait > MAX_WAIT:
            break
        sleep(wait)
    raise uk_set.SetProblem("a refill download kept failing")


def to_replace(cases: list[dict[str, Any]], sealed: dict[str, str], refills: list[dict[str, str]]) -> list[str]:
    """The excluded cases with no refill yet, in order. The truth must cover every sealed case so far."""
    if any(uk_truth.problems(c) for c in cases) or {c["id"]: c["image_sha256"] for c in cases} != sealed or len(cases) != len(sealed):
        raise uk_set.SetProblem("the truth does not cover exactly the sealed cases")
    done = {c["replaces"] for c in refills}
    return sorted(c["id"] for c in cases if c["status"] == "excluded" and c["id"] not in done)


def main(
    argv: list[str] | None = None,
    repository: Path = uk_freeze.REPOSITORY,
    fetch: Callable[[str, int, Callable[[int], None]], bytes] = download,
    pause: float = 1.0,
) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--set", type=Path, required=True)
    parser.add_argument("--truth", type=Path, required=True, help="the private truth file uk_review.py wrote")
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--by", required=True, help="the owner: no agent session downloads a refill (T2)")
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
        uk_set.log_step(args.log, "T2 start", args.by, wanted=len(wanted), manifest_sha256=manifest)
        ledger = folder / BYTES
        spent = sum(json.loads(line)["bytes"] for line in ledger.read_text(encoding="utf-8").splitlines()) if ledger.exists() else 0

        def count(size: int) -> None:
            nonlocal spent
            spent += size
            with ledger.open("a", encoding="utf-8") as handle:
                handle.write(json.dumps({"at": uk_set.now(), "bytes": size}) + "\n")

        seen = set(uk_freeze.sealed_cases(repository).values())
        cases, missing = list(record["cases"]), list(record["unavailable"])
        orders = iter(range(uk_freeze.REFILL_ORDERS.start + len(cases) + len(missing), uk_freeze.REFILL_ORDERS.stop))
        kept: list[tuple[str, bytes]] = []
        waiting, ended = list(wanted), ""
        while waiting and not ended:
            order = next(orders, None)
            if order is None:
                ended = "the refill pool is used up"
                break
            try:
                data = fetch(pool[order]["url"], MAX_BYTES - spent, count)
            except Unavailable:
                missing.append(uk_set.case_id(order))
            except uk_set.SetProblem as problem:
                ended = str(problem)
            except OverLimit:
                ended = "the next refill would pass the approved 15,000,000 bytes"
            else:
                digest = hashlib.sha256(data).hexdigest()
                if digest in seen:  # the same photo again adds nothing: passed over like an unavailable one
                    missing.append(uk_set.case_id(order))
                    continue
                seen.add(digest)
                kept.append((pool[order]["file"], data))
                cases.append({"id": uk_set.case_id(order), "image_sha256": digest, "replaces": waiting.pop(0)})
                time.sleep(pause)
        if len(cases) + len(missing) == len(record["cases"]) + len(record["unavailable"]):
            raise uk_set.SetProblem(f"{ended}; nothing changed")
        written = uk_freeze.canonical(
            {"schema_version": uk_freeze.REFILL_SCHEMA_VERSION, "freeze_sha256": freeze, "cases": cases, "unavailable": missing}
        )
        target = folder / "refills"
        target.mkdir(exist_ok=True)
        target.chmod(0o755)
        for name, data in kept:
            if (target / name).exists():  # left by a run that stopped before its record
                if (target / name).read_bytes() != data:
                    raise uk_set.SetProblem("a refill already there has other bytes")
                continue
            part = folder / "refill.part"
            part.write_bytes(data)
            part.replace(target / name)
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
    print(f"{len(kept)} refills downloaded, {len(missing)} unavailable or repeated, {spent} bytes in all")
    if ended:
        print(f"{len(waiting)} exclusion(s) still have no refill: {ended}")
    print(f"owner: record this as the refill record in section 11.4: `{digest}`")
    return 0


if __name__ == "__main__":
    sys.exit(main())

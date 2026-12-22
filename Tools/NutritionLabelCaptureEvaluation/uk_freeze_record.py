#!/usr/bin/env python3
"""Write the UK freeze record (docs/label-photo-ai-uk-v1.md 11.4, 12.6), once, before any unsealing.

Records the SHA-256 of every required file, the scorer, the current route, the bars and the 40 sealed
cases. Case hashes come from the set's `seals.txt`, so no photo is opened. It refuses if a record
exists or a frozen file has uncommitted changes, and it does not record its own digest: the owner
replaces "not recorded" in section 11.4 with it, and both land in one commit.

    python3 Tools/NutritionLabelCaptureEvaluation/uk_freeze_record.py --set <off-uk-v1> --log <private log> --by owner
"""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import uk_freeze  # noqa: E402
import uk_score  # noqa: E402
import uk_set  # noqa: E402

SCORER = "Tools/NutritionLabelCaptureEvaluation/uk_score.py"
ROUTE_SOURCE = "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoSource.swift"
SPEND_SOURCE = "Packages/FoodLedgerKit/Sources/FoodLedgerApplication/LabelPhotoSpendPolicy.swift"


def _one(pattern: str, text: str) -> str:
    found = re.findall(pattern, text, re.DOTALL)
    if len(found) != 1:
        raise uk_set.SetProblem("the current route could not be read from the app's source")
    return found[0]


def current_route(repository: Path) -> dict[str, Any]:
    """The app's current label photo route, read from its source. `E13Freeze.admit` compares it with
    the compiled one before the sealed run."""
    source = (repository / ROUTE_SOURCE).read_text(encoding="utf-8")
    name = _one(r"public static let current = (\w+)", source)
    route = _one(rf"public static let {name} = Route\((.*?)\)", source)
    limit = _one(r"public static let reasoningLimit = ([0-9_]+)", (repository / SPEND_SOURCE).read_text(encoding="utf-8"))
    return {
        "model": _one(r'model: "([^"]+)"', route),
        "endpoint": _one(r'endpoint: "([^"]+)"', route),
        "max_tokens": int(_one(r"maxOutputTokens: ([0-9_]+)", route)),
        "reasoning_limit": int(limit),
    }


def build(repository: Path, cases: dict[str, str]) -> bytes:
    def digest(path: str) -> str:
        return hashlib.sha256((repository / path).read_bytes()).hexdigest()

    data = uk_freeze.canonical(
        {
            "schema_version": uk_freeze.SCHEMA_VERSION,
            "files": {path: digest(path) for path in uk_freeze.REQUIRED_FILES},
            "scorer": {"path": SCORER, "sha256": digest(SCORER)},
            "route": current_route(repository),
            "bars": uk_score.BARS,
            "cases": [{"id": case, "image_sha256": image} for case, image in cases.items()],
        }
    )
    uk_freeze.parse(data)
    return data


def uncommitted(repository: Path) -> bool:
    status = ["git", "-C", str(repository), "status", "--porcelain", "--", *uk_freeze.REQUIRED_FILES, SCORER, ROUTE_SOURCE, SPEND_SOURCE]
    return bool(subprocess.run(status, capture_output=True, text=True, check=True).stdout.strip())


def main(argv: list[str] | None = None, repository: Path = uk_freeze.REPOSITORY) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--set", type=Path, required=True)
    parser.add_argument("--log", type=Path, required=True, help="the private collection log")
    parser.add_argument("--by", required=True, help="who runs this step: owner, or which agent session")
    args = parser.parse_args(argv)
    target = repository / uk_freeze.RECORD_PATH
    try:
        if target.exists():
            raise uk_set.SetProblem("a freeze record exists; a new freeze after truth exists spends the sealed set (11.4)")
        if uncommitted(repository):
            raise uk_set.SetProblem("a file to freeze has uncommitted changes")
        folder = uk_set.root(args.set)
        uk_set.private(args.log)
        _, manifest = uk_set.manifest(folder)
        data = build(repository, uk_set.sealed_hashes(folder))
        digest = hashlib.sha256(data).hexdigest()
        uk_set.log_step(args.log, "freeze", args.by, freeze_sha256=digest, manifest_sha256=manifest)
        target.write_bytes(data)
    except (uk_set.SetProblem, uk_freeze.FreezeRefusal) as problem:
        print(problem, file=sys.stderr)
        return 1
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"nothing frozen ({type(error).__name__})", file=sys.stderr)
        return 1
    print(f"written: {uk_freeze.RECORD_PATH}\nowner: record this in section 11.4, in the same commit: `{digest}`")
    return 0


if __name__ == "__main__":
    sys.exit(main())

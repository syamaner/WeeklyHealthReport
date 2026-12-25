#!/usr/bin/env python3
"""The owner's check of the UK sealed truth (pass 2; docs/label-photo-ai-uk-v1.md 11.3 items 3 to 6, 12.6).

    python3 Tools/NutritionLabelCaptureEvaluation/uk_review.py page --set <off-uk-v1> --drafts <T3 folder> \\
        --out <private review.html> --log <private log> --by owner [--answers <saved answers>]
    python3 Tools/NutritionLabelCaptureEvaluation/uk_review.py truth --answers <saved answers> --out <private truth.json> \\
        --log <private log> --by owner

`page` writes one local page: each sealed photo, checked against the guard, beside its draft or an empty
table. The page makes no network request. No agent opens it, the answers or the truth file (11.2 d).

`truth` is run by the owner, as it names the rows to look at again. It accepts a case only when every place
on it was ticked and confirmed at least 24 hours after its last change, and writes the private truth. Once
every exclusion has its refill (T2) it also writes the committed fixture, which holds hashes, statuses and
coverage tags only; the owner then records its SHA-256 in section 11.3, which the sealed run and its score
need. Prints counts, case IDs and the numbers of the rows to look at again, never a value.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import secrets
import sys
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import uk_freeze  # noqa: E402
import uk_set  # noqa: E402
import uk_truth  # noqa: E402

ANSWERS_SCHEMA = "label-photo-uk-truth-answers-v1"
TEMPLATE = HERE / "uk_review.html"
WAIT = timedelta(hours=24)


def places(case: dict[str, Any]) -> list[str]:
    """Every place the owner compares with the photo, blank cells included, as the page lists them."""
    if case["status"] != "usable":
        return ["decision"]
    ids = [h["header_id"] for h in case["headers"]]
    cells = [place for i in range(len(case["rows"])) for place in (f"row:{i}", *(f"cell:{i}:{column}" for column in ids))]
    return ["decision", "serving_size", "servings_per_pack", *(f"header:{column}" for column in ids), *cells]


def checked(answer: Any, case_id: str, image: str, now: datetime) -> tuple[dict[str, Any] | None, str]:
    """The confirmed truth case, or None with why it is not ready."""
    try:
        case = {**answer["case"]}
        if case["status"] != "usable":  # the page keeps the draft's table until the decision is final
            case.update(serving_size_text="", servings_per_pack_text="", headers=[], rows=[])
        if uk_truth.problems(case):
            return None, "; ".join(uk_truth.problems(case))
        if (case["id"], case["image_sha256"]) != (case_id, image):
            return None, "it belongs to another photo"
        if not answer["checked_at"] or set(answer["ticks"]) != set(places(case)):
            return None, "not every place is ticked and confirmed"
        confirmed = datetime.fromisoformat(answer["checked_at"])
        if confirmed > now or (answer["edited_at"] and confirmed - datetime.fromisoformat(answer["edited_at"]) < WAIT):
            return None, "it was not confirmed at least 24 hours after its last change"
        return case, ""
    except (KeyError, TypeError, ValueError):
        return None, "its answer is malformed"


def index(truth_sha256: str, freeze: str, cases: list[dict[str, Any]]) -> bytes:
    """The committed fixture: hashes, statuses and tags, no value."""
    rows = [{"id": c["id"], "image_sha256": c["image_sha256"], "status": c["status"], "tags": uk_truth.tags(c)} for c in cases]
    record = {"schema_version": uk_freeze.TRUTH_SCHEMA_VERSION, "freeze_sha256": freeze, "truth_sha256": truth_sha256, "cases": rows}
    return uk_freeze.canonical(record)


def page(args: argparse.Namespace, repository: Path) -> None:
    sealed = uk_freeze.sealed_cases(repository)
    photos, out = uk_set.photos(uk_set.root(args.set)), uk_set.private(args.out)
    freeze = uk_freeze.recorded_pin((repository / uk_freeze.CONTRACT_PATH).read_bytes())
    answers = _answers(args.answers, freeze) if args.answers else {}
    uk_set.log_step(args.log, "pass 2 page: sealed photos opened for truth only", args.by, cases=len(sealed))
    cases = []
    for case, image in sealed.items():
        uk_freeze.read_sealed(case, photos[case], repository)
        file = args.drafts.expanduser() / "drafts" / f"{case}.json"
        drafted = json.loads(file.read_text(encoding="utf-8")) if file.exists() else None
        if drafted and (drafted["case"]["id"], drafted["case"]["image_sha256"]) != (case, image):
            raise uk_set.SetProblem(f"{case}: the draft belongs to another photo")
        blank = {"id": case, "image_sha256": image, "status": "usable", "reason": "", "serving_size_text": "", "servings_per_pack_text": ""}
        cases.append(
            {
                "id": case,
                "photo": photos[case].as_uri(),
                "found": drafted["found"] if drafted else "",
                "uncertain": drafted["uncertain"] if drafted else [],
                "draft": drafted["case"] if drafted else {**blank, "headers": [], "rows": []},
                "answer": answers.get(case),
            }
        )
    data = {
        "schema": ANSWERS_SCHEMA,
        "freeze": freeze,
        "key": freeze[:16],
        "exclusions": uk_truth.EXCLUSIONS,
        "bases": uk_truth.BASES,
        "states": uk_truth.STATES,
        "nutrients": uk_truth.NUTRIENTS,
        "cases": cases,
    }
    # Drafted text is untrusted: no `<` reaches the markup, and the page sets it as text only.
    text = json.dumps(data).replace("<", "\\u003c")
    html = TEMPLATE.read_text(encoding="utf-8").replace("@NONCE@", secrets.token_urlsafe(16)).replace("@DATA@", text)
    out.write_text(html, encoding="utf-8")
    print(f"page written for {len(cases)} cases, {sum(bool(c['found']) for c in cases)} with a draft")


def _answers(path: Path, freeze: str) -> dict[str, Any]:
    document = json.loads(uk_set.private(path).read_text(encoding="utf-8"))
    if document.get("schema_version") != ANSWERS_SCHEMA or document.get("freeze_sha256") != freeze:
        raise uk_set.SetProblem("the answers belong to another freeze")
    return document["cases"]


def truth(args: argparse.Namespace, repository: Path, now: datetime) -> None:
    sealed = uk_freeze.sealed_cases(repository)
    freeze = uk_freeze.recorded_pin((repository / uk_freeze.CONTRACT_PATH).read_bytes())
    if uk_freeze.is_pinned(repository, uk_freeze.TRUTH_PIN_PREFIX, "truth fixture"):
        raise uk_set.SetProblem("the contract records a truth fixture; the truth is fixed")
    answers, out = _answers(args.answers, freeze), uk_set.private(args.out)
    uk_set.private(args.log)
    cases, waiting = [], []
    for case, image in sealed.items():
        found, why = checked(answers.get(case), case, image, now)
        if found is None:
            waiting.append(f"{case}: {why}")
        else:
            cases.append(found)
            if rows := uk_truth.unparsed(found):
                print(f"check {case}, row {', '.join(map(str, rows))}: no exact amount as typed, so any value the app reads is wrong")
    if waiting:
        raise uk_set.SetProblem("nothing written; these cases are not ready:\n" + "\n".join(waiting))
    document = {
        "schema_version": uk_truth.SCHEMA_VERSION,
        "freeze_sha256": freeze,
        "verified_at": max(a["checked_at"] for a in answers.values()),
        "cases": cases,
    }
    data = (json.dumps(document, ensure_ascii=False, indent=1) + "\n").encode()
    digest = hashlib.sha256(data).hexdigest()
    out.write_bytes(data)
    replaced = {c["replaces"] for c in uk_freeze.refills(repository)["cases"]}
    open_exclusions = [c["id"] for c in cases if c["status"] == "excluded" and c["id"] not in replaced]
    adequacy = uk_truth.adequacy([{"status": c["status"], "tags": uk_truth.tags(c)} for c in cases])
    uk_set.log_step(args.log, "pass 2 truth", args.by, truth_sha256=digest, counts=adequacy["counts"])
    print(json.dumps(adequacy))
    refilled = uk_freeze.refills(repository)
    pool_left = len(refilled["cases"]) + len(refilled["unavailable"]) < len(uk_freeze.REFILL_ORDERS)
    if open_exclusions and pool_left and args.no_more_refills:
        uk_set.log_step(args.log, "no more refills: exclusions stay open", args.by, open=len(open_exclusions))
    elif open_exclusions and pool_left:
        print(f"{len(open_exclusions)} exclusion(s) need a refill (T2) before the fixture is written: {', '.join(open_exclusions)}")
        return
    fixture = index(digest, freeze, cases)
    (repository / uk_freeze.TRUTH_PATH).write_bytes(fixture)
    print(f"written: {uk_freeze.TRUTH_PATH}\nowner: record this in section 11.3: `{hashlib.sha256(fixture).hexdigest()}`")


def main(argv: list[str] | None = None, repository: Path = uk_freeze.REPOSITORY, now: datetime | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    make = commands.add_parser("page")
    make.add_argument("--set", type=Path, required=True)
    make.add_argument("--drafts", type=Path, required=True, help="the T3 --out folder")
    make.add_argument("--answers", type=Path, help="an answers file saved from an earlier page")
    make.add_argument("--out", type=Path, required=True)
    make.add_argument("--log", type=Path, required=True)
    make.add_argument("--by", required=True)
    write = commands.add_parser("truth")
    write.add_argument("--answers", type=Path, required=True)
    write.add_argument("--out", type=Path, required=True)
    write.add_argument("--log", type=Path, required=True)
    write.add_argument("--by", required=True)
    write.add_argument(
        "--no-more-refills", action="store_true", help="the owner's decision, logged: write the fixture although an exclusion has no refill"
    )
    args = parser.parse_args(argv)
    try:
        if args.command == "page":
            page(args, repository)
        else:
            truth(args, repository, now or datetime.fromisoformat(uk_set.now()))
        return 0
    except (uk_set.SetProblem, uk_freeze.FreezeRefusal) as problem:
        print(problem, file=sys.stderr)
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        print(f"stopped ({type(error).__name__})", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())

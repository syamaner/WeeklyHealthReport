#!/usr/bin/env python3
"""Draft the UK sealed truth (T3, pass 1; docs/label-photo-ai-uk-v1.md U8, sections 8, 11.3 and 12.6).

Run only on the owner's yes for T3. Each sealed photo, read through the freeze guard, goes to Qwen 3.5
on its zero-data-retention endpoint through OpenRouter: no fallbacks, data collection denied, total
stop $3. Before anything is sent, two keyless catalogue GETs must list that model with image input on
that endpoint and the endpoint as ZDR; otherwise T3 stops and the owner chooses. No other model is
accepted. A photo is sent for one answer only: a transient failure is retried by the shared client (five
attempts a run), an unusable answer is not, and the owner then types that table. A photo that may have been
sent and got no answer is tried in three runs at most, so it is sent 15 times at most. That count and the
spend stop live in `--out`, so every T3 run, refills included, uses the same folder.

Raw replies and drafts stay in `--out`, a private folder outside every checkout. This prints counts,
failure kinds and cost, never a value. The key is read into memory only.

    python3 Tools/NutritionLabelCaptureEvaluation/uk_draft_truth.py --set <off-uk-v1> --out <private folder> \\
        --log <private log> --by owner --env-file <file with OPENROUTER_API_KEY>
"""

from __future__ import annotations

import argparse
import base64
import fcntl
import json
import sys
import urllib.error
import urllib.request
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import openrouter_client  # noqa: E402
import openrouter_route  # noqa: E402
import uk_freeze  # noqa: E402
import uk_set  # noqa: E402
import uk_truth  # noqa: E402
from budget import BudgetStop, LedgerBudget  # noqa: E402
from draft_untouched_truth import append, journal_open_request, key_from_env_file  # noqa: E402

MODEL = openrouter_route.RouteCModel(
    label="qwen-uk-drafting", model="qwen/qwen3.5-397b-a17b", endpoint="deepinfra/fp8", provider_name="DeepInfra"
)
INSTRUCTION = HERE / "openrouter" / "truth-drafting-instruction-uk-v1.txt"
WIRE_SCHEMA = HERE / "openrouter" / "truth-drafting-wire-schema-uk-v1.json"
CATALOGUE = "https://openrouter.ai/api/v1/"
DRAFT_SCHEMA = "label-photo-uk-draft-v1"
LIMITS = {"per_call_usd": "0.05", "total_usd": "3", "unknown_cost_calls_allowed": 3, "sealed_reserved_calls": 0}
NO_MODEL = (401, 402, 404)  # no key, credit or route: refused before any model
RUNS_WITHOUT_ANSWER = 3
FOUND = ("uk_nutrition_table", "other_language_nutrition_table", "no_nutrition_table", "multiple_panels", "illegible")


def catalogue(path: str) -> Any:
    request = urllib.request.Request(CATALOGUE + path, headers={"Accept": "application/json"})
    with openrouter_client.OPENER.open(request, timeout=30) as response:
        return json.loads(response.read(20_000_000))


def is_listed(model: Any, zdr: Any) -> bool:
    """Whether today's catalogue has the drafting model with image input on its endpoint, under ZDR."""
    try:
        listing = model["data"]
        return (
            openrouter_route.model_slug_matches(MODEL.model, listing["id"])
            and "image" in listing["architecture"]["input_modalities"]
            and sum(e["tag"] == MODEL.endpoint for e in listing["endpoints"]) == 1
            and any(
                openrouter_route.model_slug_matches(MODEL.model, e.get("model_id"))
                and e.get("tag") == MODEL.endpoint
                and e.get("safety_retention", False) is False
                for e in zdr["data"]
            )
        )
    except (KeyError, TypeError, AttributeError):
        return False


def request_body(image: bytes) -> dict[str, Any]:
    schema = json.loads(WIRE_SCHEMA.read_text(encoding="utf-8"))
    schema.pop("$comment")
    uri = "data:image/jpeg;base64," + base64.b64encode(image).decode("ascii")
    return {
        "model": MODEL.model,
        "messages": [
            {
                "role": "user",
                "content": [
                    {"type": "text", "text": INSTRUCTION.read_text(encoding="utf-8")},
                    {"type": "image_url", "image_url": {"url": uri}},
                ],
            }
        ],
        "response_format": {"type": "json_schema", "json_schema": {"name": "truth_drafting_uk_v1", "strict": True, "schema": schema}},
        "provider": openrouter_route.provider_block(MODEL.endpoint),
        "max_tokens": 8192,
        "temperature": 0,
        "stream": False,
        "reasoning": {"enabled": False},
        "usage": {"include": True},
    }


def draft(content: str, case: str, image_sha256: str) -> dict[str, Any] | None:
    """A draft in the truth's own shape, with the uncertain places listed, or None when it has another shape."""
    try:
        wire = json.loads(content)
        if wire["table_found"] not in FOUND:
            return None
        table = wire["table_found"] == FOUND[0]
        headers = wire["headers"] if table else []
        ids, rows = {h["header_id"] for h in headers}, []
        for row in wire["rows"] if table else []:
            kept: dict[str, Any] = {}
            for v in row["values"]:
                if v["printed_text"].strip() and v["header_id"] in ids:
                    kept.setdefault(v["header_id"], v)
            # A value with no column, or a second one in a cell, cannot be shown: the row is marked instead.
            lost = len(kept) < sum(bool(v["printed_text"].strip()) for v in row["values"])
            rows.append({**row, "values": list(kept.values()), "label_uncertain": row["label_uncertain"] or lost})
        result = {
            "id": case,
            "image_sha256": image_sha256,
            # The owner decides: a found table is only proposed as usable.
            "status": "usable",
            "reason": "",
            "serving_size_text": wire["serving_size_text"] if table else "",
            "servings_per_pack_text": wire["servings_per_pack_text"] if table else "",
            "headers": [{k: h[k] for k in ("header_id", "printed_text", "basis", "state")} for h in headers],
            "rows": [
                {
                    "printed_label": r["printed_label"],
                    "nutrient": r["nutrient"],
                    "values": [{k: v[k] for k in ("header_id", "printed_text")} for v in r["values"]],
                }
                for r in rows
            ],
        }
        uncertain = [name for name in ("serving_size", "servings_per_pack") if table and wire[f"{name}_uncertain"]]
        uncertain += [f"header:{h['header_id']}" for h in headers if h["uncertain"]]
        uncertain += [f"row:{i}" for i, r in enumerate(rows) if r["label_uncertain"]]
        uncertain += [f"cell:{i}:{v['header_id']}" for i, r in enumerate(rows) for v in r["values"] if v["uncertain"]]
    except (ValueError, KeyError, TypeError, AttributeError, RecursionError):
        return None
    if table and any("malformed" in p or "header id" in p for p in uk_truth.problems(result)):
        return None
    return {"schema_version": DRAFT_SCHEMA, "found": wire["table_found"], "uncertain": uncertain, "case": result}


@contextmanager
def held(out: Path) -> Iterator[None]:
    """One run per folder at a time, so no photo is sent by two."""
    with (out / "run.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise uk_set.SetProblem("another T3 run holds this folder") from None
        yield


def run(
    cases: dict[str, str],
    photos: dict[str, Path],
    out: Path,
    post: openrouter_client.PostFn,
    repository: Path,
    call: Callable[..., openrouter_client.CallResult] = openrouter_client.call_with_retry,
) -> tuple[dict[str, int], str]:
    """Drafts every case with no receipt yet. Returns the outcome counts and why it ended."""
    drafts, raw, journal = out / "drafts", out / "raw", out / "journal.jsonl"
    drafts.mkdir(exist_ok=True)
    raw.mkdir(exist_ok=True)
    if lost := journal_open_request(journal):
        # A run killed mid-call may have sent this photo, so it is never sent again: the owner types it.
        append(journal, {"event": "receipt", "case_id": lost, "at": uk_set.now(), "outcome": "interrupted"})
    events = [json.loads(line) for line in journal.read_text(encoding="utf-8").splitlines()] if journal.exists() else []
    outcomes = {e["case_id"]: e["outcome"] for e in events if e["event"] == "receipt" and e["outcome"] != "not_sent"}
    unanswered = [e["case_id"] for e in events if e.get("unanswered")]
    budget = LedgerBudget(out / "ledger.json", limits=LIMITS)

    def ended(why: str) -> tuple[dict[str, int], str]:
        return {o: list(outcomes.values()).count(o) for o in sorted(set(outcomes.values()))}, why

    for case, digest in cases.items():
        if case in outcomes:
            continue
        body = request_body(uk_freeze.read_sealed(case, photos[case], repository))
        append(journal, {"event": "request", "case_id": case, "at": uk_set.now(), "model": MODEL.model, "endpoint": MODEL.endpoint})
        sent = 0

        def ledgered(payload: dict[str, Any], timeout: float) -> tuple[int, dict[str, Any] | None, dict[str, str], float]:
            nonlocal sent
            budget.before_call(MODEL.label)  # the open call is on disk before the attempt is sent
            sent += 1
            return post(payload, timeout)

        def record(attempt: openrouter_client.Attempt, case: str = case) -> None:
            cost = openrouter_route.reported_cost(attempt.body)
            answered = attempt.status == 200 or (isinstance(attempt.body, dict) and "id" in attempt.body)
            odd = attempt.status and not attempt.retryable and not 400 <= attempt.status < 500  # a 3xx or a rare 5xx
            lost = attempt.status == 0 and openrouter_client.cut_stage(attempt.body) is None  # perhaps after sending
            if cost is None and (answered or odd or lost):
                cost = budget.per_call_usd  # a model may have run, so an unstated cost counts at the per-call limit
            kind = openrouter_client.attempt_kind(attempt.status, attempt.body, attempt.retryable)
            cost, cut = openrouter_client.charge_for_cut(attempt.body, cost, budget.per_call_usd)
            budget.record_call(
                MODEL.label, cost, purpose="uk_truth_drafting", case_id=case, at=uk_set.now(), kind=cut or kind, attempt=attempt.number
            )

        stop, cut_off, exhausted, reached, unanswered_now = "", False, False, False, False
        response: dict[str, Any] | None = None
        status = 0
        try:
            result = call(body, ledgered, on_attempt=record)
            response, status, exhausted = result.body, result.status, result.exhausted
            cut_off = any(openrouter_client.cut_stage(a.body) == openrouter_client.CUT_AFTER_SEND for a in result.attempts)
            before = openrouter_client.CUT_BEFORE_SEND
            reached = any(a.status not in NO_MODEL and openrouter_client.cut_stage(a.body) != before for a in result.attempts)
            if result.exhausted or status != 200 or result.cause:
                outcome = "request_failed"
            elif openrouter_route.route_mismatches(response, MODEL):
                outcome = "unusable_answer"
            else:
                outcome = "drafted"
        except BudgetStop:
            stop, outcome = "spend stop", "stopped_after_send" if sent else "not_sent"
        if response is not None:
            (raw / f"{case}.json").write_text(json.dumps(response, ensure_ascii=False, indent=1), encoding="utf-8")
        if outcome == "drafted" and response is not None:
            content = (response["choices"][0].get("message") or {}).get("content")
            made = draft(content, case, digest) if isinstance(content, str) else None
            if made is None:
                outcome = "unusable_answer"
            else:
                (drafts / f"{case}.json").write_text(json.dumps(made, ensure_ascii=False, indent=1), encoding="utf-8")
        if outcome == "request_failed" and (exhausted or status != 200):
            # The rest would fail alike, so the run stops. After an outage, or with no key, credit or route,
            # there is no answer and the next run tries the photo again: in three runs at most when a model
            # may have got it, and not at all when a call was cut off after it was sent. Any other refusal
            # (4xx) is final for the photo.
            stop = f"HTTP {status}" if status else "no connection"
            if cut_off or (400 <= status < 500 and status not in NO_MODEL and not exhausted):
                outcome = "refused"
            else:
                unanswered_now = reached
                if reached and unanswered.count(case) + 1 >= RUNS_WITHOUT_ANSWER:
                    stop = ""  # this photo stands as failed; the next one shows whether the service is back
                else:
                    outcome = "not_sent"
        receipt = {"event": "receipt", "case_id": case, "at": uk_set.now(), "outcome": outcome}
        append(journal, receipt | ({"unanswered": True} if unanswered_now else {}))
        if outcome != "not_sent":
            outcomes[case] = outcome
        if stop:
            return ended(stop)
    return ended("complete")


def main(argv: list[str] | None = None, repository: Path = uk_freeze.REPOSITORY) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--set", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True, help="private draft folder outside every checkout")
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--by", required=True, help="who runs this step")
    parser.add_argument("--env-file", type=Path, required=True, help="dotenv file; only OPENROUTER_API_KEY is taken from it")
    args = parser.parse_args(argv)
    try:
        cases = uk_freeze.sealed_cases(repository)  # the guard first: nothing is fetched, read or sent while it is closed
        folder, out = uk_set.root(args.set), uk_set.private(args.out)
        uk_set.private(args.log)
        photos = uk_set.photos(folder)
        if not set(cases) <= set(photos):
            raise uk_set.SetProblem("a sealed photo is missing")
        key = key_from_env_file(args.env_file)
        if not key:
            raise uk_set.SetProblem("no OPENROUTER_API_KEY in --env-file")
        try:
            listed = is_listed(catalogue(f"models/{MODEL.model}/endpoints"), catalogue("endpoints/zdr"))
        except (urllib.error.URLError, OSError, ValueError):
            raise uk_set.SetProblem("the catalogue could not be read; nothing sent") from None
        if not listed:
            raise uk_set.SetProblem("the drafting model is not listed with image input and ZDR today; nothing sent, the owner chooses (T3)")
        _, manifest = uk_set.manifest(folder)
        out.mkdir(parents=True, exist_ok=True)
        uk_set.log_step(args.log, "T3 start: unsealed for truth only", args.by, cases=len(cases), manifest_sha256=manifest)
        post = openrouter_client.http_post(key, "WeeklyHealthReport label evaluation drafting")
        with held(out):
            counts, why = run(cases, photos, out, post, repository)
        spent = json.loads((out / "ledger.json").read_text(encoding="utf-8"))["reported_spend_usd"]
        uk_set.log_step(args.log, "T3 end", args.by, ended=why, outcomes=counts, cost_usd=spent)
    except (uk_set.SetProblem, uk_freeze.FreezeRefusal) as problem:
        print(problem, file=sys.stderr)
        return 1
    except (OSError, ValueError) as error:
        print(f"T3 stopped ({type(error).__name__})", file=sys.stderr)
        return 1
    print(f"T3 {why}: {json.dumps(counts)} of {len(cases)} cases, reported cost ${spent}")
    return 0 if why == "complete" else 1


if __name__ == "__main__":
    sys.exit(main())

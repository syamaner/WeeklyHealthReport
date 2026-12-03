"""Japanese label photo J2 (#593): the OFF Japan photo selection and the J4 report. Offline only."""

from __future__ import annotations

import hashlib
import json
import os
import subprocess
import tempfile
import unittest
from decimal import Decimal
from pathlib import Path
from typing import Any
from unittest import mock

from helpers import HERE  # noqa: F401  (puts the harness folder on sys.path)

import acquire_off_japan  # noqa: E402
import e13_japan_report  # noqa: E402


def hit(code: str, rev: str = "3", key: str = "nutrition_ja") -> dict[str, Any]:
    return {"code": code, "images": {key: {"rev": rev, "imgid": "1"}, "1": {"uploader": "u"}}}


class SelectionTests(unittest.TestCase):
    def test_keeps_only_nutrition_ja_in_hash_order_and_takes_twenty_development(self):
        hits = [hit(str(1000 + i)) for i in range(30)]
        hits.append(hit("abc"))  # non-numeric
        hits.append(hit("5", key="nutrition_zh"))  # another language's panel
        hits.append(hit("6", key="nutrition_en"))
        hits.append({"code": "7", "images": {"nutrition_ja": "not a record"}})
        hits.append(hit("1000"))  # a duplicate barcode counts once
        chosen = acquire_off_japan.select(hits)
        self.assertEqual(len(chosen), 20)
        self.assertEqual([c["order_key_sha256"] for c in chosen], sorted(c["order_key_sha256"] for c in chosen))
        self.assertEqual([c["order"] for c in chosen], list(range(1, 21)))
        self.assertTrue(all(c["split"] == "development" for c in chosen))
        self.assertTrue(all(c["image_key"] == "nutrition_ja" for c in chosen))
        self.assertEqual(len({c["barcode13"] for c in chosen}), 20)
        first = chosen[0]
        self.assertEqual(first["order_key_sha256"], hashlib.sha256(first["barcode13"].encode()).hexdigest())
        self.assertTrue(first["url"].startswith("https://images.openfoodfacts.org/images/products/000/000/000/10"))
        self.assertTrue(first["url"].endswith("/nutrition_ja.3.full.jpg"))
        self.assertEqual(acquire_off_japan.rank(hits)[-1]["order"], 30, "every eligible product is ranked")

    def test_the_hash_order_is_independent_of_the_search_order(self):
        hits = [hit(str(4_900_000_000_000 + i)) for i in range(25)]
        forward = [c["barcode13"] for c in acquire_off_japan.select(hits)]
        backward = [c["barcode13"] for c in acquire_off_japan.select(list(reversed(hits)))]
        self.assertEqual(forward, backward)

    def test_query_key_and_bound(self):
        self.assertEqual(acquire_off_japan.QUERY, 'countries:"en:japan"')
        self.assertEqual(acquire_off_japan.MAX_PAGES, 100)
        self.assertEqual(acquire_off_japan.IMAGE_KEY, "nutrition_ja")
        self.assertEqual(acquire_off_japan.SELECTED, 20)
        self.assertEqual(acquire_off_japan.APPROVED_MAX_BYTES, 15_000_000)
        self.assertEqual(acquire_off_japan.LICENCE, "CC BY-SA 3.0")
        self.assertIn("WeeklyHealthReport-public-evaluation", acquire_off_japan.USER_AGENT)


class AcquireTests(unittest.TestCase):
    def pages(self, hits: list[dict[str, Any]]):
        def fetch(url: str) -> dict[str, Any]:
            self.assertIn("en%3Ajapan", url)
            return {"hits": hits, "page_count": 1, "count": len(hits)}

        return fetch

    def test_size_refusal_writes_nothing(self):
        hits = [hit(str(2000 + i)) for i in range(20)]
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "off-japan"
            code = acquire_off_japan.acquire(out, fetch=self.pages(hits), download=lambda url: b"x" * 1_000, max_bytes=19_999, pause=0)
            self.assertEqual(code, 5)
            self.assertFalse(out.exists(), "nothing is written past the bound")

    def test_the_bound_is_checked_before_anything_is_written(self):
        chosen = acquire_off_japan.select([hit(str(3000 + i)) for i in range(20)])
        with self.assertRaises(acquire_off_japan.SizeRefused):
            acquire_off_japan.fetch_batch(chosen, lambda url: b"x" * 800_000, pause=0)
        self.assertEqual(len(acquire_off_japan.fetch_batch(chosen, lambda url: b"x" * 750_000, pause=0)), 20)

    def test_too_few_eligible_products_downloads_nothing(self):
        downloads: list[str] = []
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "off-japan"
            code = acquire_off_japan.acquire(
                out, fetch=self.pages([hit(str(5000 + i)) for i in range(19)]), download=lambda url: downloads.append(url) or b"", pause=0
            )
            self.assertEqual(code, 3)
            self.assertEqual(downloads, [])

    def test_refuses_a_non_empty_folder_or_a_git_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "busy"
            out.mkdir()
            (out / "x").write_text("x")
            self.assertEqual(acquire_off_japan.acquire(out, fetch=self.pages([]), download=lambda url: b"", pause=0), 2)
        inside = HERE / "not-created-japan-photos"
        self.assertEqual(acquire_off_japan.acquire(inside, fetch=self.pages([]), download=lambda url: b"", pause=0), 2)
        self.assertFalse(inside.exists())

    def test_writes_photos_manifest_and_e13_cases(self):
        hits = [hit(str(6000 + i)) for i in range(22)]
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "off-japan"
            code = acquire_off_japan.acquire(
                out, fetch=self.pages(hits), download=lambda url: url.encode(), pause=0, now=lambda: "2026-12-02T00:00:00+00:00"
            )
            self.assertEqual(code, 0)
            manifest = json.loads((out / "off-japan-manifest-v1.json").read_text(encoding="utf-8"))
            cases = json.loads((out / "e13-japan-cases.json").read_text(encoding="utf-8"))
            self.assertEqual(manifest["schema_version"], "off-japan-photo-manifest-v1")
            self.assertEqual(manifest["licence"], "CC BY-SA 3.0")
            self.assertEqual(manifest["selection_rule"]["eligible_products_on_day"], 22)
            self.assertEqual(len(manifest["photos"]), 20)
            self.assertEqual(len(cases), 20)
            self.assertEqual(manifest["total_bytes"], sum(len(p["url"].encode()) for p in manifest["photos"]))
            for photo, case in zip(manifest["photos"], cases, strict=True):
                data = Path(case["path"]).read_bytes()
                self.assertEqual(data, photo["url"].encode())
                self.assertEqual(case["sha256"], hashlib.sha256(data).hexdigest())
                self.assertEqual(photo["sha256"], case["sha256"])
                self.assertEqual(case["split"], "development")
                self.assertEqual(case["id"], f"off-japan:{photo['barcode13']}:nutrition_ja.{photo['revision']}")
                self.assertIn("CC BY-SA 3.0", photo["attribution"])
                self.assertIn(photo["url"], photo["attribution"])
                # Exactly the members the Swift runner decodes (Tools/LabelPhotoE13 `Case`).
                self.assertEqual(set(case), {"id", "split", "path", "sha256"})


def record(
    case: str,
    reading: str | None = "usable",
    cost: str | None = "0.01",
    tap: float | None = 5.0,
    charged: str = "0.01",
    codes: list[str] | None = None,
    outcome: str = "answered",
    failure: str | None = None,
) -> dict[str, Any]:
    result: dict[str, Any] = {
        "id": case,
        "split": "development",
        "sourceSHA256": "0" * 64,
        "outcome": outcome,
        "chargedUSD": charged,
        "attempts": [],
        "format": "japan",
        "model": "google/gemini-4-argon",
        "provider": "Google",
    }
    if cost is not None:
        result["costUSD"] = cost
    if tap is not None:
        result["tapSeconds"] = tap
    if failure:
        result["failure"] = failure
    if reading is not None:
        result["japan"] = {
            "reading": reading,
            "declineCodes": codes or [],
            "storedCells": 6 if reading == "usable" else 0,
            "unreadCells": ["row_5@h1"] if reading == "usable" else [],
            "attentionItems": ["a", "b", "c"] if reading == "usable" else [],
            "conversions": ["sodium <- salt_to_sodium_v1: 320"] if reading == "usable" else [],
            "estimateScope": "rows" if reading == "usable" else "none",
            "estimateRows": ["protein"] if reading == "usable" else [],
            "notStoredRows": [],
            "failedChecks": [],
            "warnings": [],
        }
    return result


class ReportTests(unittest.TestCase):
    def records(self) -> list[dict[str, Any]]:
        return [
            record("off-japan:1", cost="0.010", tap=4.0, charged="0.010"),
            record("off-japan:2", cost="0.030", tap=6.0, charged="0.030"),
            record("off-japan:3", reading="declined", codes=["not_japanese"], cost="0.020", tap=5.0, charged="0.020"),
            record(
                "off-japan:4",
                reading="declined",
                codes=["japan_mandatory_rows_missing", "not_japanese"],
                cost="unknown",
                tap=9.0,
                charged="0.05",
            ),
            record("off-japan:5", reading=None, outcome="failed", failure="timedOut", cost=None, tap=30.0, charged="0.05"),
            record("off-japan:6", reading="unreadable", cost="0.040", tap=7.0, charged="0.040"),
        ]

    def test_case_table_and_totals(self):
        text = e13_japan_report.report(self.records())
        self.assertIn(
            "| off-japan:1 | usable | - | 6 | 1 | 3 | sodium <- salt_to_sodium_v1: 320 | rows protein | 0.010 | 4.0 "
            "| google/gemini-4-argon | Google |",
            text,
        )
        self.assertIn("| off-japan:5 | failed: timedOut | - | - | - | - | - | - | - | 30.0 |", text)
        self.assertIn("- Cases: 6", text)
        self.assertIn("- Usable: 2", text)
        self.assertIn("- Declined: 2 (japan_mandatory_rows_missing 1, not_japanese 2)", text)
        self.assertIn("- Unreadable answers: 1", text)
        self.assertIn("- failed: timedOut: 1", text)
        # Median of the reported costs 0.010, 0.020, 0.030, 0.040 (unknown left out).
        self.assertIn("- Median reported cost: 0.025 USD (answers without a reported cost left out)", text)
        # Nearest-rank p90 of 4, 5, 6, 7, 9, 30.
        self.assertIn("- 90th percentile latency: 30.0 s", text)
        self.assertIn(
            f"- Total charged: {Decimal('0.010') + Decimal('0.030') + Decimal('0.020') + Decimal('0.05') * 2 + Decimal('0.040')} USD", text
        )
        self.assertNotIn("—", text)

    def test_percentile_and_median(self):
        self.assertEqual(e13_japan_report.percentile([float(v) for v in range(1, 11)], 0.9), 9.0)
        self.assertEqual(e13_japan_report.percentile([3.0], 0.9), 3.0)
        self.assertIsNone(e13_japan_report.percentile([], 0.9))
        self.assertEqual(e13_japan_report.median([Decimal("3"), Decimal("1"), Decimal("2")]), Decimal("2"))
        self.assertIsNone(e13_japan_report.median([]))

    def test_reads_a_records_file_and_refuses_taiwan_records(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "e13-japan-records.jsonl"
            path.write_text("\n".join(json.dumps(r) for r in self.records()) + "\n", encoding="utf-8")
            out = Path(tmp) / "report.md"
            self.assertEqual(e13_japan_report.main(["--records", str(path), "--out", str(out)]), 0)
            self.assertIn("off-japan:6 | unreadable", out.read_text(encoding="utf-8"))
            taiwan = dict(self.records()[0])
            del taiwan["format"]
            path.write_text(json.dumps(taiwan) + "\n", encoding="utf-8")
            with self.assertRaises(SystemExit):
                e13_japan_report.load(path)

    def test_unknown_charges_make_the_total_incomplete_and_a_reported_zero_counts(self):
        records = [record("off-japan:1", charged="0.010"), record("off-japan:2", charged="0")]
        self.assertIn("- Total charged: 0.010 USD", e13_japan_report.report(records))
        for bad in [None, "", "free", "NaN", "Infinity"]:
            broken = record("off-japan:3")
            if bad is None:
                del broken["chargedUSD"]
            else:
                broken["chargedUSD"] = bad
            text = e13_japan_report.report([*records, broken])
            self.assertIn("- Total charged: incomplete (1 record(s) with an unknown charge; known charges sum to 0.010 USD)", text, bad)

    def write_records(self, folder: Path) -> Path:
        path = folder / "e13-japan-records.jsonl"
        path.write_text(json.dumps(record("off-japan:1")) + "\n", encoding="utf-8")
        return path

    def test_the_report_destination_is_checked(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            records = self.write_records(folder)
            original = records.read_bytes()
            # The input itself, directly or through a symbolic link, is never overwritten.
            link = folder / "link.md"
            link.symlink_to(records)
            for out in [records, link, folder / "." / records.name]:
                self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(out), "--force"]), 2, out)
            self.assertEqual(records.read_bytes(), original)
            # An existing file needs --force; a directory is refused.
            existing = folder / "report.md"
            existing.write_text("keep", encoding="utf-8")
            self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(existing)]), 2)
            self.assertEqual(existing.read_text(encoding="utf-8"), "keep")
            self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(existing), "--force"]), 0)
            self.assertIn("off-japan:1", existing.read_text(encoding="utf-8"))
            self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(folder)]), 2)
            # Never inside a git checkout, even through a symbolic link to one.
            inside = HERE / "not-created-j4-report.md"
            self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(inside)]), 2)
            self.assertFalse(inside.exists())
            checkout_link = folder / "checkout"
            checkout_link.symlink_to(HERE)
            self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(checkout_link / "not-created.md")]), 2)
            self.assertFalse((HERE / "not-created.md").exists())

    def test_a_hard_link_or_case_only_alias_of_the_input_is_refused_even_with_force(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            records = self.write_records(folder)
            original = records.read_bytes()
            hard = folder / "hard-link.md"
            os.link(records, hard)
            alias = folder / records.name.upper()
            for out in [hard, alias]:
                self.assertIsNotNone(e13_japan_report.refuse_destination(out, [records], force=True), out)
                self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(out), "--force"]), 2, out)
            self.assertEqual(records.read_bytes(), original)

    def test_an_existing_tracked_file_in_a_checkout_is_refused_even_with_force(self):
        tracked = HERE / "README.md"
        before = tracked.read_bytes()
        with tempfile.TemporaryDirectory() as tmp:
            records = self.write_records(Path(tmp))
            refusal = e13_japan_report.refuse_destination(tracked, [records], force=True)
            self.assertIsNotNone(refusal)
            if refusal is not None:
                self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(tracked), "--force"]), 2)
        self.assertEqual(tracked.read_bytes(), before)

    def test_the_git_probe_fails_closed(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "report.md"
            self.assertIsNone(acquire_off_japan.git_checkout_containing(target), "outside any checkout")
            failures: list[Any] = [
                OSError("no git"),
                subprocess.CompletedProcess(args=[], returncode=1, stdout="", stderr="fatal: unsafe repository"),
                subprocess.CompletedProcess(args=[], returncode=0, stdout="", stderr=""),
            ]
            for failure in failures:

                def run(*args: Any, failure: Any = failure, **kwargs: Any) -> Any:
                    if isinstance(failure, Exception):
                        raise failure
                    return failure

                with mock.patch.object(acquire_off_japan.subprocess, "run", run):
                    self.assertIsNotNone(acquire_off_japan.git_checkout_containing(target), failure)
                    self.assertIsNotNone(e13_japan_report.refuse_destination(target, [], force=True), failure)

    def test_git_environment_variables_cannot_hide_the_checkout(self):
        tracked = HERE / "README.md"
        before = tracked.read_bytes()
        bogus = {"GIT_DIR": "/nonexistent", "GIT_WORK_TREE": "/nonexistent", "GIT_CEILING_DIRECTORIES": str(HERE.parents[2])}
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, bogus):
            records = self.write_records(Path(tmp))
            self.assertIsNotNone(acquire_off_japan.git_checkout_containing(tracked))
            refusal = e13_japan_report.refuse_destination(tracked, [records], force=True)
            self.assertIsNotNone(refusal)
            if refusal is not None:
                self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(tracked), "--force"]), 2)
            outside = Path(tmp) / "report.md"
            self.assertIsNone(acquire_off_japan.git_checkout_containing(outside), "a folder outside any checkout is allowed")
            self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(outside)]), 0)
        self.assertEqual(tracked.read_bytes(), before)

    def test_a_git_entry_alone_marks_a_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / ".git").write_text("gitdir: /nonexistent\n", encoding="utf-8")
            target = root / "deeper" / "report.md"
            self.assertEqual(acquire_off_japan.git_checkout_containing(target), str(root))

    def test_an_exported_git_dir_with_an_external_worktree_is_a_checkout(self):
        clean = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            metadata, tree = root / "metadata.git", root / "external-tree"
            tree.mkdir()
            tracked = tree / "AGENTS.md"
            tracked.write_text("tracked", encoding="utf-8")
            for command in [
                ["git", "init", "--quiet", "--bare", str(metadata)],
                ["git", "--git-dir", str(metadata), "config", "core.bare", "false"],
                ["git", "--git-dir", str(metadata), "config", "core.worktree", str(tree)],
                ["git", "--git-dir", str(metadata), "add", "AGENTS.md"],
            ]:
                subprocess.run(command, check=True, capture_output=True, env=clean, cwd=tree)
            self.assertFalse((tree / ".git").exists(), "no .git ancestor")
            records = self.write_records(root)
            with mock.patch.dict(os.environ, {"GIT_DIR": str(metadata)}):
                self.assertIsNotNone(acquire_off_japan.git_checkout_containing(tracked))
                self.assertIsNotNone(e13_japan_report.refuse_destination(tracked, [records], force=True))
                self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(tracked), "--force"]), 2)
            self.assertEqual(tracked.read_text(encoding="utf-8"), "tracked")

    def test_force_never_replaces_records_or_other_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            records = self.write_records(folder)
            other = folder / "rerun-1.jsonl"
            other.write_text(json.dumps(record("off-japan:9")) + "\n", encoding="utf-8")
            disguised = folder / "notes.md"
            disguised.write_text(json.dumps(record("off-japan:8")) + "\n", encoding="utf-8")
            text_file = folder / "notes.txt"
            text_file.write_text("keep", encoding="utf-8")
            new_jsonl = folder / "new.JSONL"
            for out in [other, disguised, text_file, new_jsonl]:
                before = out.read_bytes() if out.exists() else None
                self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(out), "--force"]), 2, out)
                self.assertEqual(out.read_bytes() if out.exists() else None, before, out)
            report = folder / "j4-report.md"
            report.write_text("# old report\n", encoding="utf-8")
            self.assertEqual(e13_japan_report.main(["--records", str(records), "--out", str(report), "--force"]), 0)
            self.assertIn("off-japan:1", report.read_text(encoding="utf-8"))

    def test_only_a_whole_plain_non_negative_decimal_is_a_charge(self):
        for text in ["0", "0.010", "12"]:
            self.assertIsNotNone(e13_japan_report.decimal(text), text)
        for text in ["-0.01", "-1", "+1", "1e3", "0garbage", " 1", "NaN", "Infinity", "", True, "0x1"]:
            self.assertIsNone(e13_japan_report.decimal(text), text)
        records = [record("off-japan:1", charged="0.010"), record("off-japan:2", charged="-0.5")]
        text = e13_japan_report.report(records)
        self.assertIn("- Total charged: incomplete (1 record(s) with an unknown charge; known charges sum to 0.010 USD)", text)


if __name__ == "__main__":
    unittest.main()


class NestedImagesShapeTests(unittest.TestCase):
    def test_nested_selected_nutrition_ja_is_read(self):
        hit = {
            "code": "4901777333802",
            "images": {"selected": {"nutrition": {"ja": {"rev": 9, "imgid": 3}}}, "uploaded": {"3": {"uploader": "someone"}}},
        }
        item = acquire_off_japan.candidate_from_hit(hit)
        self.assertIsNotNone(item)
        assert item is not None
        self.assertEqual(item["revision"], "9")
        self.assertTrue(item["url"].endswith("/490/177/733/3802/nutrition_ja.9.full.jpg"))

    def test_nested_without_ja_is_skipped(self):
        hit = {"code": "4901777333802", "images": {"selected": {"nutrition": {"en": {"rev": 2, "imgid": 1}}}, "uploaded": {}}}
        self.assertIsNone(acquire_off_japan.candidate_from_hit(hit))

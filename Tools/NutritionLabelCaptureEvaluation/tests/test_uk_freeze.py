"""The UK freeze guard (#632, docs/label-photo-ai-uk-v1.md test 13): synthetic files only, offline."""

from __future__ import annotations

import hashlib
import json
import re
import tempfile
import unittest
from collections.abc import Callable
from pathlib import Path
from typing import Any
from unittest import mock

from helpers import HERE  # noqa: F401  (puts the harness folder on sys.path)

import uk_freeze  # noqa: E402

PHOTO = b"synthetic photo"
SWIFT = uk_freeze.REPOSITORY / "Tools/LabelPhotoE13/Sources/LabelPhotoE13Support/E13Freeze.swift"


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class FreezeGuardTests(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repository = Path(folder.name) / "repository"
        self.photo = Path(folder.name) / "021.jpg"
        self.photo.write_bytes(PHOTO)
        for path in (*uk_freeze.REQUIRED_FILES, "Tools/scorer.py"):
            self.write(path, path)
        self.freeze()

    def write(self, path: str, text: str) -> None:
        file = self.repository / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf-8")

    def contract(self, value: str) -> None:
        self.write(
            uk_freeze.CONTRACT_PATH, f"# Contract\n\n{uk_freeze.PIN_PREFIX} {value}\n{uk_freeze.REFILL_PIN_PREFIX}{uk_freeze.UNPINNED}\n"
        )

    def freeze(self, edit: Callable[[dict[str, Any]], Any] = lambda record: None) -> None:
        record: dict[str, Any] = {
            "schema_version": uk_freeze.SCHEMA_VERSION,
            "files": {path: sha(path.encode()) for path in uk_freeze.REQUIRED_FILES},
            "scorer": {"path": "Tools/scorer.py", "sha256": sha(b"Tools/scorer.py")},
            "route": {"model": "m", "endpoint": "e", "max_tokens": 2400, "reasoning_limit": 500},
            "bars": {"no_edit_tables_minimum": "0.80"},
            "cases": [{"id": "uk-021", "image_sha256": sha(PHOTO)}],
        }
        edit(record)
        self.freeze_text(uk_freeze.canonical(record).decode())

    def freeze_text(self, text: str) -> None:
        self.write(uk_freeze.RECORD_PATH, text)
        self.contract(f"`{sha(text.encode())}`")

    def refused(self, reason: str, case_id: str = "uk-021") -> None:
        with self.assertRaisesRegex(uk_freeze.FreezeRefusal, re.escape(reason)) as caught:
            uk_freeze.read_sealed(case_id, self.photo, self.repository)
        self.assertNotIn(str(self.photo), str(caught.exception))

    def test_a_frozen_case_is_read(self) -> None:
        self.assertEqual(uk_freeze.read_sealed("uk-021", self.photo, self.repository), PHOTO)

    def test_nothing_is_read_before_the_freeze(self) -> None:
        real = Path.read_bytes

        def guarded(path: Path) -> bytes:
            self.assertNotEqual(path, self.photo, "the photo was opened while the guard was closed")
            return real(path)

        with mock.patch.object(Path, "read_bytes", guarded):
            self.contract("not recorded")
            self.refused("records no freeze SHA-256")
            self.write(uk_freeze.CONTRACT_PATH, "# Contract\n")
            self.refused("exactly one")
            line = f"{uk_freeze.PIN_PREFIX} `{'0' * 64}`\n"
            self.write(uk_freeze.CONTRACT_PATH, line * 2)
            self.refused("found 2")
            self.write(uk_freeze.CONTRACT_PATH, line)
            self.refused("not the one the contract records")
            (self.repository / uk_freeze.RECORD_PATH).unlink()
            self.refused("cannot be read")

    def test_a_changed_frozen_file_is_refused(self) -> None:
        for path in (*uk_freeze.REQUIRED_FILES, "Tools/scorer.py"):
            self.write(path, "changed")
            self.refused(f"{path} has changed since the freeze")
            self.write(path, path)

    def test_an_incomplete_record_is_refused(self) -> None:
        short = {"id": "a", "image_sha256": "short"}
        twice = [{"id": "a", "image_sha256": sha(PHOTO)}, {"id": "b", "image_sha256": sha(PHOTO)}]
        edits: list[tuple[dict[str, Any], str]] = [
            ({"files": {}}, "leaves out a required file"),
            ({"schema_version": "other"}, "another schema version"),
            ({"bars": {}}, "no bars"),
            ({"route": {"model": "m", "endpoint": "e", "max_tokens": 2**63, "reasoning_limit": 500}}, "out of range"),
            ({"scorer": None}, "one written form"),
            ({"route": {"model": "m"}}, "one written form"),
            ({"extra": 1}, "one written form"),
            ({"scorer": {"path": "../scorer.py", "sha256": "0"}}, "leaves the repository"),
            ({"cases": []}, "case list"),
            ({"cases": [short]}, "case list"),
            ({"cases": twice}, "case list"),
        ]
        for edit, reason in edits:
            with self.subTest(reason=reason, edit=edit):
                self.freeze(lambda record, edit=edit: record.update(edit))
                self.refused(reason)

    def test_any_other_written_form_is_refused(self) -> None:
        text = (self.repository / uk_freeze.RECORD_PATH).read_text(encoding="utf-8")
        changes = [
            ("2400", "2400.0"),
            ('{"bars"', '{ "bars"'),
            ('"cases":', '"cases":[],"cases":'),
            ('"id":"uk-021"', '"id":"uk-021","order":21'),
            ("uk-021", "uk-0\u00e921"),
            ("uk-021", "uk-0\\u000021"),
            ("\n", ""),
        ]
        self.freeze_text("[" * 200_000 + "\n")
        self.refused("one written form")
        for old, new in changes:
            with self.subTest(new=new):
                self.assertIn(old, text)
                self.freeze_text(text.replace(old, new))
                self.refused("one written form")

    def test_the_written_form_is_the_shared_golden(self) -> None:
        # The same bytes as E13FreezeTests.swift's golden.
        golden = (
            '{"bars":{"b":"1"},"cases":[{"id":"uk-021","image_sha256":"00"}],'
            '"files":{"A/a.txt":"1","a/B.txt":"2","a/a10.txt":"3","a/a2.txt":"4"},'
            '"route":{"endpoint":"e","max_tokens":2400,"model":"m/n","reasoning_limit":500},'
            '"schema_version":"s","scorer":{"path":"p","sha256":"0"}}\n'
        )
        self.assertEqual(uk_freeze.canonical(json.loads(golden)).decode(), golden)
        swift = (uk_freeze.REPOSITORY / "Tools/LabelPhotoE13/Tests/LabelPhotoE13SupportTests/E13FreezeTests.swift").read_text(
            encoding="utf-8"
        )
        self.assertIn(golden.strip(), swift)

    def test_only_a_frozen_photo_is_read(self) -> None:
        self.refused("not in the freeze record", case_id="uk-022")
        self.photo.write_bytes(b"another photo")
        self.refused("does not have its frozen SHA-256")


class RepositoryTests(unittest.TestCase):
    def test_the_contract_has_one_pin_line_and_the_guard_matches_it(self) -> None:
        contract = (uk_freeze.REPOSITORY / uk_freeze.CONTRACT_PATH).read_text(encoding="utf-8")
        self.assertEqual(sum(line.startswith(uk_freeze.PIN_PREFIX) for line in contract.splitlines()), 1)
        if (uk_freeze.REPOSITORY / uk_freeze.RECORD_PATH).exists():
            uk_freeze.load()  # the record only: frozen files may change again once U4 has ended
        else:
            with self.assertRaisesRegex(uk_freeze.FreezeRefusal, "records no freeze SHA-256"):
                uk_freeze.verify()

    def test_the_swift_guard_has_the_same_constants(self) -> None:
        swift = SWIFT.read_text(encoding="utf-8")
        for name, value in [
            ("schemaVersion", uk_freeze.SCHEMA_VERSION),
            ("recordPath", uk_freeze.RECORD_PATH),
            ("contractPath", uk_freeze.CONTRACT_PATH),
            ("pinPrefix", uk_freeze.PIN_PREFIX),
            ("truthSchemaVersion", uk_freeze.TRUTH_SCHEMA_VERSION),
            ("truthPath", uk_freeze.TRUTH_PATH),
            ("truthPinPrefix", uk_freeze.TRUTH_PIN_PREFIX),
        ]:
            self.assertIn(f'public static let {name} = "{value}"', swift)
        block = swift.split("requiredFiles = [", 1)[1].split("]", 1)[0]
        self.assertEqual(tuple(re.findall(r'"([^"]+)"', block)), uk_freeze.REQUIRED_FILES)


if __name__ == "__main__":
    unittest.main()

import copy
import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location(
    "project_mext", Path(__file__).parents[1] / "project_mext.py"
)
assert spec is not None and spec.loader is not None
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

IDENTIFIERS = [identifier for identifier, _ in m.MAPPING.values()]


# Macros whose energy agrees with the Atwater cross-check (4 x 5 + 9 x 4 + 4 x 11 + 2 x 1 = 102).
DEFAULTS = {
    "ENERC_KCAL": ("n", "100"),
    "PROT-": ("n", "5"),
    "FAT-": ("n", "4"),
    "CHOCDF-": ("n", "12"),
    "FIB-": ("n", "1"),
}


def sheet(values):
    """A synthetic main table: notes header, unit row, identifier row and one food row (13)."""
    identifier_row, unit_row, food = (
        {},
        {},
        {
            0: ("s", "01"),
            1: ("s", "01088"),
            3: ("s", "こめ　［水稲めし］　精白米　うるち米"),
            4: ("n", "0"),
            m.NOTES_COLUMN: ("s", "備考の例"),
        },
    )
    for index, (identifier, unit) in enumerate(m.MAPPING.values()):
        column = 6 + index
        identifier_row[column] = ("s", identifier)
        unit_row[column] = ("s", "(…… " + unit + " ……)")
        food[column] = values.get(identifier, DEFAULTS.get(identifier, ("n", "1")))
    return {
        2: {m.NOTES_COLUMN: ("s", "備　　考")},
        m.UNIT_ROW: unit_row,
        m.IDENTIFIER_ROW: identifier_row,
        13: food,
    }


REVIEW = {
    "schema": "mext-reviewed-foods-v1",
    "aliasPolicy": "mext-reviewed-names-v1",
    "records": [
        dict(
            id="01088",
            sourceName="こめ ［水稲めし］ 精白米 うるち米",
            name="Cooked white rice",
            preparation="cooked",
            aliases=["white rice"],
        )
    ],
}


class MEXTProjectionTests(unittest.TestCase):
    def project(self, values=None, review=None):
        return m.project(sheet(values or {}), review or REVIEW)[0][0]

    def testBinaryDoubleBecomesTheDecimalMEXTPrints(self):
        record = self.project(
            {"PROT-": ("n", "2.2999999999999998"), "FE": ("n", "7.0000000000000007E-2")}
        )
        self.assertEqual(record["nutrients"]["protein"]["literal"], "2.3")
        self.assertEqual(record["nutrients"]["protein"]["amount"], 2.3)
        self.assertEqual(record["nutrients"]["protein"]["cell"], "2.2999999999999998")
        self.assertEqual(record["nutrients"]["iron"]["literal"], "0.07")
        self.assertFalse(record["nutrients"]["protein"]["estimated"])
        self.assertEqual(record["nutrients"]["protein"]["sourceRow"], 13)

    def testBracketedValuesAreLabelledEstimatesAndEstimatedZeroIsKept(self):
        record = self.project(
            {"ENERC_KCAL": ("n", "168"), "FAT-": ("s", "(11.3)"), "CHOLE": ("s", "(0)")}
        )
        self.assertEqual(record["nutrients"]["fat_total"]["literal"], "(11.3)")
        self.assertTrue(record["nutrients"]["fat_total"]["estimated"])
        self.assertEqual(record["nutrients"]["cholesterol"]["amount"], 0)
        self.assertTrue(record["nutrients"]["cholesterol"]["estimated"])

    def testTraceNotDeterminedAndBlanksStayUnknownNeverZero(self):
        record = self.project(
            {
                "NA": ("s", "Tr"),
                "K": ("s", "(Tr)"),
                "CA": ("s", "-"),
                "MG": ("s", "*"),
                "P": ("s", ""),
            }
        )
        for key in ["sodium", "potassium", "calcium", "magnesium", "phosphorus"]:
            self.assertNotIn(key, record["nutrients"])
        # A macro at trace counts as assessed, so the record stays; its value stays unknown.
        record = self.project({"ENERC_KCAL": ("n", "66"), "FAT-": ("s", "Tr")})
        self.assertNotIn("fat_total", record["nutrients"])

    def testMissingEnergyOrUnassessedMacrosRejectTheRecord(self):
        for values in [
            {"ENERC_KCAL": ("s", "Tr")},
            {"ENERC_KCAL": ("s", "-")},
            {"PROT-": ("s", "-")},
            {"CHOCDF-": ("s", "")},
        ]:
            with self.assertRaises(ValueError):
                self.project(values)

    def testInvalidNumbersAndUnexpectedMarkersAreRejected(self):
        for value in [
            ("n", "-1"),
            ("n", "nan"),
            ("s", "<1"),
            ("s", "1 g"),
            ("s", "(abc)"),
            ("s", "Tr."),
        ]:
            with self.assertRaises(ValueError):
                self.project({"NA": value})

    def testIdentityDriftDuplicatesAndMovedColumnsAreRejected(self):
        review = copy.deepcopy(REVIEW)
        review["records"][0]["sourceName"] = "こめ 玄米"
        with self.assertRaises(ValueError):
            m.project(sheet({}), review)
        rows = sheet({})
        rows[14] = dict(rows[13])
        with self.assertRaises(ValueError):
            m.project(rows, REVIEW)
        rows = sheet({})
        rows[m.IDENTIFIER_ROW][100] = ("s", "NA")
        with self.assertRaises(ValueError):
            m.project(rows, REVIEW)
        rows = sheet({})
        rows[m.UNIT_ROW] = {6: ("s", "(…… g ……)")}
        with self.assertRaises(ValueError):
            m.project(rows, REVIEW)
        rows = sheet({})
        rows[2] = {}
        with self.assertRaises(ValueError):
            m.project(rows, REVIEW)

    def testPreparationNeverContradictsTheSourceName(self):
        self.assertEqual(m.preparation("まあじ 皮つき 生", "raw"), "raw")
        self.assertEqual(m.preparation("だいこん 根 皮なし 生 おろし", "raw"), "raw")
        with self.assertRaises(ValueError):
            m.preparation("うどん ゆで", "raw")
        with self.assertRaises(ValueError):
            m.preparation("うどん ゆで", "unknown")
        self.assertEqual(m.preparation("木綿豆腐", "unknown"), "unknown")
        with self.assertRaises(ValueError):
            m.preparation("木綿豆腐", "boiled")

    def testReviewedAliasesKeepTheSourceNameAndEnglishName(self):
        record = self.project()
        self.assertEqual(
            record["aliases"],
            ["white rice", "Cooked white rice", "こめ ［水稲めし］ 精白米 うるち米"],
        )
        self.assertEqual(record["notes"], "備考の例")


class MEXTReviewRuleTests(unittest.TestCase):
    def values(self, **amounts):
        base = {
            "ENERC_KCAL": ("n", "100"),
            "PROT-": ("n", "5"),
            "FAT-": ("n", "4"),
            "CHOCDF-": ("n", "12"),
            "FIB-": ("n", "0"),
        }
        base.update(amounts)
        return base

    def testAReasonedOverrideSetsAPrintedValueBackToUnknown(self):
        review = copy.deepcopy(REVIEW)
        review["records"][0]["unknownOverrides"] = {
            "FE": "Source note: trace, printed for convenience."
        }
        record = m.project(sheet(self.values()), review)[0][0]
        self.assertNotIn("iron", record["nutrients"])
        self.assertEqual(record["unknownOverrides"], ["FE"])
        for bad in [{"FE": " "}, {"XX": "reason"}]:
            review["records"][0]["unknownOverrides"] = bad
            with self.assertRaises(ValueError):
                m.project(sheet(self.values()), review)
        review["records"][0]["unknownOverrides"] = {"FE": "reason"}
        with self.assertRaises(ValueError):
            m.project(sheet(self.values(FE=("s", "Tr"))), review)

    def testEnergyThatContradictsTheMacrosIsRefusedUnlessExplained(self):
        # 4 x 6 + 9 x 19.3 + 4 x 26.7 + 2 x 3.5 = 311.5 kcal against a printed 221 (the dropped 18056 case).
        spring_roll = self.values(
            ENERC_KCAL=("n", "221"),
            **{
                "PROT-": ("n", "6"),
                "FAT-": ("n", "19.3"),
                "CHOCDF-": ("n", "30.2"),
                "FIB-": ("n", "3.5"),
            },
        )
        with self.assertRaises(ValueError):
            m.project(sheet(spring_roll), REVIEW)
        review = copy.deepcopy(REVIEW)
        review["records"][0]["energyCheckExempt"] = "Alcohol supplies energy."
        self.assertEqual(
            m.project(sheet(spring_roll), review)[0][0]["nutrients"]["energy_consumed"][
                "amount"
            ],
            221,
        )

    def testCompoundCookingWordsAreNeverRaw(self):
        for name in [
            "だいず 油揚げ 生",
            "うなぎ かば焼",
            "焼き竹輪 生",
            "蒸しかまぼこ 生",
        ]:
            with self.assertRaises(ValueError):
                m.preparation(name, "raw")
        self.assertEqual(m.preparation("だいず 油揚げ 生", "unknown"), "unknown")

    def testACookingMethodAnywhereInTheNameMeansCooked(self):
        with self.assertRaises(ValueError):
            m.preparation("さつまいも 焼き 皮つき", "unknown")


class MEXTWorkbookReaderTests(unittest.TestCase):
    def testSharedStringsRichRunsFuriganaInlineStringsAndNumbers(self):
        import tempfile
        import zipfile

        main = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
        rel = 'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
        shared = (
            f"<sst {main}><si><t>こめ</t><rPh><t>コメ</t></rPh></si>"
            "<si><r><t>(11</t></r><r><t>.3)</t></r><rPh><t>ヨミ</t></rPh></si></sst>"
        )
        sheet_xml = (
            f'<worksheet {main}><sheetData><row r="13">'
            '<c r="A13" t="s"><v>0</v></c><c r="B13" t="s"><v>1</v></c>'
            '<c r="C13"><v>2.2999999999999998</v></c>'
            '<c r="D13" t="inlineStr"><is><t>うどん</t><rPh><t>ウドン</t></rPh></is></c>'
            "</row></sheetData></worksheet>"
        )
        book = f'<workbook {main} {rel}><sheets><sheet name="表全体" sheetId="1" r:id="rId1"/></sheets></workbook>'
        rels = (
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>'
        )
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "book.xlsx"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("xl/sharedStrings.xml", shared)
                archive.writestr("xl/workbook.xml", book)
                archive.writestr("xl/_rels/workbook.xml.rels", rels)
                archive.writestr("xl/worksheets/sheet1.xml", sheet_xml)
            rows, digest = m.read_sheet(path, "表全体")
        self.assertEqual(rows[13][0], ("s", "こめ"))
        self.assertEqual(rows[13][1], ("s", "(11.3)"))
        self.assertEqual(rows[13][2], ("n", "2.2999999999999998"))
        self.assertEqual(rows[13][3], ("s", "うどん"))
        self.assertEqual(len(digest), 64)
        self.assertEqual(m.literal(*rows[13][1]), ("11.3", True))
        self.assertEqual(m.literal(*rows[13][2]), ("2.3", False))


if __name__ == "__main__":
    unittest.main()

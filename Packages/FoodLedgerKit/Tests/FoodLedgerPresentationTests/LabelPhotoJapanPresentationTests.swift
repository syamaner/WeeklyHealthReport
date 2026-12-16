import FoodLedgerApplication
import FoodLedgerDomain
@testable import FoodLedgerPresentation
import Foundation
import XCTest

/// The Japanese label switch and Confirm for a Japanese label (docs/label-photo-ai-japan-v1.md J2,
/// J3, J5 to J8 and section 6): synthetic fixtures and closures only; no network, no image framework.
@MainActor
final class LabelPhotoJapanPresentationTests: XCTestCase {
    typealias J = LabelPhotoJapanManifest
    typealias Base = LabelPhotoPresentationTests

    /// Accepts exactly the fixtures' records: `salt_to_sodium_v1` (0.6 g salt, 240.0 mg sodium) and
    /// `kj_to_kcal_v1` (1550 kJ, 370.5 kcal, as pinned in the pasted presentation fixtures).
    struct FixtureConversions: PastedLabelConversionChecking {
        func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool {
            [LabelPhotoJapanPresentationTests.sodium, LabelPhotoJapanPresentationTests.kcal].contains(record)
        }
    }

    nonisolated static let kcal = PastedLabelManifest.Conversion(nutrient: "energy_kcal", rule: "kj_to_kcal_v1", ruleVersion: "pasted-label-conversions-v1",
        sourceHeaderID: "h1", sourceRowID: "energy_kj", operandText: "1550", operandUnit: "kJ", factorText: "4.184",
        intermediateText: "370.458891", storedText: "370.5")

    nonisolated static let sodium = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
        sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.6", operandUnit: "g_salt", factorText: "2.5",
        intermediateText: "240.000000", storedText: "240.0")

    static func cell(_ row: String, _ nutrient: String, _ label: String, _ printed: String, _ decimal: String, _ unit: String,
                     parent: String? = nil) -> PastedLabelManifest.Candidate.Cell {
        .init(rowID: row, parentRowID: parent, nutrient: nutrient, printedLabel: label, headerID: "h1", basis: "per_100g", printedText: printed,
              comparator: "=", decimalText: decimal, unit: unit, canonicalUnit: unit, servingConversion: "not_applicable")
    }

    /// One 100g当たり column: the five mandatory rows, 脂質 printed 0 (J6), 糖質 read but not stored (J5),
    /// salt only, so sodium converts under `salt_to_sodium_v1` (J1).
    static let baseCells = [
            cell("energy_kcal", "energy_kcal", "熱量", "250kcal", "250", "kcal"), cell("protein", "protein", "たんぱく質", "5.2g", "5.2", "g"),
            cell("fat", "fat", "脂質", "0g", "0", "g"), cell("carbohydrate", "carbohydrate", "炭水化物", "34.6g", "34.6", "g"),
            cell("row_5", "unrecognised", "糖質", "30.1g", "30.1", "g", parent: "carbohydrate"), cell("salt", "salt", "食塩相当量", "0.6g", "0.6", "g"),
        ]

    /// The same table with energy printed per 100 g in kJ only, so kcal is calculated from it there;
    /// kcal is printed only in a second, per-serving column (1袋(45g)当たり).
    static var kilojouleCells: [PastedLabelManifest.Candidate.Cell] {
        [cell("energy_kj", "energy_kj", "エネルギー", "1550kJ", "1550", "kJ")] + baseCells.filter { $0.nutrient != "energy_kcal" }
            + [.init(rowID: "energy_kcal", parentRowID: nil, nutrient: "energy_kcal", printedLabel: "熱量", headerID: "h2", basis: "per_serving",
                     printedText: "167kcal", comparator: "=", decimalText: "167", unit: "kcal", canonicalUnit: "kcal", servingConversion: "45g")]
    }

    static func candidate(cells: [PastedLabelManifest.Candidate.Cell] = baseCells) -> PastedLabelManifest.Candidate {
        var headers: [PastedLabelManifest.Candidate.Header] = [.init(headerID: "h1", printedText: "100g当たり", basis: "per_100g", servingConversion: nil)]
        if cells.contains(where: { $0.headerID == "h2" }) {
            headers.append(.init(headerID: "h2", printedText: "1袋(45g)当たり", basis: "per_serving", servingConversion: "45g"))
        }
        return PastedLabelManifest.Candidate(route: "C", inputSHA256: Base.image.sha256, declined: false, declineReasons: [], wouldMarkReady: true,
            language: "ja", servingSize: nil, servingsPerPack: nil,
            headers: headers,
            cells: cells, warnings: ["not_stored_row: row_5"])
    }

    static func reading(estimate: J.EstimateStatement = .wholeTable, checks: [LabelReading.Check] = [],
                        cells: [PastedLabelManifest.Candidate.Cell] = baseCells, conversions: [PastedLabelManifest.Conversion] = [sodium],
                        details: J.ReadDetails = .empty) -> LabelPhotoReading {
        LabelPhotoReading(imageSHA256: Base.image.sha256, candidate: candidate(cells: cells), inferredFormat: LabelPhotoFormat.japan.rawValue,
            gate: .init(format: LabelPhotoFormat.japan.rawValue, skipped: nil, hardDeclines: [], flags: []), checks: checks,
            conversions: conversions, storedHeaderID: "h1",
            versions: .init(mapping: J.mappingVersion, gate: J.gateVersion, arithmetic: J.arithmeticVersion, conversion: J.conversionVersion),
            format: .japan, estimateStatement: estimate, japanDetails: details)
    }

    static func locations(cells: [PastedLabelManifest.Candidate.Cell] = baseCells) -> LabelPhotoManifest.Locations {
        let region = LabelPhotoManifest.Region(x: "0.4", y: "0.3", w: "0.1", h: "0.05")
        return .init(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: ["ja-JP", "en-US"],
                     records: candidate(cells: cells).cells.map { .init(item: LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID),
                                                             status: .found, region: region) })
    }

    static func request() -> LabelPhotoManifest.Request {
        .init(model: "google/gemini-4-argon", endpoint: "google-vertex/us", reasoningLimit: 500, maxOutputTokens: 2_400,
              instructionVersion: J.instructionVersion, instructionSHA256: String(repeating: "c", count: 64),
              wireSchemaVersion: J.wireSchemaVersion, wireSchemaSHA256: String(repeating: "d", count: 64),
              catalogueCheck: .init(at: 1_792_899_000_000, slug: "google/gemini-4-argon", endpoint: "google-vertex/us",
                                    inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"))
    }

    static let wireText = #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[],"rows":[],"estimate_statement":{"scope":"whole_table","rows":[]}}"#

    static func reply() -> LabelPhotoWireReply {
        .init(wireText: wireText, model: "google/gemini-4-argon", provider: "Google", generationID: "gen-ja-1", finishReason: "stop",
              attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01"),
              requestedAt: 1_792_899_900_000, completedAt: 1_792_899_910_000)
    }

    let clock = Base.Clock()
    var builder: LabelPhotoJapanConfirmation {
        LabelPhotoJapanConfirmation(clock: clock, encoder: FoundationCanonicalJSONEncoder(), digester: Base.digester, conversions: FixtureConversions())
    }

    func review(estimate: J.EstimateStatement = .wholeTable, checks: [LabelReading.Check] = [],
                cells: [PastedLabelManifest.Candidate.Cell] = baseCells, conversions: [PastedLabelManifest.Conversion] = [sodium],
                details: J.ReadDetails = .empty) throws -> LabelPhotoJapanReview {
        try builder.review(reading: Self.reading(estimate: estimate, checks: checks, cells: cells, conversions: conversions, details: details),
                           image: Base.image, reply: Self.reply(), request: Self.request(), locations: Self.locations(cells: cells))
    }

    func source(_ review: LabelPhotoJapanReview? = nil) throws -> LabelPhotoSourceModel {
        try LabelPhotoSourceModel(japanReview: review ?? self.review(), imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic rice crackers", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059311"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059310"), locale: try LedgerText("ja_JP"))
    }

    /// The Taiwan route's Confirm, from the v1 presentation fixtures.
    func taiwanSource() throws -> LabelPhotoSourceModel {
        let builder = LabelPhotoConfirmation(clock: clock, encoder: FoundationCanonicalJSONEncoder(), digester: Base.digester,
                                             conversions: Base.NoConversions())
        let review = try builder.review(reading: Base.reading(), image: Base.image, reply: Base.reply(), request: Base.request(),
                                        locations: Base.locations())
        return try LabelPhotoSourceModel(review: review, imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic crackers", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000009301"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000009300"), locale: try LedgerText("zh_TW"))
    }

    static let items = ["energy_kcal@h1", "protein@h1", "fat@h1", "carbohydrate@h1", "salt@h1"]

    // MARK: Confirm (section 6)

    func testEveryValueIsItsOwnRowToCheckAndRowsNotStoredHaveNoActions() throws {
        let model = try source()
        XCTAssertTrue(model.isJapaneseLabel)
        XCTAssertNil(model.review)
        let items = model.rows.filter(\.isAttentionItem)
        XCTAssertEqual(items.map(\.id), Self.items)
        for row in items {
            XCTAssertEqual(row.state, .toCheck, row.id)
            XCTAssertEqual(row.state.text, "Check it against the photo")
            XCTAssertTrue(row.state.needsCheck)
            XCTAssertEqual(row.actions, [.matches, .correct, .leaveUnknown], row.id)
        }
        let toushitsu = try XCTUnwrap(model.rows.first { $0.id == "row_5@h1" })
        XCTAssertEqual(toushitsu.state, .notStored)
        XCTAssertEqual(toushitsu.state.text, "Read, not stored")
        XCTAssertEqual(toushitsu.actions, [], "a row not stored has no action")
        XCTAssertFalse(toushitsu.isAttentionItem)
        XCTAssertEqual(model.readNotStoredRows.map(\.id), ["row_5@h1"])
        XCTAssertEqual(model.attentionSummary, "Japanese label: check every value against the photo.")
        XCTAssertEqual(model.blocker, "Check the 5 highlighted values against the photo.")
        XCTAssertEqual(model.sourceLine, "From a label photo, read by AI · per 100 g · Japanese label")
        XCTAssertFalse(model.sourceLine.contains("Taiwan"))
    }

    func testTheSaltRowCorrectsSodiumInMilligrams() throws {
        let model = try source()
        let salt = try XCTUnwrap(model.rows.first { $0.id == "salt@h1" })
        XCTAssertEqual(salt.unit, "mg", "the correction is of the sodium calculated from it")
        XCTAssertEqual(salt.correctionTitle, LabelPhotoText.sodiumFromSalt)
        XCTAssertEqual(model.rows.first { $0.id == "protein@h1" }?.correctionTitle, "Protein")
        XCTAssertEqual(salt.title, "Salt", "named as printed until corrected")
        XCTAssertNil(model.correct("salt@h1", text: "236"))
        let corrected = try XCTUnwrap(model.rows.first { $0.id == "salt@h1" })
        XCTAssertEqual(corrected.state, .corrected)
        XCTAssertEqual(corrected.value, "236 mg")
        XCTAssertEqual(corrected.title, "Sodium, calculated from salt equivalent", "the corrected value is sodium, and says so")
        XCTAssertEqual(corrected.accessibilityLabel, "Sodium, calculated from salt equivalent, per 100 g, 236 mg, Corrected by you")
        XCTAssertEqual(model.unresolvedCount, 4)
        // The saved entry names it the same way.
        var review = try XCTUnwrap(model.japanReview)
        for item in review.unresolved { review = try builder.check(item, in: review) }
        let manifest = try builder.manifest(review, details: PastedLabelDetails(name: "Synthetic rice crackers", brand: nil, fortification: .no))
        XCTAssertTrue(LabelPhotoSavedEntryText.japanStateLines(manifest).contains("Sodium, calculated from salt equivalent, per 100 g: Corrected by you"))
        XCTAssertFalse(LabelPhotoSavedEntryText.japanStateLines(manifest).contains { $0.hasPrefix("Salt,") })
    }

    /// A kJ source in the stored column (kcal not printed there): the correction is energy in kcal,
    /// named from the conversion's target, never sodium.
    func testAKilojouleSourceRowCorrectsEnergyInKilocalories() throws {
        let cells = Self.kilojouleCells
        let model = try source(review(cells: cells, conversions: [Self.kcal, Self.sodium]))
        let kj = try XCTUnwrap(model.rows.first { $0.id == "energy_kj@h1" })
        XCTAssertTrue(kj.isAttentionItem, "a conversion source is an item")
        XCTAssertEqual(kj.unit, "kcal")
        XCTAssertEqual(kj.correctionTitle, "Energy (kcal), calculated from energy (kJ)")
        XCTAssertFalse(kj.correctionTitle.contains("Sodium"))
        XCTAssertEqual(model.rows.first { $0.id == "salt@h1" }?.correctionTitle, LabelPhotoText.sodiumFromSalt)
        XCTAssertNil(model.correct("energy_kj@h1", text: "371"))
        let corrected = try XCTUnwrap(model.rows.first { $0.id == "energy_kj@h1" })
        XCTAssertEqual(corrected.value, "371 kcal")
        XCTAssertEqual(corrected.title, "Energy (kcal), calculated from energy (kJ)")
        XCTAssertEqual(LabelPhotoText.calculated(target: "sodium", source: "salt"), LabelPhotoText.sodiumFromSalt)
    }

    /// J7 and J8: a named estimate row whose value was not read is still named, on Confirm and on the
    /// reopened entry; with every named row unread the note stays a rows note, never the whole table.
    func testNamedEstimateRowsIncludeUnreadRowsAndAnUnreadRowIsSeenNotMatched() throws {
        let fibre = J.UnreadCell(rowID: "row_7", headerID: "h1", nutrient: "fibre", printedLabel: "食物繊維", printedValue: "1.0～2.0g")
        let details = J.ReadDetails(unreadCells: [fibre], unreadServingsPerPack: nil, servingSizeFromHeader: nil)
        let both = try XCTUnwrap(J.EstimateStatement.rows(["protein", "row_7"]))
        let onlyUnread = try XCTUnwrap(J.EstimateStatement.rows(["row_7"]))
        let candidate = Self.candidate()
        XCTAssertEqual(LabelPhotoText.estimateNote(both, candidate: candidate, details: details),
                       "The label says these values are estimates: Protein, Fibre.")
        XCTAssertEqual(LabelPhotoText.estimateNote(onlyUnread, candidate: candidate, details: details),
                       "The label says these values are estimates: Fibre.")
        XCTAssertNotEqual(LabelPhotoText.estimateNote(onlyUnread, candidate: candidate), LabelPhotoText.estimateWholeTable,
                          "rows that cannot be named stay a rows note")
        XCTAssertEqual(LabelPhotoText.estimateNote(onlyUnread, candidate: candidate), LabelPhotoText.estimateSomeRows)

        let review = try review(estimate: onlyUnread, details: details)
        XCTAssertTrue(review.findings.items.map(\.id).contains("row_7@h1"), "an unread ledger value is an item")
        // Confirm.
        let model = try source(review)
        XCTAssertEqual(model.notes.last, "The label says these values are estimates: Fibre.")
        let unread = try XCTUnwrap(model.rows.first { $0.id == "row_7@h1" })
        XCTAssertEqual(unread.value, "Not read: 1.0～2.0g")
        XCTAssertEqual(unread.matchesTitle, "Seen on the photo", "no read value to match")
        XCTAssertEqual(model.rows.first { $0.id == "protein@h1" }?.matchesTitle, "Matches the photo")
        model.matches("row_7@h1")
        XCTAssertNil(model.actionFailure)
        XCTAssertEqual(model.japanReview?.resolutions["row_7@h1"]?.resolution, .checked)
        XCTAssertEqual(model.rows.first { $0.id == "row_7@h1" }?.state, .checked)
        // Still unknown: checking an unread value stores no number.
        if case .measured? = model.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .fiber })?.value {
            XCTFail("a checked unread value stays unknown")
        }
        // The reopened entry.
        var resolved = try XCTUnwrap(model.japanReview)
        for item in resolved.unresolved { resolved = try builder.check(item, in: resolved) }
        let manifest = try builder.manifest(resolved, details: PastedLabelDetails(name: "Synthetic rice crackers", brand: nil, fortification: .no))
        let lines = LabelPhotoSavedEntryText.japanStateLines(manifest)
        XCTAssertEqual(lines.last, "The label says these values are estimates: Fibre.")
        XCTAssertTrue(lines.contains("Fibre, per 100 g: Checked by you"))
    }

    /// An unread servings-per-pack line (a printed range) is seen, not matched, like an unread value.
    func testAnUnreadServingsPerPackLineIsSeenNotMatched() throws {
        let details = J.ReadDetails(unreadCells: [], unreadServingsPerPack: "2～3", servingSizeFromHeader: nil)
        let reading = Self.reading(details: details)
        let locations = LabelPhotoJapanSource.locationsWithUnreadLines(Self.locations(), candidate: reading.candidate, details: details)
        let review = try builder.review(reading: reading, image: Base.image, reply: Self.reply(), request: Self.request(), locations: locations)
        let model = try source(review)
        let line = try XCTUnwrap(model.servingRows.first { $0.id == PastedLabelManifest.Correction.servingsPerPack })
        XCTAssertTrue(line.isAttentionItem)
        XCTAssertEqual(line.value, "Not read: 2～3")
        XCTAssertEqual(line.matchesTitle, "Seen on the photo")
        XCTAssertEqual(model.rows.first { $0.id == "protein@h1" }?.matchesTitle, "Matches the photo")
    }

    func testLogIsDisabledUntilTheLastRowIsResolvedOneAtATime() throws {
        let model = try source()
        var blockers: [String?] = []
        model.onBlockerChange = { blockers.append($0) }
        for (index, item) in Self.items.enumerated() {
            XCTAssertFalse(model.canLog, "\(Self.items.count - index) still to check")
            if item == "protein@h1" { model.leaveUnknown(item) } else { model.matches(item) }
            XCTAssertNil(model.actionFailure, item)
        }
        XCTAssertTrue(model.canLog)
        XCTAssertNil(model.blocker)
        XCTAssertNil(model.attentionSummary)
        XCTAssertEqual(blockers.last, .some(nil))
        XCTAssertEqual(model.rows.first { $0.id == "protein@h1" }?.state, .leftUnknown)
        XCTAssertEqual(model.rows.first { $0.id == "fat@h1" }?.state, .checked)
        guard case let .measured(sodium)? = model.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .sodium })?.value else {
            return XCTFail("checked salt stores the converted sodium")
        }
        XCTAssertEqual(sodium.amount, 240)
    }

    func testAFailedCheckListsItsRowsButOffersNoGroupAction() throws {
        // 4 × 5.2 + 9 × 0 + 4 × 34.6 = 159.2 against 250 kcal: the energy check fails.
        let failed = LabelReading.Check(name: "energy", basis: "per_100g", nutrient: nil, child: nil, status: .fail)
        let model = try source(review(checks: [failed]))
        let item = try XCTUnwrap(model.checkItems.first)
        XCTAssertFalse(item.offersGroupAction, "no bulk action resolves an unevaluated_locale item (J2)")
        XCTAssertFalse(item.itemIDs.isEmpty)
        let before = model.unresolvedCount
        model.checkGroup(item.id)
        XCTAssertEqual(model.unresolvedCount, before, "I've checked them resolves nothing on a Japanese label")
        XCTAssertFalse(model.canLog)
    }

    func testTheZeroAndEstimateNotesShowWhenTheyApply() throws {
        let model = try source()
        XCTAssertEqual(model.notes, [LabelPhotoText.japaneseZeroNote, "The label says these values are estimates."])
        XCTAssertTrue(LabelPhotoText.japaneseZeroNote.hasPrefix("On Japanese labels 0 may mean less than a small amount"))
        let named = try source(review(estimate: try XCTUnwrap(J.EstimateStatement.rows(["protein", "fat"]))))
        XCTAssertEqual(named.notes.last, "The label says these values are estimates: Protein, Fat.")
        let none = try source(review(estimate: .none))
        XCTAssertEqual(none.notes, [LabelPhotoText.japaneseZeroNote], "no estimate statement, no estimate note")
    }

    func testTheTaiwanSourceIsUnchanged() throws {
        let taiwan = try taiwanSource()
        XCTAssertFalse(taiwan.isJapaneseLabel)
        XCTAssertNotNil(taiwan.review)
        XCTAssertEqual(taiwan.notes, [])
        XCTAssertTrue(taiwan.sourceLine.hasSuffix("Traditional Chinese, Taiwan layout"))
        XCTAssertTrue(taiwan.checkItems.allSatisfy(\.offersGroupAction))
    }

    // MARK: Decline copy (J3, invariant 2)

    func testEveryJapanCodeHasItsOwnSentence() {
        XCTAssertEqual(LabelPhotoText.declines(["japanese_label_signs"]),
                       ["This looks like a Japanese label. Choose Japanese as the label, then read again."], "the Taiwan branch suggests the choice")
        let codes = ["unsupported_script", "not_a_food_nutrition_panel", "japanese_required_row_missing", "japanese_script_missing",
                     "unsupported_language", "duplicate_values", "value_for_undeclared_column", "row_without_column"]
        var seen: Set<String> = []
        for code in codes {
            let sentences = LabelPhotoText.declines([code], format: .japan)
            XCTAssertEqual(sentences.count, 1, code)
            XCTAssertNotEqual(sentences.first, LabelPhotoText.failedUnusable, code)
            XCTAssertTrue(seen.insert(sentences[0]).inserted, "\(code) has a sentence of its own")
        }
        XCTAssertEqual(LabelPhotoText.declines(["not_japanese"], format: .japan), [LabelPhotoText.declinedNotJapanese],
                       "the model's own decline under the Japan instruction")
        XCTAssertEqual(LabelPhotoText.declines(["no_nutrition_table"], format: .japan), [LabelPhotoText.declinedNoTable])
        XCTAssertEqual(LabelPhotoText.declines(["japanese_script_missing"], format: .japan),
                       ["This does not look like a Japanese label. If it is another kind of label, change Label, then read again."])
        let language = LabelPhotoText.declines(["unsupported_language"], format: .japan)[0]
        XCTAssertTrue(language.contains("Japanese"), "with Japanese chosen, the language sentence does not name only Taiwan and English")
        // With Taiwan chosen, the shared copy is unchanged.
        XCTAssertEqual(LabelPhotoText.declines(["unsupported_language"]), LabelPhotoText.declines(["unsupported_language"], format: .taiwan))
        XCTAssertFalse(LabelPhotoText.declines(["unsupported_language"])[0].contains("Japanese"))
    }

    func testJapanCopyHasNoEmDashOrMedicalWording() {
        let copy = [LabelPhotoText.labelChoiceTitle, LabelPhotoText.labelChoiceHint, LabelPhotoText.japaneseLabelFooter,
                    LabelPhotoText.japaneseSummary, LabelPhotoText.toCheck, LabelPhotoText.readNotStored, LabelPhotoText.japaneseZeroNote,
                    LabelPhotoText.estimateWholeTable, LabelPhotoText.sodiumFromSalt, LabelPhotoText.declinedJapaneseSigns,
                    LabelPhotoText.declinedJapaneseScript, LabelPhotoText.declinedJapaneseRowMissing, LabelPhotoText.declinedNotJapanese,
                    LabelPhotoText.declinedJapaneseLanguage, LabelPhotoText.declinedDuplicateValues, LabelPhotoText.declinedUndeclaredColumn,
                    LabelPhotoText.declinedRowWithoutColumn]
        for text in copy {
            XCTAssertFalse(text.contains("\u{2014}"), text)
            for word in ["healthy", "unhealthy", "risk", "diagnos", "too much", "too high", "should eat", "recommend"] {
                XCTAssertFalse(text.lowercased().contains(word), "\(word) in \(text)")
            }
        }
        XCTAssertTrue(LabelPhotoText.japaneseLabelFooter.contains("check every value"))
    }

    // MARK: Saved entry (reopen)

    func testTheSavedEntryNamesTheJapaneseLabelAndItsNotes() throws {
        var review = try review()
        for item in Self.items { review = try builder.check(item, in: review) }
        let manifest = try builder.manifest(review, details: PastedLabelDetails(name: "Synthetic rice crackers", brand: nil, fortification: .no))
        let lines = LabelPhotoSavedEntryText.japanStateLines(manifest)
        XCTAssertEqual(Array(lines.prefix(5)), ["Energy (kcal), per 100 g: Checked by you", "Protein, per 100 g: Checked by you",
                                                "Fat, per 100 g: Checked by you", "Carbohydrate, per 100 g: Checked by you",
                                                "Salt, per 100 g: Checked by you"])
        XCTAssertEqual(Array(lines.dropFirst(5)), [LabelPhotoText.japaneseZeroNote, LabelPhotoText.estimateWholeTable])
        XCTAssertEqual(FoodLogText.source(family: .otherSource, basis: .per100Grams, isPlainWater: false, isLabelPhoto: true, labelFormat: .japan),
                       "From a label photo · per 100 g · Japanese label")
        XCTAssertEqual(FoodLogText.source(family: .otherSource, basis: .per100Grams, isPlainWater: false, isLabelPhoto: true),
                       "From a label photo · per 100 g · Traditional Chinese, Taiwan layout", "Taiwan unchanged")
    }

    // MARK: The Label choice (UK U1, replacing the Japan J3 switch)

    final class Switch {
        var stored: LabelPhotoFormat = .taiwan
        var writes: [LabelPhotoFormat] = []
        /// The Name and Brand each Japan Confirm was built with.
        var japanDetails: [PastedLabelDetails] = []
    }

    func screen(_ script: Base.Script, switch store: Switch, japanSource: LabelPhotoSourceModel? = nil) throws -> LabelPhotoScreenModel {
        let taiwan = try taiwanSource()
        return LabelPhotoScreenModel(environment: .init(
            prepare: { _, _ in .success(Base.image) },
            read: { _, format, progress in
                script.reads += 1
                script.formats.append(format)
                progress(1)
                if script.hold {
                    while !Task.isCancelled { await Task.yield() }
                    return .failed(.cancelled)
                }
                return script.outcome
            },
            status: { script.status }, keyState: { script.key }, isOnline: { script.online }, consentOn: { script.consented },
            makeConfirm: { _, _, _ in taiwan },
            makeJapanConfirm: { _, _, details in store.japanDetails.append(details); return try japanSource ?? self.source() },
            labelFormat: { store.stored }, setLabelFormat: { store.stored = $0; store.writes.append($0) }))
    }

    func ready(_ model: LabelPhotoScreenModel) async {
        model.choose(Data([1]))
        model.useCrop(.whole)
        model.name = "Synthetic rice crackers"
        await model.refresh()
    }

    func waitUntil(_ condition: @escaping () -> Bool) async throws {
        for _ in 0..<2_000 where !condition() { await Task.yield() }
        XCTAssertTrue(condition())
    }

    func testTheSwitchIsOffByDefaultAndTaiwanIsRead() async throws {
        let script = Base.Script(); script.consented = true
        script.outcome = .declined(["unsupported_language"])
        let model = try screen(script, switch: Switch())
        XCTAssertEqual(model.labelFormat, .taiwan)
        XCTAssertEqual(model.format, .taiwan)
        await ready(model)
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 1 }
        XCTAssertEqual(script.formats, [.taiwan])
    }

    /// Read first, name later, for a Japanese reading: it is held with no name and Continue opens
    /// the Japan Confirm with the Name and Brand entered then.
    func testAJapanReadingWithNoNameWaitsAndContinueOpensTheJapanConfirm() async throws {
        let script = Base.Script(); script.consented = true
        let japan = try source()
        script.outcome = .japanReview(try review())
        let store = Switch(); store.stored = .japan
        let model = try screen(script, switch: store, japanSource: japan)
        model.choose(Data([1])); model.useCrop(.whole)
        await model.refresh()
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 1 }
        XCTAssertEqual(model.phase, .needsName)
        XCTAssertNil(model.confirmSource)
        XCTAssertTrue(store.japanDetails.isEmpty, "no Confirm is built without a name")
        model.name = "Synthetic rice crackers"; model.brand = "Synthetic brand"
        model.continueToConfirm()
        XCTAssertTrue(model.confirmSource === japan)
        XCTAssertEqual(store.japanDetails, [PastedLabelDetails(name: "Synthetic rice crackers", brand: "Synthetic brand")])
        XCTAssertEqual(script.formats, [.japan])
    }

    func testTheSwitchIsRememberedAndSelectsTheJapanRead() async throws {
        let script = Base.Script(); script.consented = true
        let japan = try source()
        script.outcome = .japanReview(try review())
        let store = Switch()
        let model = try screen(script, switch: store, japanSource: japan)
        model.setLabelFormat(.japan)
        XCTAssertEqual(model.labelFormat, .japan)
        XCTAssertEqual(store.writes, [.japan], "written through to the device preference")
        XCTAssertEqual(try screen(script, switch: store).labelFormat, .japan, "a new screen reads it back")
        await ready(model)
        model.readTapped()
        try await waitUntil { model.confirmSource != nil }
        XCTAssertEqual(script.formats, [.japan])
        XCTAssertTrue(model.confirmSource === japan, "a Japan review opens the Japan Confirm")
        XCTAssertTrue(model.confirmSource?.isJapaneseLabel == true)
        model.setLabelFormat(.taiwan)
        XCTAssertEqual(store.writes, [.japan, .taiwan])
        XCTAssertEqual(store.stored, .taiwan)
    }

    func testTogglingClearsADeclineAndIsRefusedWhileBusy() async throws {
        let script = Base.Script(); script.consented = true
        script.outcome = .declined(["japanese_label_signs"])
        let store = Switch()
        let model = try screen(script, switch: store)
        await ready(model)
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 1 }
        XCTAssertEqual(model.phase, .declined(["This looks like a Japanese label. Choose Japanese as the label, then read again."]))
        model.setLabelFormat(.japan)
        XCTAssertEqual(model.phase, .editing, "the decline was for the other format")
        // Declines of a Japan read use the Japan sentences.
        script.outcome = .declined(["japanese_script_missing"])
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 2 }
        XCTAssertEqual(model.phase, .declined([LabelPhotoText.declinedNotJapanese]))
        // While a read is under way the choice does not move (UK test 10).
        script.hold = true
        model.readTapped()
        try await waitUntil { model.isBusy }
        model.setLabelFormat(.taiwan)
        model.setLabelFormat(.uk)
        XCTAssertEqual(model.labelFormat, .japan)
        XCTAssertEqual(store.writes, [.japan])
        model.cancel()
        try await waitUntil { !model.isBusy }
    }

    func testAJapanReviewWithNoJapanConfirmIsUnusable() async throws {
        let script = Base.Script(); script.consented = true
        script.outcome = .japanReview(try review())
        let taiwan = try taiwanSource()
        let model = LabelPhotoScreenModel(environment: .init(
            prepare: { _, _ in .success(Base.image) }, read: { _, _, _ in script.outcome }, status: { script.status },
            keyState: { script.key }, isOnline: { script.online }, consentOn: { script.consented }, makeConfirm: { _, _, _ in taiwan }))
        XCTAssertEqual(model.labelFormat, .taiwan, "the default reader is Taiwan")
        model.setLabelFormat(.japan)
        await ready(model)
        model.readTapped()
        try await waitUntil { !model.isBusy && model.phase != .reading }
        XCTAssertEqual(model.phase, .failed(LabelPhotoText.failedUnusable))
        XCTAssertNil(model.confirmSource)
    }
}

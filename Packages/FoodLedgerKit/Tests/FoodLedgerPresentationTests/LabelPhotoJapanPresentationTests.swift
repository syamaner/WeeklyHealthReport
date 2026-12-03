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

    /// Accepts exactly the fixture's `salt_to_sodium_v1` record (0.6 g salt, 240.0 mg sodium).
    struct FixtureConversions: PastedLabelConversionChecking {
        func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool { record == LabelPhotoJapanPresentationTests.sodium }
    }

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
    static func candidate() -> PastedLabelManifest.Candidate {
        let cells = [
            cell("energy_kcal", "energy_kcal", "熱量", "250kcal", "250", "kcal"), cell("protein", "protein", "たんぱく質", "5.2g", "5.2", "g"),
            cell("fat", "fat", "脂質", "0g", "0", "g"), cell("carbohydrate", "carbohydrate", "炭水化物", "34.6g", "34.6", "g"),
            cell("row_5", "unrecognised", "糖質", "30.1g", "30.1", "g", parent: "carbohydrate"), cell("salt", "salt", "食塩相当量", "0.6g", "0.6", "g"),
        ]
        return PastedLabelManifest.Candidate(route: "C", inputSHA256: Base.image.sha256, declined: false, declineReasons: [], wouldMarkReady: true,
            language: "ja", servingSize: nil, servingsPerPack: nil,
            headers: [.init(headerID: "h1", printedText: "100g当たり", basis: "per_100g", servingConversion: nil)],
            cells: cells, warnings: ["not_stored_row: row_5"])
    }

    static func reading(estimate: J.EstimateStatement = .wholeTable, checks: [LabelReading.Check] = []) -> LabelPhotoReading {
        LabelPhotoReading(imageSHA256: Base.image.sha256, candidate: candidate(), inferredFormat: LabelPhotoFormat.japan.rawValue,
            gate: .init(format: LabelPhotoFormat.japan.rawValue, skipped: nil, hardDeclines: [], flags: []), checks: checks,
            conversions: [sodium], storedHeaderID: "h1",
            versions: .init(mapping: J.mappingVersion, gate: J.gateVersion, arithmetic: J.arithmeticVersion, conversion: J.conversionVersion),
            format: .japan, estimateStatement: estimate, japanDetails: .empty)
    }

    static func locations() -> LabelPhotoManifest.Locations {
        let region = LabelPhotoManifest.Region(x: "0.4", y: "0.3", w: "0.1", h: "0.05")
        return .init(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: ["ja-JP", "en-US"],
                     records: candidate().cells.map { .init(item: LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID),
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

    func review(estimate: J.EstimateStatement = .wholeTable, checks: [LabelReading.Check] = []) throws -> LabelPhotoJapanReview {
        try builder.review(reading: Self.reading(estimate: estimate, checks: checks), image: Base.image, reply: Self.reply(), request: Self.request(),
                           locations: Self.locations())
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
        XCTAssertNil(model.correct("salt@h1", text: "236"))
        let corrected = try XCTUnwrap(model.rows.first { $0.id == "salt@h1" })
        XCTAssertEqual(corrected.state, .corrected)
        XCTAssertEqual(corrected.value, "236 mg")
        XCTAssertEqual(model.unresolvedCount, 4)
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
                       ["This looks like a Japanese label. Turn on Japanese label, then read again."], "the Taiwan branch suggests the switch")
        let codes = ["unsupported_script", "not_a_food_nutrition_panel", "japanese_required_row_missing", "japanese_script_missing",
                     "unsupported_language", "duplicate_values", "value_for_undeclared_column", "row_without_column"]
        var seen: Set<String> = []
        for code in codes {
            let sentences = LabelPhotoText.declines([code], japaneseLabel: true)
            XCTAssertEqual(sentences.count, 1, code)
            XCTAssertNotEqual(sentences.first, LabelPhotoText.failedUnusable, code)
            XCTAssertTrue(seen.insert(sentences[0]).inserted, "\(code) has a sentence of its own")
        }
        XCTAssertEqual(LabelPhotoText.declines(["not_japanese"], japaneseLabel: true), [LabelPhotoText.declinedNotJapanese],
                       "the model's own decline under the Japan instruction")
        XCTAssertEqual(LabelPhotoText.declines(["no_nutrition_table"], japaneseLabel: true), [LabelPhotoText.declinedNoTable])
        XCTAssertEqual(LabelPhotoText.declines(["japanese_script_missing"], japaneseLabel: true),
                       ["This does not look like a Japanese label. Turn off Japanese label for other labels, then read again."])
        let language = LabelPhotoText.declines(["unsupported_language"], japaneseLabel: true)[0]
        XCTAssertTrue(language.contains("Japanese"), "with the switch on, the language sentence does not name only Taiwan and English")
        // With the switch off, the shared copy is unchanged.
        XCTAssertEqual(LabelPhotoText.declines(["unsupported_language"]), LabelPhotoText.declines(["unsupported_language"], japaneseLabel: false))
        XCTAssertFalse(LabelPhotoText.declines(["unsupported_language"])[0].contains("Japanese"))
    }

    func testJapanCopyHasNoEmDashOrMedicalWording() {
        let copy = [LabelPhotoText.japaneseLabelToggle, LabelPhotoText.japaneseLabelHint, LabelPhotoText.japaneseLabelFooter,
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
        XCTAssertEqual(FoodLogText.source(family: .otherSource, basis: .per100Grams, isPlainWater: false, isLabelPhoto: true, japaneseLabel: true),
                       "From a label photo · per 100 g · Japanese label")
        XCTAssertEqual(FoodLogText.source(family: .otherSource, basis: .per100Grams, isPlainWater: false, isLabelPhoto: true),
                       "From a label photo · per 100 g · Traditional Chinese, Taiwan layout", "Taiwan unchanged")
    }

    // MARK: The Japanese label switch (J3)

    final class Switch {
        var stored = false
        var writes: [Bool] = []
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
            makeJapanConfirm: { _, _, _ in try japanSource ?? self.source() },
            japaneseLabel: { store.stored }, setJapaneseLabel: { store.stored = $0; store.writes.append($0) }))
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
        XCTAssertFalse(model.japaneseLabel)
        XCTAssertEqual(model.format, .taiwan)
        await ready(model)
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 1 }
        XCTAssertEqual(script.formats, [.taiwan])
    }

    func testTheSwitchIsRememberedAndSelectsTheJapanRead() async throws {
        let script = Base.Script(); script.consented = true
        let japan = try source()
        script.outcome = .japanReview(try review())
        let store = Switch()
        let model = try screen(script, switch: store, japanSource: japan)
        model.setJapaneseLabel(true)
        XCTAssertTrue(model.japaneseLabel)
        XCTAssertEqual(store.writes, [true], "written through to the device preference")
        XCTAssertTrue(try screen(script, switch: store).japaneseLabel, "a new screen reads it back")
        await ready(model)
        model.readTapped()
        try await waitUntil { model.confirmSource != nil }
        XCTAssertEqual(script.formats, [.japan])
        XCTAssertTrue(model.confirmSource === japan, "a Japan review opens the Japan Confirm")
        XCTAssertTrue(model.confirmSource?.isJapaneseLabel == true)
        model.setJapaneseLabel(false)
        XCTAssertEqual(store.writes, [true, false])
        XCTAssertFalse(store.stored)
    }

    func testTogglingClearsADeclineAndIsRefusedWhileBusy() async throws {
        let script = Base.Script(); script.consented = true
        script.outcome = .declined(["japanese_label_signs"])
        let store = Switch()
        let model = try screen(script, switch: store)
        await ready(model)
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 1 }
        XCTAssertEqual(model.phase, .declined(["This looks like a Japanese label. Turn on Japanese label, then read again."]))
        model.setJapaneseLabel(true)
        XCTAssertEqual(model.phase, .editing, "the decline was for the other format")
        // Declines of a Japan read use the Japan sentences.
        script.outcome = .declined(["japanese_script_missing"])
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 2 }
        XCTAssertEqual(model.phase, .declined([LabelPhotoText.declinedNotJapanese]))
        // While a read is under way the switch does not move.
        script.hold = true
        model.readTapped()
        try await waitUntil { model.isBusy }
        model.setJapaneseLabel(false)
        XCTAssertTrue(model.japaneseLabel)
        XCTAssertEqual(store.writes, [true])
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
        XCTAssertFalse(model.japaneseLabel, "the default reader is off")
        model.setJapaneseLabel(true)
        await ready(model)
        model.readTapped()
        try await waitUntil { !model.isBusy && model.phase != .reading }
        XCTAssertEqual(model.phase, .failed(LabelPhotoText.failedUnusable))
        XCTAssertNil(model.confirmSource)
    }
}

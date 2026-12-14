import FoodLedgerApplication
import FoodLedgerDomain
@testable import FoodLedgerPresentation
import Foundation
import XCTest

/// The UK English Label choice and Confirm for a UK label (docs/label-photo-ai-uk-v1.md U1 to U5,
/// section 6 and 12.3): synthetic fixtures and closures only; no network, no image framework.
@MainActor
final class LabelPhotoUKPresentationTests: XCTestCase {
    typealias UK = LabelPhotoUKManifest
    typealias Base = LabelPhotoPresentationTests
    typealias Japan = LabelPhotoJapanPresentationTests

    static func cell(_ row: String, _ nutrient: String, _ label: String, _ printed: String, _ decimal: String, _ unit: String,
                     header: String = "h1", parent: String? = nil) -> PastedLabelManifest.Candidate.Cell {
        .init(rowID: row, parentRowID: parent, nutrient: nutrient, printedLabel: label, headerID: header, basis: "per_100g", printedText: printed,
              comparator: "=", decimalText: decimal, unit: unit, canonicalUnit: unit, servingConversion: "not_applicable")
    }

    /// A per 100g as-sold column and a per 100g as-prepared column; saturates printed 0 (U3), polyols
    /// read but not stored, salt only (sodium from salt at 2.5), fibre `Trace` (not declared).
    static let cells = [
        cell("energy_kcal", "energy_kcal", "Energy", "250kcal", "250", "kcal"), cell("fat", "fat", "Fat", "10.1g", "10.1", "g"),
        cell("saturates", "saturates", "of which saturates", "0g", "0", "g", parent: "fat"),
        cell("carbohydrate", "carbohydrate", "Carbohydrate", "34.6g", "34.6", "g"),
        cell("row_5", "unrecognised", "of which polyols", "0.5g", "0.5", "g", parent: "carbohydrate"),
        cell("protein", "protein", "Protein", "5.2g", "5.2", "g"), cell("salt", "salt", "Salt", "0.6g", "0.6", "g"),
        cell("energy_kcal", "energy_kcal", "Energy", "120kcal", "120", "kcal", header: "h2"),
    ]

    static let fibre = UK.Cell(rowID: "fibre", headerID: "h1", nutrient: "fibre", printedLabel: "Fibre", printedValue: "Trace")

    static var details: UK.ReadDetails {
        .init(unreadCells: [], notDeclaredCells: [fibre], unreadServingsPerPack: nil,
              headerStates: [.init(headerID: "h1", state: "as_sold"), .init(headerID: "h2", state: UK.asPrepared)])
    }

    static func candidate() -> PastedLabelManifest.Candidate {
        PastedLabelManifest.Candidate(route: "C", inputSHA256: Base.image.sha256, declined: false, declineReasons: [], wouldMarkReady: true,
            language: "en", servingSize: nil, servingsPerPack: nil,
            headers: [.init(headerID: "h1", printedText: "Per 100g", basis: "per_100g", servingConversion: nil),
                      .init(headerID: "h2", printedText: "Per 100g as prepared", basis: "per_100g", servingConversion: nil)],
            cells: cells, warnings: ["not_stored_row: row_5"])
    }

    static func reading() -> LabelPhotoReading {
        LabelPhotoReading(imageSHA256: Base.image.sha256, candidate: candidate(), inferredFormat: LabelPhotoFormat.uk.rawValue,
            gate: .init(format: LabelPhotoFormat.uk.rawValue, skipped: nil, hardDeclines: [], flags: []), checks: [],
            conversions: [Japan.sodium], storedHeaderID: "h1",
            versions: .init(mapping: UK.mappingVersion, gate: UK.gateVersion, arithmetic: UK.arithmeticVersion, conversion: UK.conversionVersion),
            format: .uk, ukDetails: details)
    }

    static func locations() -> LabelPhotoManifest.Locations {
        let region = LabelPhotoManifest.Region(x: "0.4", y: "0.3", w: "0.1", h: "0.05")
        return .init(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: UK.locatorLanguages,
                     records: candidate().cells.map { .init(item: LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID),
                                                            status: .found, region: region) })
    }

    static func request() -> LabelPhotoManifest.Request {
        .init(model: "google/gemini-4-argon", endpoint: "google-vertex/global", reasoningLimit: 500, maxOutputTokens: 2_400,
              instructionVersion: UK.instructionVersion, instructionSHA256: String(repeating: "c", count: 64),
              wireSchemaVersion: UK.wireSchemaVersion, wireSchemaSHA256: String(repeating: "d", count: 64),
              catalogueCheck: .init(at: 1_792_899_000_000, slug: "google/gemini-4-argon", endpoint: "google-vertex/global",
                                    inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"))
    }

    /// The answer the candidate was mapped from: the verifier reads its headers and rows back (U4, 12.1).
    static var wireText: String {
        func value(_ header: String, _ text: String, _ declared: String = "value") -> String {
            #"{"header_id":"\#(header)","printed_text":"\#(text)","declared":"\#(declared)"}"#
        }
        func row(_ label: String, _ nutrient: String, _ values: [String], parent: String = "none") -> String {
            #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[\#(values.joined(separator: ","))]}"#
        }
        let rows = [row("Energy", "energy_kcal", [value("h1", "250kcal"), value("h2", "120kcal")]), row("Fat", "fat", [value("h1", "10.1g")]),
                    row("of which saturates", "saturates", [value("h1", "0g")], parent: "fat"),
                    row("Carbohydrate", "carbohydrate", [value("h1", "34.6g")]),
                    row("of which polyols", "unrecognised", [value("h1", "0.5g")], parent: "carbohydrate"),
                    row("Protein", "protein", [value("h1", "5.2g")]), row("Salt", "salt", [value("h1", "0.6g")]),
                    row("Fibre", "fibre", [value("h1", "Trace", "not_declared")])]
        return #"{"declined":false,"decline_reasons":[],"language":"en","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"Per 100g","basis":"per_100g","state":"as_sold"},{"header_id":"h2","printed_text":"Per 100g as prepared","basis":"per_100g","state":"as_prepared"}],"rows":["# + rows.joined(separator: ",") + "]}"
    }

    static func reply() -> LabelPhotoWireReply {
        .init(wireText: wireText,
              model: "google/gemini-4-argon", provider: "Google", generationID: "gen-uk-1", finishReason: "stop",
              attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01"),
              requestedAt: 1_792_899_900_000, completedAt: 1_792_899_910_000)
    }

    let clock = Base.Clock()
    var builder: LabelPhotoUKConfirmation {
        LabelPhotoUKConfirmation(clock: clock, encoder: FoundationCanonicalJSONEncoder(), digester: Base.digester,
                                 conversions: Japan.FixtureConversions())
    }

    func review() throws -> LabelPhotoUKReview {
        try builder.review(reading: Self.reading(), image: Base.image, reply: Self.reply(), request: Self.request(), locations: Self.locations())
    }

    func source(_ review: LabelPhotoUKReview? = nil) throws -> LabelPhotoSourceModel {
        try LabelPhotoSourceModel(ukReview: review ?? self.review(), imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000063311"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000063310"), locale: try LedgerText("en_GB"))
    }

    static let items = ["energy_kcal@h1", "fat@h1", "saturates@h1", "carbohydrate@h1", "protein@h1", "salt@h1"]

    // MARK: Confirm (section 6)

    func testEveryValueIsItsOwnRowWithNoBulkActionAndTheSummaryAndSourceNameTheUKLabel() throws {
        let model = try source()
        XCTAssertTrue(model.isUKLabel)
        XCTAssertFalse(model.isJapaneseLabel)
        XCTAssertNil(model.review)
        XCTAssertNotNil(model.ukReview)
        XCTAssertEqual(model.labelFormat, .uk)
        let items = model.rows.filter(\.isAttentionItem)
        XCTAssertEqual(items.map(\.id), Self.items)
        for row in items {
            XCTAssertEqual(row.state, .toCheck, row.id)
            XCTAssertEqual(row.actions, [.matches, .correct, .leaveUnknown], row.id)
        }
        XCTAssertTrue(model.checkItems.allSatisfy { !$0.offersGroupAction }, "U2: one row at a time, no bulk action")
        XCTAssertEqual(model.attentionSummary, LabelPhotoText.ukSummary)
        XCTAssertEqual(model.attentionSummary, "UK label: check every value against the photo.")
        XCTAssertEqual(model.sourceLine, "From a label photo, read by AI · per 100 g · UK English label")
        XCTAssertFalse(model.sourceLine.contains("Taiwan"))
        XCTAssertEqual(model.rows.first { $0.id == "salt@h1" }?.correctionTitle, "Sodium, calculated from salt")
        XCTAssertEqual(model.rows.first { $0.id == "salt@h1" }?.unit, "mg")
    }

    func testReadNotStoredAsPreparedAndNotDeclaredRowsAreShownAsSuch() throws {
        let model = try source()
        let polyols = try XCTUnwrap(model.rows.first { $0.id == "row_5@h1" })
        XCTAssertEqual(polyols.state, .notStored)
        XCTAssertEqual(polyols.state.text, "Read, not stored")
        XCTAssertEqual(polyols.actions, [])
        let prepared = try XCTUnwrap(model.rows.first { $0.id == "energy_kcal@h2" })
        XCTAssertEqual(prepared.state, .preparedNotStored)
        XCTAssertEqual(prepared.state.text, "As prepared, not stored")
        XCTAssertEqual(prepared.actions, [], "U4: an as-prepared value is never offered")
        XCTAssertFalse(prepared.isAttentionItem)
        let fibre = try XCTUnwrap(model.rows.first { $0.id == "fibre@h1" })
        XCTAssertEqual(fibre.state, .notDeclared)
        XCTAssertEqual(fibre.state.text, "Not declared")
        XCTAssertEqual(fibre.value, "Trace", "what was printed, never a zero; the state says Not declared")
        XCTAssertFalse(fibre.isAttentionItem, "a not-declared value is never a row to check")
        XCTAssertEqual(fibre.actions, [.correct])
        XCTAssertEqual(fibre.correctTitle, "Enter a value")
        XCTAssertFalse(fibre.state.needsCheck)
    }

    func testTheZeroNoteShowsWhenAStoredValueWasPrintedZero() throws {
        XCTAssertEqual(try source().notes, [LabelPhotoText.ukZeroNote])
        XCTAssertEqual(LabelPhotoText.ukZeroNote, "On UK labels 0 g may mean less than 0.5 g per 100 g (0.1 g for saturates, 0.01 g for salt).")
    }

    func testANotDeclaredValueIsEnteredRemovedAndNeverBlocksLog() throws {
        let model = try source()
        let unresolved = model.unresolvedCount
        XCTAssertNil(model.correct("fibre@h1", text: "1.2"))
        let entered = try XCTUnwrap(model.rows.first { $0.id == "fibre@h1" })
        XCTAssertEqual(entered.state, .entered)
        XCTAssertEqual(entered.value, "1.2 g")
        XCTAssertEqual(entered.actions, [.correct, .leaveUnknown])
        XCTAssertEqual(entered.leaveUnknownTitle, "Remove my value")
        XCTAssertEqual(model.unresolvedCount, unresolved, "an entry resolves no item and needs none")
        model.leaveUnknown("fibre@h1")
        let removed = try XCTUnwrap(model.rows.first { $0.id == "fibre@h1" })
        XCTAssertEqual(removed.state, .notDeclared)
        XCTAssertEqual(removed.value, "Trace")
        // Log waits for each value, one at a time.
        for id in Self.items {
            XCTAssertFalse(model.canLog, id)
            model.matches(id)
        }
        XCTAssertTrue(model.canLog)
    }

    func testTheSavedEntryNamesTheUKLabelItsEntryAndItsZeroNote() throws {
        var review = try review()
        review = try builder.enter(notDeclared: "fibre@h1", value: .init(decimalText: "1.2", unit: "g", comparator: "="), in: review)
        for item in Self.items { review = try builder.check(item, in: review) }
        let manifest = try builder.manifest(review, details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no))
        let lines = LabelPhotoSavedEntryText.ukStateLines(manifest)
        XCTAssertEqual(Array(lines.prefix(6)), ["Energy (kcal), per 100 g: Checked by you", "Fat, per 100 g: Checked by you",
                                                "Saturated fat, per 100 g: Checked by you", "Carbohydrate, per 100 g: Checked by you",
                                                "Protein, per 100 g: Checked by you", "Salt, per 100 g: Checked by you"])
        XCTAssertTrue(lines.contains("Fibre, per 100 g: Not declared, entered by you"))
        XCTAssertEqual(lines.last, LabelPhotoText.ukZeroNote)
        XCTAssertEqual(FoodLogText.source(family: .otherSource, basis: .per100Grams, isPlainWater: false, isLabelPhoto: true, labelFormat: .uk),
                       "From a label photo · per 100 g · UK English label")
    }

    // MARK: Decline copy and the Label choice copy (U1, section 6)

    func testEveryUKCodeHasItsOwnSentenceAndTaiwanCopyIsUnchanged() {
        XCTAssertEqual(LabelPhotoText.declines([LabelPhotoReading.chooseUKEnglishCopyKey]), [LabelPhotoText.declinedChooseUKEnglish],
                       "a Taiwan read inferring UK suggests choosing UK English")
        XCTAssertEqual(LabelPhotoReading.chooseUKEnglishCopyKey, "layout_not_supported_choose_uk_english")
        let codes = ["as_prepared_only", "not_english", "two_basis_header", "duplicate_values", "value_for_undeclared_column",
                     "row_without_column", "unsupported_script", "layout_not_supported", "unsupported_language"]
        var seen: Set<String> = []
        for code in codes {
            let sentences = LabelPhotoText.declines([code], format: .uk)
            XCTAssertEqual(sentences.count, 1, code)
            XCTAssertNotEqual(sentences.first, LabelPhotoText.failedUnusable, code)
            XCTAssertTrue(seen.insert(sentences[0]).inserted, "\(code) has a sentence of its own")
        }
        XCTAssertEqual(LabelPhotoText.declines(["not_a_food_nutrition_panel"], format: .uk), [LabelPhotoText.declinedSupplement])
        XCTAssertEqual(LabelPhotoText.declines(["no_nutrition_table"], format: .uk), [LabelPhotoText.declinedNoTable])
        // The UK sentences never reach a Taiwan or Japan read.
        XCTAssertEqual(LabelPhotoText.declines(["as_prepared_only"]), LabelPhotoText.declines(["as_prepared_only"], format: .taiwan))
        XCTAssertNotEqual(LabelPhotoText.declines(["layout_not_supported"]), [LabelPhotoText.declinedNotUK])
        XCTAssertNotEqual(LabelPhotoText.declines(["unsupported_language"], format: .japan), [LabelPhotoText.declinedUKLanguage])
    }

    func testTheLabelChoiceCopy() {
        XCTAssertEqual(LabelPhotoFormat.allCases.map(LabelPhotoText.labelChoiceName), ["Taiwan", "Japanese", "UK English"])
        XCTAssertEqual(LabelPhotoText.labelChoiceFooter(.uk), LabelPhotoText.ukLabelFooter)
        XCTAssertEqual(LabelPhotoText.labelChoiceFooter(.japan), LabelPhotoText.japaneseLabelFooter)
        XCTAssertEqual(LabelPhotoText.labelChoiceFooter(.taiwan), LabelPhotoText.taiwanLabelFooter)
        XCTAssertTrue(LabelPhotoText.ukLabelFooter.contains("check every value"))
        let copy = [LabelPhotoText.labelChoiceTitle, LabelPhotoText.labelChoiceHint, LabelPhotoText.taiwanLabelFooter, LabelPhotoText.ukLabelFooter,
                    LabelPhotoText.ukSummary, LabelPhotoText.ukZeroNote, LabelPhotoText.notDeclared, LabelPhotoText.enterValue,
                    LabelPhotoText.removeValue, LabelPhotoText.preparedNotStored, LabelPhotoText.ukLayout, LabelPhotoText.declinedChooseUKEnglish,
                    LabelPhotoText.declinedNotUK, LabelPhotoText.declinedNotEnglish, LabelPhotoText.declinedAsPreparedOnly,
                    LabelPhotoText.declinedTwoBasisHeader, LabelPhotoText.declinedUKScript, LabelPhotoText.declinedUKLanguage]
            + LabelPhotoFormat.allCases.map(LabelPhotoText.labelChoiceName)
        for text in copy {
            XCTAssertFalse(text.contains("\u{2014}"), text)
            for word in ["healthy", "unhealthy", "risk", "diagnos", "too much", "too high", "should eat", "recommend", "switch"] {
                XCTAssertFalse(text.lowercased().contains(word), "\(word) in \(text)")
            }
        }
    }

    // MARK: The Label choice on the screen (U1)

    func testAUKChoiceReadsTheUKFormatAndOpensTheUKConfirm() async throws {
        let script = Base.Script(); script.consented = true
        let uk = try source()
        script.outcome = .ukReview(try review())
        let store = Japan.Switch()
        var ukDetails: [PastedLabelDetails] = []
        let taiwan = try Japan().taiwanSource()
        let model = LabelPhotoScreenModel(environment: .init(
            prepare: { _, _ in .success(Base.image) },
            read: { _, format, progress in script.reads += 1; script.formats.append(format); progress(1); return script.outcome },
            status: { script.status }, keyState: { script.key }, isOnline: { script.online }, consentOn: { script.consented },
            makeConfirm: { _, _, _ in taiwan },
            makeUKConfirm: { _, _, details in ukDetails.append(details); return uk },
            labelFormat: { store.stored }, setLabelFormat: { store.stored = $0; store.writes.append($0) }))
        model.setLabelFormat(.uk)
        XCTAssertEqual(store.writes, [.uk])
        model.choose(Data([1])); model.useCrop(.whole)
        model.name = "Synthetic oat biscuits"
        await model.refresh()
        model.readTapped()
        for _ in 0..<2_000 where model.confirmSource == nil { await Task.yield() }
        XCTAssertEqual(script.formats, [.uk])
        XCTAssertTrue(model.confirmSource === uk)
        XCTAssertTrue(model.confirmSource?.isUKLabel == true)
        XCTAssertEqual(ukDetails.map(\.name), ["Synthetic oat biscuits"])
    }

    func testAUKReviewWithNoUKConfirmIsUnusable() async throws {
        let script = Base.Script(); script.consented = true
        script.outcome = .ukReview(try review())
        let taiwan = try Japan().taiwanSource()
        let model = LabelPhotoScreenModel(environment: .init(
            prepare: { _, _ in .success(Base.image) }, read: { _, _, _ in script.outcome }, status: { script.status },
            keyState: { script.key }, isOnline: { script.online }, consentOn: { script.consented }, makeConfirm: { _, _, _ in taiwan }))
        model.setLabelFormat(.uk)
        model.choose(Data([1])); model.useCrop(.whole); model.name = "Synthetic oat biscuits"
        await model.refresh()
        model.readTapped()
        for _ in 0..<2_000 where model.isBusy || model.phase == .reading { await Task.yield() }
        XCTAssertEqual(model.phase, .failed(LabelPhotoText.failedUnusable))
        XCTAssertNil(model.confirmSource)
    }
}

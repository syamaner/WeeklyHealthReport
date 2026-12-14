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
                     header: String = "h1", parent: String? = nil, basis: String = "per_100g",
                     serving: String = "not_applicable") -> PastedLabelManifest.Candidate.Cell {
        .init(rowID: row, parentRowID: parent, nutrient: nutrient, printedLabel: label, headerID: header, basis: basis, printedText: printed,
              comparator: "=", decimalText: decimal, unit: unit, canonicalUnit: unit, servingConversion: serving)
    }

    /// A per 100g as-sold column and a per 100g as-prepared column; saturates printed 0 (U3), polyols
    /// read but not stored, salt only (sodium from salt at 2.5), fibre `Trace` (not declared).
    /// With `zeroElsewhere`, saturates print 0.1g in the stored column and 0g only in an as-sold
    /// `Per 30g serving` column `h3` that is not stored (section 6: no zero note then).
    static func cells(zeroElsewhere: Bool = false) -> [PastedLabelManifest.Candidate.Cell] { [
        cell("energy_kcal", "energy_kcal", "Energy", "250kcal", "250", "kcal"), cell("fat", "fat", "Fat", "10.1g", "10.1", "g"),
        zeroElsewhere ? cell("saturates", "saturates", "of which saturates", "0.1g", "0.1", "g", parent: "fat")
            : cell("saturates", "saturates", "of which saturates", "0g", "0", "g", parent: "fat"),
        cell("carbohydrate", "carbohydrate", "Carbohydrate", "34.6g", "34.6", "g"),
        cell("row_5", "unrecognised", "of which polyols", "0.5g", "0.5", "g", parent: "carbohydrate"),
        cell("protein", "protein", "Protein", "5.2g", "5.2", "g"), cell("salt", "salt", "Salt", "0.6g", "0.6", "g"),
        cell("energy_kcal", "energy_kcal", "Energy", "120kcal", "120", "kcal", header: "h2"),
    ] + (zeroElsewhere ? [cell("saturates", "saturates", "of which saturates", "0g", "0", "g", header: "h3", parent: "fat",
                               basis: "per_serving", serving: "30g")] : []) }

    static let fibre = UK.Cell(rowID: "fibre", headerID: "h1", nutrient: "fibre", printedLabel: "Fibre", printedValue: "Trace")

    static func details(zeroElsewhere: Bool = false) -> UK.ReadDetails {
        .init(unreadCells: [], notDeclaredCells: [fibre], unreadServingsPerPack: nil,
              headerStates: [.init(headerID: "h1", state: "as_sold"), .init(headerID: "h2", state: UK.asPrepared)]
                + (zeroElsewhere ? [.init(headerID: "h3", state: "as_sold")] : []))
    }

    static func candidate(zeroElsewhere: Bool = false) -> PastedLabelManifest.Candidate {
        PastedLabelManifest.Candidate(route: "C", inputSHA256: Base.image.sha256, declined: false, declineReasons: [], wouldMarkReady: true,
            language: "en", servingSize: nil, servingsPerPack: nil,
            headers: [.init(headerID: "h1", printedText: "Per 100g", basis: "per_100g", servingConversion: nil),
                      .init(headerID: "h2", printedText: "Per 100g as prepared", basis: "per_100g", servingConversion: nil)]
                + (zeroElsewhere ? [.init(headerID: "h3", printedText: "Per 30g serving", basis: "per_serving", servingConversion: "30g")] : []),
            cells: cells(zeroElsewhere: zeroElsewhere), warnings: ["not_stored_row: row_5"])
    }

    static func reading(zeroElsewhere: Bool = false) -> LabelPhotoReading {
        LabelPhotoReading(imageSHA256: Base.image.sha256, candidate: candidate(zeroElsewhere: zeroElsewhere), inferredFormat: LabelPhotoFormat.uk.rawValue,
            gate: .init(format: LabelPhotoFormat.uk.rawValue, skipped: nil, hardDeclines: [], flags: []), checks: [],
            conversions: [Japan.sodium], storedHeaderID: "h1",
            versions: .init(mapping: UK.mappingVersion, gate: UK.gateVersion, arithmetic: UK.arithmeticVersion, conversion: UK.conversionVersion),
            format: .uk, ukDetails: details(zeroElsewhere: zeroElsewhere))
    }

    static func locations(zeroElsewhere: Bool = false) -> LabelPhotoManifest.Locations {
        let region = LabelPhotoManifest.Region(x: "0.4", y: "0.3", w: "0.1", h: "0.05")
        return .init(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: UK.locatorLanguages,
                     records: candidate(zeroElsewhere: zeroElsewhere).cells.map { .init(item: LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID),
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
    static func wireText(zeroElsewhere: Bool = false) -> String {
        func value(_ header: String, _ text: String, _ declared: String = "value") -> String {
            #"{"header_id":"\#(header)","printed_text":"\#(text)","declared":"\#(declared)"}"#
        }
        func row(_ label: String, _ nutrient: String, _ values: [String], parent: String = "none") -> String {
            #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[\#(values.joined(separator: ","))]}"#
        }
        let rows = [row("Energy", "energy_kcal", [value("h1", "250kcal"), value("h2", "120kcal")]), row("Fat", "fat", [value("h1", "10.1g")]),
                    row("of which saturates", "saturates", zeroElsewhere ? [value("h1", "0.1g"), value("h3", "0g")] : [value("h1", "0g")],
                        parent: "fat"),
                    row("Carbohydrate", "carbohydrate", [value("h1", "34.6g")]),
                    row("of which polyols", "unrecognised", [value("h1", "0.5g")], parent: "carbohydrate"),
                    row("Protein", "protein", [value("h1", "5.2g")]), row("Salt", "salt", [value("h1", "0.6g")]),
                    row("Fibre", "fibre", [value("h1", "Trace", "not_declared")])]
        return #"{"declined":false,"decline_reasons":[],"language":"en","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"Per 100g","basis":"per_100g","state":"as_sold"},{"header_id":"h2","printed_text":"Per 100g as prepared","basis":"per_100g","state":"as_prepared"}"#
            + (zeroElsewhere ? #",{"header_id":"h3","printed_text":"Per 30g serving","basis":"per_serving","state":"as_sold"}"# : "")
            + #"],"rows":["# + rows.joined(separator: ",") + "]}"
    }

    static func reply(zeroElsewhere: Bool = false) -> LabelPhotoWireReply {
        .init(wireText: wireText(zeroElsewhere: zeroElsewhere),
              model: "google/gemini-4-argon", provider: "Google", generationID: "gen-uk-1", finishReason: "stop",
              attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01"),
              requestedAt: 1_792_899_900_000, completedAt: 1_792_899_910_000)
    }

    /// The fixture conversions, plus sodium calculated from a bounded salt (`<0.5g`).
    struct FixtureConversions: PastedLabelConversionChecking {
        func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool {
            Japan.FixtureConversions().storedTextMatches(record)
                || [boundedSodium("0.501", "<", "200.400000", "200.4"), boundedSodium("0.5", "<=", "200.000000", "200.0")].contains(record)
        }
    }
    nonisolated static func boundedSodium(_ operand: String, _ comparator: String, _ intermediate: String,
                                          _ stored: String) -> PastedLabelManifest.Conversion {
        .init(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1", sourceHeaderID: "h1",
              sourceRowID: "salt", operandText: operand, operandUnit: "g_salt", factorText: "2.5", intermediateText: intermediate,
              storedText: stored, comparator: comparator, rounding: "outward")
    }

    let clock = Base.Clock()
    var builder: LabelPhotoUKConfirmation {
        LabelPhotoUKConfirmation(clock: clock, encoder: FoundationCanonicalJSONEncoder(), digester: Base.digester,
                                 conversions: FixtureConversions())
    }

    func review(zeroElsewhere: Bool = false) throws -> LabelPhotoUKReview {
        try builder.review(reading: Self.reading(zeroElsewhere: zeroElsewhere), image: Base.image, reply: Self.reply(zeroElsewhere: zeroElsewhere),
                           request: Self.request(), locations: Self.locations(zeroElsewhere: zeroElsewhere))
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
        XCTAssertTrue(LabelPhotoText.showsUKZeroNote(["saturates@h1"], storedHeaderID: "h1"))
        XCTAssertFalse(LabelPhotoText.showsUKZeroNote(["saturates@h3"], storedHeaderID: "h1"))
        XCTAssertFalse(LabelPhotoText.showsUKZeroNote(["saturates@h10"], storedHeaderID: "h1"), "the whole header ID, not a prefix")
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

    /// Section 6 (blind review fold): a 0 printed only in an as-sold column that is not stored shows no
    /// note, on Confirm or on the saved entry; the record still lists that cell.
    func testAZeroPrintedOnlyInAColumnNotStoredShowsNoNote() throws {
        var review = try review(zeroElsewhere: true)
        XCTAssertEqual(review.printedZeroCells, ["saturates@h3"])
        XCTAssertEqual(review.storedHeaderID, "h1")
        XCTAssertEqual(try source(review).notes, [], "no stored cell printed 0")
        for item in review.unresolved { review = try builder.check(item, in: review) }
        let manifest = try builder.manifest(review, details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no))
        XCTAssertEqual(manifest.printedZeroCells, ["saturates@h3"], "the record member is unchanged")
        XCTAssertFalse(LabelPhotoSavedEntryText.ukStateLines(manifest).contains(LabelPhotoText.ukZeroNote))
    }

    /// The saved entry names a corrected salt cell by the sodium calculated from it, in the UK wording.
    func testACorrectedSaltIsNamedAsSodiumFromSaltOnTheSavedEntry() throws {
        var review = try review()
        review = try builder.correct("salt@h1", value: .init(decimalText: "236", unit: "mg", comparator: "="), in: review)
        for item in Self.items where item != "salt@h1" { review = try builder.check(item, in: review) }
        let manifest = try builder.manifest(review, details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no))
        let lines = LabelPhotoSavedEntryText.ukStateLines(manifest)
        XCTAssertTrue(lines.contains("Sodium, calculated from salt, per 100 g: Corrected by you"), "\(lines)")
        XCTAssertFalse(lines.contains { $0.contains("salt equivalent") }, "the Japan wording never reaches a UK entry")
    }

    /// Once a value is entered the action reads "Change my value"; every action on a not-declared row
    /// is spoken with its row and column (blind review fold).
    func testAnEnteredValueReadsChangeMyValueAndEveryActionNamesItsRow() throws {
        let model = try source()
        let fresh = try XCTUnwrap(model.rows.first { $0.id == "fibre@h1" })
        XCTAssertEqual(fresh.correctTitle, "Enter a value")
        XCTAssertEqual(fresh.correctAccessibilityLabel, "Enter a value, Fibre, per 100 g")
        XCTAssertNil(model.correct("fibre@h1", text: "1.2"))
        let entered = try XCTUnwrap(model.rows.first { $0.id == "fibre@h1" })
        XCTAssertEqual(entered.correctTitle, "Change my value")
        XCTAssertEqual(LabelPhotoText.changeValue, "Change my value")
        XCTAssertEqual(entered.correctAccessibilityLabel, "Change my value, Fibre, per 100 g")
        XCTAssertEqual(entered.leaveUnknownAccessibilityLabel, "Remove my value, Fibre, per 100 g")
        // An item's buttons keep their visible titles, as before.
        let protein = try XCTUnwrap(model.rows.first { $0.id == "protein@h1" })
        XCTAssertEqual(protein.correctAccessibilityLabel, protein.correctTitle)
        XCTAssertEqual(protein.leaveUnknownAccessibilityLabel, protein.leaveUnknownTitle)
    }

    /// Codex review fold: on a corrected UK value, checking restores the label's reading, so the action
    /// names it (and the sodium calculated from salt); an uncorrected value keeps "Matches the photo".
    func testACorrectedUKValuesCheckActionNamesTheLabelsReading() throws {
        let model = try source()
        XCTAssertEqual(model.rows.first { $0.id == "protein@h1" }?.matchesTitle, "Matches the photo")
        XCTAssertNil(model.correct("protein@h1", text: "5.4"))
        let protein = try XCTUnwrap(model.rows.first { $0.id == "protein@h1" })
        XCTAssertEqual(protein.matchesTitle, "Use the label's value: 5.2g")
        XCTAssertEqual(protein.matchesAccessibilityLabel, "Use the label's value, 5.2g")
        XCTAssertNil(model.correct("salt@h1", text: "236"))
        let salt = try XCTUnwrap(model.rows.first { $0.id == "salt@h1" })
        XCTAssertEqual(salt.matchesTitle, "Use the label's value: 0.6g · Sodium 240 mg · Calculated")
        XCTAssertEqual(salt.matchesAccessibilityLabel, "Use the label's value, 0.6g; sodium 240 milligrams, calculated")
        model.matches("protein@h1")
        let restored = try XCTUnwrap(model.rows.first { $0.id == "protein@h1" })
        XCTAssertEqual(restored.value, "5.2g", "the label's reading is restored")
        XCTAssertEqual(restored.state, .checked)
        XCTAssertEqual(restored.matchesTitle, "Matches the photo")
        // Japan keeps its wording: a corrected Japanese value still reads "Matches the photo".
        let japan = try Japan().source()
        XCTAssertNil(japan.correct("protein@h1", text: "5.4"))
        XCTAssertEqual(japan.rows.first { $0.id == "protein@h1" }?.matchesTitle, "Matches the photo")
    }

    /// A variant of the fixture review: other cells or conversions, printed serving lines and unread cells.
    func variant(cells: [PastedLabelManifest.Candidate.Cell]? = nil, conversions: [PastedLabelManifest.Conversion]? = nil,
                 servingSize: PastedLabelManifest.Candidate.ServingSize? = nil, unread: [UK.Cell] = [],
                 unreadServingsPerPack: String? = nil) throws -> LabelPhotoSourceModel {
        let base = Self.candidate()
        let candidate = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: "en", servingSize: servingSize, servingsPerPack: nil, headers: base.headers,
            cells: cells ?? base.cells, warnings: base.warnings)
        let details = UK.ReadDetails(unreadCells: unread, notDeclaredCells: [Self.fibre], unreadServingsPerPack: unreadServingsPerPack,
                                     headerStates: Self.details().headerStates)
        let r = Self.reading()
        let reading = LabelPhotoReading(imageSHA256: r.imageSHA256, candidate: candidate, inferredFormat: r.inferredFormat, gate: r.gate,
            checks: [], conversions: conversions ?? r.conversions, storedHeaderID: "h1", versions: r.versions, format: .uk, ukDetails: details)
        // The answer and the locations follow the variant: a bounded salt, an unread sugars row, the serving lines.
        var wire = Self.wireText()
        if let salt = candidate.cells.first(where: { $0.nutrient == "salt" && $0.headerID == "h1" && $0.comparator != "=" }) {
            wire = wire.replacingOccurrences(of: #""printed_text":"0.6g","declared":"value""#,
                                             with: #""printed_text":"\#(salt.printedText)","declared":"bound""#)
        }
        for cell in unread {
            wire = String(wire.dropLast(2)) + #",{"printed_label":"\#(cell.printedLabel)","nutrient":"\#(cell.nutrient)","parent_nutrient":"carbohydrate","values":[{"header_id":"h1","printed_text":"\#(cell.printedValue)","declared":"value"}]}]}"#
        }
        if let servingSize { wire = wire.replacingOccurrences(of: #""serving_size_text":"unknown""#, with: #""serving_size_text":"\#(servingSize.printedText)""#) }
        if let unreadServingsPerPack {
            wire = wire.replacingOccurrences(of: #""servings_per_pack_text":"unknown""#, with: #""servings_per_pack_text":"\#(unreadServingsPerPack)""#)
        }
        let reply = Self.reply()
        let shownReply = LabelPhotoWireReply(wireText: wire, model: reply.model, provider: reply.provider, generationID: reply.generationID,
            finishReason: reply.finishReason, attempts: reply.attempts, usage: reply.usage, requestedAt: reply.requestedAt, completedAt: reply.completedAt)
        let base0 = Self.locations()
        var records = candidate.cells.map { LabelPhotoManifest.Location(item: LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID),
                                                                                status: .found, region: base0.records[0].region) }
        if servingSize != nil { records.append(.init(item: PastedLabelManifest.Correction.servingSize, status: .notFound, region: nil)) }
        if unreadServingsPerPack != nil { records.append(.init(item: PastedLabelManifest.Correction.servingsPerPack, status: .notFound, region: nil)) }
        let locations = LabelPhotoManifest.Locations(locatorVersion: base0.locatorVersion, visionRevision: base0.visionRevision,
                                                     languages: base0.languages, records: records)
        return try source(try builder.review(reading: reading, image: Base.image, reply: shownReply, request: Self.request(),
                                             locations: locations))
    }

    /// Codex round 2 fold: sodium calculated from a bounded salt keeps its bound in the restore action,
    /// rounded outward, on screen and in VoiceOver.
    func testTheRestoreActionKeepsACalculatedBound() throws {
        // A fractional bound (<0.501g salt is sodium below 200.4 mg) is shown rounded outward, 201 mg; an
        // inclusive bound reads "up to" (Codex round 3 fold).
        for (printed, comparator, decimal, sodium, title, spoken) in [
            ("<0.501g", "<", "0.501", Self.boundedSodium("0.501", "<", "200.400000", "200.4"),
             "Use the label's value: <0.501g · Sodium less than 201 mg · Calculated",
             "Use the label's value, <0.501g; sodium less than 201 milligrams, calculated"),
            ("<=0.5g", "<=", "0.5", Self.boundedSodium("0.5", "<=", "200.000000", "200.0"),
             "Use the label's value: <=0.5g · Sodium up to 200 mg · Calculated",
             "Use the label's value, <=0.5g; sodium up to 200 milligrams, calculated"),
        ] {
            let bounded = Self.cells().map { $0.nutrient == "salt" && $0.headerID == "h1"
                ? PastedLabelManifest.Candidate.Cell(rowID: "salt", parentRowID: nil, nutrient: "salt", printedLabel: "Salt", headerID: "h1",
                                                     basis: "per_100g", printedText: printed, comparator: comparator, decimalText: decimal,
                                                     unit: "g", canonicalUnit: "g", servingConversion: "not_applicable") : $0 }
            let model = try variant(cells: bounded, conversions: [sodium])
            XCTAssertNil(model.correct("salt@h1", text: "150"), printed)
            let salt = try XCTUnwrap(model.rows.first { $0.id == "salt@h1" })
            XCTAssertEqual(salt.matchesTitle, title)
            XCTAssertEqual(salt.matchesAccessibilityLabel, spoken)
        }
    }

    /// Codex round 2 fold: on UK rows a corrected serving line names the printed line it restores, and on a
    /// printed but unread value the person entered, the action that clears it says so.
    func testUKRestoreAndClearActionsSayWhatTheyDo() throws {
        let sugars = UK.Cell(rowID: "sugars", headerID: "h1", nutrient: "sugars", printedLabel: "of which sugars", printedValue: "approx 1g")
        let model = try variant(servingSize: .init(printedText: "30g", decimalText: "30", unit: "g", canonicalUnit: "g"), unread: [sugars],
                                unreadServingsPerPack: "about 5")
        let serving = try XCTUnwrap(model.servingRows.first { $0.id == PastedLabelManifest.Correction.servingSize })
        XCTAssertEqual(serving.matchesTitle, "Matches the photo")
        XCTAssertNil(model.correct(PastedLabelManifest.Correction.servingSize, text: "35"))
        let corrected = try XCTUnwrap(model.servingRows.first { $0.id == PastedLabelManifest.Correction.servingSize })
        XCTAssertEqual(corrected.value, "35 g")
        XCTAssertEqual(corrected.matchesTitle, "Use the label's value: 30g")
        XCTAssertEqual(corrected.matchesAccessibilityLabel, "Use the label's value, 30g")
        model.matches(PastedLabelManifest.Correction.servingSize)
        XCTAssertEqual(model.servingRows.first { $0.id == PastedLabelManifest.Correction.servingSize }?.value, "30g", "the printed line is restored")
        // Codex round 3 fold: a serving line with no recognised quantity has nothing to restore; checking a
        // value entered for it clears that value, and the action says so.
        let about = try variant(servingSize: .init(printedText: "Serving size about 30g", decimalText: nil, unit: nil, canonicalUnit: nil))
        let size = PastedLabelManifest.Correction.servingSize
        if about.servingRows.first(where: { $0.id == size })?.actions.contains(.matches) == true {
            XCTAssertEqual(about.servingRows.first { $0.id == size }?.matchesTitle, "Matches the photo")
            XCTAssertNil(about.correct(size, text: "35"))
            let entered = try XCTUnwrap(about.servingRows.first { $0.id == size })
            XCTAssertEqual(entered.value, "35 g")
            XCTAssertEqual(entered.matchesTitle, "Remove my value")
            XCTAssertEqual(entered.matchesAccessibilityLabel, "Remove my value")
            about.matches(size)
            XCTAssertEqual(about.servingRows.first { $0.id == size }?.value, "Serving size about 30g")
        } else {
            XCTFail("a printed serving line with no quantity is an item to check")
        }

        XCTAssertEqual(model.rows.first { $0.id == "sugars@h1" }?.matchesTitle, "Seen on the photo")
        XCTAssertNil(model.correct("sugars@h1", text: "1.0"))
        let entered = try XCTUnwrap(model.rows.first { $0.id == "sugars@h1" })
        XCTAssertEqual(entered.value, "1.0 g")
        XCTAssertEqual(entered.matchesTitle, "Remove my value")
        model.matches("sugars@h1")
        let cleared = try XCTUnwrap(model.rows.first { $0.id == "sugars@h1" })
        XCTAssertEqual(cleared.value, "Not read: approx 1g", "the entered value is gone; the row stays unknown")
        XCTAssertEqual(cleared.matchesTitle, "Seen on the photo")

        let pack = PastedLabelManifest.Correction.servingsPerPack
        XCTAssertEqual(model.servingRows.first { $0.id == pack }?.matchesTitle, "Seen on the photo")
        XCTAssertNil(model.correct(pack, text: "5"))
        XCTAssertEqual(model.servingRows.first { $0.id == pack }?.matchesTitle, "Remove my value")
    }

    /// Codex review fold: two portion columns are never both read "per serving"; the weight, or the
    /// printed heading, tells them apart, on Confirm and on the saved entry.
    func testColumnsSharingABasisAreNamedApart() throws {
        typealias Header = PastedLabelManifest.Candidate.Header
        let headers: [Header] = [.init(headerID: "h1", printedText: "Per 100g", basis: "per_100g", servingConversion: nil),
                                 .init(headerID: "h2", printedText: "Per biscuit (12.5g)", basis: "per_serving", servingConversion: "12.5g"),
                                 .init(headerID: "h3", printedText: "Per 2 biscuits (25g)", basis: "per_serving", servingConversion: "25g"),
                                 .init(headerID: "h4", printedText: "Per 100g as prepared", basis: "per_100g", servingConversion: nil)]
        XCTAssertEqual(LabelPhotoText.ukColumnNames(headers, prepared: ["h4"]),
                       ["h1": "per 100 g", "h2": "per serving (12.5g)", "h3": "per serving (25g)", "h4": "per 100 g"])
        let unweighed: [Header] = [.init(headerID: "h2", printedText: "Per biscuit", basis: "per_serving", servingConversion: nil),
                                   .init(headerID: "h3", printedText: "Per bar", basis: "per_serving", servingConversion: nil)]
        XCTAssertEqual(LabelPhotoText.ukColumnNames(unweighed, prepared: []), ["h2": "per serving (Per biscuit)", "h3": "per serving (Per bar)"])
        let sameWeight: [Header] = [.init(headerID: "h2", printedText: "Per biscuit (12.5g)", basis: "per_serving", servingConversion: "12.5g"),
                                    .init(headerID: "h3", printedText: "Per piece (12.5g)", basis: "per_serving", servingConversion: "12.5g")]
        XCTAssertEqual(LabelPhotoText.ukColumnNames(sameWeight, prepared: []),
                       ["h2": "per serving (Per biscuit (12.5g))", "h3": "per serving (Per piece (12.5g))"])
        // The saved entry's lines use the same names.
        var review = try review()
        for item in review.unresolved { review = try builder.check(item, in: review) }
        let m = try builder.manifest(review, details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no))
        let candidate = PastedLabelManifest.Candidate(route: m.candidate.route, inputSHA256: m.candidate.inputSHA256, declined: false,
            declineReasons: [], wouldMarkReady: true, language: "en", servingSize: nil, servingsPerPack: nil, headers: Array(headers.prefix(3)),
            cells: [Self.cell("fat", "fat", "Fat", "10.1g", "10.1", "g"),
                    Self.cell("fat", "fat", "Fat", "1.3g", "1.3", "g", header: "h2", basis: "per_serving", serving: "12.5g"),
                    Self.cell("fat", "fat", "Fat", "2.5g", "2.5", "g", header: "h3", basis: "per_serving", serving: "25g")], warnings: [])
        let at = m.attention[0].at
        let shown = LabelPhotoUKManifest(image: m.image, request: m.request, response: m.response, identityMapping: m.identityMapping,
            candidate: candidate, locations: m.locations, storedHeaderID: "h1", conversions: [], flagsShown: [], checksFailed: [], corrections: [],
            attention: ["fat@h1", "fat@h2", "fat@h3"].map { .init(item: $0, reasons: [.unevaluatedLocale], resolution: .checked, at: at) },
            readDetails: .init(unreadCells: [], notDeclaredCells: [], unreadServingsPerPack: nil,
                               headerStates: ["h1", "h2", "h3"].map { .init(headerID: $0, state: "as_sold") }),
            correctionItems: [], name: m.name, brand: m.brand)
        XCTAssertEqual(LabelPhotoSavedEntryText.ukStateLines(shown), ["Fat, per 100 g: Checked by you", "Fat, per serving (12.5g): Checked by you",
                                                                      "Fat, per serving (25g): Checked by you"])
    }

    /// Codex review fold: entered salt keeps its comparator when shown, so a bound is never an amount.
    func testEnteredSaltKeepsItsComparator() {
        func record(_ comparator: String?) -> PastedLabelManifest.Conversion {
            .init(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1", sourceHeaderID: "h1",
                  sourceRowID: "salt", operandText: "0.5", operandUnit: "g_salt", factorText: "2.5", intermediateText: "200.000000",
                  storedText: "200.0", comparator: comparator)
        }
        let locale = Locale(identifier: "en_GB")
        XCTAssertEqual(LabelPhotoSourceModel.enteredSalt(record("<"), locale: locale), "< 0.5 g")
        XCTAssertEqual(LabelPhotoSourceModel.enteredSalt(record("<="), locale: locale), "<= 0.5 g")
        XCTAssertEqual(LabelPhotoSourceModel.enteredSalt(record(nil), locale: locale), "0.5 g")
        XCTAssertEqual(LabelPhotoSourceModel.enteredSalt(record("="), locale: locale), "0.5 g")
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
        XCTAssertEqual(LabelPhotoText.declines(["as_prepared_only"]), ["The app could not read the table in this photo. Crop to one nutrition table, then try again."])
        XCTAssertEqual(LabelPhotoText.declines(["layout_not_supported"]), ["The app cannot read this label layout yet. It reads Traditional Chinese (Taiwan layout) labels."])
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
                    LabelPhotoText.removeValue, LabelPhotoText.changeValue, LabelPhotoText.preparedNotStored, LabelPhotoText.ukLayout, LabelPhotoText.declinedChooseUKEnglish,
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

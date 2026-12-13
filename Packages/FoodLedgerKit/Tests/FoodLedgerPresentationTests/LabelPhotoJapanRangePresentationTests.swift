import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
@testable import FoodLedgerPresentation
import Foundation
import XCTest

/// Confirm for a Japanese label printing ranges (docs/label-photo-ai-japan-ranges-v1.md section 6 and
/// contract tests 9 and 11): the range row, its VoiceOver label, each resolution and the calculated sodium
/// range. Synthetic fixtures and closures only.
@MainActor
final class LabelPhotoJapanRangePresentationTests: XCTestCase {
    typealias J = LabelPhotoJapanManifest
    typealias P = LabelPhotoJapanPresentationTests
    typealias Base = LabelPhotoPresentationTests

    /// The salt port's range method, worked by hand for 0.3 to 0.6 g salt (120.0 to 240.0 mg sodium).
    struct Salt: LabelSaltToSodiumConverting {
        func sodium(fromSaltText decimalText: String, comparator: String, sourceHeaderID: String,
                    sourceRowID: String) -> PastedLabelManifest.Conversion? {
            decimalText == "0.4" && comparator == "=" ? Self.entered : nil
        }
        /// 0.4 g salt entered for the salt range: 160.0 mg sodium, the record the real converter emits (checked in
        /// the reading tests, `testTheEnteredSaltFixtureIsTheRealConvertersRecord`).
        static let entered = LabelPhotoJapanSaltFixtures.enteredPointFour
        func sodiumRange(lowerText: String, upperText: String, sourceHeaderID: String,
                         sourceRowID: String) -> (lower: PastedLabelManifest.Conversion, upper: PastedLabelManifest.Conversion)? {
            if lowerText == "0.1234", upperText == "0.5678" { return (Self.fineLower, Self.fineUpper) }
            if lowerText == "3.1", upperText == "3.4" { return (Self.wideLower, Self.wideUpper) }
            guard lowerText == "0.3", upperText == "0.6" else { return nil }
            return (Self.lower, Self.upper)
        }
        static let lower = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
            sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.3", operandUnit: "g_salt", factorText: "2.5",
            intermediateText: "120.000000", storedText: "120.0", comparator: ">=", rounding: "outward")
        /// 0.1234 to 0.5678 g salt: 49.36 mg rounded down to 49.3, 227.12 mg rounded up to 227.2.
        static let fineLower = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
            sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.1234", operandUnit: "g_salt", factorText: "2.5",
            intermediateText: "49.360000", storedText: "49.3", comparator: ">=", rounding: "outward")
        static let fineUpper = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
            sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.5678", operandUnit: "g_salt", factorText: "2.5",
            intermediateText: "227.120000", storedText: "227.2", comparator: "<=", rounding: "outward")
        /// 3.1 to 3.4 g salt: 1,240 to 1,360 mg sodium.
        static let wideLower = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
            sourceHeaderID: "h1", sourceRowID: "salt", operandText: "3.1", operandUnit: "g_salt", factorText: "2.5",
            intermediateText: "1240.000000", storedText: "1240.0", comparator: ">=", rounding: "outward")
        static let wideUpper = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
            sourceHeaderID: "h1", sourceRowID: "salt", operandText: "3.4", operandUnit: "g_salt", factorText: "2.5",
            intermediateText: "1360.000000", storedText: "1360.0", comparator: "<=", rounding: "outward")
        static let upper = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
            sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.6", operandUnit: "g_salt", factorText: "2.5",
            intermediateText: "240.000000", storedText: "240.0", comparator: "<=", rounding: "outward")
    }

    struct Conversions: PastedLabelConversionChecking {
        func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool {
            [Salt.lower, Salt.upper, Salt.fineLower, Salt.fineUpper, Salt.entered, Salt.wideLower, Salt.wideUpper].contains(record)
        }
    }

    /// The fixture table without its read salt; fibre printed 0.5～1.2 g and salt 0.3～0.6 g, both unread.
    static let cells = P.baseCells.filter { $0.nutrient != "salt" }
    static let unread = [J.UnreadCell(rowID: "fibre", headerID: "h1", nutrient: "fibre", printedLabel: "食物繊維", printedValue: "0.5～1.2g"),
                         J.UnreadCell(rowID: "salt", headerID: "h1", nutrient: "salt", printedLabel: "食塩相当量", printedValue: "0.3～0.6g")]
    static let details = J.ReadDetails(unreadCells: unread, unreadServingsPerPack: nil, servingSizeFromHeader: nil)

    /// The Japan builder whose replay port (ranges contract 7.3) answers with a scripted read: what the reader
    /// gives for this fixture's wire text (the fixture's own read, under mapping v2), fixed by the test and
    /// never taken from a stored manifest. This layer cannot run the real reader.
    static func replaying(_ reading: LabelPhotoReading, salt: (any LabelSaltToSodiumConverting)? = Salt()) -> LabelPhotoJapanConfirmation {
        LabelPhotoJapanConfirmation(clock: Base.Clock(), encoder: FoundationCanonicalJSONEncoder(), digester: Base.digester,
                                    conversions: Conversions(), saltConverter: salt, replay: scriptedReplay(reading))
    }

    /// The scripted replay port for a fixture's read (under mapping v2), for the builder and the save service.
    static func scriptedReplay(_ reading: LabelPhotoReading) -> ScriptedLabelPhotoJapanReplay {
        let versions = LabelPhotoReading.Versions(mapping: LabelPhotoJapanManifestV3.mappingVersion, gate: reading.versions.gate,
                                                  arithmetic: reading.versions.arithmetic, conversion: reading.versions.conversion)
        let replayed = LabelPhotoReading(imageSHA256: reading.imageSHA256, candidate: reading.candidate, inferredFormat: reading.inferredFormat,
            gate: reading.gate, checks: reading.checks, conversions: reading.conversions, storedHeaderID: reading.storedHeaderID,
            versions: versions, format: .japan, estimateStatement: reading.estimateStatement, japanDetails: reading.japanDetails,
            japanRanges: reading.japanRanges)
        return ScriptedLabelPhotoJapanReplay(replayed)
    }

    /// The stored response the range rows come from: each range is that response's own cell (7.2).
    static func reply(_ unread: [J.UnreadCell], cells: [PastedLabelManifest.Candidate.Cell] = cells) -> LabelPhotoWireReply {
        // One wire row per row ID, in the table's order (so 糖質 stays row_5), with its value in each column.
        var order: [String] = []
        var rows: [String: (label: String, nutrient: String, values: [String])] = [:]
        func add(_ rowID: String, _ label: String, _ nutrient: String, _ header: String, _ text: String) {
            if rows[rowID] == nil { order.append(rowID); rows[rowID] = (label, nutrient, []) }
            rows[rowID]?.values.append(#"{"header_id":"\#(header)","printed_text":"\#(text)"}"#)
        }
        for cell in cells { add(cell.rowID, cell.printedLabel, cell.nutrient, cell.headerID, cell.printedText) }
        for cell in unread { add(cell.rowID, cell.printedLabel, cell.nutrient, cell.headerID, cell.printedValue) }
        let wireRows = order.compactMap { id in rows[id].map {
            #"{"printed_label":"\#($0.label)","nutrient":"\#($0.nutrient)","parent_nutrient":"none","values":[\#($0.values.joined(separator: ","))]}"#
        } }
        var headers = [#"{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"}"#]
        if cells.contains(where: { $0.headerID == "h2" }) || unread.contains(where: { $0.headerID == "h2" }) {
            headers.append(#"{"header_id":"h2","printed_text":"1袋(45g)当たり","basis":"per_serving"}"#)
        }
        let wire = #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"unknown","servings_per_pack_text":"unknown","headers":[\#(headers.joined(separator: ","))],"rows":[\#(wireRows.joined(separator: ","))],"estimate_statement":{"scope":"none","rows":[]}}"#
        let base = P.reply()
        return LabelPhotoWireReply(wireText: wire, model: base.model, provider: base.provider, generationID: base.generationID,
                                   finishReason: base.finishReason, attempts: base.attempts, usage: base.usage,
                                   requestedAt: base.requestedAt, completedAt: base.completedAt)
    }

    /// Confirm over any fixture table: the cells read, the unread cells, a builder and a display locale.
    static func reading(unread: [J.UnreadCell], cells: [PastedLabelManifest.Candidate.Cell] = cells) -> LabelPhotoReading {
        let details = J.ReadDetails(unreadCells: unread, unreadServingsPerPack: nil, servingSizeFromHeader: nil)
        let base = P.reading(estimate: .none, cells: cells, conversions: [], details: details)
        return LabelPhotoReading(imageSHA256: base.imageSHA256, candidate: base.candidate, inferredFormat: base.inferredFormat, gate: base.gate,
            checks: [], conversions: [], storedHeaderID: "h1", versions: base.versions, format: .japan, estimateStatement: J.EstimateStatement.none,
            japanDetails: details, japanRanges: LabelPhotoJapanManifestV3.rangeCells(details, referenceIntakeHeaders: []) { _, _ in nil })
    }

    func source(unread: [J.UnreadCell], cells: [PastedLabelManifest.Candidate.Cell] = cells,
                builder: LabelPhotoJapanConfirmation? = nil) throws -> LabelPhotoSourceModel {
        let reading = Self.reading(unread: unread, cells: cells)
        let builder = builder ?? Self.replaying(reading)
        let review = try builder.review(reading: reading, image: Base.image, reply: Self.reply(unread, cells: cells), request: P.request(),
                                        locations: P.locations(cells: cells))
        return try LabelPhotoSourceModel(japanReview: review, imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic ranged crackers", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059411"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059410"), locale: try LedgerText("ja_JP"))
    }

    func source() throws -> LabelPhotoSourceModel {
        let base = P.reading(estimate: .none, cells: Self.cells, conversions: [], details: Self.details)
        let reading = LabelPhotoReading(imageSHA256: base.imageSHA256, candidate: base.candidate, inferredFormat: base.inferredFormat, gate: base.gate,
            checks: [], conversions: [], storedHeaderID: "h1", versions: base.versions, format: .japan, estimateStatement: J.EstimateStatement.none,
            japanDetails: Self.details, japanRanges: LabelPhotoJapanManifestV3.rangeCells(Self.details, referenceIntakeHeaders: []) { _, _ in nil })
        let builder = Self.replaying(reading)
        let review = try builder.review(reading: reading, image: Base.image, reply: Self.reply(Self.unread), request: P.request(),
                                        locations: P.locations(cells: Self.cells))
        return try LabelPhotoSourceModel(japanReview: review, imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic ranged crackers", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059411"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059410"), locale: try LedgerText("ja_JP"))
    }

    func row(_ source: LabelPhotoSourceModel, _ id: String) throws -> LabelPhotoSourceModel.Row {
        try XCTUnwrap(source.rows.first { $0.id == id })
    }

    func testTheRangeRowShowsTheLabelsRangeAndItsVoiceOverLabel() throws {
        let source = try source()
        let fibre = try row(source, "fibre@h1")
        XCTAssertEqual(fibre.value, "Label prints a range: 0.5 to 1.2 g")
        XCTAssertEqual(fibre.actions, [.matches, .correct, .leaveUnknown], "Check, Enter a value and Leave unknown")
        XCTAssertEqual(fibre.matchesTitle, LabelPhotoText.matchesPhoto, "a printed range has a value to match")
        XCTAssertTrue(fibre.accessibilityLabel.contains("between 0.5 and 1.2 grams"), fibre.accessibilityLabel)
        XCTAssertFalse(fibre.accessibilityLabel.contains("～"))
        XCTAssertEqual(fibre.state, .toCheck)
    }

    func testASaltRangeShowsTheCalculatedSodiumRange() throws {
        let salt = try row(try source(), "salt@h1")
        XCTAssertEqual(salt.value, "Label prints a range: 0.3 to 0.6 g · Sodium 120 to 240 mg · Calculated")
        XCTAssertTrue(salt.accessibilityLabel.contains("sodium between 120 and 240 milligrams, calculated"), salt.accessibilityLabel)
    }

    func testEachResolutionAndTheStoredValues() throws {
        let source = try source()
        source.matches("fibre@h1")
        XCTAssertEqual(try row(source, "fibre@h1").state, .checked)
        source.matches("salt@h1")
        let nutrients = source.input.candidates[0].candidate.nutrients
        guard case let .bounded(fibre) = nutrients.entries.first(where: { $0.key == .fiber })?.value else { return XCTFail("fibre bound") }
        XCTAssertEqual(fibre.lower, 0.5); XCTAssertEqual(fibre.upper, 1.2)
        // Display text and the Copy all line share the bound display (no aggregation change).
        XCTAssertEqual(NutrientOriginText.amount(.bounded(fibre), origin: .printed), "0.5 to 1.2 g")
        guard case let .bounded(sodium) = nutrients.entries.first(where: { $0.key == .sodium })?.value else { return XCTFail("sodium bound") }
        XCTAssertEqual(sodium.lower, 120); XCTAssertEqual(sodium.upper, 240)
        XCTAssertEqual(NutrientOriginText.amount(.bounded(sodium), origin: .calculated(rule: "salt_to_sodium_v1")), "120 to 240 mg · Calculated")

        XCTAssertNil(source.correct("fibre@h1", text: "0.8"))
        XCTAssertEqual(try row(source, "fibre@h1").state, .entered)
        XCTAssertEqual(try row(source, "fibre@h1").value, "0.8 g")
        source.leaveUnknown("fibre@h1")
        XCTAssertEqual(try row(source, "fibre@h1").state, .leftUnknown)
        guard case .unknown = source.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .fiber })?.value else {
            return XCTFail("left unknown")
        }
    }

    func testACheckedRangeThatStoresNothingSaysSo() throws {
        let unread = Self.unread + [J.UnreadCell(rowID: "fibre_2", headerID: "h1", nutrient: "fibre", printedLabel: "食物繊維", printedValue: "0.6～1.4g")]
        let details = J.ReadDetails(unreadCells: unread, unreadServingsPerPack: nil, servingSizeFromHeader: nil)
        let base = P.reading(estimate: .none, cells: Self.cells, conversions: [], details: details)
        let reading = LabelPhotoReading(imageSHA256: base.imageSHA256, candidate: base.candidate, inferredFormat: base.inferredFormat, gate: base.gate,
            checks: [], conversions: [], storedHeaderID: "h1", versions: base.versions, format: .japan, estimateStatement: J.EstimateStatement.none,
            japanDetails: details, japanRanges: LabelPhotoJapanManifestV3.rangeCells(details, referenceIntakeHeaders: []) { _, _ in nil })
        let builder = Self.replaying(reading)
        let review = try builder.review(reading: reading, image: Base.image, reply: Self.reply(unread), request: P.request(),
                                        locations: P.locations(cells: Self.cells))
        let checked = try builder.check("fibre@h1", in: review)
        let source = try LabelPhotoSourceModel(japanReview: checked, imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic ranged crackers", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059411"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059410"), locale: try LedgerText("ja_JP"))
        XCTAssertEqual(try row(source, "fibre@h1").value, "Label prints a range: 0.5 to 1.2 g · " + LabelPhotoText.rangeStaysUnknown)
        XCTAssertEqual(try row(source, "fibre_2@h1").value, "Label prints a range: 0.6 to 1.4 g", "unchecked: no note yet")
    }

    /// A salt range beside printed sodium is no item: it shows the label's range, read but not stored.
    func testASaltRangeBesideSodiumShowsTheRangeReadNotStored() throws {
        let cells = Self.cells + [P.cell("sodium", "sodium", "ナトリウム", "200mg", "200", "mg")]
        let base = P.reading(estimate: .none, cells: cells, conversions: [], details: Self.details)
        let reading = LabelPhotoReading(imageSHA256: base.imageSHA256, candidate: base.candidate, inferredFormat: base.inferredFormat, gate: base.gate,
            checks: [], conversions: [], storedHeaderID: "h1", versions: base.versions, format: .japan, estimateStatement: J.EstimateStatement.none,
            japanDetails: Self.details, japanRanges: LabelPhotoJapanManifestV3.rangeCells(Self.details, referenceIntakeHeaders: []) { _, _ in nil })
        let builder = Self.replaying(reading)
        let review = try builder.review(reading: reading, image: Base.image, reply: Self.reply(Self.unread, cells: cells), request: P.request(), locations: P.locations(cells: cells))
        let source = try LabelPhotoSourceModel(japanReview: review, imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic ranged crackers", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059411"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059410"), locale: try LedgerText("ja_JP"))
        let salt = try row(source, "salt@h1")
        XCTAssertEqual(salt.value, "Label prints a range: 0.3 to 0.6 g")
        XCTAssertEqual(salt.state, .notStored)
        XCTAssertEqual(salt.state.text, LabelPhotoText.readNotStored)
        XCTAssertFalse(salt.isAttentionItem)
        XCTAssertTrue(salt.accessibilityLabel.contains("between 0.3 and 0.6 grams"), salt.accessibilityLabel)
    }

    /// Left unknown, a salt range no longer implies a calculated sodium (fix round 1, item 8).
    func testALeftUnknownSaltRangeShowsNoCalculatedSodium() throws {
        let source = try source()
        source.leaveUnknown("salt@h1")
        let salt = try row(source, "salt@h1")
        XCTAssertEqual(salt.state, .leftUnknown)
        XCTAssertEqual(salt.value, "Label prints a range: 0.3 to 0.6 g")
        XCTAssertFalse(salt.accessibilityLabel.contains("sodium between"), salt.accessibilityLabel)
    }

    /// The saved entry shows a stored bound as a bound, scaled to the logged amount, never "Unknown"
    /// (fix round 1, item 6). The day total keeps its known-minimum rule.
    func testTheSavedEntryShowsAStoredBoundScaledToTheAmount() throws {
        func bound(_ lower: Double?, _ upper: Double, closed: Bool, unit: NutrientUnit, sourceUnit: String,
                   transforms: [NutrientTransform] = []) throws -> NutrientValue {
            let provenance = NutrientProvenance(sourceKind: .userVerifiedPanel, sourceID: try ExternalIdentifier(LabelPhotoSource.sourceID),
                sourceReleaseID: try ExternalIdentifier("label-photo:fixture-v1"), evidenceID: try RandomLedgerIDGenerator().makeID(EvidenceTag.self),
                capturedAt: Date(timeIntervalSince1970: 1_792_900_000), transforms: transforms)
            return .bounded(try NutrientBounds(lower: lower, upper: upper, lowerClosed: lower != nil, upperClosed: closed, origin: .measured, unit: unit,
                sourceValue: .bounded(SourceBoundedNutrientValue(lower: lower, upper: upper, lowerClosed: lower != nil, upperClosed: closed,
                    unit: LedgerText(sourceUnit), basis: .per100Grams)), provenance: [provenance]))
        }
        let en = Locale(identifier: "en_GB")
        let unknown = FoodIntakeTotal(key: .fiber, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
        let half = 0.5  // 50 g of a per 100 g label
        XCTAssertEqual(FoodLogText.nutrient(unknown, stored: try bound(0.5, 1.2, closed: true, unit: .grams, sourceUnit: "g"), scale: 1, locale: en),
                       "0.5 to 1.2 g")
        XCTAssertEqual(FoodLogText.nutrient(unknown, stored: try bound(0.5, 1.2, closed: true, unit: .grams, sourceUnit: "g"), scale: half, locale: en),
                       "0.25 to 0.6 g")
        XCTAssertEqual(FoodLogText.nutrient(unknown, stored: try bound(nil, 0.5, closed: false, unit: .grams, sourceUnit: "g"), scale: half, locale: en),
                       "Less than 0.25 g", "an upper bound only (未満)")
        let salt = [NutrientTransform(transformID: try LedgerText("salt_to_sodium_v1"), transformVersion: try LedgerText("pasted-label-conversions-v1"))]
        let sodium = FoodIntakeTotal(key: .sodium, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
        XCTAssertEqual(FoodLogText.nutrient(sodium, stored: try bound(120, 240, closed: true, unit: .milligrams, sourceUnit: "g_salt", transforms: salt),
                                            scale: 1, locale: en), "120 to 240 mg · Calculated")
        XCTAssertEqual(FoodLogText.nutrient(unknown, stored: .unknown(.notDeclared), scale: 1, locale: en), "Unknown")
        XCTAssertEqual(FoodLogText.nutrient(unknown, stored: try bound(0.5, 1.2, closed: true, unit: .grams, sourceUnit: "g"), scale: nil, locale: en),
                       "Unknown", "an unscalable amount stays unknown")
    }

    // MARK: Fix round 2

    static func savedBound(_ lower: Double?, _ upper: Double, closed: Bool = true, unit: NutrientUnit = .grams, sourceUnit: String = "g",
                           origin: BoundOrigin = .measured, transforms: [NutrientTransform] = []) throws -> NutrientValue {
        let provenance = NutrientProvenance(sourceKind: origin == .augmented ? .genericCompositionDataset : .userVerifiedPanel,
            sourceID: try ExternalIdentifier(LabelPhotoSource.sourceID),
            sourceReleaseID: try ExternalIdentifier("label-photo:fixture-v1"), evidenceID: try RandomLedgerIDGenerator().makeID(EvidenceTag.self),
            capturedAt: Date(timeIntervalSince1970: 1_792_900_000), transforms: transforms)
        return .bounded(try NutrientBounds(lower: lower, upper: upper, lowerClosed: lower != nil, upperClosed: closed, origin: origin, unit: unit,
            sourceValue: .bounded(SourceBoundedNutrientValue(lower: lower, upper: upper, lowerClosed: lower != nil, upperClosed: closed,
                unit: LedgerText(sourceUnit), basis: .per100Grams)), provenance: [provenance]))
    }

    /// Scaled bounds round outward at the shown precision and never collapse or narrow.
    func testASavedBoundRoundsOutwardAndNeverShowsZeroAsAnUpperEnd() throws {
        let en = Locale(identifier: "en_GB")
        let fibre = FoodIntakeTotal(key: .fiber, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
        XCTAssertEqual(FoodLogText.nutrient(fibre, stored: try Self.savedBound(0.06, 0.14), scale: 0.01, locale: en), "0 to 0.002 g",
                       "0.0006 to 0.0014 g: lower down, upper up")
        XCTAssertEqual(FoodLogText.nutrient(fibre, stored: try Self.savedBound(nil, 0.04, closed: false), scale: 0.01, locale: en),
                       "Less than 0.001 g", "never 'Less than 0 g'")
        let salt = [NutrientTransform(transformID: try LedgerText("salt_to_sodium_v1"), transformVersion: try LedgerText("pasted-label-conversions-v1"))]
        let sodium = FoodIntakeTotal(key: .sodium, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
        XCTAssertEqual(FoodLogText.nutrient(sodium, stored: try Self.savedBound(49.3, 227.2, unit: .milligrams, sourceUnit: "g_salt", transforms: salt),
                                            scale: 0.5, locale: en), "24 to 114 mg · Calculated", "24.65 to 113.6 mg, whole and outward")
    }

    /// An augmented bound (a Ciqual "< 0.1 g") is an estimate, as its exact values are.
    func testAnAugmentedSavedBoundIsMarkedEstimated() throws {
        let fibre = FoodIntakeTotal(key: .fiber, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
        XCTAssertEqual(FoodLogText.nutrient(fibre, stored: try Self.savedBound(nil, 0.1, closed: false, origin: .augmented), scale: 1,
                                            locale: Locale(identifier: "en_GB")), "Less than 0.1 g · Estimated")
    }

    func testASavedBoundUsesTheLocale() throws {
        let fibre = FoodIntakeTotal(key: .fiber, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
        XCTAssertEqual(FoodLogText.nutrient(fibre, stored: try Self.savedBound(0.5, 1.2), scale: 1, locale: Locale(identifier: "de_DE")),
                       "0,5 to 1,2 g")
    }

    /// Without a salt converter a salt range's sodium cannot be calculated: Matches the photo is not offered.
    func testASaltRangeWithoutAConverterOffersNoMatch() throws {
        let base = P.reading(estimate: .none, cells: Self.cells, conversions: [], details: Self.details)
        let reading = LabelPhotoReading(imageSHA256: base.imageSHA256, candidate: base.candidate, inferredFormat: base.inferredFormat, gate: base.gate,
            checks: [], conversions: [], storedHeaderID: "h1", versions: base.versions, format: .japan, estimateStatement: J.EstimateStatement.none,
            japanDetails: Self.details, japanRanges: LabelPhotoJapanManifestV3.rangeCells(Self.details, referenceIntakeHeaders: []) { _, _ in nil })
        let builder = Self.replaying(reading, salt: nil)
        let review = try builder.review(reading: reading, image: Base.image, reply: Self.reply(Self.unread), request: P.request(),
                                        locations: P.locations(cells: Self.cells))
        let source = try LabelPhotoSourceModel(japanReview: review, imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic ranged crackers", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059411"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059410"), locale: try LedgerText("ja_JP"))
        XCTAssertEqual(try row(source, "salt@h1").actions, [.correct, .leaveUnknown])
        XCTAssertEqual(try row(source, "fibre@h1").actions, [.matches, .correct, .leaveUnknown])
    }

    /// Two fibre ranges, one entered by the person: the checked one says the entry is stored instead.
    func testACheckedRangeBesideAPersonsEntryOnTheOtherRowSaysTheEntryIsStored() throws {
        let unread = Self.unread + [J.UnreadCell(rowID: "fibre_2", headerID: "h1", nutrient: "fibre", printedLabel: "食物繊維", printedValue: "0.6～1.4g")]
        let details = J.ReadDetails(unreadCells: unread, unreadServingsPerPack: nil, servingSizeFromHeader: nil)
        let base = P.reading(estimate: .none, cells: Self.cells, conversions: [], details: details)
        let reading = LabelPhotoReading(imageSHA256: base.imageSHA256, candidate: base.candidate, inferredFormat: base.inferredFormat, gate: base.gate,
            checks: [], conversions: [], storedHeaderID: "h1", versions: base.versions, format: .japan, estimateStatement: J.EstimateStatement.none,
            japanDetails: details, japanRanges: LabelPhotoJapanManifestV3.rangeCells(details, referenceIntakeHeaders: []) { _, _ in nil })
        let builder = Self.replaying(reading)
        var review = try builder.review(reading: reading, image: Base.image, reply: Self.reply(unread), request: P.request(),
                                        locations: P.locations(cells: Self.cells))
        review = try builder.check("fibre@h1", in: review)
        review = try builder.correct("fibre_2@h1", value: .init(decimalText: "0.8", unit: "g", comparator: "="), in: review)
        let source = try LabelPhotoSourceModel(japanReview: review, imageBytes: Base.imageBytes,
            details: PastedLabelDetails(name: "Synthetic ranged crackers", brand: nil, fortification: .no), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059411"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000059410"), locale: try LedgerText("ja_JP"))
        XCTAssertEqual(try row(source, "fibre@h1").value, "Label prints a range: 0.5 to 1.2 g · " + LabelPhotoText.rangeOtherRowEntered)
    }

    /// Ends that straddle one display step are never snapped together: rounding is strictly outward.
    func testNearlyEqualSavedBoundEndsStayDistinct() throws {
        let fibre = FoodIntakeTotal(key: .fiber, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
        XCTAssertEqual(FoodLogText.nutrient(fibre, stored: try Self.savedBound(0.0009999999995, 0.0010000000005), scale: 1,
                                            locale: Locale(identifier: "en_GB")), "0 to 0.002 g")
    }

    /// Confirm's bound displays round outward too: never "0.001 to 0.001 g" for 0.0006～0.0014 g.
    func testConfirmBoundDisplaysRoundOutward() throws {
        let value = try Self.savedBound(0.0006, 0.0014)
        let entry = try NutrientEntry(key: .fiber, value: value)
        let en = Locale(identifier: "en_GB")
        XCTAssertEqual(FoodConfirmationView.sourceNutrientValue(entry, locale: en), "0–0.002 g bounded")
        XCTAssertEqual(NutrientOriginText.amount(value, origin: .printed, locale: en), "0 to 0.002 g")
        XCTAssertEqual(NutrientOriginText.amount(try Self.savedBound(nil, 0.0004, closed: false), origin: .printed, locale: en), "Less than 0.001 g")
        XCTAssertEqual(FoodConfirmationView.sourceNutrientValue(entry, locale: Locale(identifier: "de_DE")), "0–0,002 g bounded")
    }

    // MARK: Fix round 6

    /// A range in a column that is not stored shows as that column's unread cells do in v1: "Not read", Seen
    /// on the photo, never Matches the photo (checking it stores nothing).
    func testARangeInAColumnNotStoredShowsAsV1() throws {
        let cells = Self.cells + [P.cell("energy_kcal", "energy_kcal", "熱量", "250kcal", "250", "kcal")].map {
            PastedLabelManifest.Candidate.Cell(rowID: $0.rowID, parentRowID: nil, nutrient: $0.nutrient, printedLabel: $0.printedLabel, headerID: "h2",
                basis: "per_serving", printedText: "113kcal", comparator: "=", decimalText: "113", unit: "kcal", canonicalUnit: "kcal",
                servingConversion: "45g")
        }
        let unread = Self.unread + [J.UnreadCell(rowID: "sugars", headerID: "h2", nutrient: "sugars", printedLabel: "糖類", printedValue: "0.2～0.5g")]
        let row = try row(try source(unread: unread, cells: cells), "sugars@h2")
        XCTAssertEqual(row.value, LabelPhotoText.notRead(printed: "0.2～0.5g"))
        XCTAssertEqual(row.matchesTitle, LabelPhotoText.seenOnPhoto)
        XCTAssertFalse(row.actions.contains(.correct))
        XCTAssertNil(row.spokenValue)
    }

    /// Confirm's calculated sodium range rounds outward to whole mg, as the saved entry does.
    func testConfirmsCalculatedSodiumRangeIsWholeAndOutward() throws {
        let unread = [Self.unread[0], J.UnreadCell(rowID: "salt", headerID: "h1", nutrient: "salt", printedLabel: "食塩相当量", printedValue: "0.1234～0.5678g")]
        let salt = try row(try source(unread: unread), "salt@h1")
        XCTAssertEqual(salt.value, "Label prints a range: 0.1234 to 0.5678 g · Sodium 49 to 228 mg · Calculated")
    }

    /// Source details show a calculated mg range as the photo row does: whole mg, rounded outward.
    func testSourceDetailsShowACalculatedSodiumRangeWholeAndOutward() throws {
        let sodium = try Self.savedBound(49.3, 227.2, unit: .milligrams, sourceUnit: "g_salt",
            transforms: [NutrientTransform(transformID: try LedgerText("salt_to_sodium_v1"),
                                           transformVersion: try LedgerText("pasted-label-conversions-v1"))])
        let en = Locale(identifier: "en_GB")
        XCTAssertEqual(NutrientOriginText.amount(sodium, origin: .calculated(rule: "salt_to_sodium_v1"), locale: en),
                       "49 to 228 mg · Calculated")
        // A printed (not calculated) mg range keeps the three-place outward display.
        XCTAssertEqual(NutrientOriginText.amount(sodium, origin: .printed, locale: en), "49.3 to 227.2 mg")
    }

    /// The range's ends are numbers in the display locale; the wording stays.
    func testTheRangeTextUsesTheDisplayLocale() throws {
        let source = try source()
        source.displayLocale = Locale(identifier: "de_DE")
        let fibre = try row(source, "fibre@h1")
        XCTAssertEqual(fibre.value, "Label prints a range: 0,5 to 1,2 g")
        XCTAssertTrue(fibre.accessibilityLabel.contains("between 0,5 and 1,2 grams"), fibre.accessibilityLabel)
        XCTAssertEqual(try row(source, "salt@h1").value, "Label prints a range: 0,3 to 0,6 g · Sodium 120 to 240 mg · Calculated")
    }

    /// A salt range beside printed sodium has v1's not-stored state, actions and label shape (only its value differs).
    func testASaltRangeBesideSodiumHasV1sNotStoredStateAndLabel() throws {
        let cells = Self.cells + [P.cell("sodium", "sodium", "ナトリウム", "200mg", "200", "mg")]
        let salt = try row(try source(unread: Self.unread, cells: cells), "salt@h1")
        XCTAssertEqual(salt.state, .notStored)
        XCTAssertEqual(salt.actions, [])
        XCTAssertFalse(salt.isAttentionItem)
        XCTAssertEqual(salt.accessibilityLabel, "\(salt.title), \(salt.column), between 0.3 and 0.6 grams, \(LabelPhotoText.readNotStored)")
    }

    /// M1: after Correct, the check action names the label's range with both ends, so restoring it is explicit;
    /// pressing it stores the range again as checked.
    func testAfterCorrectTheCheckActionNamesTheRangeItRestores() throws {
        let source = try source()
        XCTAssertNil(source.correct("fibre@h1", text: "0.8"))
        var fibre = try row(source, "fibre@h1")
        XCTAssertEqual(fibre.state, .entered)
        XCTAssertEqual(fibre.value, "0.8 g")
        XCTAssertEqual(fibre.actions.first, .matches)
        XCTAssertEqual(fibre.matchesTitle, "Use the label's range: 0.5 to 1.2 g")
        XCTAssertEqual(fibre.matchesAccessibilityLabel, "Use the label's range, between 0.5 and 1.2 grams")
        source.matches("fibre@h1")
        fibre = try row(source, "fibre@h1")
        XCTAssertEqual(fibre.state, .checked)
        XCTAssertEqual(fibre.value, "Label prints a range: 0.5 to 1.2 g")
        guard case let .bounded(bound) = source.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .fiber })?.value else {
            return XCTFail("the range is stored again")
        }
        XCTAssertEqual(bound.lower, 0.5); XCTAssertEqual(bound.upper, 1.2)

        // A corrected salt range names its calculated sodium range too, in the display locale.
        XCTAssertNil(source.correct("salt@h1", text: "0.4"))
        var salt = try row(source, "salt@h1")
        XCTAssertEqual(salt.state, .entered)
        XCTAssertEqual(salt.matchesTitle, "Use the label's range: 0.3 to 0.6 g · Sodium 120 to 240 mg · Calculated")
        XCTAssertEqual(salt.matchesAccessibilityLabel,
                       "Use the label's range, between 0.3 and 0.6 grams; sodium between 120 and 240 milligrams, calculated")
        source.displayLocale = Locale(identifier: "de_DE")
        XCTAssertEqual(try row(source, "salt@h1").matchesTitle, "Use the label's range: 0,3 to 0,6 g · Sodium 120 to 240 mg · Calculated")
        source.matches("salt@h1")
        salt = try row(source, "salt@h1")
        XCTAssertEqual(salt.state, .checked)
        guard case let .bounded(sodium) = source.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .sodium })?.value else {
            return XCTFail("the sodium range is stored again")
        }
        XCTAssertEqual(sodium.lower, 120); XCTAssertEqual(sodium.upper, 240)
        // An uncorrected range keeps "Matches the photo", read with the range in the row's own label.
        XCTAssertEqual(try row(try self.source(), "fibre@h1").matchesAccessibilityLabel, LabelPhotoText.matchesPhoto)
    }

    private final class Attachments: EvidenceAttachmentStoring, @unchecked Sendable {
        func persist(_ bytes: Data, mediaKind: LedgerText) throws -> AttachmentDescriptor {
            try AttachmentDescriptor(sha256: SHA256Digester().sha256(bytes), mediaKind: mediaKind, byteCount: bytes.count,
                                     relativePath: LedgerText("label-photos/synthetic.jpg"))
        }
        func removeIfUnreferenced(_ descriptor: AttachmentDescriptor) throws {}
    }

    /// M3: with a German display locale (whatever the system locale), Confirm's range row, its Source details
    /// and compact source value, and the saved entry show one calculated sodium range, 1.240 to 1.360 mg.
    func testTheCalculatedSodiumRangeUsesTheDisplayLocaleOnConfirmSourceDetailsAndTheSavedEntry() throws {
        let de = Locale(identifier: "de_DE")
        let unread = [Self.unread[0], J.UnreadCell(rowID: "salt", headerID: "h1", nutrient: "salt", printedLabel: "食塩相当量", printedValue: "3.1～3.4g")]
        let reading = Self.reading(unread: unread)
        let source = try source(unread: unread)
        source.displayLocale = de
        XCTAssertEqual(try row(source, "salt@h1").value, "Label prints a range: 3,1 to 3,4 g · Sodium 1.240 to 1.360 mg · Calculated")
        source.matches("fibre@h1")
        source.matches("salt@h1")

        let store = InMemoryFoodLedgerStore()
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-00000000a000"), committer: store,
            clock: Base.Clock(), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
        let service = FoodConfirmationService(ledger: ledger, reader: store, clock: Base.Clock(), ids: RandomLedgerIDGenerator(),
            digester: SHA256Digester(), pastedLabelConversions: Conversions(), labelPhotoReplay: Self.scriptedReplay(reading))
        let model = FoodConfirmationViewModel(state: FoodConfirmationState(input: source.input, prefillSourceQuantity: false)) { state in
            try service.saveLabelPhoto(state, imageBytes: source.imageBytes, attachmentStore: Attachments(),
                                       operationID: RandomLedgerIDGenerator().makeID(OperationTag.self))
        }
        // Source details (the reference section) and the compact source value, before an amount is given.
        let entry = try XCTUnwrap(model.sourceReferenceEntries.first { $0.key == .sodium })
        XCTAssertEqual(model.displayValue(.sodium, FoodConfirmationView.sourceNutrientValue(entry, locale: de), source: true, locale: de),
                       "1.240 to 1.360 mg · Calculated")
        let review = model.nutritionReview(locale: de)
        let compact = try XCTUnwrap(review.mainRows.first { $0.key == .sodium } ?? review.otherRows.first { $0.key == .sodium })
        XCTAssertEqual(model.displayValue(.sodium, compact.value, consumed: model.consumedAmount(.sodium, review), source: !review.isConsumed,
                                          locale: de), "1.240 to 1.360 mg · Calculated")
        // A printed (not calculated) range in the same locale: the row, the compact source value and Source details.
        XCTAssertEqual(try row(source, "fibre@h1").value, "Label prints a range: 0,5 to 1,2 g")
        let compactFibre = try XCTUnwrap(review.otherRows.first { $0.key == .fiber })
        XCTAssertEqual(model.displayValue(.fiber, compactFibre.value, consumed: model.consumedAmount(.fiber, review), source: !review.isConsumed,
                                          locale: de), "[0,5–1,2] g")
        let fibreEntry = try XCTUnwrap(model.sourceReferenceEntries.first { $0.key == .fiber })
        XCTAssertEqual(model.displayValue(.fiber, FoodConfirmationView.sourceNutrientValue(fibreEntry, locale: de), source: true, locale: de),
                       "0,5–1,2 g bounded")

        model.send(.setQuantity(100, .grams))
        model.log()
        let saved = try XCTUnwrap(model.savedResult, "\(model.state.phase)")
        let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
        guard case let .calculated(totals) = detail.nutrition, let sodium = totals.first(where: { $0.key == .sodium }) else {
            return XCTFail("saved sodium")
        }
        XCTAssertEqual(PastedLabelSavedEntryText.value(sodium, detail: detail, locale: de), "1.240 to 1.360 mg · Calculated")
        let fibre = try XCTUnwrap(totals.first { $0.key == .fiber })
        XCTAssertEqual(PastedLabelSavedEntryText.value(fibre, detail: detail, locale: de), "0,5 to 1,2 g")
    }

    /// Fix round 9, L2: only an allow-listed calculation is calculated. A sodium upper bound carrying only a unit
    /// conversion (mass-g-to-mg/v1) is printed: no "Calculated" tag and no whole-mg rounding.
    func testAUnitConversionTransformIsNotCalculated() throws {
        let en = Locale(identifier: "en_GB")
        let unit = [NutrientTransform(transformID: try LedgerText("mass-g-to-mg"), transformVersion: try LedgerText("v1"))]
        let sodium = FoodIntakeTotal(key: .sodium, knownAmount: nil, incompleteContributions: 1, includesEstimates: false)
        let shown = FoodLogText.nutrient(sodium, stored: try Self.savedBound(nil, 0.4, closed: false, unit: .milligrams, sourceUnit: "g",
                                                                             transforms: unit), scale: 1, locale: en)
        XCTAssertEqual(shown, "Less than 0.4 mg")
        XCTAssertFalse(shown.contains("Calculated"))
    }

    // MARK: Fix round 10

    /// Q2: with an amount eaten, Confirm's compact view shows a bound scaled to the amount, rounded outward
    /// (whole mg for calculated sodium), exactly as the saved entry does; in the display locale too.
    func testConfirmAndTheSavedEntryAgreeOnScaledBoundsAtFiftyGrams() throws {
        let source = try source()
        source.matches("fibre@h1")
        source.matches("salt@h1")
        let reading = Self.reading(unread: Self.unread)
        let store = InMemoryFoodLedgerStore()
        let ledger = FoodLedgerService(actorID: try LedgerID("00000000-0000-0000-0000-00000000a000"), committer: store,
            clock: Base.Clock(), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
        let service = FoodConfirmationService(ledger: ledger, reader: store, clock: Base.Clock(), ids: RandomLedgerIDGenerator(),
            digester: SHA256Digester(), pastedLabelConversions: Conversions(), labelPhotoReplay: Self.scriptedReplay(reading))
        let model = FoodConfirmationViewModel(state: FoodConfirmationState(input: source.input, prefillSourceQuantity: false)) { state in
            try service.saveLabelPhoto(state, imageBytes: source.imageBytes, attachmentStore: Attachments(),
                                       operationID: RandomLedgerIDGenerator().makeID(OperationTag.self))
        }
        model.send(.setQuantity(50, .grams))
        let en = Locale(identifier: "en_GB"), de = Locale(identifier: "de_DE")
        func confirmShows(_ key: NutrientKey, _ locale: Locale) throws -> String {
            let review = model.nutritionReview(locale: locale)
            XCTAssertTrue(review.isConsumed)
            let row = try XCTUnwrap((review.mainRows + review.otherRows).first { $0.key == key })
            return model.displayValue(key, row.value, consumed: model.consumedAmount(key, review), source: !review.isConsumed, locale: locale)
        }
        XCTAssertEqual(try confirmShows(.fiber, en), "0.25 to 0.6 g")
        XCTAssertEqual(try confirmShows(.sodium, en), "60 to 120 mg · Calculated")
        XCTAssertEqual(try confirmShows(.fiber, de), "0,25 to 0,6 g")

        model.log()
        let saved = try XCTUnwrap(model.savedResult, "\(model.state.phase)")
        let detail = SavedFoodEntryDetail(stored: saved, isEstimate: false, history: [])
        guard case let .calculated(totals) = detail.nutrition else { return XCTFail("saved totals") }
        for (key, locale) in [(NutrientKey.fiber, en), (.sodium, en), (.fiber, de), (.sodium, de)] {
            let total = try XCTUnwrap(totals.first { $0.key == key })
            XCTAssertEqual(PastedLabelSavedEntryText.value(total, detail: detail, locale: locale), try confirmShows(key, locale),
                           "\(key.rawValue) \(locale.identifier)")
        }
    }

    /// Q1: a corrected value is shown in the display locale at the precision typed; the stored text is unchanged.
    func testACorrectedValueIsShownInTheDisplayLocale() throws {
        let source = try source()
        source.displayLocale = Locale(identifier: "de_DE")
        XCTAssertNil(source.correct("fibre@h1", text: "0.8"))
        XCTAssertEqual(try row(source, "fibre@h1").value, "0,8 g")
        XCTAssertNil(source.correct("fibre@h1", text: "0.80"))
        XCTAssertEqual(try row(source, "fibre@h1").value, "0,80 g", "the precision typed")
        XCTAssertEqual(source.japanReview?.correction(for: "fibre@h1")?.corrected.decimalText, "0.80", "the stored text is unchanged")
        source.displayLocale = Locale(identifier: "en_GB")
        XCTAssertEqual(try row(source, "fibre@h1").value, "0.80 g")

        // Fix round 11, L1: entered salt is shown in the display locale too; its operand is stored as typed,
        // and the sodium calculated from it is shown in the same locale.
        let de = Locale(identifier: "de_DE")
        source.displayLocale = de
        XCTAssertNil(source.correct("salt@h1", text: "0.4"))
        let salt = try row(source, "salt@h1")
        XCTAssertEqual(salt.state, .entered)
        XCTAssertEqual(salt.value, "0,4 g")
        XCTAssertEqual(source.japanReview?.enteredConversions["salt@h1"]?.operandText, "0.4", "the stored operand is unchanged")
        // The sodium from the entered salt (160 mg, stored as the person's entry) is shown in the display locale.
        guard case let .measured(sodium) = source.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .sodium })?.value else {
            return XCTFail("entered sodium")
        }
        XCTAssertEqual(sodium.amount, 160)
        XCTAssertEqual(source.japanReview?.enteredConversions["salt@h1"]?.storedText, "160.0")
        let model = FoodConfirmationViewModel(state: FoodConfirmationState(input: source.input, prefillSourceQuantity: false)) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        let entry = try XCTUnwrap(model.sourceReferenceEntries.first { $0.key == .sodium })
        XCTAssertEqual(model.displayValue(.sodium, FoodConfirmationView.sourceNutrientValue(entry, locale: de), source: true, locale: de),
                       "160 mg measured")
    }

    /// I3: a reference-intake cell of the same nutrient in the column is not a second printed row, as storage
    /// counts it (`LabelPhotoJapanSource`, `basis != "reference_intake"`). Such a cell cannot reach storage (the
    /// source refuses its read details), so the count is checked on Confirm's own range value.
    func testAReferenceIntakeCellIsNotASecondPrintedRow() throws {
        let percent = PastedLabelManifest.Candidate.Cell(rowID: "fibre_2", parentRowID: nil, nutrient: "fibre", printedLabel: "食物繊維", headerID: "h1",
            basis: "reference_intake", printedText: "5%", comparator: "=", decimalText: "5", unit: "%", canonicalUnit: "%",
            servingConversion: "not_applicable")
        let cells = Self.cells + [percent]
        let reading = Self.reading(unread: Self.unread, cells: cells)
        let builder = Self.replaying(reading)
        var review = try builder.review(reading: reading, image: Base.image, reply: Self.reply(Self.unread, cells: cells), request: P.request(),
                                        locations: P.locations(cells: cells))
        review = try builder.check("fibre@h1", in: review)
        let range = try XCTUnwrap(review.rangeCell("fibre@h1"))
        let unread = try XCTUnwrap(review.details.unreadCells.first { $0.item == "fibre@h1" })
        let shown = LabelPhotoSourceModel.rangeValue(range, unread: unread, in: review, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(shown.text, "Label prints a range: 0.5 to 1.2 g", "no 'printed on two rows' note")
    }
}


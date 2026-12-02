import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import XCTest

/// Japan contract tests 6 and 7, rule by rule (docs/label-photo-ai-japan-v1.md 10.3): each rule the
/// mapping applies is re-checked by the verifier from the stored manifest and candidate, never from
/// warnings. Each tamper changes one stored text or token, rebuilds the manifest (attention
/// recomputed, hashes rebound by the confirmation builder) and expects refusal. And the builder
/// never lets `canLog` be true for a review whose manifest would not verify.
extension LabelPhotoJapanContractTests {
    typealias Cell = PastedLabelManifest.Candidate.Cell

    func replacing(_ base: PastedLabelManifest.Candidate, cells: [Cell]? = nil, headers: [PastedLabelManifest.Candidate.Header]? = nil,
                   servingsPerPack: PastedLabelManifest.Candidate.ServingsPerPack? = nil) -> PastedLabelManifest.Candidate {
        PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: base.wouldMarkReady, language: base.language, servingSize: base.servingSize,
            servingsPerPack: servingsPerPack ?? base.servingsPerPack, headers: headers ?? base.headers, cells: cells ?? base.cells,
            warnings: base.warnings)
    }

    func cell(_ base: Cell, label: String? = nil, printed: String? = nil, decimal: String? = nil, unit: String? = nil,
              nutrient: String? = nil) -> Cell {
        Cell(rowID: base.rowID, parentRowID: base.parentRowID, nutrient: nutrient ?? base.nutrient, printedLabel: label ?? base.printedLabel,
             headerID: base.headerID, basis: base.basis, printedText: printed ?? base.printedText, comparator: base.comparator,
             decimalText: decimal ?? base.decimalText, unit: unit ?? base.unit, canonicalUnit: base.canonicalUnit,
             servingConversion: base.servingConversion)
    }

    /// The tampered candidate is refused when its manifest is built and verified.
    func assertRefused(_ candidate: PastedLabelManifest.Candidate, details: J.ReadDetails = .empty,
                       corrections: [PastedLabelManifest.Correction] = [], resolutions: [String: LabelPhotoAttention.Resolution] = [:],
                       conversions: [PastedLabelManifest.Conversion] = [F.sodium], entered: [PastedLabelManifest.Conversion] = [],
                       correctionItems: [String]? = nil, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: candidate, corrections: corrections, resolutions: resolutions,
                                                        conversions: conversions, details: details, enteredConversions: entered,
                                                        correctionItems: correctionItems)),
                             message, file: file, line: line)
    }

    /// `canLog` true implies the logged manifest verifies (and false refuses Log).
    func assertCanLogImpliesVerified(_ builder: LabelPhotoJapanConfirmation, _ review: LabelPhotoJapanReview,
                                     file: StaticString = #filePath, line: UInt = #line) {
        if review.canLog {
            XCTAssertTrue((try? log(builder, review)).map(F.verify) == true, "canLog but the manifest does not verify", file: file, line: line)
        } else {
            XCTAssertThrowsError(try log(builder, review), file: file, line: line)
        }
    }

    // MARK: Rules, one tamper each

    func testRuleValueTextIsAnExactPrintedAmount() throws {
        let base = try F.candidate()
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: base))), "the untampered fixture verifies")
        var cells = base.cells
        cells[1] = cell(cells[1], printed: "約5.2g")
        assertRefused(replacing(base, cells: cells), "約5.2g is not an exact amount")
        cells = base.cells
        cells[1] = cell(cells[1], printed: "5.2～6g")
        assertRefused(replacing(base, cells: cells), "a range is not an exact amount")
        cells = base.cells
        cells[1] = cell(cells[1], printed: "5.3g")
        assertRefused(replacing(base, cells: cells), "the decimal text must be the printed one")
    }

    func testRuleUnitFromTheRowLabel() throws {
        let base = try F.candidate()
        var cells = base.cells
        cells[1] = cell(cells[1], label: "たんぱく質（g）", printed: "5.2")
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: replacing(base, cells: cells)))), "a bracketed label unit is read")
        cells[1] = cell(cells[1], label: "たんぱく質", printed: "5.2")
        assertRefused(replacing(base, cells: cells), "no unit printed anywhere")
        cells[1] = cell(cells[1], label: "たんぱく質（mg）", printed: "5.2")
        assertRefused(replacing(base, cells: cells), "the label's unit must be the stored unit")
    }

    func testRuleToushitsuIsNeverStoredReadOrUnread() throws {
        var cells = F.baseCells
        cells[5] = cell(cells[5], nutrient: "sugars")
        assertRefused(try F.candidate(cells: cells), "read 糖質 as sugars")
        // Unread 糖質 tagged sugars, with an entered sugars value.
        let base = try F.candidate()
        let details = F.details(unread: [.init(rowID: "sugars", headerID: "h1", nutrient: "sugars", printedLabel: "糖質（g）", printedValue: "20～30g")])
        let entered = PastedLabelManifest.Correction(kind: .entered, nutrient: "sugars", rowID: nil, headerID: "h1", recognised: nil,
            corrected: .init(decimalText: "25", unit: "g", comparator: "="), at: Date(timeIntervalSince1970: 1_700_000_800))
        assertRefused(base, details: details, corrections: [entered], resolutions: ["sugars@h1": .entered], "unread 糖質 as sugars")
    }

    func testRulePer100BasisIsAnExactExpression() throws {
        let base = try F.candidate()
        assertRefused(replacing(base, headers: [.init(headerID: "h1", printedText: "約100g当たり", basis: "per_100g", servingConversion: nil)]),
                      "約100g当たり is no exact per 100 basis")
        assertRefused(replacing(base, headers: [.init(headerID: "h1", printedText: "100g～200g当たり", basis: "per_100g", servingConversion: nil)]),
                      "a ranged basis")
        assertRefused(replacing(base, headers: [.init(headerID: "h1", printedText: "100ml当たり", basis: "per_100g", servingConversion: nil)]),
                      "the expression must name the basis's unit")
    }

    func testRuleServingsPerPackIsAnExactCount() throws {
        let base = try F.candidate()
        let exact = replacing(base, servingsPerPack: .init(printedText: "1袋に2食分", decimalText: "2", approximate: false))
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: exact))))
        assertRefused(replacing(base, servingsPerPack: .init(printedText: "1袋に2–3食分", decimalText: "2", approximate: false)), "a range")
        assertRefused(replacing(base, servingsPerPack: .init(printedText: "本品は約2食分", decimalText: "2", approximate: false)),
                      "約 must stay approximate")
    }

    func testRuleMandatoryRowsAndTheSaltScript() throws {
        assertRefused(try F.candidate(cells: F.baseCells.filter { $0.nutrient != "protein" }), "a mandatory row missing")
        var cells = F.baseCells
        cells[6] = cell(cells[6], label: "Salt")
        assertRefused(try F.candidate(cells: cells), "a salt row not in Japanese script")
        // A mandatory row present but unread is present.
        let (unreadProtein, details) = withUnread(try F.candidate(), removing: ["protein"], row: "protein", nutrient: "protein",
                                                  label: "たんぱく質", printed: "5～6g")
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: unreadProtein, details: details))))
    }

    func testRuleHeaderIDsAndReadDetailsAreAdmitted() throws {
        let base = try F.candidate()
        let at = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: "ja", servingSize: base.servingSize, servingsPerPack: nil,
            headers: [.init(headerID: "h@1", printedText: "100g当たり", basis: "per_100g", servingConversion: nil)],
            cells: base.cells.map { Cell(rowID: $0.rowID, parentRowID: $0.parentRowID, nutrient: $0.nutrient, printedLabel: $0.printedLabel,
                                         headerID: "h@1", basis: $0.basis, printedText: $0.printedText, comparator: $0.comparator,
                                         decimalText: $0.decimalText, unit: $0.unit, canonicalUnit: $0.canonicalUnit,
                                         servingConversion: $0.servingConversion) },
            warnings: base.warnings)
        assertRefused(at, conversions: [], "a header ID holding @")
        assertRefused(base, details: F.details(unread: [.init(rowID: "fibre", headerID: "h9", nutrient: "fibre", printedLabel: "食物繊維",
                                                              printedValue: "1～2g")]), "an unread cell in an undeclared column")
        assertRefused(base, details: F.details(unread: [.init(rowID: "protein", headerID: "h1", nutrient: "protein", printedLabel: "たんぱく質",
                                                              printedValue: "5～6g")]), "an unread cell that is also a read cell")
    }

    func testRuleTheServingSizeIsThePersonsOnlyBesideAPer100Column() throws {
        // Per-serving stored column (1袋(45g)当たり, no line): an entered serving size is refused.
        let perServing = try F.candidate(perServing: true)
        let entered = PastedLabelManifest.Correction(kind: .entered, nutrient: "serving_size", rowID: nil, headerID: "h1", recognised: nil,
            corrected: .init(decimalText: "20", unit: "g", comparator: "="), at: Date(timeIntervalSince1970: 1_700_000_800))
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: perServing, corrections: [entered],
                                                        servingBasis: .perServing(try PositiveQuantity(value: 20, unit: .grams)))))
        // (1) 1包装(約100g)当たり with an unresolved 1個(20g) line: an entered 20 g is refused.
        let inexactHeader = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: "1包装(約100g)当たり", basis: "per_serving",
                                                                  servingConversion: nil)
        let inexactCells = perServing.cells.map { Cell(rowID: $0.rowID, parentRowID: $0.parentRowID, nutrient: $0.nutrient,
            printedLabel: $0.printedLabel, headerID: "h1", basis: "per_serving", printedText: $0.printedText, comparator: $0.comparator,
            decimalText: $0.decimalText, unit: $0.unit, canonicalUnit: $0.canonicalUnit, servingConversion: "unknown") }
        let inexact = PastedLabelManifest.Candidate(route: perServing.route, inputSHA256: perServing.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: false, language: "ja", servingSize: .init(printedText: "1個(20g)", decimalText: nil, unit: nil, canonicalUnit: nil),
            servingsPerPack: nil, headers: [inexactHeader], cells: inexactCells, warnings: perServing.warnings)
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: inexact, servingBasis: .perServing(try PositiveQuantity(value: 1, unit: .count))))),
                      "untampered, per 1 count")
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: inexact, corrections: [entered], resolutions: ["serving_size": .entered],
                                                        servingBasis: .perServing(try PositiveQuantity(value: 20, unit: .grams)))))
        // (2) A correction naming the header's 100 g as the recognised serving line is refused.
        let fromHeader = PastedLabelManifest.Correction(kind: .corrected, nutrient: "serving_size", rowID: nil, headerID: "h1",
            recognised: .init(printedText: "1包装(約100g)当たり", decimalText: "100", unit: "g", comparator: "="),
            corrected: .init(decimalText: "20", unit: "g", comparator: "="), at: Date(timeIntervalSince1970: 1_700_000_800))
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: inexact, corrections: [fromHeader], resolutions: ["serving_size": .corrected],
                                                        servingBasis: .perServing(try PositiveQuantity(value: 20, unit: .grams)))))
        // Beside a per 100 g column the person's serving size is allowed, naming the printed line only.
        let per100 = try F.candidate()
        let corrected = PastedLabelManifest.Correction(kind: .corrected, nutrient: "serving_size", rowID: nil, headerID: "h1",
            recognised: .init(printedText: "1袋(45g)", decimalText: "45", unit: "g", comparator: "="),
            corrected: .init(decimalText: "40", unit: "g", comparator: "="), at: Date(timeIntervalSince1970: 1_700_000_800))
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: per100, corrections: [corrected], resolutions: ["serving_size": .corrected]))))
        let wrongText = PastedLabelManifest.Correction(kind: .corrected, nutrient: "serving_size", rowID: nil, headerID: "h1",
            recognised: .init(printedText: "100g当たり", decimalText: "45", unit: "g", comparator: "="),
            corrected: .init(decimalText: "40", unit: "g", comparator: "="), at: Date(timeIntervalSince1970: 1_700_000_800))
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: per100, corrections: [wrongText], resolutions: ["serving_size": .corrected])))
    }

    func testRuleTwoSaltRowsAdmitNoConversion() throws {
        var cells = F.baseCells
        cells.append(F.cell("salt_2", "salt", "食塩相当量（mg）", "600", "600", "mg"))
        let candidate = try F.candidate(cells: cells)
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: candidate, conversions: []))), "no conversion verifies")
        assertRefused(candidate, conversions: [F.sodium], "a conversion beside a second salt row")
        XCTAssertFalse(LabelPhotoAttentionJapan.itemCells(candidate, storedHeaderID: "h1").contains("salt@h1"))
    }

    func testRuleAPerServingColumnNeverBorrowsTheLinesWeight() throws {
        // 1袋当たり (no weight) with the line 1袋(45g): rule A, the column is per 1 count, and the line
        // has no amount beside it.
        let base = try F.candidate(perServing: true)
        let header = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: "1袋当たり", basis: "per_serving", servingConversion: nil)
        let cells = base.cells.map { Cell(rowID: $0.rowID, parentRowID: $0.parentRowID, nutrient: $0.nutrient, printedLabel: $0.printedLabel,
            headerID: "h1", basis: "per_serving", printedText: $0.printedText, comparator: $0.comparator, decimalText: $0.decimalText,
            unit: $0.unit, canonicalUnit: $0.canonicalUnit, servingConversion: "unknown") }
        func candidate(lineAmount: Bool) -> PastedLabelManifest.Candidate {
            PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
                wouldMarkReady: true, language: "ja",
                servingSize: .init(printedText: "1袋(45g)", decimalText: lineAmount ? "45" : nil, unit: lineAmount ? "g" : nil,
                                   canonicalUnit: lineAmount ? "g" : nil),
                servingsPerPack: nil, headers: [header], cells: cells, warnings: base.warnings)
        }
        let gram45 = ResolutionBasis.perServing(try PositiveQuantity(value: 45, unit: .grams))
        let one = ResolutionBasis.perServing(try PositiveQuantity(value: 1, unit: .count))
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: candidate(lineAmount: false), servingBasis: one))), "per 1 count")
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: candidate(lineAmount: false), servingBasis: gram45)), "a record claiming 45 g")
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: candidate(lineAmount: true), servingBasis: gram45)),
                             "a line amount beside a per-serving column without its own weight")
        let lineWeighted = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: "1袋当たり", basis: "per_serving",
                                                                 servingConversion: "45g")
        let borrowed = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: "ja", servingSize: candidate(lineAmount: false).servingSize, servingsPerPack: nil,
            headers: [lineWeighted], cells: base.cells, warnings: base.warnings)
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: borrowed, servingBasis: one)), "a column weight borrowed from the line")
        let (_, review) = try japanReview(candidate: candidate(lineAmount: false))
        XCTAssertNil(review.storedServingWeight, "the builder shows per 1 count")
    }

    func testRuleBWholePackOnlyBesideAPer100ColumnWithExactLineAndCount() throws {
        // Per 100 g, exact 1袋(45g) and exact 1袋に5食分: whole pack is 5 servings.
        let per100 = replacing(try F.candidate(), servingsPerPack: .init(printedText: "1袋に5食分", decimalText: "5", approximate: false))
        let input = try F.input(try F.manifest(candidate: per100))
        XCTAssertEqual(LabelServingPolicy.wholePack(input, candidate: input.candidates[0])?.servings, 5)
        // An approximate count: none.
        let about = replacing(try F.candidate(), servingsPerPack: .init(printedText: "本品は約5食分", decimalText: "5", approximate: true))
        let aboutInput = try F.input(try F.manifest(candidate: about))
        XCTAssertNil(LabelServingPolicy.wholePack(aboutInput, candidate: aboutInput.candidates[0]))
        // A per-serving stored column (1包装(100g)当たり) with 1食(20g) and 1袋に5食分: never (no 500 g).
        let base = try F.candidate(perServing: true)
        let header = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: "1包装(100g)当たり", basis: "per_serving",
                                                           servingConversion: "100g")
        let cells = base.cells.map { Cell(rowID: $0.rowID, parentRowID: $0.parentRowID, nutrient: $0.nutrient, printedLabel: $0.printedLabel,
            headerID: "h1", basis: "per_serving", printedText: $0.printedText, comparator: $0.comparator, decimalText: $0.decimalText,
            unit: $0.unit, canonicalUnit: $0.canonicalUnit, servingConversion: "100g") }
        let perServing = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: "ja", servingSize: .init(printedText: "1食(20g)", decimalText: nil, unit: nil, canonicalUnit: nil),
            servingsPerPack: .init(printedText: "1袋に5食分", decimalText: "5", approximate: false), headers: [header], cells: cells,
            warnings: base.warnings)
        let perServingInput = try F.input(try F.manifest(candidate: perServing,
                                                         servingBasis: .perServing(try PositiveQuantity(value: 100, unit: .grams))))
        XCTAssertEqual(LabelServingPolicy.serving(perServingInput, candidate: perServingInput.candidates[0]),
                       try PositiveQuantity(value: 100, unit: .grams))
        XCTAssertNil(LabelServingPolicy.wholePack(perServingInput, candidate: perServingInput.candidates[0]))
    }

    func testRuleAnIllegibleTargetRowStopsTheConversion() throws {
        let (candidate, details) = withUnread(try F.candidate(), row: "sodium", nutrient: "sodium", label: "ナトリウム", printed: "unknown")
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: candidate, conversions: [], details: details))))
        assertRefused(candidate, details: details, conversions: [F.sodium], "a conversion beside an illegible sodium row")
    }

    func testRulePrintedBasisAgreesWithTheModelsBasis() throws {
        let base = try F.candidate(perServing: true)
        let header = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: "100g～200g当たり", basis: "per_serving", servingConversion: nil)
        let cells = base.cells.map { Cell(rowID: $0.rowID, parentRowID: $0.parentRowID, nutrient: $0.nutrient, printedLabel: $0.printedLabel,
            headerID: "h1", basis: "per_serving", printedText: $0.printedText, comparator: $0.comparator, decimalText: $0.decimalText,
            unit: $0.unit, canonicalUnit: $0.canonicalUnit, servingConversion: "unknown") }
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: replacing(base, cells: cells, headers: [header]),
                                                        servingBasis: .perServing(try PositiveQuantity(value: 1, unit: .count)))),
                             "a header printing 100g tagged per serving")
        // The per-unit fallback still holds: 1袋(100g)当たり is per serving.
        XCTAssertEqual(LabelPhotoJapanManifest.printedBasis("1袋(100g)当たり"), "per_serving")
        XCTAssertNil(LabelPhotoJapanManifest.printedBasis("11個当たり"))
    }

    func testRuleEveryPrintedWireRowIsAccountedFor() throws {
        let rowsWith = { (extra: String) in
            #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"1袋(45g)","servings_per_pack_text":"unknown","headers":[{"header_id":"h1","printed_text":"100g当たり","basis":"per_100g"}],"rows":["# + extra + #"],"estimate_statement":{"scope":"none","rows":[]}}"#
        }
        let sodium = #"{"printed_label":"ナトリウム","nutrient":"sodium","parent_nutrient":"none","values":[]}"#
        // The answer printed a sodium row; a record without it (and converting salt) is refused.
        XCTAssertThrowsError(try F.input(try F.manifest(wire: rowsWith(sodium))), "a printed row not accounted for")
        let (candidate, details) = withUnread(try F.candidate(), row: "sodium", nutrient: "sodium", label: "ナトリウム", printed: "")
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: candidate, conversions: [], details: details, wire: rowsWith(sodium)))))
        // A value naming a column the answer never declared is refused.
        let undeclared = #"{"printed_label":"ナトリウム","nutrient":"sodium","parent_nutrient":"none","values":[{"header_id":"h9","printed_text":"200mg"}]}"#
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: candidate, conversions: [], details: details, wire: rowsWith(undeclared))))
    }

    func testRuleCellsAgreeWithTheirHeaders() throws {
        let base = try F.candidate()
        var cells = base.cells
        cells[1] = Cell(rowID: cells[1].rowID, parentRowID: nil, nutrient: "protein", printedLabel: cells[1].printedLabel, headerID: "h1",
                        basis: "per_serving", printedText: cells[1].printedText, comparator: "=", decimalText: "5.2", unit: "g",
                        canonicalUnit: "g", servingConversion: "unknown")
        assertRefused(replacing(base, cells: cells), "a per-serving cell under a per 100 g header")
        cells = base.cells
        cells[1] = Cell(rowID: cells[1].rowID, parentRowID: nil, nutrient: "protein", printedLabel: cells[1].printedLabel, headerID: "h9",
                        basis: "per_100g", printedText: cells[1].printedText, comparator: "=", decimalText: "5.2", unit: "g",
                        canonicalUnit: "g", servingConversion: "not_applicable")
        assertRefused(replacing(base, cells: cells), "a cell in an undeclared column")
    }

    func testRuleTheServingLineAgreesWithThePerServingHeader() throws {
        let base = try F.candidate(perServing: true)
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: base, servingBasis: .perServing(try PositiveQuantity(value: 45, unit: .grams))))))
        // The column prints 45 g; a serving line of 20 g stored beside it (5x nutrition) is refused.
        let twenty = PastedLabelManifest.Candidate(route: base.route, inputSHA256: base.inputSHA256, declined: false, declineReasons: [],
            wouldMarkReady: true, language: "ja", servingSize: .init(printedText: "1個(20g)", decimalText: "20", unit: "g", canonicalUnit: "g"),
            servingsPerPack: nil, headers: base.headers, cells: base.cells, warnings: base.warnings)
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: twenty, servingBasis: .perServing(try PositiveQuantity(value: 20, unit: .grams)))))
        // A header weight that disagrees with its cells' serving weight is refused.
        let header = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: "1袋(45g)当たり", basis: "per_serving", servingConversion: "20g")
        let cells = base.cells.map { cell($0) }.map { Cell(rowID: $0.rowID, parentRowID: $0.parentRowID, nutrient: $0.nutrient,
            printedLabel: $0.printedLabel, headerID: "h1", basis: "per_serving", printedText: $0.printedText, comparator: $0.comparator,
            decimalText: $0.decimalText, unit: $0.unit, canonicalUnit: $0.canonicalUnit, servingConversion: "20g") }
        XCTAssertThrowsError(try F.input(try F.manifest(candidate: replacing(base, cells: cells, headers: [header]),
                                                        servingBasis: .perServing(try PositiveQuantity(value: 45, unit: .grams)))))
    }

    // MARK: Left unknown wins, and the builder keeps canLog honest

    func testALeftUnknownSaltRowStopsEverySodiumFromSalt() throws {
        // Read 食塩相当量 0.6g and an unread second salt row 0.5～1g, no sodium printed.
        let (candidate, details) = withUnread(try F.candidate(), row: "salt_2", nutrient: "salt", label: "食塩相当量", printed: "0.5～1g")
        let record = GoldenSaltConversion().sodium(fromSaltText: "0.6", comparator: "=", sourceHeaderID: "h1", sourceRowID: "salt_2")!
        let entry = PastedLabelManifest.Correction(kind: .entered, nutrient: "sodium", rowID: nil, headerID: "h1", recognised: nil,
            corrected: .init(decimalText: "240.0", unit: "mg", comparator: "="), at: Date(timeIntervalSince1970: 1_700_000_800))
        // The verifier: salt left unknown with sodium entered from salt_2 is refused.
        assertRefused(candidate, details: details, corrections: [entry], resolutions: ["salt@h1": .leftUnknown, "salt_2@h1": .entered],
                      conversions: [], entered: [record], "sodium derived from salt while a salt row is left unknown")
        // And with salt_2 left unknown, the read salt's conversion is refused too.
        assertRefused(candidate, details: details, resolutions: ["salt_2@h1": .leftUnknown], conversions: [F.sodium],
                      "a conversion from salt while a salt row is left unknown")
        // The builder (the reader admits no conversion beside two salt rows): neither salt row is an item,
        // salt_2 cannot be entered, and sodium stays unknown.
        let (builder, review) = try japanReview(candidate: candidate, details: details, conversions: [])
        XCTAssertFalse(review.findings.items.contains { $0.id == "salt@h1" || $0.id == "salt_2@h1" })
        XCTAssertThrowsError(try builder.correct("salt_2@h1", value: .init(decimalText: "0.6", unit: "g", comparator: "="), in: review))
        var unknown = review
        for item in unknown.unresolved { unknown = try builder.check(item, in: unknown) }
        assertCanLogImpliesVerified(builder, unknown)
        let input = try log(builder, unknown)
        XCTAssertEqual(F.value(input, .sodium), .unknown(.notDeclared))
        let saved = try service().saveLabelPhoto(state(input, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(10_001))
        XCTAssertEqual(try XCTUnwrap(try service().reopen(logItemID: saved.logItem.logItemID)).input.candidates[0].candidate.nutrients,
                       input.candidates[0].candidate.nutrients)
    }

    func testTheBuilderRefusesACorrectionBesideALeftUnknownSibling() throws {
        let (candidate, details) = withUnread(try F.candidate(), row: "fat_2", nutrient: "fat", label: "脂質", printed: "5～15g")
        let (builder, review) = try japanReview(candidate: candidate, details: details)
        // Correct fat, then leave fat_2 unknown: refused, so canLog never lies.
        let corrected = try builder.correct("fat@h1", value: .init(decimalText: "11", unit: "g", comparator: "="), in: review)
        XCTAssertThrowsError(try builder.leaveUnknown("fat_2@h1", in: corrected))
        var done = corrected
        for item in done.unresolved { done = try builder.check(item, in: done) }
        assertCanLogImpliesVerified(builder, done)
        // Leave fat_2 unknown, then correct fat: refused; entering fat_2 beside a read fat row: refused.
        let left = try builder.leaveUnknown("fat_2@h1", in: review)
        XCTAssertThrowsError(try builder.correct("fat@h1", value: .init(decimalText: "11", unit: "g", comparator: "="), in: left))
        XCTAssertThrowsError(try builder.correct("fat_2@h1", value: .init(decimalText: "9", unit: "g", comparator: "="), in: review))
        var leftDone = left
        for item in leftDone.unresolved { leftDone = try builder.check(item, in: leftDone) }
        assertCanLogImpliesVerified(builder, leftDone)
        XCTAssertEqual(F.value(try log(builder, leftDone), .fatTotal), .unknown(.notDeclared))
    }
}

import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerGRDB
import XCTest

/// Corrections bound to items (docs/label-photo-ai-japan-v1.md section 6, J7): every correction and
/// entered conversion binds exactly one item resolved `corrected` or `entered`, and every such item
/// exactly one correction. And, enumerated over small action sequences, `canLog` true always means
/// the manifest verifies and saves.
extension LabelPhotoJapanContractTests {
    func sodiumEntry(_ amount: String = "240.0") -> PastedLabelManifest.Correction {
        PastedLabelManifest.Correction(kind: .entered, nutrient: "sodium", rowID: nil, headerID: "h1", recognised: nil,
                                       corrected: .init(decimalText: amount, unit: "mg", comparator: "="), at: Date(timeIntervalSince1970: 1_700_000_800))
    }

    func testEveryCorrectionBindsExactlyOneResolvedItem() throws {
        // Unread salt 0.5～1g, no sodium printed: entered salt converts to sodium bound to the salt item.
        let (candidate, details) = withUnread(try F.candidate(), removing: ["salt"], row: "salt", nutrient: "salt", label: "食塩相当量",
                                              printed: "0.5～1g")
        let record = GoldenSaltConversion().sodium(fromSaltText: "0.6", comparator: "=", sourceHeaderID: "h1", sourceRowID: "salt")!
        XCTAssertTrue(F.verify(try F.input(try F.manifest(candidate: candidate, corrections: [sodiumEntry()], resolutions: ["salt@h1": .entered],
                                                          conversions: [], details: details, enteredConversions: [record],
                                                          correctionItems: ["salt@h1"]))), "the bound entry verifies")
        // Unbound: a sodium entry with no item.
        assertRefused(candidate, details: details, corrections: [sodiumEntry()], resolutions: ["salt@h1": .leftUnknown], conversions: [],
                      correctionItems: ["sodium"], "an unbound correction")
        // Bound to a left-unknown item, and to a checked item.
        assertRefused(candidate, details: details, corrections: [sodiumEntry()], resolutions: ["salt@h1": .leftUnknown], conversions: [],
                      correctionItems: ["salt@h1"], "a correction bound to a left-unknown item")
        assertRefused(candidate, details: details, corrections: [sodiumEntry()], resolutions: ["salt@h1": .checked], conversions: [],
                      correctionItems: ["salt@h1"], "a correction bound to a checked item")
        // Duplicate binding: two corrections to one item.
        assertRefused(candidate, details: details, corrections: [sodiumEntry(), sodiumEntry("250.0")], resolutions: ["salt@h1": .entered],
                      conversions: [], entered: [record], correctionItems: ["salt@h1", "salt@h1"], "two corrections bound to one item")
        // An entered resolution with no correction bound.
        assertRefused(candidate, details: details, resolutions: ["salt@h1": .entered], conversions: [], correctionItems: [],
                      "an entered item without its correction")
    }

    func testTwoUnreadRowsOfANutrientTakeAnEntryOnOneAndSave() throws {
        var cells = F.baseCells
        cells.removeAll { $0.nutrient == "fat" || $0.nutrient == "saturates" }
        let base = try F.candidate(cells: cells)
        let details = F.details(unread: [.init(rowID: "fat", headerID: "h1", nutrient: "fat", printedLabel: "脂質", printedValue: "0.5～1.2g"),
                                         .init(rowID: "fat_2", headerID: "h1", nutrient: "fat", printedLabel: "脂質", printedValue: "1～2g")])
        let (builder, review) = try japanReview(candidate: base, details: details)
        var resolved = try builder.correct("fat@h1", value: .init(decimalText: "1", unit: "g", comparator: "="), in: review)
        resolved = try builder.check("fat_2@h1", in: resolved)
        for item in resolved.unresolved { resolved = try builder.check(item, in: resolved) }
        XCTAssertEqual(resolved.correctionItems, ["fat@h1"])
        let input = try log(builder, resolved)
        guard case let .measured(fat) = try XCTUnwrap(F.value(input, .fatTotal)) else { return XCTFail("the entered fat is stored") }
        XCTAssertEqual(fat.amount, 1)
        let saved = try service().saveLabelPhoto(state(input, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(10_101))
        XCTAssertNotNil(try service().reopen(logItemID: saved.logItem.logItemID))
    }

    func testEnteringAnUnreadPackLineResolvesItAndSaves() throws {
        let candidate = try F.candidate(servingsPerPackNotRead: true)
        let details = F.details(servingsPerPackNotRead: true)
        let (builder, review) = try japanReview(candidate: candidate, details: details)
        var checked = try builder.check("servings_per_pack", in: review)
        checked = try builder.enter("servings_per_pack", value: .init(decimalText: "2", unit: "count", comparator: "="), in: checked)
        XCTAssertEqual(checked.resolutions["servings_per_pack"]?.resolution, .entered, "enter on a printed line resolves it")
        for item in checked.unresolved { checked = try builder.check(item, in: checked) }
        let input = try log(builder, checked)
        let saved = try service().saveLabelPhoto(state(input, amount: 100, unit: .grams), imageBytes: F.imageBytes, attachmentStore: store,
                                                 operationID: LedgerFixtures.operationID(10_102))
        XCTAssertNotNil(try service().reopen(logItemID: saved.logItem.logItemID))
    }

    // MARK: Enumerated action sequences

    enum Action: CaseIterable { case check, correct, enter, leaveUnknown }

    /// A valid value for each action target, so a refused action is the builder's rule, not a bad value.
    func value(for item: String) -> PastedLabelManifest.Correction.Value {
        switch item {
        case "salt@h1": .init(decimalText: "0.6", unit: "g", comparator: "=")
        case "servings_per_pack": .init(decimalText: "2", unit: "count", comparator: "=")
        case "serving_size": .init(decimalText: "40", unit: "g", comparator: "=")
        default: .init(decimalText: "1", unit: "g", comparator: "=")
        }
    }

    func apply(_ action: Action, _ item: String, _ builder: LabelPhotoJapanConfirmation,
               _ review: LabelPhotoJapanReview) -> LabelPhotoJapanReview {
        var next: LabelPhotoJapanReview?
        switch action {
        case .check: next = try? builder.check(item, in: review)
        case .correct: next = try? builder.correct(item, value: value(for: item), in: review)
        case .enter: next = try? builder.enter(item, value: value(for: item), in: review)
        case .leaveUnknown: next = try? builder.leaveUnknown(item, in: review)
        }
        // The preview never throws after a permitted action.
        if let next {
            XCTAssertNoThrow(try builder.preview(next, details: PastedLabelDetails(name: "Synthetic rice crackers"),
                                                 imageEvidenceID: LedgerFixtures.id(9_401, EvidenceTag.self),
                                                 manifestEvidenceID: LedgerFixtures.id(9_400, EvidenceTag.self), locale: LedgerText("ja_JP")),
                             "preview after \(action) \(item)")
        }
        return next ?? review
    }

    func testThePreviewNeverAppliesAConflictingLeaveUnknown() throws {
        let (candidate, details) = withUnread(try F.candidate(), row: "fat_2", nutrient: "fat", label: "脂質", printed: "5～15g")
        let (builder, review) = try japanReview(candidate: candidate, details: details)
        let corrected = try builder.correct("fat@h1", value: .init(decimalText: "1", unit: "g", comparator: "="), in: review)
        XCTAssertThrowsError(try builder.leaveUnknown("fat_2@h1", in: corrected))
        let preview = try builder.preview(corrected, details: PastedLabelDetails(name: "Synthetic rice crackers"),
                                          imageEvidenceID: LedgerFixtures.id(9_401, EvidenceTag.self),
                                          manifestEvidenceID: LedgerFixtures.id(9_400, EvidenceTag.self), locale: LedgerText("ja_JP"))
        guard case let .measured(fat) = try XCTUnwrap(F.value(preview, .fatTotal)) else { return XCTFail("the corrected fat is shown") }
        XCTAssertEqual(fat.amount, 1)
        XCTAssertFalse(corrected.canLog, "the preview changes nothing: Log still waits")
    }

    func testEveryEnumeratedActionSequenceThatCanLogVerifiesAndSaves() throws {
        // Fixture A: read fat with an unread second fat row, duplicate read protein rows, read salt
        // converting to sodium, and an unread pack line. Fixture B: an unread salt row with no sodium.
        // It also has a second, per-serving column (1個当たり, weighted by the 1袋(45g) line) and a
        // percentage printed in the per 100 g column (an unread fibre cell).
        var cellsA = F.baseCells
        cellsA.append(F.cell("protein_2", "protein", "たんぱく質", "5.3g", "5.3", "g"))
        cellsA.append(PastedLabelManifest.Candidate.Cell(rowID: "energy_kcal", parentRowID: nil, nutrient: "energy_kcal", printedLabel: "エネルギー",
            headerID: "h2", basis: "per_serving", printedText: "113kcal", comparator: "=", decimalText: "113", unit: "kcal", canonicalUnit: "kcal",
            servingConversion: "45g"))
        let plainA = try F.candidate(cells: cellsA, servingsPerPackNotRead: true)
        let baseA = replacing(plainA, headers: plainA.headers + [.init(headerID: "h2", printedText: "1個当たり", basis: "per_serving",
                                                                       servingConversion: "45g")])
        let detailsA = F.details(servingsPerPackNotRead: true,
                                 unread: [.init(rowID: "fat_2", headerID: "h1", nutrient: "fat", printedLabel: "脂質", printedValue: "5～15g"),
                                          .init(rowID: "fibre", headerID: "h1", nutrient: "fibre", printedLabel: "食物繊維", printedValue: "10%")])
        let (baseB, detailsB) = withUnread(try F.candidate(), removing: ["salt"], row: "salt", nutrient: "salt", label: "食塩相当量",
                                           printed: "0.5～1g")
        // Fixture C: a per-serving stored column (1袋(45g)当たり, no line), where no serving size may be recorded.
        let baseC = try F.candidate(perServing: true)
        // Fixture D: two salt rows in the stored column, so no salt to sodium.
        var cellsD = F.baseCells
        cellsD.append(F.cell("salt_2", "salt", "食塩相当量（mg）", "600", "600", "mg"))
        let baseD = try F.candidate(cells: cellsD)
        let fixtures = [(baseA, detailsA, [F.sodium], ["fat@h1", "fat_2@h1", "protein@h1", "salt@h1", "servings_per_pack", "energy_kcal@h2",
                                                       "fibre@h1"]),
                        (baseB, detailsB, [], ["salt@h1", "energy_kcal@h1", "serving_size", "servings_per_pack"]),
                        (baseC, J.ReadDetails.empty, [F.sodium], ["serving_size", "servings_per_pack", "fat@h1"]),
                        (baseD, J.ReadDetails.empty, [], ["salt@h1", "salt_2@h1", "energy_kcal@h1"])]
        var sequences = 0, logged = 0
        let other = FileManager.default.temporaryDirectory.appendingPathComponent("photo-japan-enum-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: other) }
        let enumStore = try FoodLedgerGRDBStore.temporary(directory: other, encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester)
        let enumService = try FoodConfirmationService(ledger: LedgerFixtures.service(enumStore), reader: enumStore, clock: LedgerFixtures.clock,
            ids: RandomLedgerIDGenerator(), digester: LedgerFixtures.digester, pastedLabelConversions: GoldenPastedLabelConversions())
        for (candidate, details, conversions, targets) in fixtures {
            let (builder, start) = try japanReview(candidate: candidate, details: details, conversions: conversions)
            let steps = targets.flatMap { item in Action.allCases.map { ($0, item) } }
            // Every sequence of up to two steps, then every remaining item checked.
            var plans: [[(Action, String)]] = steps.map { [$0] }
            for first in steps { for second in steps { plans.append([first, second]) } }
            for plan in plans {
                sequences += 1
                var review = start
                for (action, item) in plan { review = apply(action, item, builder, review) }
                for item in review.unresolved { review = (try? builder.check(item, in: review)) ?? review }
                guard review.canLog else {
                    XCTAssertThrowsError(try builder.confirmation(review, details: PastedLabelDetails(name: "n"), imageEvidenceID: LedgerFixtures.id(1, EvidenceTag.self),
                                                                  manifestEvidenceID: LedgerFixtures.id(2, EvidenceTag.self), attachment: nil,
                                                                  locale: LedgerText("ja_JP")))
                    continue
                }
                logged += 1
                // Unique evidence IDs per case so every save lands in the one store.
                let input = try builder.confirmation(review, details: PastedLabelDetails(name: "Synthetic rice crackers", fortification: .no),
                    imageEvidenceID: LedgerFixtures.id(200_000 + 2 * logged, EvidenceTag.self),
                    manifestEvidenceID: LedgerFixtures.id(200_001 + 2 * logged, EvidenceTag.self), attachment: nil, locale: LedgerText("ja_JP"))
                XCTAssertTrue(F.verify(input), "\(plan.map { "\($0.0) \($0.1)" })")
                var saveState = FoodConfirmationState(input: input, prefillSourceQuantity: false)
                FoodConfirmationReducer.reduce(state: &saveState, action: .setQuantity(100, .grams))
                saveState.answerPendingDifferences()
                FoodConfirmationReducer.reduce(state: &saveState, action: .accept)
                XCTAssertNoThrow(try enumService.saveLabelPhoto(saveState, imageBytes: F.imageBytes, attachmentStore: enumStore,
                                                                operationID: LedgerFixtures.operationID(300_000 + logged)),
                                 "\(plan.map { "\($0.0) \($0.1)" })")
            }
        }
        XCTAssertEqual(sequences, 28 + 784 + 16 + 256 + 12 + 144 + 12 + 144, "every sequence of one or two steps over the four fixtures")
        XCTAssertGreaterThan(logged, 100)
        print("Japan builder enumeration: \(sequences) sequences, \(logged) logged and saved")
    }
}

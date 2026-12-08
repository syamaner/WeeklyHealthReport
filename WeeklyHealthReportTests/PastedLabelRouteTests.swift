import XCTest
import SwiftUI
import Vision
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
@testable import WeeklyHealthReport

/// Pasted nutrition label PR 4 (#93) at app level, through the composition root and the real
/// on-device reader (contract tests 23 and 24): Add food → Paste nutrition label → read →
/// Confirm → Log, and a declined paste → edit → read → Confirm. Every label text here is
/// synthetic, in the Taiwan template shape of the evaluation; none is a real product label.
@MainActor
final class PastedLabelRouteTests: XCTestCase {
    private static let rows = [
        "熱量  167.7 大卡  419.2 大卡",
        "蛋白質  6.0 公克  15.1 公克",
        "脂肪  3.8 公克  9.6 公克",
        "　飽和脂肪  0.5 公克  1.3 公克",
        "　反式脂肪  < 0.1 公克  < 0.1 公克",
        "碳水化合物  29.2 公克  72.9 公克",
        "　糖  < 0.5 公克  < 0.5 公克",
        "　膳食纖維  3.8 公克  9.6 公克",
        "鈉  101 毫克  252 毫克"
    ]

    private static func taiwan(_ rows: [String] = rows, header: String = "　　　　每份  每100公克", pack: String? = "本包裝含 2 份") -> String {
        (["營養標示", "每一份量 40 公克"] + [pack].compactMap { $0 } + [header] + rows).joined(separator: "\n") + "\n"
    }

    private static let base = taiwan()
    private static let kilojoulesOnly = taiwan(["熱量  701.7 kJ  1754 kJ"] + rows.dropFirst())
    /// A supplement marker in the header (gate G2).
    private static let supplement = taiwan(header: "　　　　營養補充 每份  每100公克")

    func testAddFoodPasteNutritionLabelReadConfirmAndLog() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.base
        let source = try XCTUnwrap(model.readLabel(), "\(model.declineMessages)")
        XCTAssertFalse(root.searchDiagnostics.pastedLabelLines.isEmpty, "Developer tools show the reading while the screen is open")
        XCTAssertTrue(source.isEditable)
        XCTAssertEqual(source.sourceLine, "From pasted label · per 100 g · Traditional Chinese, Taiwan layout")
        XCTAssertEqual(source.rows.first { $0.id == "protein" }?.value, "15.1 g")
        XCTAssertEqual(source.rows.first { $0.id == "protein" }?.origin, .printed)
        XCTAssertEqual(source.readButNotUsed.map(\.title), ["反式脂肪"], "trans fat is read but not stored (#270)")

        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        let view = root.pastedLabelConfirmation(confirm, source: source, editLabelText: {}, leave: {})
        answer(confirm, source)
        XCTAssertTrue(confirm.missingSourceDetails.isEmpty, "Fortification answered on Confirm: no sourceIdentityMissing")
        XCTAssertNil(source.setValue("fibre", text: "9.8", unit: "g"), "printed 9.6, corrected by the user")
        XCTAssertEqual(confirm.state.selectedCandidate.candidate.nutrients.entries.first { $0.key == .fiber }?.value.provenance.first?.sourceKind,
                       .manualDeclaration, "a correction replaces Confirm's source input")
        confirm.send(.setQuantity(40, .grams))
        XCTAssertTrue(confirm.canLog, confirm.blockedReason ?? "")
        for (size, name) in [(DynamicTypeSize.large, "standard"), (.accessibility3, "accessibility3")] {
            render(NavigationStack { PastedLabelTextView(model: model, openConfirm: { _ in }, search: {}, scanBarcode: {}, leave: {}) }
                .environment(\.dynamicTypeSize, size), "Pasted label - label text \(name)")
            render(NavigationStack { view }.environment(\.dynamicTypeSize, size), "Pasted label - Confirm \(name)")
        }
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.state.phase == .editing ? (confirm.blockedReason ?? "") : "\(confirm.state.phase)")
        model.dismissed()
        XCTAssertTrue(root.searchDiagnostics.pastedLabelLines.isEmpty, "cleared when the screen closes")
        XCTAssertEqual(model.text, "")

        // The saved entry, Edit and Recent foods show the stored label read-only, never re-read.
        let detail = try XCTUnwrap(try root.foodLogService.savedEntry(saved.logItem.logItemID))
        XCTAssertEqual(detail.valueOrigins[.fiber], .correctedByYou)
        XCTAssertEqual(detail.valueOrigins[.protein], .printed)
        XCTAssertEqual(PastedLabelSavedEntryText.originLines(detail), ["Fibre: Corrected by you"])
        let reopened = try XCTUnwrap(try root.model(reopening: saved.logItem.logItemID))
        let stored = try XCTUnwrap(PastedLabelSourceModel.stored(reopened.state))
        XCTAssertFalse(stored.isEditable)
        XCTAssertEqual(stored.rows.map(\.origin), source.rows.map(\.origin))
        let relog = try XCTUnwrap(try root.model(relogging: saved.logItem.logItemID))
        XCTAssertNotNil(PastedLabelSourceModel.stored(relog.state))
        // Identity and bytes, not Date equality (a store round trip can differ below a millisecond).
        XCTAssertEqual(relog.state.input.evidence.map(\.evidenceID), saved.evidence.map(\.evidenceID), "re-log reuses the stored evidence")
        XCTAssertEqual(relog.state.input.evidence.map(\.byteHash), saved.evidence.map(\.byteHash))
    }

    /// #272 through the composition root: a label logged as Not stated, answered Unfortified
    /// through Add food details on a Recent re-log, then re-logged again. The second re-log starts
    /// with the person's answer, says so, asks no Fortification question, and logs with the last
    /// amount; nothing is saved before Log.
    func testAFoodDetailsAnswerOnARelogCarriesIntoTheNextRecentRelog() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.base
        let source = try XCTUnwrap(model.readLabel(), "\(model.declineMessages)")
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        answer(confirm, source, .notStated)
        confirm.send(.setQuantity(40, .grams))
        confirm.log()
        let notStated = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "\(confirm.state.phase)")

        let answering = try XCTUnwrap(try root.model(relogging: notStated.logItem.logItemID))
        XCTAssertTrue(answering.asksLabelFortification, "Not stated is never carried")
        XCTAssertEqual(answering.foodDetailsActionTitle, FoodConfirmationViewModel.addFoodDetailsTitle)
        var draft = FoodDetailsDraft(model: answering)
        draft.fortification = FortificationState.unfortified.rawValue
        draft.reason = "Synthetic: the ingredients show no added vitamins."
        XCTAssertTrue(answering.applyFoodDetails(draft))
        XCTAssertNil(answering.savedResult, "Apply is not a save")
        XCTAssertTrue(answering.canLog, answering.blockedReason ?? "")
        answering.log()
        let corrected = try XCTUnwrap(answering.savedResult, answering.blockedReason ?? "\(answering.state.phase)")
        XCTAssertEqual(corrected.productVersion.identity.fortification, .unfortified)

        let before = try XCTUnwrap(try root.foodLogService.savedEntry(corrected.logItem.logItemID))
        let relog = try XCTUnwrap(try root.model(relogging: corrected.logItem.logItemID))
        XCTAssertEqual(relog.foodDetailsSummary, "Food details from your last entry: packaged, as sold, not fortified.")
        XCTAssertFalse(relog.asksLabelFortification, "not asked again")
        XCTAssertEqual(relog.foodDetailsActionTitle, FoodConfirmationViewModel.correctFoodDetailsTitle)
        XCTAssertEqual(relog.state.quantity.value, 40, "the last amount")
        XCTAssertNil(relog.savedResult)
        XCTAssertTrue(relog.canLog, relog.blockedReason ?? "")
        render(NavigationStack { FoodConfirmationView(model: relog) {} }, "Pasted label - re-log with carried food details")
        relog.log()
        let again = try XCTUnwrap(relog.savedResult, relog.blockedReason ?? "\(relog.state.phase)")
        XCTAssertNotEqual(again.logItem.logItemID, corrected.logItem.logItemID, "a new entry")
        XCTAssertEqual(again.productVersion.identity, corrected.productVersion.identity)
        XCTAssertEqual(again.evidence.map(\.evidenceID), corrected.evidence.map(\.evidenceID), "the same evidence")
        // Append-only: the earlier entry still reads at its own version.
        let after = try XCTUnwrap(try root.foodLogService.savedEntry(corrected.logItem.logItemID))
        XCTAssertEqual(after.logItemVersionID, before.logItemVersionID, "the earlier entry is unchanged")
        XCTAssertEqual(after.edibleQuantity, before.edibleQuantity)
    }

    /// pasted-label-serving-v2 (owner, 19 October 2026), now v3 for a parser-v3 reading (reader v3
    /// section 5.6): the per 100 g label prints a 40 g
    /// serving size and exactly 2 servings per pack, so Confirm offers servings and whole pack.
    func testAPer100GramLabelOffersServingsAndWholePackThroughThePrintedServingSize() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.base
        let source = try XCTUnwrap(model.readLabel(), "\(model.declineMessages)")
        XCTAssertEqual(source.sourceLine, "From pasted label · per 100 g · Traditional Chinese, Taiwan layout")
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        let view = root.pastedLabelConfirmation(confirm, source: source, editLabelText: {}, leave: {})
        answer(confirm, source)
        XCTAssertEqual(confirm.state.quantity.unit, .grams,
                       "#502 decision 2 (replacing #306 C8): the unit follows the per 100 g stored column; servings stay offered")
        XCTAssertEqual(confirm.labelReadFrom(freshReading: true)?.value, "Per 100 g", "#502 P1: Read from names the column")
        XCTAssertNil(confirm.state.quantity.value, "no amount is chosen for the user")
        XCTAssertTrue(confirm.countsPastedLabelServings)
        XCTAssertEqual(confirm.pastedLabelWholePack, PastedLabelWholePack(servings: 2, origin: .printed))
        confirm.chooseWholePack()
        XCTAssertTrue(confirm.canLog, confirm.blockedReason ?? "")
        render(NavigationStack { view }, "Pasted label - Confirm per 100 g whole pack")
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "\(confirm.state.phase)")
        XCTAssertEqual(saved.logItemVersion.edibleQuantity.value, 80, "2 servings × 40 g")
        XCTAssertEqual(saved.quantityConversion?.methodVersion.value, "pasted-label-serving-v3")
        let reopened = try XCTUnwrap(try root.model(reopening: saved.logItem.logItemID))
        XCTAssertEqual(reopened.state.quantity.value, 2)
        XCTAssertEqual(reopened.state.quantity.unit, .count)
    }

    /// Confirm column choice v1 P1 (#502): through the real reader, the read-only Read from row names the
    /// per 100 g column and lists the per-serving column, at the default size and at an accessibility size,
    /// where it wraps and grows rather than truncating. Read back from the rendered pixels.
    func testTheReadFromRowRendersAtDefaultAndAccessibilitySizes() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.base
        let source = try XCTUnwrap(model.readLabel(), "\(model.declineMessages)")
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        let row = try XCTUnwrap(confirm.labelReadFrom(freshReading: true))
        XCTAssertEqual(row.value, "Per 100 g")
        XCTAssertEqual(row.others.map(\.title), ["Per serving, 40 g"])
        XCTAssertEqual(row.accessibilityLabel, "Read from, per 100 grams, Printed: 每100公克")
        // The real Confirm screen, as the paste route builds it, so removing the row from Confirm fails here.
        let view = root.pastedLabelConfirmation(confirm, source: source, editLabelText: {}, leave: {})
        var heights: [DynamicTypeSize: CGFloat] = [:]
        for size in [DynamicTypeSize.large, .accessibility3] {
            let rows = VStack(alignment: .leading) { LabelReadFromRows(row: row) }.dynamicTypeSize(size).frame(width: 358)
            heights[size] = UIHostingController(rootView: rows)
                .sizeThatFits(in: CGSize(width: 358, height: CGFloat.greatestFiniteMagnitude)).height
            let lines = recognisedText(renderImage(NavigationStack { view }.dynamicTypeSize(size), "Pasted label - Confirm Read from \(size)"))
            let screen = lines.joined(separator: " ").lowercased()
            // Since #502 P2 the pasted route shows the switch (every column, then section 6's footer)
            // in place of P1's "Also on the label" list.
            for expected in ["Read from", "Per 100 g", "Per serving, 40 g", "Values come from this column", "Tap another column"] {
                XCTAssertTrue(screen.contains(expected.lowercased()), "\(size) Confirm shows \(expected); it shows: \(screen)")
            }
            // Order (section 7): Read from sits in Amount eaten, before the label's values.
            let readFrom = try XCTUnwrap(lines.firstIndex { $0.lowercased().contains("read from") }, "\(size)")
            // The label values' section header, alone on its line (the Food section's source line also starts so).
            let nutrition = try XCTUnwrap(lines.lastIndex {
                $0.trimmingCharacters(in: .whitespaces).lowercased() == PastedLabelText.sectionTitle.lowercased()
            }, "\(size): \(lines)")
            XCTAssertLessThan(readFrom, nutrition, "\(size): Read from comes before the label values")
        }
        let regular = try XCTUnwrap(heights[.large]), large = try XCTUnwrap(heights[.accessibility3])
        XCTAssertGreaterThan(regular, 0)
        XCTAssertGreaterThan(large, regular * 1.5, "the row wraps and grows at accessibility sizes instead of truncating")
    }

    /// Confirm column choice v1 P2 (#502) contract test 11, on the simulator through the composition root
    /// and the real reader (the project has no XCUITest target): paste a synthetic two-column label,
    /// switch to the per-serving column, check the amount unit and the Nutrition header, Log, reopen.
    func testAPastedTwoColumnLabelSwitchesColumnLogsAndReopens() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.base
        let source = try XCTUnwrap(model.readLabel(), "\(model.declineMessages)")
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        let view = root.pastedLabelConfirmation(confirm, source: source, editLabelText: {}, leave: {})
        answer(confirm, source)
        XCTAssertTrue(source.canSwitchColumns, "the composition root wires the column converter")
        let row = try XCTUnwrap(confirm.labelReadFrom(freshReading: true, switchable: true))
        XCTAssertEqual(row.choices.map(\.title), ["Per serving, 40 g", "Per 100 g"])
        XCTAssertEqual(row.choices.map(\.isSelected), [false, true])
        let perServing = row.choices[0].id
        render(NavigationStack { view }, "Pasted label - Confirm column switch before")

        confirm.selectLabelColumn(perServing, source: source)
        XCTAssertNil(confirm.pendingColumnSwitch, "no corrections: the switch applies at once")
        XCTAssertEqual(confirm.labelReadFrom(freshReading: true, switchable: true)?.value, "Per serving, 40 g")
        XCTAssertEqual(confirm.state.quantity.unit, .count, "the empty amount follows the per-serving column")
        XCTAssertEqual(confirm.columnSwitchAnnouncement, "Now reading from per serving. Amount in servings.")
        XCTAssertEqual(source.rows.first { $0.id == "protein" }?.value, "6 g", "the per-serving column's printed protein")
        XCTAssertTrue(root.searchDiagnostics.pastedLabelLines.contains("Pasted label column switched: \(perServing). Read from: Per serving, 40 g"),
                      "\(root.searchDiagnostics.pastedLabelLines)")
        confirm.send(.setQuantity(1.5, .count))
        XCTAssertEqual(confirm.nutritionReviewBasis, "For 60 g eaten", "1.5 servings of the per-serving column's 40 g")
        XCTAssertTrue(confirm.canLog, confirm.blockedReason ?? "")
        render(NavigationStack { view }, "Pasted label - Confirm column switch after")
        render(NavigationStack { view }.dynamicTypeSize(.accessibility3), "Pasted label - Confirm column switch accessibility3")

        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "\(confirm.state.phase)")
        XCTAssertEqual(saved.evidence.first?.captureMethodVersion.value, "pasted-nutrition-label-v3")
        XCTAssertEqual(saved.logItemVersion.edibleQuantity.value, 60, "1.5 servings × 40 g")
        let reopened = try XCTUnwrap(try root.model(reopening: saved.logItem.logItemID), "a manifest v3 entry reopens")
        let readOnly = try XCTUnwrap(reopened.labelReadFrom(freshReading: false, switchable: true))
        XCTAssertEqual(readOnly.value, "Per serving, 40 g")
        XCTAssertTrue(readOnly.choices.isEmpty, "a reopened entry is read only (5.7)")
        XCTAssertEqual(readOnly.footer, "Saved with this column. Log it again from the label to use another column.")
        XCTAssertEqual(reopened.state.quantity.unit, .count)
    }

    /// Final journey QA: through the real reader, an "about" pack count is shown as read and
    /// explained, and an approximate serving size is marked, never "Not stated".
    func testApproximateServingLinesAreShownAsReadThroughTheRealReader() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = (["營養標示", "每一份量 25-30 公克", "本包裝含約10份", "　　　　每份  每100公克"] + Self.rows).joined(separator: "\n") + "\n"
        let source = try XCTUnwrap(model.readLabel(), "\(model.declineMessages)")
        let size = try XCTUnwrap(source.servingLines.first)
        XCTAssertEqual(size.value, "25–30 g · Printed (printed: 每一份量 25-30 公克)")
        XCTAssertEqual(size.flag, PastedLabelText.rangeServingSize)
        let pack = try XCTUnwrap(source.servingLines.last)
        XCTAssertEqual(pack.value, "about 10 · Printed (printed: 本包裝含約10份)")
        XCTAssertEqual(pack.flag, PastedLabelText.approximatePack)
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        XCTAssertFalse(confirm.countsPastedLabelServings)
        XCTAssertNil(confirm.pastedLabelWholePack)
    }

    func testADeclinedPasteCanBeEditedAndReadAgain() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.supplement
        XCTAssertNil(model.readLabel())
        XCTAssertEqual(model.declineMessages, ["This looks like a supplement panel, which the app does not read."])
        XCTAssertEqual(model.text, Self.supplement, "the text is kept")
        XCTAssertTrue(root.searchDiagnostics.pastedLabelLines.first?.contains("not_a_food_nutrition_panel") == true)
        XCTAssertEqual(try root.intakeProjection(for: Date()).summary.itemCount, 0, "a decline writes nothing")
        model.text = Self.base
        let source = try XCTUnwrap(model.readLabel())
        XCTAssertTrue(model.declineMessages.isEmpty)
        XCTAssertEqual(source.pastedText, Self.base)
        // Fortification is asked on Confirm (#306): an inline question, never the details form.
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        confirm.answersLabelFortification(for: source)
        XCTAssertEqual(confirm.missingSourceDetails, [])
        XCTAssertNil(confirm.foodDetailsActionTitle)
        XCTAssertEqual(confirm.labelFortification, .unanswered)
        XCTAssertTrue(confirm.requirements.contains(.decideDifference(.fortification)))
    }

    func testAKilojouleOnlyLabelShowsCalculatedEnergyEverywhere() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.kilojoulesOnly
        let source = try XCTUnwrap(model.readLabel(), "\(model.declineMessages)")
        let energy = try XCTUnwrap(source.rows.first { $0.id == "energy_kcal" })
        XCTAssertEqual(energy.origin, .calculated(rule: "kj_to_kcal_v1"))
        // Review Q1: the gate's G3 on the kcal row is satisfied by the calculated value.
        XCTAssertNil(energy.flag)
        XCTAssertFalse(source.review?.flags.contains { $0.concerns == "energy_kcal" } ?? true, "not in the review's flags")
        XCTAssertFalse(source.manifest.flagsShown.contains { $0.concerns == "energy_kcal" }, "not in flags_shown")
        XCTAssertTrue(energy.value.hasPrefix("about "))
        XCTAssertTrue(energy.originText.hasPrefix("Calculated from 1754 kJ (printed)"))
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        _ = root.pastedLabelConfirmation(confirm, source: source, editLabelText: {}, leave: {})
        answer(confirm, source)
        confirm.send(.setQuantity(100, .grams))
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult)
        let detail = try XCTUnwrap(try root.foodLogService.savedEntry(saved.logItem.logItemID))
        XCTAssertEqual(detail.valueOrigins[.energyConsumed], .calculated(rule: "kj_to_kcal_v1"))
        XCTAssertTrue(PastedLabelSavedEntryText.reportText(detail)?.contains("Calculated from 1754 kJ (printed), kcal = kJ ÷ 4.184") == true)
        let day = try root.intakeProjection(for: saved.logItemVersion.occurredAt)
        XCTAssertEqual(day.summary.totals.first { $0.key == .energyConsumed }?.includesEstimates, true,
                       "a calculated contribution marks the day total as including estimates")
    }

    /// Reader v3 section 3.1 rules 3 and 4: split serving and pack lines are joined, and Confirm
    /// says so on each row and in the warnings; the joined serving size still offers servings.
    func testSplitServingAndPackLinesAreReadAndShownAsReadFromTwoLines() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.base.replacingOccurrences(of: "每一份量 40 公克", with: "每一份量\n40 公克")
            .replacingOccurrences(of: "本包裝含 2 份", with: "本包裝含\n2 份")
        let source = try XCTUnwrap(model.readLabel(), "\(model.declineMessages)")
        XCTAssertEqual(source.manifest.warningsShown, ["serving_line_joined:serving_size", "serving_line_joined:servings_per_pack"])
        XCTAssertEqual(source.servingLines.first { $0.id == "serving_size" }?.flag, "Read from two lines of the label. Check the serving size.")
        XCTAssertEqual(source.servingLines.first { $0.id == "servings_per_pack" }?.flag,
                       "Read from two lines of the label. Check the servings per pack.")
        XCTAssertTrue(source.warnings.contains("Read from two lines of the label. Check the serving size."))
        XCTAssertTrue(source.reportText.contains("(serving_line_joined:serving_size)"))
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        XCTAssertEqual(confirm.pastedLabelWholePack, PastedLabelWholePack(servings: 2, origin: .printed))
    }

    /// Review R2: after a decline the user takes Search foods instead and logs there; no
    /// pasted-label Developer tools line outlives the label route.
    func testADeclineThenSearchAndLogLeavesNoPastedLabelLines() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic oat crackers"
        model.text = Self.supplement
        XCTAssertNil(model.readLabel())
        XCTAssertFalse(root.searchDiagnostics.pastedLabelLines.isEmpty)
        // The flow's "Search foods instead" and "Scan barcode instead" actions call this first.
        model.leaveForAnotherRoute()
        XCTAssertTrue(root.searchDiagnostics.pastedLabelLines.isEmpty)
        let search = try root.genericFoodSearchModel(locale: Locale(identifier: "en_GB"))
        search.query = "clementine"
        search.search()
        guard case let .results(route) = search.phase else { throw XCTSkip("Expected offline fruit candidates") }
        let candidate = try XCTUnwrap(route.confirmation.candidates.first)
        let input = try PopulatedFoodConfirmation(evidence: route.confirmation.evidence, sourceReleases: route.confirmation.sourceReleases,
            candidates: [candidate], expectedIdentity: candidate.candidate.identity, expectedEdibleQuantity: candidate.candidate.edibleQuantity)
        let confirm = root.model(for: input)
        let identity = try DecisiveIdentity(preparation: PreparationState(kind: .raw), bone: .notApplicable, skin: .skinless,
            drained: .notApplicable, packingMedium: .named(LedgerText("none — synthetic fixture")), fortification: .unfortified,
            servingBasis: candidate.candidate.identity.servingBasis)
        confirm.send(.applyCorrection(FoodCorrection(name: try LedgerText("Synthetic clementine flesh"), brand: nil, variant: nil,
            identity: identity, nutrients: candidate.candidate.nutrients,
            reason: try LedgerText("Explicit identity assertions for an isolated fixture"))))
        confirm.send(.setQuantity(100, .grams))
        confirm.save()
        XCTAssertNotNil(confirm.savedResult)
        XCTAssertTrue(root.searchDiagnostics.pastedLabelLines.isEmpty, "nothing reappears after logging elsewhere")
        XCTAssertEqual(model.text, Self.supplement, "the text stays for a return to the label screen")
    }

    /// Nutrition label (#454, docs/nutrition-label-entry-v1.md 6.1 and 6.2 test 8): one row replaces
    /// Paste nutrition label and Photo of nutrition label, with the subtitle keyed on the mode.
    func testAddFoodOffersOneNutritionLabelRow() throws {
        let root = try makeRoot()
        var opened = false
        let view = AddFoodView(recents: [], search: { _ in }, scanBarcode: {}, pasteOrDictate: {}, nutritionLabel: { opened = true },
                               nutritionLabelPhotos: root.labelPhotoEnabled, favourites: {}, relog: { _ in })
        let action = try XCTUnwrap(Mirror(reflecting: view).descendant("nutritionLabel") as? () -> Void)
        action()
        XCTAssertTrue(opened)
        XCTAssertNil(Mirror(reflecting: view).descendant("pasteLabel"), "no Paste nutrition label route")
        XCTAssertNil(Mirror(reflecting: view).descendant("photoLabel"), "no Photo of nutrition label route")
        XCTAssertEqual(Mirror(reflecting: view).descendant("nutritionLabelPhotos") as? Bool, false, "off by default (17.22)")
        XCTAssertEqual(NutritionLabelEntryText.addFoodRow, "Nutrition label")
        XCTAssertNotNil(Mirror(reflecting: AddFoodFlowView(root: root)).descendant("root"))
        for (size, name) in [(DynamicTypeSize.large, "standard"), (.accessibility3, "accessibility3")] {
            render(NavigationStack { view }.environment(\.dynamicTypeSize, size), "Add food - nutrition label row \(name)")
        }
    }

    // MARK: Nutrition label (#454, 6.2 tests 5 and 6): pasted and empty text

    func testPastedTextReachesTheTextScreenByteForByte() throws {
        let root = try makeRoot()
        let padded = "\n\t " + Self.base + " \u{3000}\r\n"
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"), initialText: padded)
        XCTAssertEqual(Array(model.text.utf8), Array(padded.utf8), "no trim, normalisation or truncation")
        let flow = PastedLabelFlowView(root: root, initialText: padded) {}
        XCTAssertNotNil(Mirror(reflecting: flow).descendant("_model"))
        let long = String(repeating: "熱", count: PastedLabelManifest.maximumTextScalars + 1)
        let tooLong = root.pastedLabelTextModel(initialText: long)
        tooLong.name = "Synthetic crackers"
        XCTAssertEqual(tooLong.text, long)
        XCTAssertTrue(tooLong.isTooLong, "a text over the limit reaches the screen and is blocked there")
        XCTAssertFalse(tooLong.canRead)
    }

    func testAPastedReadGivesTheSameManifestAsTypedText() throws {
        let root = try makeRoot()
        let pasted = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"), initialText: Self.base)
        let typed = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        typed.text = Self.base
        for model in [pasted, typed] { model.name = "Synthetic oat crackers" }
        let pastedSource = try XCTUnwrap(pasted.readLabel(), "\(pasted.declineMessages)")
        let typedSource = try XCTUnwrap(typed.readLabel(), "\(typed.declineMessages)")
        XCTAssertEqual(pastedSource.pastedText, typedSource.pastedText)
        XCTAssertEqual(pastedSource.manifest, typedSource.manifest, "the same reading and manifest")
        XCTAssertEqual(pastedSource.rows.map(\.value), typedSource.rows.map(\.value), "the same values; only evidence IDs differ")
    }

    func testTypeOrPasteTextOpensTheTextScreenEmpty() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel()
        XCTAssertEqual(model.text, "")
        let visit = NutritionLabelVisit(root: root)
        visit.entry.typeOrPaste()
        XCTAssertTrue(visit.showsText)
        XCTAssertEqual(visit.text, "")
        XCTAssertFalse(visit.showsPhoto)
    }

    // MARK: Helpers

    /// What the paste route does on opening Confirm, then the user's answer (#306).
    private func answer(_ confirm: FoodConfirmationViewModel, _ source: PastedLabelSourceModel,
                        _ answer: FoodConfirmationViewModel.LabelFortification = .no) {
        confirm.answersLabelFortification(for: source)
        confirm.answerLabelFortification(answer)
    }

    // MARK: Reader v3 PR 4: the basis sheet journey (section 8.4, contract test 16)

    /// A synthetic one-column table whose column heading did not copy, with its energy line
    /// naming per 100 ml (decision 23's hint).
    private static let unheaded = (["營養標示", "每一份量 40 公克", "本包裝含 2 份", "熱量  167.7 大卡(每100毫升)"]
        + ["蛋白質  6.0 公克", "脂肪  3.8 公克", "　飽和脂肪  0.5 公克", "　反式脂肪  0 公克", "碳水化合物  29.2 公克", "　糖  2.0 公克",
           "鈉  101 毫克"]).joined(separator: "\n") + "\n"

    func testAnUnheadedTableAsksForItsBasisThenConfirmsChangesAndLogs() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic chosen crackers"
        model.text = Self.unheaded
        XCTAssertNil(model.readLabel(), "the basis sheet comes first")
        let sheet = try XCTUnwrap(model.basisSheet, "\(model.declineMessages)")
        XCTAssertEqual(sheet.request.offered, ["per_serving", "per_100g", "per_100ml"])
        XCTAssertEqual(model.basisOptions.map(\.title), ["Per serving (40 g)", "Per 100 g", "Per 100 mL"])
        XCTAssertEqual(model.basisHint, "The label’s energy line says 每100毫升.")
        for (size, name) in [(DynamicTypeSize.large, "standard"), (.accessibility3, "accessibility3")] {
            render(PastedLabelBasisSheetView(model: model, open: { _ in }, closeConfirm: {}).environment(\.dynamicTypeSize, size),
                   "Pasted label - basis sheet \(name)")
        }
        let perServing = try XCTUnwrap(sheet.request.options.first { $0.arrangement.identifier == "per_serving" }?.arrangement)
        let source = try XCTUnwrap(model.chooseBasis(perServing))
        XCTAssertEqual(source.sourceLine, "From pasted label · per serving · Chosen by you · Traditional Chinese, Taiwan layout")
        XCTAssertEqual(source.basisHintNote, "The label’s energy line says 每100毫升.")
        XCTAssertTrue(source.canChangeBasis)
        XCTAssertTrue(root.searchDiagnostics.pastedLabelLines.contains { $0.hasPrefix("Basis: per serving · Chosen by you") })
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        let view = root.pastedLabelConfirmation(confirm, source: source, editLabelText: {}, leave: {})
        answer(confirm, source)
        render(NavigationStack { view }, "Pasted label - Confirm chosen basis")
        // Change: the current choice is labelled, dismissing keeps it.
        source.changeBasis?()
        XCTAssertEqual(model.basisOptions.filter(\.isCurrent).map(\.id), ["per_serving"])
        render(PastedLabelBasisSheetView(model: model, open: { _ in }, closeConfirm: {}), "Pasted label - basis sheet from Change")
        model.basisSheetDismissed()
        XCTAssertEqual(source.currentArrangement?.identifier, "per_serving")
        confirm.send(.setQuantity(1, .count))
        XCTAssertTrue(confirm.canLog, confirm.blockedReason ?? "")
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "\(confirm.state.phase)")
        XCTAssertEqual(saved.evidence.first?.captureMethodVersion.value, "pasted-nutrition-label-v2")
        XCTAssertEqual(saved.quantityConversion?.methodVersion.value, "pasted-label-serving-v1")
        XCTAssertEqual(saved.logItemVersion.edibleQuantity.value, 40, "1 serving × 40 g")
        let detail = try XCTUnwrap(try root.foodLogService.savedEntry(saved.logItem.logItemID))
        XCTAssertEqual(PastedLabelSavedEntryText.sourceLine(detail), source.sourceLine)
        XCTAssertEqual(PastedLabelSavedEntryText.basisHintNote(detail), source.basisHintNote)
        XCTAssertNotNil(try root.model(reopening: saved.logItem.logItemID), "a manifest v2 entry reopens")
    }

    /// Journey QA 1 of #284 and #282: at accessibility-extra-extra-extra-large, with the chosen
    /// option's plausibility warnings and fortification not answered, only Log stays pinned; the
    /// warnings and hint scroll with the content, and the fortification answers show in full (#306).
    func testAtTheLargestTextSizeOnlyLogIsPinnedAndNothingIsTruncated() throws {
        let root = try makeRoot()
        let model = root.pastedLabelTextModel(locale: Locale(identifier: "en_GB"))
        model.name = "Synthetic heavy crackers"
        model.text = (["營養標示", "每一份量 250 公克", "本包裝含 1 份"] + ["熱量  950 大卡", "蛋白質  30.0 公克", "脂肪  45.0 公克",
            "　飽和脂肪  15.0 公克", "　反式脂肪  0 公克", "碳水化合物  110.0 公克", "　糖  60.0 公克", "鈉  600 毫克"]).joined(separator: "\n") + "\n"
        render(NavigationStack { PastedLabelTextView(model: model, openConfirm: { _ in }, search: {}, scanBarcode: {}, leave: {}) }
            .environment(\.dynamicTypeSize, .accessibility5), "Pasted label - label text accessibility5")
        XCTAssertNil(model.readLabel())
        let option = try XCTUnwrap(model.basisSheet?.request.options.first { $0.arrangement.identifier == "per_100g" })
        XCTAssertEqual(option.plausibilityWarnings.count, 2)
        let source = try XCTUnwrap(model.chooseBasis(option.arrangement))
        XCTAssertEqual(source.warnings.count, 2)
        let confirm = root.model(for: try XCTUnwrap(source.input), prefillSourceQuantity: false)
        confirm.answersLabelFortification(for: source)
        XCTAssertEqual(confirm.blockedReason, "Answer whether the label says vitamins or minerals are added.",
                       "fortification not answered and no amount: the label-wording hint beside Log")
        XCTAssertTrue(FoodConfirmationView.pinsOnlyLog(isAccessibilitySize: true, warningCount: source.warnings.count,
                                                       hasBlockedReason: true, hasEstimate: false))
        let view = root.pastedLabelConfirmation(confirm, source: source, editLabelText: {}, leave: {})
        render(NavigationStack { view }.environment(\.dynamicTypeSize, .accessibility5), "Pasted label - Confirm warnings accessibility5")
        render(NavigationStack { view }, "Pasted label - Confirm warnings standard")
    }

    private func makeRoot() throws -> FoodLedgerCompositionRoot {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let name = "pasted-label-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return try FoodLedgerCompositionRoot(fileManager: IntakeRenderFileManager(directory: directory), userDefaults: defaults)
    }

    private func render<V: View>(_ content: V, _ name: String) {
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.isHidden = false
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { window.layer.render(in: $0.cgContext) }
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertEqual(image.size.width, 390)
        window.isHidden = true
    }

    /// Renders in a tall window at 3x for text recognition, attaches the picture and returns it.
    private func renderImage<V: View>(_ content: V, _ name: String) -> UIImage {
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 4_000))
        window.rootViewController = host
        window.isHidden = false
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let format = UIGraphicsImageRendererFormat(); format.scale = 3
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { window.layer.render(in: $0.cgContext) }
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
        window.isHidden = true
        return image
    }

    /// The text Vision reads from a rendered picture, in overlapping bands at full resolution.
    private func recognisedText(_ image: UIImage) -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        let band = Int(500 * image.scale), overlap = Int(80 * image.scale)
        var lines: [String] = []
        var top = 0
        while top < cgImage.height {
            if let slice = cgImage.cropping(to: CGRect(x: 0, y: top, width: cgImage.width, height: min(band, cgImage.height - top))) {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                do { try VNImageRequestHandler(cgImage: slice).perform([request]) } catch { XCTFail("text recognition failed: \(error)") }
                lines += (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            }
            top += band - overlap
        }
        return lines
    }
}

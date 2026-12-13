import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
import FoodLedgerTestSupport
import FoodGenericSearch
import SwiftUI
import XCTest

@MainActor
final class FoodConfirmationPresentationTests: XCTestCase {
    func testDocumentedMilkVolumeEstimateRequiresExplicitTapAndClearsOnEdit() throws {
        let policy = try CoFIDWholeMilkVolumeConversion()
        let search = try CoFIDGenericFoodSearch(ids: RandomLedgerIDGenerator())
        let request = GenericFoodSearchRequest(
            text: try LedgerText("Milk, whole, pasteurised, average"),
            identity: GenericFoodIdentityQuery(), capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
            locale: try LedgerText("en_GB")
        )
        guard case let .confirmation(route) = try search.search(request),
              let milk = route.matches.map(\.candidate).first(where: policy.applies(to:)) else {
            return XCTFail("Expected CoFID milk")
        }
        let input = try PopulatedFoodConfirmation(
            evidence: route.confirmation.evidence,
            sourceReleases: route.confirmation.sourceReleases + [policy.sourceRelease],
            candidates: [milk], expectedIdentity: milk.candidate.identity,
            expectedEdibleQuantity: milk.candidate.edibleQuantity
        )
        let model = FoodConfirmationViewModel(
            state: FoodConfirmationState(input: input), volumeConversionOffering: policy
        ) { _ in throw CocoaError(.fileWriteUnknown) }
        model.send(.setQuantity(200, .millilitres))
        XCTAssertNotNil(model.availableVolumeConversion)
        XCTAssertNil(model.state.quantity.conversion)
        XCTAssertTrue(model.consumedNutrition.allSatisfy { $0.knownAmount == nil })
        // B1: before the estimate, mL on this per 100 g record logs without nutrition, and both
        // "Enter grams instead" and the sourced estimate are offered.
        XCTAssertEqual(model.logButtonTitle, "Log without nutrition")
        XCTAssertEqual(model.sourceUnitAction?.actionTitle, "Enter grams instead")
        model.applyAvailableVolumeConversion()
        XCTAssertNil(model.unitBasisMismatch, "the estimate reaches the gram basis")
        XCTAssertEqual(model.logButtonTitle, "Log about 130 kcal", "an estimated quantity reads about (count-portion-estimate-v1, gate F8)")
        // The main screen names the estimate plainly; the method identifier stays in its details.
        XCTAssertEqual(model.conversionMethodLabel, "Whole milk volume estimate (1.03 g per mL, PHE)")
        XCTAssertFalse(try XCTUnwrap(model.conversionMethodLabel).contains("cofid-"))
        XCTAssertFalse(try XCTUnwrap(model.conversionMethodLabel).contains("CoFID"), "the factor is not a CoFID field")
        XCTAssertTrue(try XCTUnwrap(model.state.quantity.conversion).methodVersion.value.contains("milk"), "identifier kept in the state")
        XCTAssertEqual(model.state.quantity.conversion?.convertedQuantity.value, 206)
        XCTAssertTrue(model.quantityBasisWarning?.contains("Estimated edible mass") == true)
        XCTAssertEqual(try XCTUnwrap(model.consumedNutrition.first { $0.key == .energyConsumed }?.knownAmount), 129.78, accuracy: 0.0001)
        XCTAssertTrue(model.consumedNutrition.first { $0.key == .energyConsumed }?.includesEstimates == true)
        model.removeOfferedVolumeConversion()
        XCTAssertNil(model.state.quantity.conversion)
        model.applyAvailableVolumeConversion()
        model.send(.setQuantity(250, .millilitres))
        XCTAssertNil(model.state.quantity.conversion)
        XCTAssertTrue(model.consumedNutrition.allSatisfy { $0.knownAmount == nil })
    }

    /// Owner change: the available estimate sits above Log, stating the energy applying it would
    /// give; Log keeps "Log without nutrition" and nothing applies until the tap.
    func testVolumeEstimateLogBarActionShowsBesideLogUntilApplied() throws {
        let policy = try CoFIDWholeMilkVolumeConversion()
        let search = try CoFIDGenericFoodSearch(ids: RandomLedgerIDGenerator())
        let request = GenericFoodSearchRequest(
            text: try LedgerText("Milk, whole, pasteurised, average"),
            identity: GenericFoodIdentityQuery(), capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
            locale: try LedgerText("en_GB")
        )
        guard case let .confirmation(route) = try search.search(request),
              let milk = route.matches.map(\.candidate).first(where: policy.applies(to:)) else {
            return XCTFail("Expected CoFID milk")
        }
        let input = try PopulatedFoodConfirmation(
            evidence: route.confirmation.evidence,
            sourceReleases: route.confirmation.sourceReleases + [policy.sourceRelease],
            candidates: [milk], expectedIdentity: milk.candidate.identity,
            expectedEdibleQuantity: milk.candidate.edibleQuantity
        )
        let model = FoodConfirmationViewModel(
            state: FoodConfirmationState(input: input), volumeConversionOffering: policy
        ) { _ in throw CocoaError(.fileWriteUnknown) }
        XCTAssertNil(model.volumeEstimateLogBarAction, "no amount yet")
        model.send(.setQuantity(200, .grams))
        XCTAssertNil(model.volumeEstimateLogBarAction, "grams need no estimate")

        model.send(.setQuantity(200, .millilitres))
        let action = try XCTUnwrap(model.volumeEstimateLogBarAction)
        XCTAssertEqual(action.title, "Use sourced whole-milk volume estimate (about 130 kcal)")
        XCTAssertEqual(action.accessibilityLabel, "Use sourced whole-milk volume estimate, about 130 kcal")
        XCTAssertEqual(model.logButtonTitle, "Log without nutrition", "Log keeps its own title")
        XCTAssertNil(model.state.quantity.conversion, "showing the action applies nothing")

        model.applyAvailableVolumeConversion()
        XCTAssertNil(model.volumeEstimateLogBarAction, "hidden once applied")
        XCTAssertEqual(model.logButtonTitle, "Log about 130 kcal", "the action's energy is the applied Log total")
        model.removeOfferedVolumeConversion()
        XCTAssertNotNil(model.volumeEstimateLogBarAction, "offered again after removal")

        model.send(.setQuantity(250, .millilitres))
        XCTAssertEqual(model.volumeEstimateLogBarAction?.title, "Use sourced whole-milk volume estimate (about 162 kcal)", "257.5 g × 63 kcal/100 g")
        model.send(.setQuantity(0.5, .millilitres))
        XCTAssertEqual(model.volumeEstimateLogBarAction?.title, "Use sourced whole-milk volume estimate (less than 1 kcal)")

        let withoutSource = FoodConfirmationViewModel(
            state: FoodConfirmationState(input: try PopulatedFoodConfirmation(
                evidence: route.confirmation.evidence, sourceReleases: route.confirmation.sourceReleases,
                candidates: [milk], expectedIdentity: milk.candidate.identity,
                expectedEdibleQuantity: milk.candidate.edibleQuantity)),
            volumeConversionOffering: policy
        ) { _ in throw CocoaError(.fileWriteUnknown) }
        withoutSource.send(.setQuantity(200, .millilitres))
        XCTAssertNil(withoutSource.volumeEstimateLogBarAction, "not offered when the tap could not apply it")
        XCTAssertNotNil(withoutSource.availableVolumeConversion)
        XCTAssertNil(withoutSource.applicableVolumeConversion, "the amount-section button is gated the same way")
        XCTAssertEqual(model.applicableVolumeConversion, model.availableVolumeConversion)
    }

    /// An offering whose applied amount still cannot be scaled leaves the kcal out (never
    /// invented), and the action is disabled while a save is in progress.
    func testVolumeEstimateLogBarActionOmitsUnknownEnergyAndDisablesWhileSaving() throws {
        let policy = try CoFIDWholeMilkVolumeConversion()
        let search = try CoFIDGenericFoodSearch(ids: RandomLedgerIDGenerator())
        let request = GenericFoodSearchRequest(
            text: try LedgerText("Milk, whole, pasteurised, average"),
            identity: GenericFoodIdentityQuery(), capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
            locale: try LedgerText("en_GB")
        )
        guard case let .confirmation(route) = try search.search(request),
              let milk = route.matches.map(\.candidate).first(where: policy.applies(to:)) else {
            return XCTFail("Expected CoFID milk")
        }
        let input = try PopulatedFoodConfirmation(
            evidence: route.confirmation.evidence,
            sourceReleases: route.confirmation.sourceReleases + [policy.sourceRelease],
            candidates: [milk], expectedIdentity: milk.candidate.identity,
            expectedEdibleQuantity: milk.candidate.edibleQuantity
        )
        let stub = UnscalableVolumeOffering(sourceRelease: policy.sourceRelease, sourceURL: policy.sourceURL)
        let unknown = FoodConfirmationViewModel(
            state: FoodConfirmationState(input: input), volumeConversionOffering: stub
        ) { _ in throw CocoaError(.fileWriteUnknown) }
        unknown.send(.setQuantity(200, .millilitres))
        let fallback = try XCTUnwrap(unknown.volumeEstimateLogBarAction)
        XCTAssertEqual(fallback.title, "Use sourced whole-milk volume estimate", "no kcal when applying gives none")
        XCTAssertEqual(fallback.accessibilityLabel, "Use sourced whole-milk volume estimate")
        XCTAssertTrue(fallback.isEnabled)

        var enabledDuringSave: Bool?
        weak var saving: FoodConfirmationViewModel?
        let model = FoodConfirmationViewModel(
            state: FoodConfirmationState(input: input), volumeConversionOffering: policy
        ) { _ in
            enabledDuringSave = saving?.volumeEstimateLogBarAction?.isEnabled
            throw CocoaError(.fileWriteUnknown)
        }
        saving = model
        model.send(.setQuantity(200, .millilitres))
        XCTAssertEqual(model.volumeEstimateLogBarAction?.isEnabled, true)
        model.save()
        XCTAssertEqual(enabledDuringSave, false, "disabled while saving")
        XCTAssertEqual(model.volumeEstimateLogBarAction?.isEnabled, true, "enabled again after a failed save")
        XCTAssertNil(model.state.quantity.conversion, "saving never applies the estimate")
    }

    func testArchiveGuidanceStatesIntegrityAndIndependentDeletionBoundaries() {
        XCTAssertTrue(FoodArchiveGuidance.integrity.contains("check integrity"))
        XCTAssertTrue(FoodArchiveGuidance.integrity.contains("do not encrypt or anonymise"))
        XCTAssertTrue(FoodArchiveGuidance.deletion.contains("does not delete"))
        XCTAssertTrue(FoodArchiveGuidance.deletion.contains("exported separately"))
    }

    func testFailureMessagesProvideNonColourRecoveryInstructions() {
        XCTAssertEqual(
            FoodConfirmationViewModel.message(for: FoodQuantityValidationError.missingPlateWeight),
            "Enter or choose an empty plate weight."
        )
        XCTAssertEqual(
            FoodConfirmationViewModel.message(for: FoodConfirmationSaveError.invalidQuantity),
            "Enter an amount greater than zero."
        )
        XCTAssertEqual(
            FoodConfirmationViewModel.message(
                for: FoodConfirmationSaveError.unmetRequirements([.decideDifference(.preparation)])
            ),
            "Answer ‘How was it prepared?’ to log."
        )
        XCTAssertTrue(
            FoodConfirmationViewModel.message(for: CocoaError(.fileWriteUnknown))
                .contains("try again")
        )
    }

    func testSharedViewBuildsForAccessibilityTextSize() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState()) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        let view = FoodConfirmationView(model: model, leave: {})
            .environment(\.dynamicTypeSize, .accessibility5)
        XCTAssertFalse(String(describing: view).isEmpty)
    }

    func testSaveFailurePreservesPopulatedStateAndOffersRecoveryMessage() throws {
        let initial = try fixtureState()
        let model = FoodConfirmationViewModel(state: initial) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        model.send(.setQuantity(175, .grams))
        model.log()

        XCTAssertEqual(model.state.selectedCandidate, initial.selectedCandidate)
        XCTAssertEqual(model.state.quantity.value, 175)
        guard case let .saveFailed(message) = model.state.phase else {
            return XCTFail("Expected a recoverable save failure")
        }
        XCTAssertTrue(message.contains("try again"))
    }

    func testSaveGuidanceUsesTypedRequirementsAndOneLogAction() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState()) { _ in
            XCTFail("Guidance must not save")
            throw CocoaError(.fileWriteUnknown)
        }
        XCTAssertTrue(model.requirements.isEmpty, "Acceptance is the Log press, not a requirement")
        model.send(.setQuantity(nil, .grams))
        XCTAssertEqual(model.requirements, [.amountMissing])
        XCTAssertFalse(model.canLog)
        XCTAssertEqual(model.blockedReason, "Enter an amount greater than zero.")
        model.send(.setQuantity(100, .grams))
        XCTAssertTrue(model.canLog)
        model.send(.setQuantity(2, .count))
        XCTAssertEqual(model.requirements, [.countNeedsMeasuredAmount])
        model.send(.setQuantity(100, .grams))
        model.send(.setPlateChoice(.missing))
        XCTAssertEqual(model.requirements, [.emptyPlateWeightMissing])
        for requirement in model.requirements + [.sourceIdentityMissing([.skin])] {
            XCTAssertFalse(FoodLogRequirementText.text(requirement).contains("Open"))
            XCTAssertFalse(FoodLogRequirementText.text(requirement).contains("disclosure"))
        }
    }

    /// Contract test 16: whenever Log would write an estimate, the notice is on the primary screen
    /// model (not a details disclosure), and inline decisions drive Log and the blocked reason.
    func testEstimateNoticeAndInlineDecisionsDriveTheLogAction() throws {
        let base = try fixtureState().input
        let identity = base.candidates[0].candidate.identity
        let raw = try DecisiveIdentity(preparation: PreparationState(kind: .raw), bone: identity.bone, skin: identity.skin,
            drained: identity.drained, packingMedium: identity.packingMedium, fortification: identity.fortification,
            servingBasis: identity.servingBasis)
        let input = try PopulatedFoodConfirmation(evidence: base.evidence, sourceReleases: base.sourceReleases,
            candidates: base.candidates, expectedIdentity: raw, expectedEdibleQuantity: base.expectedEdibleQuantity)
        var saves = 0
        let model = FoodConfirmationViewModel(state: FoodConfirmationState(input: input)) { state in
            saves += 1
            throw CocoaError(.fileWriteUnknown)
        }
        XCTAssertEqual(model.pendingDifferences, [.preparation])
        XCTAssertFalse(model.canLog)
        XCTAssertEqual(model.blockedReason, "Answer ‘How was it prepared?’ to log.")
        XCTAssertFalse(model.savesEstimate)
        model.log()
        XCTAssertEqual(saves, 0, "A blocked Log press never saves")
        model.send(.decideDifference(.preparation, .matchesSource))
        XCTAssertTrue(model.canLog)
        XCTAssertFalse(model.savesEstimate)
        model.send(.decideDifference(.preparation, .notSure))
        XCTAssertTrue(model.savesEstimate)
        XCTAssertEqual(FoodConfirmationViewModel.estimateNotice, "Logged as an estimate. Unknown details stay unknown.")
        XCTAssertEqual(model.offeredChoices(.preparation).map {
            FoodLogRequirementText.choice($0, facet: .preparation, source: model.sourceState(.preparation))
        }, ["As sold, as the source", "Raw", "Cooked", "Reheated", "Not sure"])
        model.log()
        XCTAssertEqual(saves, 1, "One Log press saves once")
        XCTAssertEqual(model.state.decision, .accepted)
        let view = FoodConfirmationView(model: model, leave: {}).environment(\.dynamicTypeSize, .accessibility5)
        XCTAssertFalse(String(describing: view).isEmpty)
    }

    /// Review fix 6: a reopened entry older than the window shows its stored time read-only, and an
    /// amount-only edit saves with the stored occurredAt unchanged (no clamped time is written back).
    func testReopenedTenDayOldEntryAmountEditKeepsStoredTime() throws {
        struct Clock: LedgerClock { let value: Date; func now() -> Date { value } }
        final class IDs: LedgerIDGenerating, @unchecked Sendable {
            private var value = 9_000
            func makeID<Tag>(_ tag: Tag.Type) throws -> LedgerID<Tag> {
                value += 1; return try LedgerID(String(format: "00000000-0000-0000-0000-%012x", value))
            }
        }
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let old = now.addingTimeInterval(-10 * 86_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        let store = InMemoryFoodLedgerStore()
        let ids = IDs()
        func service(at date: Date) -> FoodConfirmationService {
            let ledger = FoodLedgerService(actorID: try! LedgerID("00000000-0000-0000-0000-000000000999"), committer: store,
                clock: Clock(value: date), encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
            return FoodConfirmationService(ledger: ledger, reader: store, clock: Clock(value: date), ids: ids,
                digester: SHA256Digester(), calendar: calendar)
        }
        var state = try fixtureState()
        state.decision = .accepted
        let saved = try service(at: old).save(state, operationID: LedgerID("00000000-0000-0000-0000-000000000501"))
        XCTAssertEqual(saved.logItemVersion.occurredAt, old)
        let current = service(at: now)
        let reopened = try XCTUnwrap(current.reopen(logItemID: saved.logItem.logItemID))
        let model = FoodConfirmationViewModel(state: reopened, now: { now }, calendar: calendar) { state in
            try current.save(state, operationID: LedgerID("00000000-0000-0000-0000-000000000502"))
        }
        XCTAssertFalse(model.canChangeOccurredAt, "Outside the window the time is shown read-only")
        XCTAssertEqual(model.displayedOccurredAt, old)
        model.send(.setQuantity(150, .grams))
        XCTAssertTrue(model.requirements.isEmpty)
        model.log()
        let result = try XCTUnwrap(model.savedResult)
        XCTAssertEqual(result.logItemVersion.occurredAt, old)
        XCTAssertEqual(result.logItemVersion.reportingDate, saved.logItemVersion.reportingDate)
        XCTAssertEqual(result.logItemVersion.edibleQuantity.value, 150)
    }

    func testMissingIdentityErrorNamesSpecificFields() {
        let message = FoodConfirmationViewModel.message(
            for: FoodConfirmationSaveError.unmetRequirements([.sourceIdentityMissing([.preparation, .packingMedium])])
        )
        XCTAssertTrue(message.contains("raw/cooked preparation"))
        XCTAssertTrue(message.contains("packing liquid or none"))
        XCTAssertTrue(message.contains("Choose a different match or add the food details"))
    }

    /// B2: the unit picker clears the amount through the reducer, so Log is blocked with the
    /// amount requirement until a new amount is typed; Log then states whole kcal.
    func testUnitPickerClearsTheAmountAndBlocksLog() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        model.send(.setQuantity(150, .grams))
        XCTAssertTrue(model.canLog)
        model.chooseQuantityUnit(.millilitres)
        XCTAssertNil(model.state.quantity.value)
        XCTAssertEqual(model.requirements, [.amountMissing])
        XCTAssertFalse(model.canLog)
        XCTAssertEqual(model.blockedReason, "Enter an amount greater than zero.")
        model.chooseQuantityUnit(.grams)
        model.send(.setQuantityText("150"))
        XCTAssertTrue(model.canLog)
    }

    /// B1: an amount whose unit cannot be scaled to the source basis logs without nutrition, says
    /// so on the button, and offers the source's unit inline (clearing the amount). The v5 rule is
    /// unchanged: such a save is still allowed.
    func testUnscalableUnitLogsWithoutNutritionAndOffersTheSourceUnit() throws {
        let grams = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true), savesFavourite: true,
                                              favouriteAction: { _ in }) { _ in throw CocoaError(.fileWriteUnknown) }
        grams.send(.setQuantity(200, .millilitres))
        XCTAssertEqual(grams.unitBasisMismatch, .millilitresOnGramBasis)
        XCTAssertEqual(grams.logButtonTitle, "Log without nutrition and save favourite", "both apply")
        grams.savesFavourite = false
        XCTAssertEqual(grams.logButtonTitle, "Log without nutrition")
        grams.savesFavourite = true
        XCTAssertTrue(grams.canLog, "presentation only: confirmation v5 still allows the save")
        XCTAssertEqual(grams.sourceUnitAction?.actionTitle, "Enter grams instead")
        XCTAssertEqual(grams.quantityBasisWarning, "This food’s nutrition is per 100 g, and millilitres cannot be converted to grams for it. Logged in mL, this entry has no nutrition.")
        grams.useSourceBasisUnit()
        XCTAssertEqual(grams.state.quantity.unit, .grams)
        XCTAssertNil(grams.state.quantity.value, "the amount is cleared, not reread in grams")
        XCTAssertNil(grams.unitBasisMismatch)
        XCTAssertFalse(grams.canLog)
        XCTAssertEqual(grams.logButtonTitle, "Log and save favourite")

        let millilitres = FoodConfirmationViewModel(state: try fixtureState(basis: .per100Millilitres, knownProtein: true)) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        millilitres.send(.setQuantity(200, .grams))
        XCTAssertEqual(millilitres.unitBasisMismatch, .gramsOnMillilitreBasis)
        XCTAssertEqual(millilitres.sourceUnitAction?.actionTitle, "Enter mL instead")
        XCTAssertEqual(millilitres.logButtonTitle, "Log without nutrition")
        millilitres.useSourceBasisUnit()
        XCTAssertEqual(millilitres.state.quantity.unit, .millilitres)
        XCTAssertNil(millilitres.state.quantity.value)
        millilitres.send(.setQuantity(200, .millilitres))
        XCTAssertEqual(millilitres.logButtonTitle, "Log")
        // A measured weight is grams whatever the picker says: no unit action can resolve it.
        millilitres.send(.beginDirectWeight)
        millilitres.send(.setDirectWeight(150))
        XCTAssertEqual(millilitres.unitBasisMismatch, .gramsOnMillilitreBasis)
        XCTAssertNil(millilitres.sourceUnitAction)
        XCTAssertEqual(millilitres.logButtonTitle, "Log without nutrition")
        // A count converted to grams scales on a per 100 g source.
        let count = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in throw CocoaError(.fileWriteUnknown) }
        count.chooseQuantityUnit(.count)
        count.send(.setQuantity(2, .count))
        count.send(.setConversion(QuantityConversionDraft(
            convertedQuantity: try PositiveQuantity(value: 150, unit: .grams), methodVersion: try LedgerText("measured-v1"))))
        XCTAssertNil(count.unitBasisMismatch)
    }

    /// Owner decision D: Confirm states a time outside the window under When (as well as in the
    /// Log bar), and shows the backdating notice only while When is Now.
    func testWhenRequirementAndNoticeAreInline() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var state = try fixtureState()
        state.occurredAt = now.addingTimeInterval(-8 * 86_400 - 3_600)
        let model = FoodConfirmationViewModel(state: state, now: { now }, calendar: Calendar(identifier: .gregorian),
                                              whenNotice: FoodLogText.backdatingLimitNotice) { _ in throw CocoaError(.fileWriteUnknown) }
        XCTAssertEqual(model.whenRequirementText, "Choose a time within the last 7 days.")
        XCTAssertEqual(model.blockedReason, model.whenRequirementText)
        model.send(.setOccurredAt(now.addingTimeInterval(3_600)))
        XCTAssertEqual(model.whenRequirementText, "Choose a time that is not in the future.")
        model.send(.setOccurredAt(nil))
        XCTAssertNil(model.whenRequirementText)
        XCTAssertEqual(model.whenNotice, "Entries can be logged up to 7 days back.")
    }

    /// Review fix: a unit change clears the count conversion fields as well as the state's, so
    /// count, g, count never brings an earlier conversion back.
    func testCountToGramsToCountDoesNotRestoreAnEarlierConversion() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in throw CocoaError(.fileWriteUnknown) }
        let locale = Locale(identifier: "en_GB")
        var fields = FoodConfirmationView.ConversionFields(text: "150", unit: .grams, method: .choice(.kitchenScale))
        model.chooseQuantityUnit(.count)
        model.send(.setQuantity(2, .count))
        model.send(.setConversion(fields.draft(locale: locale)))
        XCTAssertEqual(model.state.quantity.conversion?.convertedQuantity.value, 150)
        XCTAssertEqual(model.conversionMethodLabel, "Kitchen scale", "a v1 code is shown by its label")
        model.chooseQuantityUnit(.grams)
        fields = .cleared // what the view does on the switch
        XCTAssertNil(model.state.quantity.conversion)
        model.chooseQuantityUnit(.count)
        model.send(.setConversion(fields.draft(locale: locale)))
        XCTAssertNil(model.state.quantity.conversion, "nothing comes back")
        XCTAssertEqual(fields, FoodConfirmationView.ConversionFields(text: "", unit: .grams, method: nil))
        XCTAssertTrue(model.requirements.contains(.countNeedsMeasuredAmount))
    }

    /// #296 / #299 (count-conversion-method-v1): three eggs and 168 g. Log stays blocked until a
    /// method is chosen; the field-local text names the missing part; measured choices store their
    /// versioned code and nothing is chosen for the user.
    func testCountConversionMethodIsAClosedChoiceStoredAsAVersionedCode() throws {
        let locale = Locale(identifier: "en_GB")
        let weightOnly = FoodConfirmationView.ConversionFields(text: "168", unit: .grams, method: nil)
        XCTAssertNil(weightOnly.draft(locale: locale))
        // count-portion-estimate-v1 copy (#307).
        XCTAssertEqual(weightOnly.requirementText(locale: locale), "Choose how you got the weight.")
        XCTAssertEqual(FoodConfirmationView.ConversionFields(text: "200", unit: .millilitres, method: nil).requirementText(locale: locale),
                       "Choose how you got the weight.")
        XCTAssertEqual(FoodConfirmationView.ConversionFields(text: "", unit: .grams, method: .choice(.kitchenScale)).requirementText(locale: locale),
                       "Enter the total weight.")
        XCTAssertEqual(FoodConfirmationView.ConversionFields(text: "0", unit: .grams, method: .choice(.packageWeight)).requirementText(locale: locale),
                       "Enter the total weight.")
        XCTAssertEqual(FoodConfirmationView.ConversionFields.cleared.requirementText(locale: locale),
                       "Enter the total weight and choose how you got it.")
        XCTAssertNil(FoodConfirmationView.ConversionFields(text: "168", unit: .grams, method: .choice(.estimatedByEye)).draft(locale: locale),
                     "an estimate is never a measured conversion")

        for (method, code, label) in [(CountConversionMethod.kitchenScale, "user_count_conversion_v1:kitchen_scale", "Kitchen scale"),
                                      (.packageWeight, "user_count_conversion_v1:package_weight", "Package weight")] {
            let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in throw CocoaError(.fileWriteUnknown) }
            model.chooseQuantityUnit(.count)
            model.send(.setQuantity(3, .count))
            model.send(.setConversion(weightOnly.draft(locale: locale)))
            XCTAssertEqual(model.requirements, [.countNeedsMeasuredAmount])
            XCTAssertFalse(model.canLog)
            let complete = FoodConfirmationView.ConversionFields(text: "168", unit: .grams, method: .choice(method))
            XCTAssertNil(complete.requirementText(locale: locale))
            model.send(.setConversion(complete.draft(locale: locale)))
            XCTAssertTrue(model.canLog, "\(model.requirements)")
            XCTAssertEqual(model.state.quantity.conversion?.methodVersion.value, code)
            XCTAssertEqual(model.conversionMethodLabel, label)
            XCTAssertNil(model.state.quantity.conversion?.sourceReleaseID)
            XCTAssertNil(model.state.quantity.conversion?.evidenceID)
            XCTAssertNil(model.state.quantity.directWeight)
            let stored = try LedgerText(code)
            XCTAssertEqual(FoodConfirmationView.ConversionFields.MethodSelection(stored: stored), .choice(method), "reopen restores the choice")
        }
    }

    /// count-conversion-method-v1 section 3: "Estimated by eye" writes no conversion. It opens
    /// direct weight with the estimated basis, keeps the count as the original input and carries
    /// grams, never millilitres.
    func testEstimatedByEyeIsAnEstimatedDirectWeightNotAConversion() throws {
        let locale = Locale(identifier: "en_GB")
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in throw CocoaError(.fileWriteUnknown) }
        model.chooseQuantityUnit(.count)
        model.send(.setQuantity(3, .count))
        let fields = FoodConfirmationView.ConversionFields(text: "168", unit: .grams, method: .choice(.estimatedByEye))
        model.useEstimatedCountWeight(grams: fields.estimatedGrams(locale: locale))
        XCTAssertNil(model.state.quantity.conversion)
        XCTAssertEqual(model.state.quantity.directWeight?.totalGrams, 168)
        XCTAssertEqual(model.state.quantity.directWeight?.basis, .estimated)
        XCTAssertEqual(model.state.quantity.value, 3)
        XCTAssertEqual(model.state.quantity.unit, .count, "the count stays as the original input")
        XCTAssertTrue(model.canLog, "\(model.requirements)")

        XCTAssertNil(FoodConfirmationView.ConversionFields(text: "200", unit: .millilitres, method: .choice(.estimatedByEye))
            .estimatedGrams(locale: locale), "millilitres are never read as grams")
        let empty = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in throw CocoaError(.fileWriteUnknown) }
        empty.chooseQuantityUnit(.count)
        empty.send(.setQuantity(3, .count))
        empty.useEstimatedCountWeight(grams: nil)
        XCTAssertEqual(empty.state.quantity.directWeight?.basis, .estimated)
        XCTAssertEqual(empty.requirements, [.measuredWeightMissing])
    }

    /// count-conversion-method-v1 section 4: a typed method recorded before v1 is shown as typed and
    /// kept unchanged; unknown codes in the v1 namespace are not admitted.
    func testRecordedTypedMethodIsKeptAndUnknownCodesAreNotAdmitted() throws {
        let locale = Locale(identifier: "en_GB")
        let typed = try LedgerText("weighed on the kitchen scale")
        let selection = FoodConfirmationView.ConversionFields.MethodSelection(stored: typed)
        XCTAssertEqual(selection, .recorded(typed))
        XCTAssertEqual(FoodConfirmationView.ConversionFields.label(selection), "Recorded: weighed on the kitchen scale")
        XCTAssertEqual(FoodConfirmationView.ConversionFields.storedMethodLabel(typed), "weighed on the kitchen scale")
        let draft = FoodConfirmationView.ConversionFields(text: "42", unit: .grams, method: selection).draft(locale: locale)
        XCTAssertEqual(draft?.methodVersion, typed, "re-saving writes the same text")

        XCTAssertTrue(CountConversionMethod.admits(typed))
        XCTAssertTrue(CountConversionMethod.admits(try LedgerText("user_count_conversion_v1:kitchen_scale")))
        XCTAssertTrue(CountConversionMethod.admits(try LedgerText("user_count_conversion_v1:package_weight")))
        XCTAssertFalse(CountConversionMethod.admits(try LedgerText("user_count_conversion_v1:estimated_by_eye")), "no estimate code")
        XCTAssertFalse(CountConversionMethod.admits(try LedgerText("user_count_conversion_v1:other")))
        XCTAssertFalse(CountConversionMethod.admits(try LedgerText("user_count_conversion_v2:kitchen_scale")))
        XCTAssertEqual(CountConversionMethod.allCases.map { FoodConfirmationView.ConversionFields.label(.choice($0)) },
                       ["Kitchen scale", "Package weight", "Estimated by eye"])
    }

    func testReferenceBasisAndConsumedPreviewNeverInferDensity() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        XCTAssertEqual(model.nutritionReferenceTitle, "Reference nutrition: Per 100 g")
        XCTAssertEqual(FoodConfirmationViewModel.nutrientLabel(.energyConsumed), "Energy")
        model.send(.setQuantity(200, .millilitres))
        XCTAssertTrue(model.consumedNutrition.allSatisfy { $0.knownAmount == nil })
        XCTAssertNotNil(model.quantityBasisWarning)
        model.send(.setQuantity(200, .grams))
        XCTAssertEqual(model.consumedNutrition.first { $0.key == .protein }?.knownAmount, 16)
        XCTAssertTrue(model.consumedNutrition.first { $0.key == .protein }?.includesEstimates == true)
        XCTAssertNil(model.consumedNutrition.first { $0.key == .energyConsumed }?.knownAmount)
        model.send(.setQuantity(2, .count))
        XCTAssertTrue(model.consumedNutrition.isEmpty)
        model.send(.setConversion(QuantityConversionDraft(
            convertedQuantity: try PositiveQuantity(value: 150, unit: .grams),
            methodVersion: try LedgerText("user-measured-v1"))))
        XCTAssertEqual(model.consumedNutrition.first { $0.key == .protein }?.knownAmount, 12)
    }

    func testVolumeReferenceScalesOnlySupportedVolume() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(basis: .per100Millilitres, knownProtein: true)) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        XCTAssertEqual(model.nutritionReferenceTitle, "Reference nutrition: Per 100 mL")
        model.send(.setQuantity(200, .millilitres))
        XCTAssertEqual(model.consumedNutrition.first { $0.key == .protein }?.knownAmount, 16)
        model.send(.setQuantity(200, .grams))
        XCTAssertTrue(model.consumedNutrition.allSatisfy { $0.knownAmount == nil })
    }

    func testBoundedSourceRemainsVisibleAndIsNotAnExactConsumedTotal() throws {
        let state = try fixtureState(boundedProtein: true)
        let model = FoodConfirmationViewModel(state: state) { _ in throw CocoaError(.fileWriteUnknown) }
        model.send(.setQuantity(200, .grams))
        XCTAssertNil(model.consumedNutrition.first { $0.key == .protein }?.knownAmount)
        XCTAssertEqual(model.state.selectedCandidate.candidate.nutrients, state.selectedCandidate.candidate.nutrients)
        guard case .bounded = model.state.selectedCandidate.candidate.nutrients.entries.first(where: { $0.key == .protein })?.value else {
            return XCTFail("Source bounds must remain intact")
        }
    }

    func testPlatePreviewUsesSameSubtractionAsSavingAndInvalidAmountsStayUnavailable() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        let plate = try PlateWeightVersion(
            plateWeightVersionID: PlateWeightVersionID("00000000-0000-0000-0000-000000000002"),
            plateID: PlateID("00000000-0000-0000-0000-000000000003"), ordinal: VersionOrdinal(1),
            emptyWeight: PositiveQuantity(value: 50, unit: .grams), createdAt: Date(timeIntervalSince1970: 0))
        model.send(.setQuantity(250, .grams))
        let edible = try FoodQuantityCalculator.subtractPlate(
            total: PositiveQuantity(value: 250, unit: .grams), emptyPlate: plate)
        for choice in [PlateWeightChoice.saved(plate), .new(emptyWeight: plate.emptyWeight, superseding: nil)] {
            model.send(.setPlateChoice(choice))
            XCTAssertEqual(model.consumedNutrition.first { $0.key == .protein }?.knownAmount, edible.value * 8 / 100)
        }
        for value in [0.0, -1, 50, Double.nan, Double.infinity] {
            model.send(.setQuantity(value, .grams))
            XCTAssertTrue(model.consumedNutrition.isEmpty)
        }
        model.send(.setQuantity(250, .millilitres))
        XCTAssertTrue(model.consumedNutrition.isEmpty)
        model.send(.setPlateChoice(.missing))
        XCTAssertTrue(model.consumedNutrition.isEmpty)
    }

    func testConversionInvalidationAndCorrectionBasisAreExplicit() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in
            throw CocoaError(.fileWriteUnknown)
        }
        model.send(.setQuantity(2, .count))
        model.send(.setConversion(QuantityConversionDraft(
            convertedQuantity: try PositiveQuantity(value: 150, unit: .grams), methodVersion: try LedgerText("measured-v1"))))
        model.send(.setQuantity(200, .millilitres))
        XCTAssertNil(model.state.quantity.conversion)
        XCTAssertTrue(model.consumedNutrition.allSatisfy { $0.knownAmount == nil })
        let corrected = try fixtureState(basis: .per100Millilitres, knownProtein: true).selectedCandidate
        model.send(.applyCorrection(FoodCorrection(name: corrected.name, brand: nil, variant: nil,
            identity: corrected.candidate.identity, nutrients: corrected.candidate.nutrients, reason: try LedgerText("Synthetic basis correction"))))
        XCTAssertEqual(model.nutritionReferenceTitle, "Reference nutrition: Per 100 g")
        XCTAssertEqual(model.consumedNutritionBasisLabel, "User-corrected calculation basis: Per 100 mL")
        XCTAssertEqual(model.consumedNutrition.first { $0.key == .protein }?.knownAmount, 16)
    }

    /// #276: Apply in the Food details sheet records the correction on Confirm with a visible,
    /// announced confirmation, and saves nothing; Log stays the only save.
    func testApplyingFoodDetailsConfirmsTheCorrectionWithoutSaving() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in
            XCTFail("Applying food details does not save"); throw CocoaError(.fileWriteUnknown)
        }
        XCTAssertNil(model.correctionNotice)
        var draft = FoodDetailsDraft(model: model)
        XCTAssertEqual(draft.name, model.displayedName.value)
        XCTAssertFalse(draft.canApply, "a reason is required")
        XCTAssertFalse(model.applyFoodDetails(draft))
        XCTAssertNil(model.state.correction)
        draft.reason = "Package says unfortified"
        draft.fortification = FortificationState.unfortified.rawValue
        draft.basis = .per100Millilitres
        XCTAssertTrue(model.applyFoodDetails(draft))
        let correction = try XCTUnwrap(model.state.correction)
        XCTAssertEqual(correction.reason.value, "Package says unfortified")
        XCTAssertEqual(correction.identity.fortification, .unfortified)
        XCTAssertEqual(correction.identity.servingBasis, .per100Millilitres)
        XCTAssertEqual(correction.nutrients, model.state.selectedCandidate.candidate.nutrients, "source nutrients kept")
        XCTAssertEqual(model.correctionNotice, FoodConfirmationViewModel.correctionAppliedForLog)
        XCTAssertNil(model.savedResult)
        XCTAssertEqual(model.state.phase, .editing)
        // The sheet reopens on the applied details, keeping the reason the user typed.
        let reopened = FoodDetailsDraft(model: model, reason: draft.reason)
        XCTAssertEqual(reopened.fortification, FortificationState.unfortified.rawValue)
        XCTAssertEqual(reopened.reason, "Package says unfortified")
    }

    /// #549 device check: a Jev fill arrives after Confirm opened, so opening Food details starts from
    /// Confirm's current details, keeping the reason; after an applied correction the sheet reopens on
    /// the applied answers, basis included (#352).
    func testOpeningFoodDetailsStartsFromConfirmsCurrentDetailsUntilACorrectionIsApplied() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in
            XCTFail("Food details never save"); throw CocoaError(.fileWriteUnknown)
        }
        var opened = FoodDetailsDraft(model: model)
        opened.reason = "Kept reason"
        var session = FoodDetailsDraftSession(opened)
        // Values the fixture does not hold, so an opening that did nothing would fail.
        var filled = FoodDetailsDraft(model: model)
        filled.drained = DrainedState.drained.rawValue
        filled.packingMedium = "water"
        XCTAssertNotEqual(opened.drained, filled.drained)
        XCTAssertNotEqual(opened.packingMedium, filled.packingMedium)

        // No correction yet: the sheet opens on the filled details, with the reason kept.
        session.opening(current: filled, correctionApplied: false)
        XCTAssertEqual(session.draft.drained, DrainedState.drained.rawValue)
        XCTAssertEqual(session.draft.packingMedium, "water")
        XCTAssertEqual(session.draft.reason, "Kept reason")
        XCTAssertEqual(session.kept, session.draft)

        // Typed, closed, then the fill changes and the sheet reopens: it shows Confirm's details.
        session.draft.brand = "Typed brand"
        session.closed()
        var later = filled
        later.drained = DrainedState.undrained.rawValue
        session.opening(current: later, correctionApplied: false)
        XCTAssertEqual(session.draft.drained, DrainedState.undrained.rawValue)
        XCTAssertNotEqual(session.draft.brand, "Typed brand", "unapplied typing was discarded on close")

        // Applied with a chosen basis: reopening keeps exactly the applied answers.
        session.draft.basis = .per100Millilitres
        session.draft.reason = "Package says per 100 ml"
        XCTAssertTrue(model.applyFoodDetails(session.draft))
        session.applied()
        let applied = session.draft
        session.opening(current: FoodDetailsDraft(model: model), correctionApplied: model.state.correction != nil)
        XCTAssertNotNil(model.state.correction)
        XCTAssertEqual(session.draft, applied)
        XCTAssertEqual(session.draft.basis, .per100Millilitres)
    }

    /// #352: closing Food details without Apply discards the unapplied answers, so the sheet
    /// reopens on Confirm's details; Apply keeps the applied answers for the next opening, and a
    /// later close discards only what was typed after it. Nothing is saved either way.
    func testClosingFoodDetailsDiscardsUnappliedAnswersAndApplyKeepsThem() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in
            XCTFail("Food details never save"); throw CocoaError(.fileWriteUnknown)
        }
        let original = FoodDetailsDraft(model: model)
        var session = FoodDetailsDraftSession(original)

        // Typed, then closed: everything typed is gone, and Confirm is unchanged.
        session.draft.brand = "Synthetic brand"
        session.draft.reason = "Typed but not applied"
        session.draft.basis = .per100Grams
        session.closed()
        XCTAssertEqual(session.draft, original)
        XCTAssertNil(model.state.correction)

        // A refused Apply is not applied: closing still discards it.
        session.draft.reason = "Named method missing"
        session.draft.preparation = PreparationKind.named.rawValue
        XCTAssertFalse(model.applyFoodDetails(session.draft))
        session.closed()
        XCTAssertEqual(session.draft, original)

        // Applied: the next opening shows the applied answers, including the reason and basis.
        session.draft.reason = "Package says unfortified"
        session.draft.fortification = FortificationState.unfortified.rawValue
        session.draft.basis = .per100Millilitres
        XCTAssertTrue(model.applyFoodDetails(session.draft))
        session.applied()
        let applied = session.draft
        session.closed()
        XCTAssertEqual(session.draft, applied, "the sheet closing after Apply keeps the applied answers")

        // Typed after Apply, then closed: back to the applied answers; the correction is unchanged.
        let correction = try XCTUnwrap(model.state.correction)
        session.draft.variant = "Typed after Apply"
        session.closed()
        XCTAssertEqual(session.draft, applied)
        XCTAssertEqual(session.kept, applied)
        XCTAssertEqual(model.state.correction, correction)
        XCTAssertNil(model.savedResult)
    }

    /// #276: an invalid answer is refused visibly instead of silently, and changes nothing.
    func testInvalidFoodDetailsAreRefusedWithoutChangingConfirm() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in throw CocoaError(.fileWriteUnknown) }
        var draft = FoodDetailsDraft(model: model)
        draft.reason = "Named method missing"
        draft.preparation = PreparationKind.named.rawValue
        draft.preparationMethod = "  "
        XCTAssertTrue(draft.canApply)
        XCTAssertNil(draft.correction(for: model.state.selectedCandidate))
        XCTAssertFalse(model.applyFoodDetails(draft))
        XCTAssertNil(model.state.correction)
        XCTAssertNil(model.correctionNotice)
        XCTAssertFalse(FoodDetailsDraft.invalidDetailsMessage.isEmpty)
    }

    /// #285: Return finishes the reason field instead of adding a line; pasted line breaks join.
    func testReasonFieldReturnFinishesAndPastedLinesJoin() {
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "Label", to: "Labels") == ("Labels", false))
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "Label ", to: "Label  ") == ("Label  ", false),
                      "typing without a line break is never rewritten")
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "Label", to: "Label\n") == ("Label", true))
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "Label says", to: "Label\n says") == ("Label says", true),
                      "Return mid-text also finishes")
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "", to: "\n") == ("", true))
        // Review note 1: Return over a selection ends the field and keeps the old text.
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "Label says unfortified", to: "Label \n unfortified")
                      == ("Label says unfortified", true))
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "Label", to: "\n") == ("Label", true), "Return over everything")
        // D1: a paste with line breaks collapses each break to one space, trims and finishes.
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "Label", to: "Label first\nsecond") == ("Label first second", true))
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "", to: "third\n\nfourth  \n  alpha beta\n")
                      == ("third fourth alpha beta", true))
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: "", to: "\n\n") == ("", true))
        XCTAssertEqual(FoodDetailsDraft.collapsingLineBreaks("a \r\n b"), "a b")
        XCTAssertEqual(FoodDetailsDraft.collapsingLineBreaks("no breaks"), "no breaks")
    }

    /// #276 D3 and review note 4: after Apply on a new entry the sheet stays reachable as
    /// "Correct food details"; the notice goes when the correction does.
    func testFoodDetailsActionAndNoticeFollowTheCorrection() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in throw CocoaError(.fileWriteUnknown) }
        let before = model.foodDetailsActionTitle
        XCTAssertTrue(before == nil || before == FoodConfirmationViewModel.addFoodDetailsTitle)
        var draft = FoodDetailsDraft(model: model)
        draft.reason = "Package says unfortified"
        XCTAssertTrue(model.applyFoodDetails(draft))
        if model.missingSourceDetails.isEmpty {
            XCTAssertEqual(model.foodDetailsActionTitle, FoodConfirmationViewModel.correctFoodDetailsTitle)
        }
        XCTAssertNotNil(model.correctionNotice)
        model.send(.selectCandidate(0))
        XCTAssertNil(model.state.correction, "choosing a match clears the correction")
        XCTAssertNil(model.correctionNotice)
        XCTAssertEqual(model.foodDetailsActionTitle, before)
    }

    /// #346: the single-line Food details fields wrap at accessibility sizes only, with the search
    /// field's line limit, and Return finishes a wrapping field without adding a line break.
    func testFoodDetailsFieldsWrapAtAccessibilitySizesOnly() {
        XCTAssertFalse(FoodDetailsForm.wrapsFields(at: .large))
        XCTAssertFalse(FoodDetailsForm.wrapsFields(at: .xxxLarge))
        XCTAssertTrue(FoodDetailsForm.wrapsFields(at: .accessibility1))
        XCTAssertTrue(FoodDetailsForm.wrapsFields(at: .accessibility5))
        XCTAssertEqual(FoodDetailsForm.wrappedFieldLineLimit, FoodSearchFieldText.wrappedQueryLineLimit)
        let variant = "USDA · US commercial, frozen"
        XCTAssertTrue(FoodDetailsDraft.reasonEdit(from: variant, to: variant + "\n") == (variant, true))
    }

    /// D4: picker values read in sentence case, like the rest of the copy.
    func testFoodDetailsValuesUseSentenceCase() {
        XCTAssertEqual(FoodDetailsForm.label(PreparationKind.asSold.rawValue), "As sold")
        XCTAssertEqual(FoodDetailsForm.label(SkinState.skinOn.rawValue), "Skin on")
        XCTAssertEqual(FoodDetailsForm.label(ItemClass.fortifiedFood.rawValue), "Fortified food")
        XCTAssertEqual(FoodDetailsForm.label(BoneState.notApplicable.rawValue), "Not applicable")
        XCTAssertEqual(FoodDetailsForm.label(FortificationState.unknown.rawValue), "Unknown")
    }

    func testUserPresentationCorrectionDoesNotRenameTheRetainedSourceCandidate() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in
            XCTFail("Editing presentation does not save"); throw CocoaError(.fileWriteUnknown)
        }
        let original = model.state.selectedCandidate
        let changed = try FoodCorrection(name: LedgerText("User-observed food name"), brand: LedgerText("User-observed brand"),
            variant: LedgerText("User variant"), identity: original.candidate.identity, nutrients: original.candidate.nutrients,
            reason: LedgerText("Observed identity correction with unchanged source nutrition."))
        model.send(.applyCorrection(changed))
        XCTAssertEqual(model.displayedName, changed.name)
        XCTAssertEqual(model.displayedBrand, changed.brand)
        XCTAssertEqual(model.displayedVariant, changed.variant)
        XCTAssertEqual(model.displayedIdentity, changed.identity)
        XCTAssertEqual(model.state.selectedCandidate, original)
        XCTAssertTrue(FoodConfirmationViewModel.message(for: FoodConfirmationSaveError.invalidReviewedSource).contains("serving basis changed"))
    }

    func testDirectWeightFieldRequirementsAndEstimatedConsumedPreview() throws {
        let model = FoodConfirmationViewModel(state: try fixtureState(knownProtein: true)) { _ in throw CocoaError(.fileWriteUnknown) }
        model.send(.setQuantity(200, .millilitres))
        model.send(.beginDirectWeight)
        XCTAssertNil(model.state.quantity.directWeight?.totalGrams)
        XCTAssertEqual(model.directWeightRequirements.count, 2)
        model.send(.setDirectWeight(150))
        XCTAssertEqual(model.directWeightRequirements.count, 1)
        model.send(.setWeightBasis(.estimated))
        model.send(.accept)
        XCTAssertTrue(model.requirements.isEmpty)
        XCTAssertNil(model.quantityBasisWarning)
        XCTAssertEqual(model.consumedNutrition.first { $0.key == .protein }?.knownAmount, 12)
        XCTAssertTrue(model.consumedNutrition.first { $0.key == .protein }?.includesEstimates == true)
        model.send(.setQuantityText("abc"))
        XCTAssertTrue(model.originalAmountRequirement?.contains("clear") == true)
        XCTAssertFalse(model.requirements.isEmpty)
        XCTAssertTrue(model.consumedNutrition.isEmpty)
        model.send(.setQuantityText(""))
        XCTAssertNil(model.originalAmountRequirement)
        XCTAssertTrue(model.requirements.isEmpty)
        XCTAssertEqual(model.state.quantity.directWeight?.totalGrams, 150)
        model.send(.setWeightBasis(.measured))
        XCTAssertTrue(model.consumedNutrition.first { $0.key == .protein }?.includesEstimates == true,
            "Measured quantity must not upgrade augmented source nutrients")
    }

    func testNutritionFirstReferenceAndConsumedProjectionShareExistingCalculation() throws {
        var state = try fixtureState(knownProtein: true)
        state.quantity = FoodQuantityDraft()
        let model = FoodConfirmationViewModel(state: state) { _ in throw CocoaError(.fileWriteUnknown) }
        XCTAssertFalse(model.nutritionReview.isConsumed)
        XCTAssertEqual(model.nutritionReview.basis, "Per 100 g")
        XCTAssertEqual(model.nutritionReview.mainRows.map(\.key), [.energyConsumed, .protein, .carbohydrates, .fatTotal])
        XCTAssertEqual(model.nutritionReview.mainRows.first { $0.key == .fatTotal }?.value, "Unknown")
        model.send(.setQuantityText("half"))
        XCTAssertEqual(model.state.quantity.value, 0.5)
        XCTAssertTrue(model.nutritionReview.isConsumed)
        XCTAssertEqual(model.nutritionReview.basis, "For 0.5 g eaten")
        XCTAssertEqual(model.nutritionReview.mainRows.first { $0.key == .protein }?.value, "Less than 0.1 g",
                       "0.04 g is below the one-decimal display, but never shown as zero")
        model.send(.setQuantity(0.5, .millilitres))
        XCTAssertFalse(model.nutritionReview.isConsumed)
        XCTAssertEqual(model.nutritionReview.basis, "Per 100 g")
    }
    func testSourceBasisDoesNotPrefillGenericIntakeAndCountSuggestionIsExplicit() throws {
        let input = try fixtureState().input
        let state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        let interpretation = FoodQueryInterpretation("half scallion pancake")
        let model = FoodConfirmationViewModel(state: state, searchInterpretation: interpretation) { _ in throw CocoaError(.fileWriteUnknown) }
        XCTAssertNil(model.state.quantity.value)
        XCTAssertFalse(model.nutritionReview.isConsumed)
        XCTAssertEqual(model.quantitySuggestion?.unit, "count")
        model.send(.setQuantity(0.5, .count))
        XCTAssertNil(model.state.quantity.conversion)
        XCTAssertFalse(model.nutritionReview.isConsumed)
        XCTAssertThrowsError(try model.state.calculatedEdibleQuantity())
    }
    /// M2: the compact review's source value rounds a bound's ends outward (lower down, upper up), so two
    /// nearly equal ends never show the lower end above the stored upper end.
    func testTheCompactSourceValueRoundsABoundOutward() throws {
        var state = try fixtureState(boundedProtein: true, proteinEnds: (0.12345671, 0.12345672))
        state.quantity = FoodQuantityDraft()
        let model = FoodConfirmationViewModel(state: state) { _ in throw CocoaError(.fileWriteUnknown) }
        let review = model.nutritionReview
        XCTAssertFalse(review.isConsumed, "no compatible consumed quantity")
        let row = try XCTUnwrap(review.mainRows.first { $0.key == .protein })
        let shown = model.displayValue(row.key, row.value, consumed: model.consumedAmount(row.key, review), source: !review.isConsumed)
        XCTAssertEqual(shown, "[0.123–0.124) g")
    }
    /// Fix round 9, L1: the compact basis line, its VoiceOver text and the consumed amounts use the display
    /// locale, as the values do (system en_GB, display de_DE, a 12.5 g serving).
    func testTheCompactBasisAndConsumedAmountsUseTheDisplayLocale() throws {
        let de = Locale(identifier: "de_DE")
        let serving = ResolutionBasis.perServing(try PositiveQuantity(value: 12.5, unit: .grams))
        var state = try fixtureState(basis: serving, knownProtein: true)
        state.quantity = FoodQuantityDraft()
        let model = FoodConfirmationViewModel(state: state) { _ in throw CocoaError(.fileWriteUnknown) }
        XCTAssertEqual(model.nutritionReviewBasis(locale: de), "Per serving (12,5 g)")
        XCTAssertEqual(model.nutritionReview(locale: de).basis, "Per serving (12,5 g)")
        let protein = try XCTUnwrap(model.nutritionReview(locale: de).mainRows.first { $0.key == .protein })
        XCTAssertEqual(model.nutritionRowAccessibilityLabel(protein, value: "8 g", estimated: false, locale: de), "Protein, 8 g, Per serving (12,5 g)")

        model.send(.setQuantity(18.75, .grams))
        let review = model.nutritionReview(locale: de)
        XCTAssertTrue(review.isConsumed)
        XCTAssertEqual(model.nutritionReviewBasis(locale: de), "For 18,75 g eaten")
        let consumed = try XCTUnwrap(review.mainRows.first { $0.key == .protein })
        XCTAssertEqual(consumed.value, "12 g", "8 g per 12.5 g serving, 18.75 g eaten")
        XCTAssertEqual(model.nutritionRowAccessibilityLabel(consumed, value: consumed.value, estimated: false, locale: de),
                       "Protein, 12 g, For 18,75 g eaten")
        XCTAssertEqual(FoodNutritionReviewPresentation.consumedValue(12.5, key: .protein, locale: de), "12,5 g")
        XCTAssertEqual(FoodNutritionReviewPresentation.consumedValue(0.01, key: .protein, locale: de), "Less than 0,1 g")
    }

    /// Fix round 11, M1: a calculated upper bound alone, scaled to the amount eaten, goes through the saved
    /// entry's own formatter (decimal scaling, outward rounding), so Confirm and the saved entry show the same
    /// text at integer rounding boundaries.
    func testACalculatedUpperBoundScalesAsTheSavedEntryDoes() throws {
        let salt = [NutrientTransform(transformID: try LedgerText("salt_to_sodium_v1"), transformVersion: try LedgerText("pasted-label-conversions-v1"))]
        let per100 = ResolutionBasis.per100Grams
        let serving30 = ResolutionBasis.perServing(try PositiveQuantity(value: 30, unit: .grams))
        let cases: [(upper: Double, closed: Bool, basis: ResolutionBasis, eaten: Double, expected: String)] = [
            (100, false, per100, 7, "Less than 7 mg · Calculated"),      // 100 × 0.07 is 7.000000000000001 in binary
            (15, true, serving30, 2, "2 mg or less · Calculated"),         // 15 × 2 / 30, rounded up in decimal
            (50, false, per100, 30, "Less than 15 mg · Calculated"),
            (120, true, per100, 35, "42 mg or less · Calculated"),
            (0.4, false, per100, 50, "Less than 1 mg · Calculated"),
        ]
        for (upper, closed, basis, eaten, expected) in cases {
            let stored = try LabelPhotoJapanRangePresentationTests.savedBound(nil, upper, closed: closed, unit: .milligrams, sourceUnit: "g_salt",
                                                                              transforms: salt)
            var state = try fixtureState(basis: basis, sodium: stored)
            state.quantity = FoodQuantityDraft()
            let model = FoodConfirmationViewModel(state: state) { _ in throw CocoaError(.fileWriteUnknown) }
            model.send(.setQuantity(eaten, .grams))
            let review = model.nutritionReview(locale: Locale(identifier: "en_GB"))
            XCTAssertTrue(review.isConsumed, "\(upper) \(eaten)")
            let row = try XCTUnwrap((review.mainRows + review.otherRows).first { $0.key == .sodium })
            let confirm = model.displayValue(.sodium, row.value, consumed: model.consumedAmount(.sodium, review), source: false,
                                             locale: Locale(identifier: "en_GB"))
            let scale = try XCTUnwrap(FoodIntakeSummary.scale(quantity: try PositiveQuantity(value: eaten, unit: .grams), basis: basis))
            let saved = FoodLogText.nutrient(FoodIntakeTotal(key: .sodium, knownAmount: nil, incompleteContributions: 1, includesEstimates: false),
                                             stored: stored, scale: scale, locale: Locale(identifier: "en_GB"))
            XCTAssertEqual(confirm, saved, "\(upper) mg, \(eaten) g eaten: Confirm and the saved entry agree")
            XCTAssertEqual(saved, expected, "\(upper) mg, \(eaten) g eaten")
        }
    }

    func testBoundsAndSmallKnownValuesRemainHonest() throws {
        var state = try fixtureState(boundedProtein: true)
        state.quantity = FoodQuantityDraft()
        let model = FoodConfirmationViewModel(state: state) { _ in throw CocoaError(.fileWriteUnknown) }
        XCTAssertEqual(model.nutritionReview.mainRows.first { $0.key == .protein }?.value, "[1–2) g")
        model.send(.setQuantityText("1/2"))
        XCTAssertEqual(model.nutritionReview.mainRows.first { $0.key == .protein }?.value, "Unavailable · source is bounded")
        XCTAssertNotEqual(FoodNutritionReviewPresentation.number(0.000001), "0")
        model.send(.setQuantityText("1/0"))
        XCTAssertNil(model.state.quantity.value)
        XCTAssertFalse(model.nutritionReview.isConsumed)
    }

    /// #212: the amount fields use a decimal pad, so Confirm hands the reducer canonical text. A
    /// comma decimal is accepted where it is the locale's separator and whole grams stay exact.
    func testConfirmReducerAcceptsDecimalPadTextPerLocale() throws {
        let german = Locale(identifier: "de_DE"), english = Locale(identifier: "en_GB")
        for (text, locale, expected) in [("1,5", german, 1.5), ("1500", german, 1500.0), ("1500", english, 1500), ("0.5", english, 0.5)] {
            var state = try fixtureState()
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantityText(FoodAmountFieldText.reducerText(text, locale: locale)))
            XCTAssertEqual(state.quantity.value, expected, "\(text) in \(locale.identifier)")
            XCTAssertEqual(state.quantity.invalidOriginalAmountText, false, "\(text) in \(locale.identifier)")
        }
        // Ambiguous grouping is refused with the existing invalid-amount state, never 1.5 g.
        let french = Locale(identifier: "fr_FR")
        for (text, locale) in [("1.500", german), ("1 500", french), ("1,5", english)] {
            var state = try fixtureState()
            FoodConfirmationReducer.reduce(state: &state, action: .setQuantityText(FoodAmountFieldText.reducerText(text, locale: locale)))
            XCTAssertNil(state.quantity.value, "\(text) in \(locale.identifier)")
            XCTAssertEqual(state.quantity.invalidOriginalAmountText, true, "\(text) in \(locale.identifier)")
        }
    }

    private func fixtureState(basis: ResolutionBasis = .per100Grams, knownProtein: Bool = false, boundedProtein: Bool = false,
                              proteinEnds: (lower: Double, upper: Double) = (1, 2), sodium: NutrientValue? = nil) throws -> FoodConfirmationState {
        let evidenceID = try EvidenceID("00000000-0000-0000-0000-000000000001")
        let releaseID = try ExternalIdentifier("synthetic:presentation-v1")
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let evidence = try CaptureEvidence(
            evidenceID: evidenceID,
            kind: .synthetic,
            capturedAt: date,
            locale: LedgerText("en_GB"),
            captureMethod: LedgerText("presentation_fixture"),
            captureMethodVersion: LedgerText("v1"),
            originalPayload: .text(LedgerText("populated evidence"))
        )
        let release = SourceRelease(
            sourceReleaseID: releaseID,
            sourceID: try ExternalIdentifier("synthetic"),
            releasedAt: date,
            artifactHash: try SHA256Digest(String(repeating: "a", count: 64)),
            schemaVersion: try LedgerText("v1"),
            pipelineVersion: try LedgerText("v1"),
            licence: try LedgerText("fixture"),
            attribution: try LedgerText("fixture"),
            manifestHash: try SHA256Digest(String(repeating: "b", count: 64))
        )
        let identity = try DecisiveIdentity(
            preparation: PreparationState(kind: .asSold),
            bone: .notApplicable,
            skin: .notApplicable,
            drained: .notApplicable,
            packingMedium: .named(LedgerText("none")),
            fortification: .unfortified,
            servingBasis: basis
        )
        let protein = try ExactNutrientValue(amount: 8, unit: .grams,
            sourceValue: .exact(SourceExactNutrientValue(amount: 8, unit: LedgerText("g"), basis: basis)),
            provenance: [NutrientProvenance(sourceKind: .genericCompositionDataset,
                sourceID: ExternalIdentifier("synthetic"), sourceReleaseID: releaseID, recordID: ExternalIdentifier("record:1"))])
        let bounds = try NutrientBounds(lower: proteinEnds.lower, upper: proteinEnds.upper, lowerClosed: true, upperClosed: false,
            origin: .augmented, unit: .grams,
            sourceValue: .bounded(SourceBoundedNutrientValue(lower: proteinEnds.lower, upper: proteinEnds.upper, lowerClosed: true, upperClosed: false,
                unit: LedgerText("g"), basis: basis)), provenance: protein.provenance)
        let nutrients = try NutrientSet(entries: NutrientKey.allCases.map {
            if $0 == .sodium, let sodium { return try NutrientEntry(key: $0, value: sodium) }
            return try NutrientEntry(key: $0, value: $0 == .protein && boundedProtein ? .bounded(bounds) : knownProtein && $0 == .protein ? .augmented(protein) : .unknown(.notDeclared))
        })
        let quantity = try PositiveQuantity(value: 100, unit: .grams)
        let candidate = try PopulatedFoodCandidate(
            candidate: ProviderNeutralCandidate(
                sourceReleaseID: releaseID,
                recordID: ExternalIdentifier("record:1"),
                identity: identity,
                edibleQuantity: .known(quantity, conversionVersionID: nil),
                nutrients: nutrients,
                evidenceIDs: [evidenceID]
            ),
            name: LedgerText("Fixture food"),
            itemClass: .food
        )
        return FoodConfirmationState(input: try PopulatedFoodConfirmation(
            evidence: [evidence],
            sourceReleases: [release],
            candidates: [candidate],
            expectedIdentity: identity,
            expectedEdibleQuantity: .known(quantity, conversionVersionID: nil)
        ))
    }
}

/// Offers a "conversion" that stays in millilitres, so the per 100 g source still cannot be
/// scaled after applying it: the energy for the action is unknown.
private struct UnscalableVolumeOffering: FoodVolumeConversionOffering {
    let sourceRelease: SourceRelease
    let sourceURL: URL

    func offer(for candidate: PopulatedFoodCandidate, original: PositiveQuantity) throws -> QuantityConversionDraft? {
        guard original.unit == .millilitres else { return nil }
        return QuantityConversionDraft(convertedQuantity: original, methodVersion: try LedgerText("stub-unscalable-v1"),
                                       sourceReleaseID: sourceRelease.sourceReleaseID)
    }
}

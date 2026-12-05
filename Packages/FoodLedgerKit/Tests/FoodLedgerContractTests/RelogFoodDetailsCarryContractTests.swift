import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import XCTest

/// #272: a Recent foods re-log or a Favourites log of a pasted label whose fortification the
/// person answered through Add food details carries that answer, marked as theirs, so Confirm
/// does not ask again (docs/confirm-rules-review-v1.md rule 3, #470). The stored records stay
/// byte for byte, the carried correction cites the same evidence, and nothing is saved without
/// Log. Synthetic labels only.
final class RelogFoodDetailsCarryContractTests: XCTestCase {
    private typealias F = PastedLabelFixtures

    private func requirements(_ state: FoodConfirmationState) -> [FoodLogRequirement] {
        FoodLogPolicy.requirements(state, now: LedgerFixtures.date, calendar: .current)
    }

    /// An unanswered pasted label on a Confirm that cannot rebuild it (a re-log, a favourite, or an
    /// entry saved before fortification moved to Confirm), 40 g entered.
    private func unansweredState(evidence: Int) throws -> FoodConfirmationState {
        var state = FoodConfirmationState(input: try F.input(F.manifest(answer: .unanswered, corrections: []), evidence: evidence),
                                          prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(40, .grams))
        return state
    }

    /// Add food details on Confirm: Unfortified, with the person's own typed reason.
    private func answerUnfortifiedInFoodDetails(_ state: inout FoodConfirmationState) throws {
        let source = state.selectedCandidate
        FoodConfirmationReducer.reduce(state: &state, action: .applyCorrection(FoodCorrection(name: source.name,
            brand: source.brand, variant: source.variant,
            identity: try PastedLabelIdentity.identity(fortification: .no, servingBasis: source.candidate.identity.servingBasis),
            itemClass: source.itemClass, nutrients: source.candidate.nutrients,
            reason: try LedgerText("Synthetic: the ingredients show no added vitamins."))))
    }

    private func eligibility(_ saved: StoredFoodConfirmation, service: FoodConfirmationService) throws -> QuickAddEligibility {
        var rebuilt = FoodConfirmationState(input: try service.favouriteInput(saved), prefillSourceQuantity: false)
        // As the favourites service prepares it (#470 rule 3).
        FoodConfirmationService.applyCarriedFill(from: saved, to: &rebuilt)
        FoodConfirmationReducer.reduce(state: &rebuilt, action: .setQuantity(40, .grams))
        let estimate = FoodEntryEstimateStatus.isEstimate(saved, restoredInput: try service.favouriteInput(saved))
        return QuickAddPolicy.eligibility(pinned: saved, pinnedIsEstimate: estimate, rebuilt: rebuilt,
                                          now: LedgerFixtures.date, calendar: .current)
    }

    /// Asserts the Recent re-log of `saved` starts with the person's Unfortified answer carried
    /// and visible, asks nothing, and logs as a new exact entry over the same evidence.
    private func assertCarriedRelog(_ saved: StoredFoodConfirmation, service: FoodConfirmationService, harness: TestHarness,
                                    operation: Int, _ label: String, line: UInt = #line) throws -> StoredFoodConfirmation {
        let countsBefore = try harness.reader.counts()
        var relog = try XCTUnwrap(service.relogState(logItemID: saved.logItem.logItemID), label, line: line)
        XCTAssertEqual(relog.correctionOrigin, .carried, "visibly the person's (\(label))", line: line)
        XCTAssertEqual(relog.correction?.identity.fortification, .unfortified, label, line: line)
        XCTAssertEqual(relog.correction?.reason.value, FoodDetailsFillPolicy.carriedReason, label, line: line)
        XCTAssertEqual(relog.correction?.nutrients, relog.selectedCandidate.candidate.nutrients, "values unchanged (\(label))", line: line)
        XCTAssertEqual(relog.selectedCandidate.candidate.evidenceIDs, saved.candidateDecision.candidate.evidenceIDs,
                       "bound to the same evidence (\(label))", line: line)
        XCTAssertNotEqual(relog.decision, .accepted, "carrying is not acceptance (\(label))", line: line)
        XCTAssertFalse(PastedLabelFortificationPolicy.applies(relog), "no Fortification question (\(label))", line: line)
        XCTAssertEqual(FoodLogPolicy.pendingDifferences(relog), [], label, line: line)
        XCTAssertEqual(relog.quantity.value, 40, "the last amount (\(label))", line: line)
        XCTAssertEqual(requirements(relog), [], "nothing is asked again (\(label))", line: line)
        FoodConfirmationReducer.reduce(state: &relog, action: .accept)
        XCTAssertFalse(FoodLogPolicy.savesEstimate(relog), label, line: line)
        XCTAssertEqual(try harness.reader.counts(), countsBefore, "nothing is written before Log (\(label))", line: line)
        let again = try service.save(relog, operationID: LedgerFixtures.operationID(operation))
        XCTAssertNotEqual(again.logItem.logItemID, saved.logItem.logItemID, "a new entry (\(label))", line: line)
        XCTAssertEqual(again.productVersion.identity.fortification, .unfortified, label, line: line)
        XCTAssertEqual(again.evidence.map(\.evidenceID), saved.evidence.map(\.evidenceID), "no new evidence (\(label))", line: line)
        XCTAssertEqual(again.resolutionVersion.nutrients, saved.resolutionVersion.nutrients, label, line: line)
        XCTAssertEqual(again.assertions.map(\.reason.value), [FoodDetailsFillPolicy.carriedReason],
                       "the stored reason is the fixed carried one (\(label))", line: line)
        return again
    }

    // MARK: The issue's journey

    /// The repro of #272, in its original shape: the first Confirm answered fortification through
    /// Add food details (as before pasted label Confirm v1), then Recent foods and Favourites.
    func testAnUnfortifiedAnswerGivenInFoodDetailsCarriesIntoRecentAndFavourites() throws {
        for harness in try LedgerFixtures.harnesses() {
            defer { harness.cleanup() }
            let service = try F.service(harness)
            var first = try unansweredState(evidence: 40_100)
            try answerUnfortifiedInFoodDetails(&first)
            FoodConfirmationReducer.reduce(state: &first, action: .accept)
            XCTAssertEqual(requirements(first), [], harness.name)
            let saved = try service.save(first, operationID: LedgerFixtures.operationID(40_100))
            XCTAssertTrue(FoodDetailsFillPolicy.isStoredFill(saved), "a typed reason does not stop a fill (\(harness.name))")
            let storedBytes = try LedgerFixtures.encoder.encode(try XCTUnwrap(harness.reader.foodConfirmation(logItemID: saved.logItem.logItemID)))

            let relogged = try assertCarriedRelog(saved, service: service, harness: harness, operation: 40_101, "Recent (\(harness.name))")
            XCTAssertEqual(relogged.productVersion.identity, saved.productVersion.identity, harness.name)
            XCTAssertEqual(try eligibility(saved, service: service), .sheet, "Favourites log it with an amount only (\(harness.name))")
            // Through the Favourites service itself: save the favourite, prepare it, log it.
            let favourites = try FavouritesService(ledger: LedgerFixtures.service(harness.committer),
                reader: try XCTUnwrap(harness.committer as? any FavouriteReading), confirmations: service,
                clock: LedgerFixtures.clock, ids: RandomLedgerIDGenerator(), digester: LedgerFixtures.digester, calendar: .current)
            let favourite = try favourites.saveFavourite(logItemVersionID: saved.logItemVersion.logItemVersionID)
            let countsBefore = try harness.reader.counts()
            let preparation = try favourites.prepare(.favourite(favourite))
            XCTAssertEqual(preparation.eligibility, .sheet, "quick add (\(harness.name))")
            XCTAssertEqual(preparation.state.correctionOrigin, .carried, harness.name)
            XCTAssertEqual(try harness.reader.counts(), countsBefore, "preparing writes nothing (\(harness.name))")
            var quick = preparation.state
            FoodConfirmationReducer.reduce(state: &quick, action: .accept)
            XCTAssertEqual(requirements(quick), [], harness.name)
            let fromFavourite = try service.save(quick, operationID: LedgerFixtures.operationID(40_102))
            XCTAssertNotEqual(fromFavourite.logItem.logItemID, saved.logItem.logItemID, harness.name)
            XCTAssertEqual(fromFavourite.productVersion.identity, saved.productVersion.identity, harness.name)
            XCTAssertEqual(fromFavourite.evidence.map(\.evidenceID), saved.evidence.map(\.evidenceID), harness.name)
            XCTAssertEqual(fromFavourite.assertions.map(\.reason.value), [FoodDetailsFillPolicy.carriedReason], harness.name)
            // A recipe ingredient line over the same records carries the answer too (ingredientState).
            let records = RecipeIngredientRecords(evidence: saved.evidence, sourceReleases: saved.sourceReleases,
                product: saved.product, productVersion: saved.productVersion, resolution: saved.resolution,
                resolutionVersion: saved.resolutionVersion, candidateDecision: saved.candidateDecision,
                assertions: saved.assertions, estimate: saved.estimate, quantityConversion: saved.quantityConversion)
            let ingredient = try service.ingredientState(records, amount: PositiveQuantity(value: 40, unit: .grams))
            XCTAssertEqual(ingredient.correctionOrigin, .carried, harness.name)
            XCTAssertEqual(ingredient.correction?.identity.fortification, .unfortified, harness.name)
            XCTAssertFalse(PastedLabelFortificationPolicy.applies(ingredient), harness.name)

            // Append-only: the earlier entry reads back byte for byte after the re-log and the favourite log.
            XCTAssertEqual(try LedgerFixtures.encoder.encode(try XCTUnwrap(harness.reader.foodConfirmation(logItemID: saved.logItem.logItemID))),
                           storedBytes, harness.name)
        }
    }

    /// Today's route: the label was logged as Not stated, the person then answered Unfortified
    /// through Add food details on a re-log (pasted label Confirm v1 C6), and logs it again. The
    /// answer carries, and keeps carrying from the carried entry.
    func testAnAnswerGivenOnARelogCarriesIntoTheNextRelogAndItsSuccessor() throws {
        for harness in try LedgerFixtures.harnesses() {
            defer { harness.cleanup() }
            let service = try F.service(harness)
            var first = try unansweredState(evidence: 40_200)
            FoodConfirmationReducer.reduce(state: &first, action: .accept)
            FoodConfirmationReducer.reduce(state: &first, action: .decideDifference(.fortification, .notSure))
            let notStated = try service.save(first, operationID: LedgerFixtures.operationID(40_200))

            var answered = try XCTUnwrap(service.relogState(logItemID: notStated.logItem.logItemID))
            XCTAssertNil(answered.correction, "Not stated is a decision, never carried (\(harness.name))")
            try answerUnfortifiedInFoodDetails(&answered)
            FoodConfirmationReducer.reduce(state: &answered, action: .accept)
            XCTAssertEqual(requirements(answered), [], harness.name)
            let corrected = try service.save(answered, operationID: LedgerFixtures.operationID(40_201))

            let carried = try assertCarriedRelog(corrected, service: service, harness: harness, operation: 40_202, "first re-log (\(harness.name))")
            _ = try assertCarriedRelog(carried, service: service, harness: harness, operation: 40_203, "re-log of the re-log (\(harness.name))")
            XCTAssertEqual(try eligibility(corrected, service: service), .sheet, harness.name)
            XCTAssertEqual(try eligibility(carried, service: service), .sheet, harness.name)
        }
    }

    // MARK: What is not carried

    /// Policy level only (no route rebuilds a stored label with another answer, so this pins the
    /// fill-only rule, not evidence binding): a source stating Yes keeps its own answer.
    /// Route level: a Fortified answer is not carried (rule 3.2) and the question is asked again.
    func testTheAnswerNeverOverridesASourceThatStatesFortificationAndFortifiedIsNotCarried() throws {
        for harness in try LedgerFixtures.harnesses() {
            defer { harness.cleanup() }
            let service = try F.service(harness)
            var first = try unansweredState(evidence: 40_300)
            try answerUnfortifiedInFoodDetails(&first)
            FoodConfirmationReducer.reduce(state: &first, action: .accept)
            let saved = try service.save(first, operationID: LedgerFixtures.operationID(40_300))

            let statesYes = FoodConfirmationState(input: try F.input(F.manifest(answer: .yes, corrections: []), evidence: 40_310),
                                                  prefillSourceQuantity: false)
            XCTAssertNil(FoodDetailsFillPolicy.carriedFill(from: saved, into: statesYes), "a stated Yes wins (\(harness.name))")

            var fortified = try unansweredState(evidence: 40_320)
            let source = fortified.selectedCandidate
            FoodConfirmationReducer.reduce(state: &fortified, action: .applyCorrection(FoodCorrection(name: source.name,
                brand: source.brand, variant: source.variant,
                identity: try PastedLabelIdentity.identity(fortification: .yes, servingBasis: source.candidate.identity.servingBasis),
                itemClass: .fortifiedFood, nutrients: source.candidate.nutrients, reason: try LedgerText("Synthetic: vitamins added."))))
            FoodConfirmationReducer.reduce(state: &fortified, action: .accept)
            let fortifiedSaved = try service.save(fortified, operationID: LedgerFixtures.operationID(40_320))
            let relog = try XCTUnwrap(service.relogState(logItemID: fortifiedSaved.logItem.logItemID))
            XCTAssertNil(relog.correction, "a Fortified answer is asked again (\(harness.name))")
            XCTAssertTrue(PastedLabelFortificationPolicy.applies(relog), harness.name)
        }
    }
}

import Foundation
@testable import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerGRDB
import FoodLedgerTestSupport
import XCTest

/// Recipes v1 phase 2, G17 (docs/recipes-v1-phase-2.md point 1): characterisation goldens for every
/// existing Confirm save path, written before `FoodConfirmationService`'s save was split into prepare
/// and commit. Each case runs with a deterministic ID generator and a fixed clock and pins, for every
/// operation it commits, the operation type and the SHA-256 of the exact payload bytes. The split must
/// leave every row unchanged. Synthetic fixtures only.
final class ConfirmSaveCharacterisationTests: XCTestCase {
    typealias O = OpenFoodFactsEstimateContractTests
    typealias A = ApprovedEstimateConfirmContractTests
    typealias E = ConfirmEnrichmentConfirmLayerContractTests

    /// The golden table: case name, then each committed operation as "type sha256(payload)".
    static let goldens: [String: [String]] = [
        "plain": ["confirm_food_v1 b66e7a0988e8e9acfb7f5a9159dba05c4dbf7b1cea68e88354bb912070e24e88"],
        "declaredWeight": ["confirm_food_v2 c3870c2deeb1286e1f1ad1f72a32ec91c63bb8ca3b107f2b37e96befce7d470a"],
        "typedAssertion": ["confirm_food_v3 59f753df82b1cad5e41a7a97725c657c14062bdd655e272b832e76da9b54e901"],
        "estimateLayer": ["confirm_food_v4 92480eaf8420cc7ab6028cd8bd60b13b26c06e2288d1fb887867bcdb526abf67"],
        "reopenedCorrection": ["confirm_food_v1 915cb2bb08efad7bb1b9887cb7d0ca7978a830231f73732b743dfa80051b1d95",
                               "confirm_food_v1 b63a140a5d740e00d98a1a274b1a096ba070f2c86cbb66170c4e79ac8801c1eb",
                               "confirm_food_v1 8f53deab114755e56d82fe9614ce40ab96ca913d8ef8eb52433cf7f44150ce6e"],
        "leaveOutOnly": ["confirm_food_v1 521e975aa45804ef930a36f9601955732c13c7a55f0942a47c8e64166a936152",
                         "confirm_food_v1 778b452ce6e345e277024a105cc70fcdc193d8c18a703a3f2b97a898db50a566",
                         "confirm_food_v1 218d0c2ab3d9884caa8eae7fc6dd776fbcdafb04ebd65c432630cc6872b16d01"],
        "enrichmentChoices": ["confirm_food_v1 e169072d022de013979b92f07aaa5533331ccfe2c4bfb73572bedee3e5a48c22",
                              "confirm_food_v1 cfcfbc2b88c9cfd3de89eb4f92930224823e1124eb57aea948b95e28993e940e"],
        "labelPhoto": ["confirm_food_v1 8509192a95519323fce266549d8dc3fb0d2747e4c8858d4142ebaae60299d51b"],
        "quickAdd": ["confirm_food_v1 602833851787887be4c44bcad71228afb82270b63ae5bfa5094fbfdf168a6b53",
                     "confirm_food_v1 ec4ecb9e2650439aa53bb0bc3c4ec6c6f964c9d5546dd62d731811ad007a4429"],
        "idempotentRetry": ["confirm_food_v1 09e1b198e7a1d465fed87eeae6e8a7b3649d47712f7c2d3cbb51bde3d8c1d502"],
    ]

    // MARK: Harness

    /// One store, its ledger and a confirmation service with deterministic IDs.
    struct Context {
        let harness: TestHarness
        let ledger: FoodLedgerService
        let ids: QuickAddSequenceIDs
        let service: FoodConfirmationService

        init(_ harness: TestHarness, ids: QuickAddSequenceIDs = QuickAddSequenceIDs(start: 70_000),
             calendar: Calendar = QuickAddFixtures.london, lookup: (any GenericRecordNutrientLookup)? = nil) throws {
            self.harness = harness
            self.ids = ids
            ledger = try LedgerFixtures.service(harness.committer)
            service = FoodConfirmationService(ledger: ledger, reader: harness.reader, clock: LedgerFixtures.clock, ids: ids,
                                              digester: LedgerFixtures.digester, calendar: calendar,
                                              pastedLabelConversions: GoldenPastedLabelConversions(), estimateRecords: lookup)
        }

        func operations() throws -> [LedgerOperation] {
            try XCTUnwrap(harness.committer as? any FoodArchiveLedgerAccess).archiveState().operations
        }
    }

    static func memory() throws -> TestHarness {
        let harnesses = try LedgerFixtures.harnesses()
        harnesses.dropFirst().forEach { $0.cleanup() }
        return harnesses[0]
    }

    static func grdb() throws -> TestHarness {
        let harnesses = try LedgerFixtures.harnesses()
        harnesses[0].cleanup()
        return harnesses[1]
    }

    static func rows(_ operations: [LedgerOperation]) throws -> [String] {
        try operations.map { "\($0.operationType.rawValue) \(try LedgerFixtures.digester.sha256($0.payload).value)" }
    }

    /// Compares one case with its golden rows.
    func assertGolden(_ name: String, _ operations: [LedgerOperation], file: StaticString = #filePath, line: UInt = #line) throws {
        let observed = try Self.rows(operations)
        XCTAssertEqual(observed, Self.goldens[name], "golden \(name)", file: file, line: line)
    }

    static func accepted(_ input: PopulatedFoodConfirmation, grams: Double = 150) -> FoodConfirmationState {
        var state = FoodConfirmationState(input: input, prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(grams, .grams))
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        return state
    }

    // MARK: Cases

    func testPlainSave() throws {
        let context = try Context(Self.memory())
        let state = Self.accepted(try QuickAddFixtures.exactInput(71, aliases: ["golden fixture food"]))
        _ = try context.service.save(state, operationID: LedgerFixtures.operationID(71))
        try assertGolden("plain", context.operations())
    }

    func testDeclaredWeightSave() throws {
        let context = try Context(Self.memory())
        var state = FoodConfirmationState(input: try QuickAddFixtures.exactInput(72), prefillSourceQuantity: false)
        for action: FoodConfirmationAction in [.beginDirectWeight, .setDirectWeight(180), .setWeightBasis(.measured), .accept] {
            FoodConfirmationReducer.reduce(state: &state, action: action)
        }
        _ = try context.service.save(state, operationID: LedgerFixtures.operationID(72))
        try assertGolden("declaredWeight", context.operations())
    }

    func testTypedAssertionSave() throws {
        let context = try Context(Self.memory())
        var state = FoodConfirmationState(input: try QuickAddFixtures.exactInput(73, expected: QuickAddFixtures.rawIdentity()),
                                          prefillSourceQuantity: false)
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(150, .grams))
        FoodConfirmationReducer.reduce(state: &state, action: .decideDifference(.preparation, .notSure))
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        _ = try context.service.save(state, operationID: LedgerFixtures.operationID(73))
        try assertGolden("typedAssertion", context.operations())
    }

    func testEstimateLayerSave() throws {
        let context = try Context(Self.memory())
        _ = try context.service.save(O.state(try O.input(.barcode)), operationID: LedgerFixtures.operationID(74), estimate: O.choice())
        try assertGolden("estimateLayer", context.operations())
    }

    func testReopenedCorrectionSave() throws {
        let context = try Context(Self.memory())
        let saved = try context.service.save(Self.accepted(try QuickAddFixtures.exactInput(75)), operationID: LedgerFixtures.operationID(75))
        var reopened = try XCTUnwrap(context.service.reopen(logItemID: saved.logItem.logItemID))
        FoodConfirmationReducer.reduce(state: &reopened, action: .applyCorrection(try QuickAddFixtures.correction(reopened.selectedCandidate)))
        FoodConfirmationReducer.reduce(state: &reopened, action: .setQuantity(120, .grams))
        _ = try context.service.save(reopened, operationID: LedgerFixtures.operationID(76))
        // A quantity-only edit of the corrected entry: no product, resolution or decision records.
        var edited = try XCTUnwrap(context.service.reopen(logItemID: saved.logItem.logItemID))
        FoodConfirmationReducer.reduce(state: &edited, action: .setQuantity(90, .grams))
        _ = try context.service.save(edited, operationID: LedgerFixtures.operationID(77))
        try assertGolden("reopenedCorrection", context.operations())
    }

    func testLeaveOutOnlySave() throws {
        let ids = QuickAddSequenceIDs(start: 72_000)
        let context = try Context(Self.memory(), ids: ids, calendar: A.utc, lookup: A.Lookup())
        var state = try A.state(context.service, [A.crisps], grams: 150, ids: ids)
        FoodConfirmationReducer.reduce(state: &state, action: .leaveOutEstimate(.fiber))
        let first = try context.service.save(state, operationID: LedgerFixtures.operationID(78))
        var undo = try XCTUnwrap(context.service.reopen(logItemID: first.logItem.logItemID))
        FoodConfirmationReducer.reduce(state: &undo, action: .restoreEstimate(.fiber))
        context.service.bindEstimates(&undo)
        _ = try context.service.save(undo, operationID: LedgerFixtures.operationID(79))
        var again = try XCTUnwrap(context.service.reopen(logItemID: first.logItem.logItemID))
        FoodConfirmationReducer.reduce(state: &again, action: .leaveOutEstimate(.sodium))
        _ = try context.service.save(again, operationID: LedgerFixtures.operationID(80))
        try assertGolden("leaveOutOnly", context.operations())
    }

    func testConfirmEnrichmentChoicesSave() throws {
        let ids = QuickAddSequenceIDs(start: 74_000)
        let context = try Context(Self.memory(), ids: ids)
        var state = O.state(try O.input(.search))
        E.reduce(&state, .applyNutrientSuggestion(try E.nutrients(state, ids: QuickAddSequenceIDs(start: 75_000))))
        E.reduce(&state, .accept)
        let saved = try context.service.save(state, operationID: LedgerFixtures.operationID(81))
        // A change of B choices alone on the reopened log.
        var reopened = try XCTUnwrap(context.service.reopen(logItemID: saved.logItem.logItemID))
        E.reduce(&reopened, .leaveOutOpenRouterEstimate(.iron))
        _ = try context.service.save(reopened, operationID: LedgerFixtures.operationID(82))
        try assertGolden("enrichmentChoices", context.operations())
    }

    func testLabelPhotoSave() throws {
        let harness = try Self.grdb()
        defer { harness.cleanup() }
        let context = try Context(harness)
        let store = try XCTUnwrap(harness.committer as? FoodLedgerGRDBStore)
        let input = try LabelPhotoFixtures.input(try LabelPhotoFixtures.manifest())
        _ = try context.service.saveLabelPhoto(PastedLabelFixtures.state(input), imageBytes: LabelPhotoFixtures.imageBytes,
                                               attachmentStore: store, operationID: LedgerFixtures.operationID(83))
        try assertGolden("labelPhoto", context.operations())
    }

    func testQuickAddSave() throws {
        let harness = try Self.memory()
        let quick = try QuickAddContext(harness, ids: QuickAddSequenceIDs(start: 76_000))
        var state = try quick.favourites.prepare(.builtInWater).state
        FoodConfirmationReducer.reduce(state: &state, action: .setQuantity(250, .millilitres))
        FoodConfirmationReducer.reduce(state: &state, action: .accept)
        _ = try quick.confirmations.saveQuickAdd(state, operationID: LedgerFixtures.operationID(84))
        let exact = Self.accepted(try QuickAddFixtures.exactInput(85))
        _ = try quick.confirmations.saveQuickAdd(exact, operationID: LedgerFixtures.operationID(85))
        try assertGolden("quickAdd", quick.operations())
    }

    func testIdempotentRetrySave() throws {
        let context = try Context(Self.memory())
        let state = Self.accepted(try QuickAddFixtures.exactInput(86))
        let key = try LedgerText("golden:retry")
        let first = try context.service.save(state, operationID: LedgerFixtures.operationID(86), idempotencyKey: key)
        let retried = try context.service.save(state, operationID: LedgerFixtures.operationID(86), idempotencyKey: key)
        XCTAssertEqual(retried, first, "the retry recovers the stored confirmation")
        try assertGolden("idempotentRetry", context.operations())
    }
}

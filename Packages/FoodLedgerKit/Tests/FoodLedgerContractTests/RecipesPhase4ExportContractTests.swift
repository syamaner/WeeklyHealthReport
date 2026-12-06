import Foundation
@testable import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import XCTest

/// Recipes v1 phase 4: food daily export version 8 (docs/recipes-v1-phase-4.md, "Contract tests";
/// docs/recipes-v1-contract.md section 7). Every store test runs against the GRDB and the in-memory
/// store. Synthetic fixtures only. `RECORD_FOOD_DAILY_V8_GOLDENS=1` rewrites only
/// `docs/fixtures/food-daily-v8/`, from the first store; the second store is held to the same bytes.
final class RecipesPhase4ExportContractTests: XCTestCase {
    typealias P2 = RecipesPhase2ContractTests
    typealias P3 = RecipesPhase3ContractTests
    typealias A = ApprovedEstimateConfirmContractTests
    typealias O = OpenFoodFactsEstimateContractTests
    typealias L = ConfirmEnrichmentConfirmLayerContractTests
    typealias Context = RecipesPhase3ContractTests.Context
    private typealias F = RecipeFixtures

    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../docs/fixtures").standardizedFileURL
    static let v8 = fixtures.appendingPathComponent("food-daily-v8")
    static let record = ProcessInfo.processInfo.environment["RECORD_FOOD_DAILY_V8_GOLDENS"] == "1"

    // MARK: Fixtures

    static func request(_ context: Context, recipes: RecipeMutation? = nil, records: LedgerMutation? = nil) throws -> FoodDailyExportRequest {
        let state = try context.archive.archiveState()
        return FoodDailyExportRequest(records: records ?? state.records, reportDate: P3.day, timeZone: TimeZone(identifier: "UTC")!,
                                      dataAsOf: LedgerFixtures.date.addingTimeInterval(60), exportedAt: LedgerFixtures.date.addingTimeInterval(120),
                                      appContext: ApprovedEstimateExportContractTests.app, digester: LedgerFixtures.digester, recipes: recipes ?? state.recipes)
    }

    static func export(_ context: Context) throws -> FoodDailyExportDocument {
        try FoodDailyExportBuilder.make(request(context))
    }

    /// Each store in turn; `first` is true for the store that records goldens.
    static func forEachStore(_ body: (Context, Bool) throws -> Void) throws {
        let harnesses = try LedgerFixtures.harnesses()
        defer { harnesses.forEach { $0.cleanup() } }
        for (index, harness) in harnesses.enumerated() { try body(Context(harness), index == 0) }
    }

    /// The document equals its golden byte for byte, re-encodes unchanged, passes the shape rule and
    /// the parity check, and is schema 8 with summary v8 (#344; the v7 goldens are frozen as
    /// `food-daily-*-summary-v7.json`).
    static func assertGolden(_ name: String, _ document: FoodDailyExportDocument, first: Bool, store: String,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let bytes = try FoodDailyExportSerializer.encode(document)
        let url = v8.appendingPathComponent("food-daily-\(name).json")
        if record, first {
            try FileManager.default.createDirectory(at: v8, withIntermediateDirectories: true)
            try bytes.write(to: url)
        }
        let golden = try Data(contentsOf: url)
        XCTAssertEqual(String(decoding: bytes, as: UTF8.self), String(decoding: golden, as: UTF8.self),
                       "\(store): \(name) drifted from its golden", file: file, line: line)
        let decoded = try FoodDailyExportSerializer.decode(golden)
        XCTAssertEqual(try FoodDailyExportSerializer.encode(decoded), golden, "\(name) re-encodes byte for byte", file: file, line: line)
        XCTAssertNoThrow(try FoodDailyExportShape.validate(decoded), name, file: file, line: line)
        XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(decoded), name, file: file, line: line)
        XCTAssertEqual(decoded.foodDailySchemaVersion, 8, name, file: file, line: line)
        XCTAssertEqual(decoded.summaryVersion, FoodIntakeSummary.version, name, file: file, line: line)
        XCTAssertEqual(decoded.notes.recipeIngredients, FoodDailyExportNotes.recipeIngredientsSentence, name, file: file, line: line)
        let text = String(decoding: golden, as: UTF8.self)
        XCTAssertFalse(text.contains("\n"), "one line", file: file, line: line)
        XCTAssertFalse(text.contains("\\/"), "slashes are not escaped", file: file, line: line)
    }

    static func recipeEntry(_ document: FoodDailyExportDocument) throws -> FoodDailyExportEntry {
        try XCTUnwrap(document.entries.first { $0.recipe != nil })
    }

    static func value(_ entry: FoodDailyExportEntry, _ key: NutrientKey) throws -> FoodDailyExportNutrientValue {
        try XCTUnwrap(entry.nutrients.first { $0.key == key.rawValue })
    }

    static func ingredientValue(_ entry: FoodDailyExportEntry, _ index: Int, _ key: NutrientKey) throws -> FoodDailyExportNutrientValue {
        try XCTUnwrap(entry.recipe?.ingredients[index].nutrients.first { $0.key == key.rawValue })
    }

    /// A quick-add input whose energy is replaced (built from the input's own energy provenance).
    static func replacingEnergy(_ number: Int, _ make: ([NutrientProvenance]) throws -> NutrientValue) throws -> PopulatedFoodConfirmation {
        let input = try QuickAddFixtures.exactInput(number)
        let source = input.candidates[0]
        let provenance = source.candidate.nutrients.entries.flatMap(\.value.provenance).prefix(1)
        let nutrients = try NutrientSet(entries: source.candidate.nutrients.entries.map {
            $0.key == .energyConsumed ? try NutrientEntry(key: $0.key, value: make(Array(provenance))) : $0
        })
        let candidate = try ProviderNeutralCandidate(sourceReleaseID: source.candidate.sourceReleaseID, recordID: source.candidate.recordID,
                                                     identity: source.candidate.identity, edibleQuantity: source.candidate.edibleQuantity,
                                                     nutrients: nutrients, evidenceIDs: source.candidate.evidenceIDs,
                                                     matchMetadata: source.candidate.matchMetadata)
        return try PopulatedFoodConfirmation(evidence: input.evidence, sourceReleases: input.sourceReleases,
            candidates: [PopulatedFoodCandidate(candidate: candidate, name: source.name, brand: source.brand, variant: source.variant,
                                                barcode: source.barcode, itemClass: source.itemClass, packFacts: source.packFacts)],
            expectedIdentity: input.expectedIdentity, expectedEdibleQuantity: input.expectedEdibleQuantity)
    }

    static func waterCapture(_ context: Context, millilitres: Double = 250) throws -> RecipeIngredientCapture {
        let quick = try QuickAddContext(context.harness, ids: QuickAddSequenceIDs(start: 97_000))
        var water = try quick.favourites.prepare(.builtInWater).state
        FoodConfirmationReducer.reduce(state: &water, action: .setQuantity(millilitres, .millilitres))
        FoodConfirmationReducer.reduce(state: &water, action: .accept)
        return try context.confirmations.prepareIngredient(water)
    }

    /// Saves a recipe of the given captures and logs it (whole batch unless servings are given).
    @discardableResult
    static func logRecipe(_ context: Context, _ name: String, _ captures: [RecipeIngredientCapture], yield: Double? = nil,
                          servings: Double? = nil, change: ((inout RecipeLogSession) throws -> Void)? = nil) throws -> LogItemID {
        var editor = P2.session(name, captures, yield: yield)
        let recipe = try context.editing.save(&editor)
        var session = context.logging.session(logging: recipe)
        if let servings { session.portionBasis = .servings; session.servingsEaten = servings }
        try change?(&session)
        return try context.logging.log(&session).logItemID
    }

    static func tree(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// A golden of this folder, edited as a JSON tree, then decoded.
    static func edited(_ name: String, _ edit: (inout [String: Any]) throws -> Void) throws -> FoodDailyExportDocument {
        var root = try tree(try Data(contentsOf: v8.appendingPathComponent("food-daily-\(name).json")))
        try edit(&root)
        return try FoodDailyExportSerializer.decode(try JSONSerialization.data(withJSONObject: root))
    }

    /// Edits the first recipe entry of a tree.
    static func editRecipeEntry(_ root: inout [String: Any], _ edit: (inout [String: Any]) throws -> Void) throws {
        var entries = try XCTUnwrap(root["entries"] as? [[String: Any]])
        let index = try XCTUnwrap(entries.firstIndex { $0["recipe"] != nil })
        try edit(&entries[index])
        root["entries"] = entries
    }

    static func editIngredient(_ entry: inout [String: Any], _ index: Int, _ edit: (inout [String: Any]) throws -> Void) throws {
        var recipe = try XCTUnwrap(entry["recipe"] as? [String: Any])
        var ingredients = try XCTUnwrap(recipe["ingredients"] as? [[String: Any]])
        try edit(&ingredients[index])
        recipe["ingredients"] = ingredients
        entry["recipe"] = recipe
    }

    static func editValue(_ holder: inout [String: Any], _ key: NutrientKey, _ edit: (inout [String: Any]) -> Void) throws {
        var nutrients = try XCTUnwrap(holder["nutrients"] as? [[String: Any]])
        let index = try XCTUnwrap(nutrients.firstIndex { $0["key"] as? String == key.rawValue })
        edit(&nutrients[index])
        holder["nutrients"] = nutrients
    }

    // MARK: Goldens

    func testWholeBatchServingsAndChangedLineGoldens() throws {
        try Self.forEachStore { context, first in
            let store = context.harness.name
            let whole = try Self.logRecipe(context, "Green smoothie", [try context.capture(601), try context.capture(602, grams: 100)])
            let document = try Self.export(context)
            try Self.assertGolden("whole-batch", document, first: first, store: store)
            let entry = try Self.recipeEntry(document)
            XCTAssertEqual(entry.logItemID, whole.rawValue)
            XCTAssertEqual(entry.displayName, "Green smoothie")
            XCTAssertEqual(entry.itemClass, "recipe_entry")
            XCTAssertEqual(entry.quantity, FoodDailyExportQuantity(amount: 1, unit: "recipe_batch", weightBasis: "unknown",
                amountMethod: FoodDailyExportAmountMethod(code: "direct", isEstimate: false, entered: nil, source: nil)))
            XCTAssertEqual(entry.basis.kind, "recipe_share")
            XCTAssertEqual(entry.scaleFactor, 1)
            let recipe = try XCTUnwrap(entry.recipe)
            XCTAssertEqual(recipe.portion.basis, "whole_batch"); XCTAssertNil(recipe.portion.servingsEaten); XCTAssertEqual(recipe.portion.share, 1)
            XCTAssertEqual(recipe.ingredients.count, 2)
            XCTAssertEqual(recipe.ingredients.map(\.eatenQuantity.amount), [150, 100])
            XCTAssertTrue(recipe.ingredients.allSatisfy { !$0.changedFromRecipe && !$0.plainWater })
            XCTAssertTrue(entry.nutrients.allSatisfy { $0.origin == "recipe_sum" && $0.provenance == nil })
            XCTAssertTrue(String(decoding: try FoodDailyExportSerializer.encode(document), as: UTF8.self)
                .contains(#""servings_eaten":null"#), "explicit nulls for a whole batch")
        }
        try Self.forEachStore { context, first in
            try Self.logRecipe(context, "Soup", [try context.capture(611), try context.capture(612)], yield: 3, servings: 1)
            let document = try Self.export(context)
            try Self.assertGolden("servings", document, first: first, store: context.harness.name)
            let entry = try Self.recipeEntry(document)
            XCTAssertEqual(entry.quantity.unit, "recipe_serving"); XCTAssertEqual(entry.quantity.amount, 1)
            XCTAssertEqual(entry.recipe?.portion.share, 1.0 / 3.0); XCTAssertEqual(entry.scaleFactor, 1.0 / 3.0)
            XCTAssertEqual(entry.recipe?.ingredients.first?.eatenQuantity.amount, 150.0 / 3.0)
        }
        try Self.forEachStore { context, first in
            try Self.logRecipe(context, "Stew", [try context.capture(621), try context.capture(622)]) { session in
                try context.logging.setAmount(&session, key: 1, value: 80)
            }
            let document = try Self.export(context)
            try Self.assertGolden("changed-line", document, first: first, store: context.harness.name)
            let ingredients = try XCTUnwrap(Self.recipeEntry(document).recipe?.ingredients)
            XCTAssertEqual(ingredients.map(\.changedFromRecipe), [false, true])
            XCTAssertEqual(ingredients[1].batchQuantity.amount, 80)
        }
    }

    func testUnknownNutrientGoldenIsAKnownMinimum() throws {
        try Self.forEachStore { context, first in
            let unknown = try context.confirmations.prepareIngredient(P2.accepted(try P3.withoutEnergy(632)))
            try Self.logRecipe(context, "Half known", [try context.capture(631), unknown])
            let document = try Self.export(context)
            try Self.assertGolden("unknown-nutrient", document, first: first, store: context.harness.name)
            let entry = try Self.recipeEntry(document)
            let energy = try Self.value(entry, .energyConsumed)
            let known = try XCTUnwrap(Self.ingredientValue(entry, 0, .energyConsumed).amount)
            XCTAssertEqual(energy.state, "bounded", context.harness.name)
            XCTAssertEqual(try XCTUnwrap(energy.lower), known, accuracy: 1e-9)
            XCTAssertEqual(energy.lowerClosed, true); XCTAssertNil(energy.upper); XCTAssertEqual(energy.estimated, false)
            XCTAssertEqual(try Self.ingredientValue(entry, 1, .energyConsumed).state, "unknown")
            let total = try XCTUnwrap(document.summary.first { $0.key == NutrientKey.energyConsumed.rawValue })
            XCTAssertEqual(total.state, "known_minimum")
        }
    }

    func testApprovedEstimateIngredientGolden() throws {
        try Self.forEachStore { context, first in
            let state = try A.state(context.confirmations, [A.crisps], grams: 50, ids: context.ids)
            try Self.logRecipe(context, "Crisp bowl", [try context.confirmations.prepareIngredient(state), try context.capture(641)])
            let document = try Self.export(context)
            try Self.assertGolden("approved-estimate", document, first: first, store: context.harness.name)
            let entry = try Self.recipeEntry(document)
            XCTAssertTrue(FoodDailyExportShape.holdsApprovedEstimate(entry), "the estimate is on the ingredient")
            XCTAssertNil(document.notes.openRouterEstimates)
            XCTAssertTrue(entry.nutrients.contains { $0.state == "estimated" || $0.estimated == true }, "the entry carries the estimate flag")
        }
    }

    func testARecipeDayWithAnOpenRouterEstimateHasTheSecondNotesForm() throws {
        try Self.forEachStore { context, first in
            var b = O.state(try O.input(.search))
            FoodConfirmationReducer.reduce(state: &b, action: .applyNutrientSuggestion(try L.nutrients(b, ids: context.ids)))
            FoodConfirmationReducer.reduce(state: &b, action: .accept)
            _ = try context.confirmations.save(b, operationID: try context.ids.makeID(OperationTag.self),
                                               idempotencyKey: try LedgerText("p4-openrouter"))
            try Self.logRecipe(context, "Porridge", [try context.capture(651), try context.capture(652)])
            let document = try Self.export(context)
            try Self.assertGolden("openrouter-day", document, first: first, store: context.harness.name)
            XCTAssertEqual(document.notes.openRouterEstimates, FoodDailyExportNotes.openRouterEstimatesSentence)
            XCTAssertEqual(document.entries.count, 2)
            XCTAssertTrue(document.entries.contains { $0.recipe == nil && FoodDailyExportShape.holdsOpenRouterEstimate($0) })
        }
    }

    func testAWaterOnlyRecipeGoldenFollowsTheSingleEntryRuleAndAddsToWaterOnly() throws {
        try Self.forEachStore { context, first in
            let logItemID = try Self.logRecipe(context, "Water jug", [try Self.waterCapture(context)])
            let document = try Self.export(context)
            try Self.assertGolden("water-only", document, first: first, store: context.harness.name)
            let entry = try Self.recipeEntry(document)
            XCTAssertEqual(entry.recipe?.ingredients.map(\.plainWater), [true])
            // Its own values are its component's values: the reference's exact zeros are kept.
            XCTAssertEqual(try Self.value(entry, .energyConsumed).state, "measured", context.harness.name)
            XCTAssertEqual(try Self.value(entry, .energyConsumed).amount, 0)
            // In summary it adds to water only.
            let head = try XCTUnwrap(context.records().logItemVersions.last { $0.logItemID == logItemID }).logItemVersionID.rawValue
            for total in document.summary {
                XCTAssertEqual(total.logItemVersionIDs, total.key == NutrientKey.water.rawValue ? [head] : [], total.key)
            }
            XCTAssertEqual(document.plainWater.state, "none_known", "its water is not the plain water total (D11)")
        }
    }

    // MARK: Parity

    func testParityHoldsWhereABoundedLowerEndIsNotSummed() throws {
        try Self.forEachStore { context, _ in
            let unit = NutrientKey.energyConsumed.canonicalUnit
            let bounded = try context.confirmations.prepareIngredient(P2.accepted(try Self.replacingEnergy(662) { provenance in
                .bounded(try NutrientBounds(lower: 50, upper: 80, lowerClosed: true, upperClosed: true, origin: .measured, unit: unit,
                    sourceValue: .bounded(SourceBoundedNutrientValue(lower: 50, upper: 80, lowerClosed: true, upperClosed: true,
                                                                     unit: LedgerText(unit.rawValue), basis: .per100Grams)),
                    provenance: provenance))
            }))
            try Self.logRecipe(context, "Bounded", [try context.capture(661), bounded])
            let document = try Self.export(context)
            let entry = try Self.recipeEntry(document)
            XCTAssertEqual(try Self.ingredientValue(entry, 1, .energyConsumed).state, "bounded")
            let energy = try Self.value(entry, .energyConsumed)
            XCTAssertEqual(energy.state, "bounded", context.harness.name)
            XCTAssertEqual(energy.lower, try Self.ingredientValue(entry, 0, .energyConsumed).amount, "the measured part only")
            XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(document))
        }
    }

    func testAPlainWaterIngredientsZerosStayOutOfAMixedRecipe() throws {
        try Self.forEachStore { context, _ in
            let food = try context.confirmations.prepareIngredient(P2.accepted(try P3.withoutEnergy(671)))
            try Self.logRecipe(context, "Squash", [food, try Self.waterCapture(context)])
            let document = try Self.export(context)
            let entry = try Self.recipeEntry(document)
            XCTAssertEqual(entry.recipe?.ingredients.map(\.plainWater), [false, true])
            XCTAssertEqual(try Self.ingredientValue(entry, 1, .energyConsumed).state, "measured", "the ingredient shows its zero")
            XCTAssertEqual(try Self.ingredientValue(entry, 1, .energyConsumed).amount, 0)
            let energy = try Self.value(entry, .energyConsumed)
            XCTAssertEqual(energy.state, "unknown", "\(context.harness.name): the water's zero never makes energy known")
            XCTAssertEqual(energy.reason, "no_compatible_source")
            XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(document))
        }
    }

    /// Summary v7 (frozen golden): an estimated amount marks the value even where its own value is unknown.
    func testAnEstimatedQuantityWithAnUnknownValueStillMarksTheEntryEstimatedUnderV7() throws {
        let document = try Self.edited("unknown-nutrient-summary-v7") { root in
            try Self.editRecipeEntry(&root) { entry in
                try Self.editIngredient(&entry, 1) { ingredient in
                    var quantity = ingredient["batch_quantity"] as! [String: Any]
                    var method = quantity["amount_method"] as! [String: Any]
                    method["code"] = "estimated_by_eye"; method["is_estimate"] = true
                    quantity["amount_method"] = method
                    ingredient["batch_quantity"] = quantity
                }
            }
        }
        let entry = try Self.recipeEntry(document)
        XCTAssertEqual(try Self.ingredientValue(entry, 1, .energyConsumed).state, "unknown")
        XCTAssertEqual(document.summaryVersion, FoodIntakeSummary.v7)
        let expected = FoodDailyExportRecipeParity.expected(try XCTUnwrap(entry.recipe), key: NutrientKey.energyConsumed.rawValue, rule: .v7)
        XCTAssertEqual(expected.state, "bounded"); XCTAssertEqual(expected.estimated, true)
        XCTAssertThrowsError(try FoodDailyExportRecipeParity.check(document), "the unchanged entry no longer says estimated")
    }

    /// Summary v8 (#344): an estimated amount whose value is unknown adds nothing known, so it does not
    /// mark the value; the unchanged entry still passes. With a known value it does mark it.
    func testAnEstimatedQuantityWithAnUnknownValueDoesNotMarkTheValueUnderV8() throws {
        func estimatedByEye(_ index: Int) -> (inout [String: Any]) throws -> Void {
            { root in
                try Self.editRecipeEntry(&root) { entry in
                    try Self.editIngredient(&entry, index) { ingredient in
                        var quantity = ingredient["batch_quantity"] as! [String: Any]
                        var method = quantity["amount_method"] as! [String: Any]
                        method["code"] = "estimated_by_eye"; method["is_estimate"] = true
                        quantity["amount_method"] = method
                        ingredient["batch_quantity"] = quantity
                    }
                }
            }
        }
        let document = try Self.edited("unknown-nutrient", estimatedByEye(1))
        XCTAssertEqual(document.summaryVersion, FoodIntakeSummary.version)
        let entry = try Self.recipeEntry(document)
        XCTAssertEqual(try Self.ingredientValue(entry, 1, .energyConsumed).state, "unknown")
        let recipe = try XCTUnwrap(entry.recipe)
        let expected = FoodDailyExportRecipeParity.expected(recipe, key: NutrientKey.energyConsumed.rawValue, rule: .v8)
        XCTAssertEqual(expected.state, "bounded"); XCTAssertEqual(expected.estimated, false)
        // The v7 rule would have flagged it.
        XCTAssertEqual(FoodDailyExportRecipeParity.expected(recipe, key: NutrientKey.energyConsumed.rawValue, rule: .v7).estimated, true)
        // The entry's unchanged energy value still agrees under v8 (its protein, which that ingredient
        // knows, now disagrees, as it should).
        let energy = try Self.value(entry, .energyConsumed)
        XCTAssertEqual(energy.state, expected.state); XCTAssertEqual(energy.lower, expected.lower)
        XCTAssertEqual(energy.estimated, expected.estimated)
        XCTAssertThrowsError(try FoodDailyExportRecipeParity.check(document)) {
            XCTAssertEqual(($0 as? FoodDailyExportRecipeParityMismatch)?.key, NutrientKey.protein.rawValue)
        }
        // The same estimated amount on the ingredient whose energy is known does mark the value.
        let known = try Self.edited("unknown-nutrient", estimatedByEye(0))
        let knownEntry = try Self.recipeEntry(known)
        XCTAssertNotEqual(try Self.ingredientValue(knownEntry, 0, .energyConsumed).state, "unknown")
        XCTAssertEqual(FoodDailyExportRecipeParity.expected(try XCTUnwrap(knownEntry.recipe), key: NutrientKey.energyConsumed.rawValue,
                                                            rule: .v8).estimated, true)
        XCTAssertThrowsError(try FoodDailyExportRecipeParity.check(known), "the unchanged entry does not say estimated")
    }

    /// A valid v7 file whose recipe value differs under v8 (an estimated amount on an ingredient whose
    /// energy is unknown): it passes the shape rule and parity as v7, and fails parity relabelled v8,
    /// on that value. So v7 files are checked under the v7 rule, not v8 (Codex review, #344).
    func testAV7FileWhoseValueDiffersUnderV8PassesOnlyAsV7() throws {
        var tree = try Self.tree(try Data(contentsOf: Self.v8.appendingPathComponent("food-daily-unknown-nutrient-summary-v7.json")))
        try Self.editRecipeEntry(&tree) { entry in
            try Self.editIngredient(&entry, 1) { ingredient in
                var quantity = ingredient["batch_quantity"] as! [String: Any]
                var method = quantity["amount_method"] as! [String: Any]
                method["code"] = "estimated_by_eye"; method["is_estimate"] = true
                quantity["amount_method"] = method
                ingredient["batch_quantity"] = quantity
            }
        }
        // Rewrite every value of the recipe entry as the v7 rule expects it.
        let draft = try FoodDailyExportSerializer.decode(try JSONSerialization.data(withJSONObject: tree))
        let recipe = try XCTUnwrap(try Self.recipeEntry(draft).recipe)
        let encoder = JSONEncoder()
        let values = try draft.entries.first { $0.recipe != nil }!.nutrients.map { value -> Any in
            let expected = FoodDailyExportRecipeParity.expected(recipe, key: try XCTUnwrap(value.key), rule: .v7)
            return try JSONSerialization.jsonObject(with: try encoder.encode(expected))
        }
        try Self.editRecipeEntry(&tree) { $0["nutrients"] = values }
        let v7 = try FoodDailyExportSerializer.decode(try JSONSerialization.data(withJSONObject: tree))
        XCTAssertEqual(v7.summaryVersion, FoodIntakeSummary.v7)
        let energy = try Self.value(try Self.recipeEntry(v7), .energyConsumed)
        XCTAssertEqual(energy.state, "bounded"); XCTAssertEqual(energy.estimated, true, "v7 flags the unknown ingredient's amount")
        XCTAssertNoThrow(try FoodDailyExportShape.validate(v7))
        XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(v7))
        tree["summary_version"] = FoodIntakeSummary.version
        let relabelled = try FoodDailyExportSerializer.decode(try JSONSerialization.data(withJSONObject: tree))
        XCTAssertThrowsError(try FoodDailyExportRecipeParity.check(relabelled)) {
            XCTAssertEqual(($0 as? FoodDailyExportRecipeParityMismatch)?.key, NutrientKey.energyConsumed.rawValue)
        }
    }

    /// A recipe document under a summary version with no recipe rule fails closed; v7 and v8 each
    /// pass only under their own rule.
    func testRecipeParityRuleFollowsTheSummaryVersion() throws {
        XCTAssertNil(FoodDailyExportRecipeEstimateRule(summaryVersion: FoodIntakeSummary.v6))
        XCTAssertNil(FoodDailyExportRecipeEstimateRule(summaryVersion: "food-intake-summary-v9"))
        let unknown = try Self.edited("whole-batch") { $0["summary_version"] = FoodIntakeSummary.v6 }
        XCTAssertThrowsError(try FoodDailyExportRecipeParity.check(unknown))
        XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(try Self.edited("unknown-nutrient-summary-v7") { _ in }))
        XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(try Self.edited("unknown-nutrient") { _ in }))
    }

    func testAnUnscalableIngredientIsUnknownMissingConversionAndTheEntryIncomplete() throws {
        try F.forEachStore { harness, ledger, ids in
            let (recipe, service) = try F.recipe(harness, ledger, ids)
            _ = try service.log(F.draft(recipe, secondAmount: PositiveQuantity(value: 100, unit: .millilitres)),
                                operationID: LedgerFixtures.operationID(9_661))
            let state = try F.archive(harness).archiveState()
            let document = try FoodDailyExportBuilder.make(Self.fixtureRequest(state))
            let entry = try Self.recipeEntry(document)
            let second = try XCTUnwrap(entry.recipe?.ingredients[1])
            XCTAssertNil(second.scaleFactor, harness.name)
            XCTAssertEqual(try Self.ingredientValue(entry, 1, .protein).state, "unknown")
            XCTAssertEqual(try Self.ingredientValue(entry, 1, .protein).reason, "missing_conversion")
            let protein = try Self.value(entry, .protein)
            XCTAssertEqual(protein.state, "bounded"); XCTAssertEqual(protein.lower, 20)
            XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(document))
        }
    }

    static func fixtureRequest(_ state: FoodArchiveState, day: String = "2023-11-14") -> FoodDailyExportRequest {
        FoodDailyExportRequest(records: state.records, reportDate: day, timeZone: TimeZone(identifier: "Europe/London")!,
                               dataAsOf: Date(timeIntervalSince1970: 1_700_006_400), exportedAt: Date(timeIntervalSince1970: 1_700_038_800),
                               appContext: FoodDailyExportAppContext(appVersion: "0.1.1", appBuild: "42"), recipes: state.recipes)
    }

    /// Logs a recipe whose lines are, in grams, ingredients with 1e308 kcal per 100 g, and exports it.
    static func hugeEnergyExport(_ grams: [Double], _ harness: TestHarness, _ ledger: FoodLedgerService,
                                 _ ids: RecipeFixtures.SequenceIDs) throws -> FoodDailyExportDocument {
        try F.installIngredients(ledger)
        let unit = NutrientKey.energyConsumed.canonicalUnit
        let lines = try grams.enumerated().map { index, amount -> RecipeLineDraft in
            let (product, resolution) = try F.installIngredient(ledger, base: 8_600 + 100 * index) { provenance in
                .measured(try ExactNutrientValue(amount: 1e308, unit: unit,
                    sourceValue: .exact(try SourceExactNutrientValue(amount: 1e308, unit: LedgerText(unit.rawValue), basis: .per100Grams)),
                    provenance: [provenance]))
            }
            return RecipeLineDraft(ingredient: try RecipeIngredientBinding(productVersionID: product, resolutionVersionID: resolution),
                                   amount: try PositiveQuantity(value: amount, unit: .grams))
        }
        let recipes = RecipeService(ledger: ledger, reader: try F.recipeReader(harness), clock: LedgerFixtures.clock, ids: ids)
        let recipe = try recipes.save(name: LedgerText("Huge"), lines: lines, yield: .none, operationID: ids.makeID(OperationTag.self))
        let service = RecipeLogService(ledger: ledger, reader: try F.recipeLogs(harness), clock: LedgerFixtures.clock, ids: ids)
        _ = try service.log(F.draft(recipe), operationID: LedgerFixtures.operationID(9_671))
        return try FoodDailyExportBuilder.make(Self.fixtureRequest(try F.archive(harness).archiveState()))
    }

    /// Two finite ingredient values whose sum overflows: the entry is unknown and the summary unavailable,
    /// and parity sees the overflow from the file.
    func testAnOverflowGivesAnUnknownEntryValueAndAnUnavailableSummary() throws {
        try F.forEachStore { harness, ledger, ids in
            let document = try Self.hugeEnergyExport([100, 100], harness, ledger, ids)
            let entry = try Self.recipeEntry(document)
            XCTAssertEqual(try Self.ingredientValue(entry, 0, .energyConsumed).amount, 1e308, "each part is finite")
            let energy = try Self.value(entry, .energyConsumed)
            XCTAssertEqual(energy.state, "unknown", harness.name); XCTAssertEqual(energy.reason, "missing_conversion")
            XCTAssertEqual(document.summary.first { $0.key == NutrientKey.energyConsumed.rawValue }?.state, "unavailable")
            XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(document))
        }
    }

    func testAHandAlteredValueFailsParityAndTheBuilderRefusesADocumentThatWouldFailIt() throws {
        let alterations: [(String, (inout [String: Any]) -> Void)] = [
            ("amount", { $0["amount"] = (($0["amount"] as? Double) ?? 0) + 1 }),
            ("unknown for want of a conversion", { value in
                for key in ["amount", "unit"] { value[key] = nil }
                value["state"] = "unknown"; value["reason"] = "missing_conversion"
            }),
            ("unit", { $0["unit"] = "mg" })
        ]
        for (name, alter) in alterations {
            let altered = try Self.edited("whole-batch") { root in
                try Self.editRecipeEntry(&root) { try Self.editValue(&$0, .protein, alter) }
            }
            XCTAssertNoThrow(try FoodDailyExportShape.validate(altered), "\(name): the shape alone cannot see it")
            XCTAssertThrowsError(try FoodDailyExportRecipeParity.check(altered), name) {
                XCTAssertEqual(($0 as? FoodDailyExportRecipeParityMismatch)?.key, NutrientKey.protein.rawValue, name)
            }
            XCTAssertFalse(FoodDailyExportRecipeParity.holds(altered), name)
        }
        // The bound ends of a known minimum: closed below, nothing above.
        let bounds: [(String, (inout [String: Any]) -> Void)] = [
            ("lower open", { $0["lower_closed"] = false }),
            ("upper closed", { $0["upper_closed"] = true }),
            ("unit", { $0["unit"] = "g" })
        ]
        for (name, alter) in bounds {
            let altered = try Self.edited("unknown-nutrient") { root in
                try Self.editRecipeEntry(&root) { try Self.editValue(&$0, .energyConsumed, alter) }
            }
            XCTAssertThrowsError(try FoodDailyExportRecipeParity.check(altered), name)
        }
        // One ingredient value that overflows when scaled is unknown in the file, so the entry's
        // overflow cannot be recomputed from it: the builder refuses the day.
        try F.forEachStore { harness, ledger, ids in
            XCTAssertThrowsError(try Self.hugeEnergyExport([200], harness, ledger, ids)) {
                XCTAssertEqual($0 as? FoodDailyExportError, .recipeTotalsMismatch, harness.name)
            }
        }
    }

    /// The file scales in the summary's order, `(amount × scale) × share`. A bounded ingredient whose
    /// lower end is 1.5e308 per 100 g, at 150 g, overflows when scaled before half the batch halves it:
    /// the summary counts it as incomplete either way, so the day exports, and the file must show it as
    /// unknown for want of a conversion. Scaling by `scale × share` first gave a finite bound of 1.125e308.
    func testABoundedValueThatOverflowsBeforeTheShareIsUnknownInTheFile() throws {
        try Self.forEachStore { context, _ in
            let unit = NutrientKey.energyConsumed.canonicalUnit
            let huge = try context.confirmations.prepareIngredient(P2.accepted(try Self.replacingEnergy(663) { provenance in
                .bounded(try NutrientBounds(lower: 1.5e308, upper: nil, lowerClosed: true, upperClosed: false, origin: .measured, unit: unit,
                    sourceValue: .bounded(SourceBoundedNutrientValue(lower: 1.5e308, upper: nil, lowerClosed: true, upperClosed: false,
                                                                     unit: LedgerText(unit.rawValue), basis: .per100Grams)),
                    provenance: provenance))
            }, .setQuantity(150, .grams)))
            try Self.logRecipe(context, "Half", [try context.capture(661), huge], yield: 2, servings: 1)
            let document = try Self.export(context)
            let entry = try Self.recipeEntry(document)
            XCTAssertEqual(entry.recipe?.portion.share, 0.5, context.harness.name)
            let value = try Self.ingredientValue(entry, 1, .energyConsumed)
            XCTAssertEqual(value.state, "unknown", context.harness.name)
            XCTAssertEqual(value.reason, "missing_conversion", context.harness.name)
            XCTAssertNil(value.lower, context.harness.name)
            // Below the overflow the measured ingredient still scales then halves.
            XCTAssertEqual(try Self.ingredientValue(entry, 0, .energyConsumed).state, "measured")
            XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(document))
        }
    }

    /// The summary leaves a plain water ingredient's known zeros out even when its amount does not scale;
    /// parity reads those zeros from the file as unknown for want of a conversion and skips them too.
    func testAnUnscalablePlainWaterLineInAMixedRecipeStillExports() throws {
        try Self.forEachStore { context, _ in
            try Self.logRecipe(context, "Squash", [try context.capture(681), try Self.waterCapture(context)])
            var records = try context.records()
            let water = try XCTUnwrap(records.resolutionVersions.first(where: PlainWaterReference.isPlainWater))
            records.resolutions = records.resolutions.map {
                $0.resolutionID == water.resolutionID
                    ? NutritionResolution(resolutionID: $0.resolutionID, productVersionID: $0.productVersionID, basis: .unknown, createdAt: $0.createdAt)
                    : $0
            }
            let document = try FoodDailyExportBuilder.make(Self.request(context, records: records))
            let entry = try Self.recipeEntry(document)
            XCTAssertNil(entry.recipe?.ingredients[1].scaleFactor, context.harness.name)
            XCTAssertEqual(try Self.ingredientValue(entry, 1, .energyConsumed).reason, "missing_conversion")
            XCTAssertEqual(try Self.value(entry, .energyConsumed).state, "measured", "the water's zero is left out, as in the summary")
            XCTAssertNotEqual(try Self.value(entry, .water).state, "measured", "its unscalable water leaves water incomplete")
            XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(document))
        }
    }

    /// Pins the premise of parity's plain water skip: an unscalable plain water ingredient's
    /// `unknown` `missing_conversion` values stand for stored known amounts only because the reference
    /// stores every key as measured or as `unknown` `not_declared`, which keeps its own reason in the
    /// file. A reference that stored another unknown reason or a bound would need parity to change.
    func testThePlainWaterReferenceStoresOnlyMeasuredOrNotDeclaredValues() throws {
        let water = try PlainWaterReference(digester: LedgerFixtures.digester)
        let entries = water.candidate.candidate.nutrients.entries
        XCTAssertEqual(Set(entries.map(\.key)), Set(NutrientKey.allCases), "every key is stored")
        for entry in entries {
            switch entry.value {
            case .measured: continue
            case .unknown(.notDeclared): continue
            default: XCTFail("\(entry.key.rawValue): \(entry.value) would break parity's plain water skip")
            }
        }
        XCTAssertTrue(entries.contains { if case .measured = $0.value { true } else { false } }, "water is measured")
    }

    // MARK: Summary, blocked and removed days

    func testTheSummaryNamesTheMixtureOnceAndNeverAComponent() throws {
        try Self.forEachStore { context, _ in
            let logItemID = try Self.logRecipe(context, "Green smoothie", [try context.capture(691), try context.capture(692)])
            let records = try context.records()
            let head = try XCTUnwrap(records.logItemVersions.last { $0.logItemID == logItemID })
            guard case let .mixture(components) = head.composition else { return XCTFail("a mixture") }
            let document = try Self.export(context)
            XCTAssertEqual(document.entries.count, 1, "components are never entries")
            for total in document.summary {
                XCTAssertTrue(Set(total.logItemVersionIDs).isDisjoint(with: components.map(\.rawValue)), total.key)
                XCTAssertTrue(total.logItemVersionIDs.allSatisfy { $0 == head.logItemVersionID.rawValue }, total.key)
            }
            let protein = try XCTUnwrap(document.summary.first { $0.key == NutrientKey.protein.rawValue })
            XCTAssertEqual(protein.logItemVersionIDs, [head.logItemVersionID.rawValue])
            XCTAssertEqual(protein.knownAmount, try Self.value(Self.recipeEntry(document), .protein).amount, "counted once")
        }
    }

    func testAMixtureWithoutABindingStillBlocksAndARemovedRecipeDayExportsAsSchemaTwo() throws {
        try Self.forEachStore { context, _ in
            let logItemID = try Self.logRecipe(context, "Green smoothie", [try context.capture(701), try context.capture(702)])
            var unbound = try context.records()
            unbound.recipeLogBindings = []
            XCTAssertThrowsError(try FoodDailyExportBuilder.make(Self.request(context, records: unbound))) {
                XCTAssertEqual($0 as? FoodIntakeProjectionError, .unsupportedMixture, context.harness.name)
            }
            let management = FoodLogManagementService(ledger: context.ledger, reader: ArchiveFoodLogHistoryReader(archive: context.archive),
                                                      clock: LedgerFixtures.clock, ids: context.ids)
            let head = try XCTUnwrap(try context.records().logItemVersions.last { $0.logItemID == logItemID })
            _ = try management.remove(logItemID: logItemID, expectedVersion: head.logItemVersionID,
                                      reason: try LedgerText("Removed by user from Food Log"), operationID: LedgerFixtures.operationID(70_300))
            let removed = try Self.export(context)
            XCTAssertEqual(removed.foodDailySchemaVersion, 2, context.harness.name)
            XCTAssertEqual(removed.summaryVersion, FoodIntakeSummary.version)
            XCTAssertTrue(removed.entries.isEmpty)
            XCTAssertNil(removed.notes.recipeIngredients)
            XCTAssertThrowsError(try FoodDailyExportBuilder.make(Self.request(context, recipes: RecipeMutation()))) {
                XCTAssertEqual($0 as? FoodIntakeProjectionError, .missingReference, "the recipe version is still needed")
            }
        }
    }

    // MARK: Recipe log session (design point 12)

    /// The log path itself (no screen block passed): a stored attempt with Also update on is recovered
    /// while the service's own review blocks, so the update is held, not written, and still offered.
    func testTheLogPathHoldsAlsoUpdateWhenTheServiceReviewBlocksAtRecovery() throws {
        try P3.forEachStore { context in
            let recipe = try context.recipe("Held", [721])
            var session = context.logging.session(logging: recipe)
            try context.logging.setAmount(&session, key: 0, value: 210)
            session.alsoUpdateRecipe = true
            context.committer.failAfter = .confirmRecipe
            XCTAssertThrowsError(try context.logging.log(&session))
            session.remove(key: 0)
            XCTAssertEqual(context.logging.review(session).block, .noLines, "the screen itself is not blocked; the review is")
            let revisions = { try context.operations().filter { $0.operationType == .reviseRecipe }.count }
            let before = try revisions()
            let outcome = try context.logging.log(&session)
            XCTAssertTrue(outcome.fromEarlierAttempt, context.harness.name)
            XCTAssertEqual(outcome.recipeUpdate, .heldWhileBlocked, context.harness.name)
            XCTAssertEqual(try revisions(), before, "\(context.harness.name): nothing written while blocked")
            guard case .updated = try context.logging.updateRecipeFromLoggedLines(&session) else {
                return XCTFail("\(context.harness.name): offered from the logged lines")
            }
        }
    }

    // MARK: Shape

    func testSchemaEightRejectsEachBrokenRecipeRule() throws {
        let cases: [(String, FoodDailyExportShapeError, (inout [String: Any]) throws -> Void)] = [
            ("ingredient token", .unexpectedEstimate, { root in
                try Self.editRecipeEntry(&root) { entry in
                    try Self.editIngredient(&entry, 0) { try Self.editValue(&$0, .protein) { $0["origin"] = "openrouter_estimate" } }
                }
            }),
            ("ingredient recipe_sum", .unexpectedRecipe, { root in
                try Self.editRecipeEntry(&root) { entry in
                    try Self.editIngredient(&entry, 0) { try Self.editValue(&$0, .protein) { $0["origin"] = "recipe_sum" } }
                }
            }),
            ("missing recipe sentence", .missingRecipe, { root in
                var notes = root["notes"] as! [String: Any]; notes["recipe_ingredients"] = nil; root["notes"] = notes
            }),
            ("stray OpenRouter sentence", .unexpectedEstimate, { root in
                var notes = root["notes"] as! [String: Any]
                notes["openrouter_estimates"] = FoodDailyExportNotes.openRouterEstimatesSentence; root["notes"] = notes
            }),
            ("unit mismatch", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { entry in
                    var quantity = entry["quantity"] as! [String: Any]; quantity["unit"] = "recipe_serving"; entry["quantity"] = quantity
                }
            }),
            ("portion mismatch", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { entry in
                    var recipe = entry["recipe"] as! [String: Any]
                    var portion = recipe["portion"] as! [String: Any]; portion["servings_eaten"] = 1
                    recipe["portion"] = portion; entry["recipe"] = recipe
                }
            }),
            ("scale factor not the share", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { $0["scale_factor"] = 0.5 }
            }),
            ("wrong eaten quantity", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { entry in
                    try Self.editIngredient(&entry, 0) { ingredient in
                        var eaten = ingredient["eaten_quantity"] as! [String: Any]
                        eaten["amount"] = (eaten["amount"] as! Double) + 1; ingredient["eaten_quantity"] = eaten
                    }
                }
            }),
            ("empty ingredients", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { entry in
                    var recipe = entry["recipe"] as! [String: Any]; recipe["ingredients"] = [Any](); entry["recipe"] = recipe
                }
            }),
            ("value without recipe_sum", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { try Self.editValue(&$0, .protein) { $0["origin"] = "entered_by_you" } }
            }),
            ("value with provenance", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { try Self.editValue(&$0, .protein) { $0["provenance"] = [Any]() } }
            }),
            ("weight basis", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { entry in
                    var quantity = entry["quantity"] as! [String: Any]; quantity["weight_basis"] = "declared"; entry["quantity"] = quantity
                }
            }),
            ("amount method", .invalidRecipe, { root in
                try Self.editRecipeEntry(&root) { entry in
                    var quantity = entry["quantity"] as! [String: Any]
                    var method = quantity["amount_method"] as! [String: Any]; method["code"] = "weighed"
                    quantity["amount_method"] = method; entry["quantity"] = quantity
                }
            }),
            ("summary v6", .summaryVersionNotAccepted(schema: 8, summaryVersion: FoodIntakeSummary.v6), { root in
                root["summary_version"] = FoodIntakeSummary.v6
            }),
            ("no recipe entry", .missingRecipe, { root in
                root["entries"] = [Any]()
            })
        ]
        for (name, error, edit) in cases {
            XCTAssertThrowsError(try FoodDailyExportShape.validate(try Self.edited("whole-batch", edit)), name) {
                XCTAssertEqual($0 as? FoodDailyExportShapeError, error, name)
            }
        }
        // A recipe token on an ordinary entry of a schema 8 file.
        let stray = try Self.edited("openrouter-day") { root in
            var entries = root["entries"] as! [[String: Any]]
            let index = try XCTUnwrap(entries.firstIndex { $0["recipe"] == nil })
            entries[index]["item_class"] = "recipe_entry"; root["entries"] = entries
        }
        XCTAssertThrowsError(try FoodDailyExportShape.validate(stray)) { XCTAssertEqual($0 as? FoodDailyExportShapeError, .unexpectedRecipe) }
    }

    func testEarlierSchemasRejectEveryRecipeTokenAndV7AndKeepTheOriginRecipe() throws {
        for schema in [2, 3, 5, 7] {
            let document = try Self.edited("whole-batch") { root in
                root["food_daily_schema_version"] = schema
                root["summary_version"] = FoodIntakeSummary.v6
            }
            XCTAssertThrowsError(try FoodDailyExportShape.validate(document), "schema \(schema)") {
                XCTAssertEqual($0 as? FoodDailyExportShapeError, .unexpectedRecipe, "schema \(schema)")
            }
        }
        let v7 = try ApprovedEstimateStorageContractTests.document { $0["summary_version"] = FoodIntakeSummary.v7 }
        XCTAssertThrowsError(try FoodDailyExportShape.validate(v7)) {
            XCTAssertEqual($0 as? FoodDailyExportShapeError, .summaryVersionNotAccepted(schema: 2, summaryVersion: FoodIntakeSummary.v7))
        }
        // Each token alone, on a schema 2 file.
        let tokens: [(String, (inout [String: Any]) -> Void)] = [
            ("recipe_entry", { $0["item_class"] = "recipe_entry" }),
            ("recipe_share", { $0["basis"] = ["kind": "recipe_share"] }),
            ("recipe_batch", { var q = $0["quantity"] as! [String: Any]; q["unit"] = "recipe_batch"; $0["quantity"] = q }),
            ("recipe_serving", { var q = $0["quantity"] as! [String: Any]; q["unit"] = "recipe_serving"; $0["quantity"] = q }),
            ("recipe_sum", { var n = $0["nutrients"] as! [[String: Any]]; n[0]["origin"] = "recipe_sum"; $0["nutrients"] = n })
        ]
        for (name, edit) in tokens {
            let document = try ApprovedEstimateStorageContractTests.document { root in
                var entries = root["entries"] as! [[String: Any]]; edit(&entries[0]); root["entries"] = entries
            }
            XCTAssertThrowsError(try FoodDailyExportShape.validate(document), name) {
                XCTAssertEqual($0 as? FoodDailyExportShapeError, .unexpectedRecipe, name)
            }
        }
        let sentence = try ApprovedEstimateStorageContractTests.document { root in
            var notes = root["notes"] as! [String: Any]; notes["recipe_ingredients"] = FoodDailyExportNotes.recipeIngredientsSentence
            root["notes"] = notes
        }
        XCTAssertThrowsError(try FoodDailyExportShape.validate(sentence)) { XCTAssertEqual($0 as? FoodDailyExportShapeError, .unexpectedRecipe) }
        // Schema 7 still admits an ordinary value whose origin is `recipe` (a recipe reconstruction source).
        let ce1 = try Data(contentsOf: Self.fixtures.appendingPathComponent("confirm-enrichment-v1/daily-export-schema7-mixed-day.json"))
        var root = try Self.tree(ce1)
        var entries = try XCTUnwrap(root["entries"] as? [[String: Any]])
        var changed = false
        for e in entries.indices where !changed {
            var nutrients = try XCTUnwrap(entries[e]["nutrients"] as? [[String: Any]])
            if let n = nutrients.firstIndex(where: { ($0["provenance"] as? [Any]) == nil && $0["origin"] as? String != "openrouter_estimate"
                && $0["origin"] as? String != "approved_estimate" }) {
                nutrients[n]["origin"] = "recipe"; entries[e]["nutrients"] = nutrients; changed = true
            }
        }
        XCTAssertTrue(changed)
        root["entries"] = entries
        XCTAssertNoThrow(try FoodDailyExportShape.validate(try FoodDailyExportSerializer.decode(try JSONSerialization.data(withJSONObject: root))))
        // `"recipe": null` decodes on schema 7 but does not re-encode to the same bytes.
        var nulled = try Self.tree(ce1)
        var first = try XCTUnwrap(nulled["entries"] as? [[String: Any]])
        first[0]["recipe"] = NSNull(); nulled["entries"] = first
        let bytes = try JSONSerialization.data(withJSONObject: nulled, options: [.sortedKeys, .withoutEscapingSlashes])
        XCTAssertNotEqual(try FoodDailyExportSerializer.encode(FoodDailyExportSerializer.decode(bytes)), bytes)
    }

    // MARK: Every fixture

    func testEveryFixtureStillPassesTheShapeRuleAndReEncodesUnchanged() throws {
        let manager = FileManager.default
        var files = try ["food-daily-v1", "food-daily-v2", "food-daily-v3", "food-daily-v8"].flatMap { folder in
            try manager.contentsOfDirectory(at: Self.fixtures.appendingPathComponent(folder), includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "json" }
        }
        files.append(Self.fixtures.appendingPathComponent("confirm-enrichment-v1/daily-export-schema7-mixed-day.json"))
        // The frozen summary v6 copy of the schema 7 golden (#344).
        files.append(Self.fixtures.appendingPathComponent("confirm-enrichment-v1/daily-export-schema7-mixed-day-summary-v6.json"))
        XCTAssertGreaterThanOrEqual(files.count, 24)
        for url in files {
            let data = try Data(contentsOf: url)
            let document = try FoodDailyExportSerializer.decode(data)
            XCTAssertEqual(try FoodDailyExportSerializer.encode(document), data, url.lastPathComponent)
            XCTAssertNoThrow(try FoodDailyExportShape.validate(document), url.lastPathComponent)
            XCTAssertNoThrow(try FoodDailyExportRecipeParity.check(document), url.lastPathComponent)
            XCTAssertEqual(document.foodDailySchemaVersion == 8, document.entries.contains { $0.recipe != nil }, url.lastPathComponent)
        }
    }
}

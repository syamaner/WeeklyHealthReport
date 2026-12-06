import Foundation
import FoodLedgerDomain
import XCTest

/// Recipes v1 phase 1 domain contract tests (docs/recipes-v1-contract.md section 9.4). Synthetic
/// identifiers and values only.
final class RecipeDomainTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: Share rule (D4, D9)

    func testWholeBatchHasShareOne() throws {
        XCTAssertEqual(RecipePortion.wholeBatch.share, 1)
        XCTAssertEqual(try RecipePortion(basis: .wholeBatch).shareQuantity(), try PositiveQuantity(value: 1, unit: .count))
        XCTAssertThrowsError(try RecipePortion(basis: .wholeBatch, servingsEaten: 1, yieldServings: 2))
    }

    func testOneOfThreeServingsIsReproducedExactly() throws {
        let portion = try RecipePortion(basis: .servings, servingsEaten: 1, yieldServings: 3)
        XCTAssertEqual(portion.share, 1.0 / 3.0)
        let recipe = try recipeVersion(yield: .servings(PositiveQuantity(value: 3, unit: .count)))
        let mixture = try mixtureVersion(share: 1.0 / 3.0)
        let binding = try binding(mixture, recipe: recipe, portion: portion)
        XCTAssertNoThrow(try binding.validate(mixture: mixture, recipe: recipe))
        // A rounded decimal is not the stored quotient.
        let rounded = try mixtureVersion(share: 0.333)
        XCTAssertThrowsError(try RecipeLogBinding(mixtureLogItemVersionID: rounded.logItemVersionID, recipeVersionID: recipe.recipeVersionID,
            portion: portion, components: binding.components).validate(mixture: rounded, recipe: recipe))
        // The share survives an encode and decode unchanged.
        let decoded = try JSONDecoder().decode(RecipePortion.self, from: JSONEncoder().encode(portion))
        XCTAssertEqual(decoded.share, portion.share)
    }

    func testServingsNeedAYieldAndZeroIsRejected() throws {
        XCTAssertThrowsError(try RecipePortion(basis: .servings, servingsEaten: 1))
        XCTAssertThrowsError(try RecipePortion(basis: .servings, servingsEaten: 0, yieldServings: 4))
        XCTAssertThrowsError(try RecipePortion(basis: .servings, servingsEaten: 1, yieldServings: 0))
        XCTAssertThrowsError(try RecipePortion(basis: .servings, servingsEaten: .infinity, yieldServings: 4))
        // A recipe without a yield offers whole batch only.
        let noYield = try recipeVersion(yield: .none)
        let portion = try RecipePortion(basis: .servings, servingsEaten: 1, yieldServings: 4)
        let mixture = try mixtureVersion(share: 0.25)
        XCTAssertThrowsError(try binding(mixture, recipe: noYield, portion: portion).validate(mixture: mixture, recipe: noYield))
        // A yield that differs from the recipe's own is rejected too.
        let fourServings = try recipeVersion(yield: .servings(PositiveQuantity(value: 5, unit: .count)))
        XCTAssertThrowsError(try binding(mixture, recipe: fourServings, portion: portion).validate(mixture: mixture, recipe: fourServings))
    }

    func testShareAboveOneIsAcceptedAndScalesLinearly() throws {
        let portion = try RecipePortion(basis: .servings, servingsEaten: 5, yieldServings: 4)
        XCTAssertEqual(portion.share, 1.25)
        let recipe = try recipeVersion(yield: .servings(PositiveQuantity(value: 4, unit: .count)))
        let mixture = try mixtureVersion(share: 1.25)
        XCTAssertNoThrow(try binding(mixture, recipe: recipe, portion: portion).validate(mixture: mixture, recipe: recipe))
        let summary = FoodIntakeSummary(contributions: [.recipe(components: [try component(grams: 200, protein: 10)],
                                                                share: try PositiveQuantity(value: 1.25, unit: .count))])
        XCTAssertEqual(summary.totals.first { $0.key == .protein }?.knownAmount, 25)
    }

    // MARK: Strict decoding

    func testRecipeVersionRules() throws {
        XCTAssertThrowsError(try recipeVersion(lines: []))
        let line = try recipeLine(1, position: 0)
        XCTAssertThrowsError(try recipeVersion(lines: [line, try recipeLine(1, position: 1)]), "duplicate line IDs")
        XCTAssertThrowsError(try recipeVersion(lines: [try recipeLine(2, position: 1)]), "positions follow the order")
        XCTAssertThrowsError(try recipeVersion(yield: .servings(PositiveQuantity(value: 4, unit: .grams))))
        XCTAssertThrowsError(try RecipeVersion(recipeVersionID: id(1), recipeID: id(2), ordinal: VersionOrdinal(2), name: LedgerText("Soup"),
                                               lines: [line], yield: .none, state: .active, createdAt: date), "ordinal 2 needs a predecessor")
    }

    func testStrictDecodingRoundTripsAndRejectsMalformedRecords() throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        let recipe = try recipeVersion(yield: .servings(PositiveQuantity(value: 4, unit: .count)))
        let bytes = try encoder.encode(recipe)
        XCTAssertEqual(try encoder.encode(decoder.decode(RecipeVersion.self, from: bytes)), bytes)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        object["lines"] = []
        XCTAssertThrowsError(try decoder.decode(RecipeVersion.self, from: JSONSerialization.data(withJSONObject: object)))
        XCTAssertThrowsError(try decoder.decode(RecipeYield.self, from: Data(#"{"kind":"servings","servings":{"value":4,"unit":"g"}}"#.utf8)))
        XCTAssertThrowsError(try decoder.decode(RecipeYield.self, from: Data(#"{"kind":"none","servings":{"value":4,"unit":"count"}}"#.utf8)))
        XCTAssertEqual(try decoder.decode(RecipeYield.self, from: Data(#"{"kind":"none"}"#.utf8)), RecipeYield.none)
        XCTAssertThrowsError(try decoder.decode(RecipePortion.self, from: Data(#"{"basis":"servings","servingsEaten":0,"yieldServings":3}"#.utf8)))
        XCTAssertThrowsError(try decoder.decode(RecipePortion.self, from: Data(#"{"basis":"whole_batch","servingsEaten":1}"#.utf8)))
        // An ingredient added for this log only is changed from the recipe by definition.
        XCTAssertThrowsError(try decoder.decode(RecipeLogComponent.self, from: Data(
            #"{"componentLogItemVersionID":"00000000-0000-0000-0000-000000000001","changedFromRecipe":false}"#.utf8)))
        let mixture = try mixtureVersion(share: 1)
        let binding = try binding(mixture, recipe: recipe, portion: .wholeBatch)
        let bindingBytes = try encoder.encode(binding)
        XCTAssertEqual(try encoder.encode(decoder.decode(RecipeLogBinding.self, from: bindingBytes)), bindingBytes)
        var bindingObject = try XCTUnwrap(JSONSerialization.jsonObject(with: bindingBytes) as? [String: Any])
        bindingObject["components"] = []
        XCTAssertThrowsError(try decoder.decode(RecipeLogBinding.self, from: JSONSerialization.data(withJSONObject: bindingObject)))
    }

    // MARK: Mixture initialiser and payload rules

    func testMixtureCarriesNoResolutionWeightConversionOrPlate() throws {
        let resolution: ResolutionVersionID = try id(50)
        XCTAssertNoThrow(try mixtureVersion(share: 1))
        XCTAssertThrowsError(try mixtureVersion(share: 1, resolution: resolution))
        XCTAssertThrowsError(try LogItemVersion(logItemVersionID: id(9), logItemID: id(8), ordinal: VersionOrdinal(1), occurredAt: date,
            reportingDate: LedgerText("2023-11-14"), composition: .mixture([id(10)]), edibleQuantity: PositiveQuantity(value: 100, unit: .grams),
            originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, createdAt: date), "the share is a count")
        XCTAssertThrowsError(try LogItemVersion(logItemVersionID: id(9), logItemID: id(8), ordinal: VersionOrdinal(1), occurredAt: date,
            reportingDate: LedgerText("2023-11-14"), composition: .mixture([id(10)]), edibleQuantity: PositiveQuantity(value: 1, unit: .count),
            quantityConversionVersionID: id(11), originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, createdAt: date))
        XCTAssertThrowsError(try LogItemVersion(logItemVersionID: id(9), logItemID: id(8), ordinal: VersionOrdinal(1), occurredAt: date,
            reportingDate: LedgerText("2023-11-14"), composition: .mixture([id(10)]), edibleQuantity: PositiveQuantity(value: 1, unit: .count),
            plateWeightVersionID: id(12), originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, createdAt: date))
        XCTAssertThrowsError(try LogItemVersion(logItemVersionID: id(9), logItemID: id(8), ordinal: VersionOrdinal(1), occurredAt: date,
            reportingDate: LedgerText("2023-11-14"), composition: .mixture([id(10)]), edibleQuantity: PositiveQuantity(value: 1, unit: .count),
            weightDeclaration: EdibleWeightDeclaration(basis: .measured, total: PositiveQuantity(value: 1, unit: .grams), originalInput: nil),
            originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, createdAt: date))
        // A product needs both resolution IDs; they are present or absent together.
        XCTAssertThrowsError(try productVersion(original: nil, effective: nil))
        XCTAssertThrowsError(try productVersion(original: resolution, effective: nil))
        XCTAssertNoThrow(try productVersion(original: resolution, effective: resolution))
    }

    func testPayloadBytesOmitAbsentResolutionsAndMalformedPayloadsAreRejectedOnRead() throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        let resolution: ResolutionVersionID = try id(50)
        let product = try productVersion(original: resolution, effective: resolution)
        let productBytes = try encoder.encode(product)
        let productText = String(decoding: productBytes, as: UTF8.self)
        XCTAssertTrue(productText.contains(#""effectiveResolutionVersionID":"\#(resolution.rawValue)""#))
        XCTAssertTrue(productText.contains(#""originalResolutionVersionID":"\#(resolution.rawValue)""#))
        XCTAssertEqual(try encoder.encode(decoder.decode(LogItemVersion.self, from: productBytes)), productBytes)
        let mixtureBytes = try encoder.encode(try mixtureVersion(share: 0.5))
        XCTAssertFalse(String(decoding: mixtureBytes, as: UTF8.self).contains("ResolutionVersionID"))
        XCTAssertEqual(try encoder.encode(decoder.decode(LogItemVersion.self, from: mixtureBytes)), mixtureBytes)
        // A product without its resolutions, or a mixture with one, never decodes.
        var malformedProduct = try XCTUnwrap(JSONSerialization.jsonObject(with: productBytes) as? [String: Any])
        malformedProduct["originalResolutionVersionID"] = nil; malformedProduct["effectiveResolutionVersionID"] = nil
        XCTAssertThrowsError(try decoder.decode(LogItemVersion.self, from: JSONSerialization.data(withJSONObject: malformedProduct)))
        var malformedMixture = try XCTUnwrap(JSONSerialization.jsonObject(with: mixtureBytes) as? [String: Any])
        malformedMixture["originalResolutionVersionID"] = resolution.rawValue
        malformedMixture["effectiveResolutionVersionID"] = resolution.rawValue
        XCTAssertThrowsError(try decoder.decode(LogItemVersion.self, from: JSONSerialization.data(withJSONObject: malformedMixture)))
    }

    // MARK: Removal transitions

    func testMixtureRemovalAndRestoreCopyTheOriginalWithNoResolutions() throws {
        let mixture = try mixtureVersion(share: 1)
        let reason = try LedgerText("Removed")
        let removal = try LogItemVersion(logItemVersionID: id(20), logItemID: mixture.logItemID, ordinal: VersionOrdinal(2),
            supersedesLogItemVersionID: mixture.logItemVersionID, occurredAt: mixture.occurredAt, reportingDate: mixture.reportingDate,
            composition: .removed(mixture.logItemVersionID), edibleQuantity: mixture.edibleQuantity,
            originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, correctionReason: reason, createdAt: date)
        XCTAssertNoThrow(try removal.validateRemovalTransition(predecessor: mixture))
        let restore = try LogItemVersion(logItemVersionID: id(21), logItemID: mixture.logItemID, ordinal: VersionOrdinal(3),
            supersedesLogItemVersionID: removal.logItemVersionID, occurredAt: mixture.occurredAt, reportingDate: mixture.reportingDate,
            composition: mixture.composition, edibleQuantity: mixture.edibleQuantity,
            originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, correctionReason: reason, createdAt: date)
        XCTAssertNoThrow(try restore.validateRemovalTransition(predecessor: removal, removedOriginal: mixture))
        // A removal that invents resolution IDs does not copy its original.
        let resolution: ResolutionVersionID = try id(50)
        let invented = try LogItemVersion(logItemVersionID: id(22), logItemID: mixture.logItemID, ordinal: VersionOrdinal(2),
            supersedesLogItemVersionID: mixture.logItemVersionID, occurredAt: mixture.occurredAt, reportingDate: mixture.reportingDate,
            composition: .removed(mixture.logItemVersionID), edibleQuantity: mixture.edibleQuantity,
            originalResolutionVersionID: resolution, effectiveResolutionVersionID: resolution, correctionReason: reason, createdAt: date)
        XCTAssertThrowsError(try invented.validateRemovalTransition(predecessor: mixture))
        // A restore to another composition is not a restore.
        let other = try LogItemVersion(logItemVersionID: id(23), logItemID: mixture.logItemID, ordinal: VersionOrdinal(3),
            supersedesLogItemVersionID: removal.logItemVersionID, occurredAt: mixture.occurredAt, reportingDate: mixture.reportingDate,
            composition: .mixture([id(99)]), edibleQuantity: mixture.edibleQuantity,
            originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, correctionReason: reason, createdAt: date)
        XCTAssertThrowsError(try other.validateRemovalTransition(predecessor: removal, removedOriginal: mixture))
    }

    // MARK: Component rules (contract 4.2)

    func testComponentRules() throws {
        let componentItem: LogItemID = try id(30), mixtureItem: LogItemID = try id(31)
        let component = try productVersion(item: componentItem, version: 32)
        let mixture = try mixtureVersion(share: 1, item: mixtureItem, components: [component.logItemVersionID])
        let none: (LogItemVersionID) throws -> LogItemVersion? = { _ in nil }
        let noOwner: (LogItemID) throws -> LogItemID? = { _ in nil }
        XCTAssertNoThrow(try RecipeComponentRules.validate([component, mixture], newLogItemIDs: [componentItem, mixtureItem], boundMixtureVersionIDs: Self.bound,
                                                           storedVersion: none, owningMixture: noOwner))
        // Every mixture is a recipe: without its binding in the mutation it is refused.
        XCTAssertThrowsError(try RecipeComponentRules.validate([component, mixture], newLogItemIDs: [componentItem, mixtureItem],
                                                               boundMixtureVersionIDs: [], storedVersion: none, owningMixture: noOwner))
        // Rule 6: components before the mixture version.
        XCTAssertThrowsError(try RecipeComponentRules.validate([mixture, component], newLogItemIDs: [componentItem, mixtureItem], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: none, owningMixture: noOwner))
        // Rule 1: a new component item is created in the same mutation.
        XCTAssertThrowsError(try RecipeComponentRules.validate([component, mixture], newLogItemIDs: [mixtureItem], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: none, owningMixture: noOwner))
        // Rule 4: an existing ordinary entry never becomes a component.
        XCTAssertThrowsError(try RecipeComponentRules.validate([mixture], newLogItemIDs: [mixtureItem], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: { $0 == component.logItemVersionID ? component : nil },
                                                               owningMixture: noOwner))
        // Rule 2: never shared between two mixtures.
        let second = try mixtureVersion(share: 1, item: id(33), version: 34, components: [component.logItemVersionID])
        XCTAssertThrowsError(try RecipeComponentRules.validate([component, mixture, second], newLogItemIDs: [componentItem, mixtureItem, id(33)], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: none, owningMixture: noOwner))
        // Rule 3: never a mixture (no nesting) or a removal.
        let inner = try mixtureVersion(share: 1, item: id(35), version: 36, components: [component.logItemVersionID])
        let outer = try mixtureVersion(share: 1, item: id(37), version: 38, components: [inner.logItemVersionID])
        XCTAssertThrowsError(try RecipeComponentRules.validate([component, inner, outer], newLogItemIDs: [componentItem, id(35), id(37)], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: none, owningMixture: noOwner))
        let removed = try LogItemVersion(logItemVersionID: id(39), logItemID: componentItem, ordinal: VersionOrdinal(2),
            supersedesLogItemVersionID: component.logItemVersionID, occurredAt: date, reportingDate: LedgerText("2023-11-14"),
            composition: .removed(component.logItemVersionID), edibleQuantity: component.edibleQuantity,
            originalResolutionVersionID: component.originalResolutionVersionID, effectiveResolutionVersionID: component.effectiveResolutionVersionID,
            correctionReason: LedgerText("Removed"), createdAt: date)
        let overRemoval = try mixtureVersion(share: 1, item: mixtureItem, version: 40, components: [removed.logItemVersionID])
        XCTAssertThrowsError(try RecipeComponentRules.validate([removed, overRemoval], newLogItemIDs: [mixtureItem], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: { $0 == component.logItemVersionID ? component : nil },
                                                               owningMixture: noOwner))
        // A component removed on its own, outside its mixture, is rejected.
        XCTAssertThrowsError(try RecipeComponentRules.validate([removed], newLogItemIDs: [], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: { $0 == component.logItemVersionID ? component : nil },
                                                               owningMixture: { $0 == componentItem ? mixtureItem : nil }))
        // Rule 5: the same occasion as the mixture.
        let late = try productVersion(item: componentItem, version: 41, occurredAt: date.addingTimeInterval(60))
        let lateMixture = try mixtureVersion(share: 1, item: mixtureItem, components: [late.logItemVersionID])
        XCTAssertThrowsError(try RecipeComponentRules.validate([late, lateMixture], newLogItemIDs: [componentItem, mixtureItem], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: none, owningMixture: noOwner))
        // A product entry is never corrected into a mixture.
        let entry = try productVersion(item: id(42), version: 43)
        let converted = try LogItemVersion(logItemVersionID: id(44), logItemID: id(42), ordinal: VersionOrdinal(2),
            supersedesLogItemVersionID: entry.logItemVersionID, occurredAt: date, reportingDate: LedgerText("2023-11-14"),
            composition: .mixture([component.logItemVersionID]), edibleQuantity: PositiveQuantity(value: 1, unit: .count),
            originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, correctionReason: LedgerText("Changed"), createdAt: date)
        XCTAssertThrowsError(try RecipeComponentRules.validate([component, converted], newLogItemIDs: [componentItem], boundMixtureVersionIDs: Self.bound,
                                                               storedVersion: { $0 == entry.logItemVersionID ? entry : nil },
                                                               owningMixture: noOwner))
    }

    func testExclusionCoversEveryMixtureVersionIncludingSupersededOnes() throws {
        let first = try productVersion(item: id(30), version: 32)
        let dropped = try productVersion(item: id(50), version: 51)
        let original = try mixtureVersion(share: 1, item: id(31), components: [first.logItemVersionID, dropped.logItemVersionID])
        // A correction drops one component; the dropped item stays excluded.
        let corrected = try LogItemVersion(logItemVersionID: id(52), logItemID: id(31), ordinal: VersionOrdinal(2),
            supersedesLogItemVersionID: original.logItemVersionID, occurredAt: date, reportingDate: LedgerText("2023-11-14"),
            composition: .mixture([first.logItemVersionID]), edibleQuantity: PositiveQuantity(value: 1, unit: .count),
            originalResolutionVersionID: nil, effectiveResolutionVersionID: nil, correctionReason: LedgerText("Changed"), createdAt: date)
        let ordinary = try productVersion(item: id(60), version: 61)
        let excluded = RecipeComponentExclusion.componentLogItemIDs([first, dropped, original, corrected, ordinary])
        XCTAssertEqual(excluded, [try id(30), try id(50)])
    }

    // MARK: food-intake-summary-v7

    func testRecipeSumIsCountedOnceAndAnUnknownComponentKeepsAnAccountedSubtotal() throws {
        let share = try PositiveQuantity(value: 0.5, unit: .count)
        let known = try component(grams: 200, protein: 10)
        let unknown = FoodIntakeContribution(quantity: try PositiveQuantity(value: 50, unit: .grams), basis: .unknown,
                                             nutrients: try nutrients(protein: 5))
        let recipe = FoodIntakeContribution.recipe(components: [known, unknown], share: share)
        let summary = FoodIntakeSummary(contributions: [recipe])
        XCTAssertEqual(summary.summaryVersion, "food-intake-summary-v8", "v7 rules plus #344's estimate rule")
        XCTAssertEqual(summary.itemCount, 1)
        let protein = try XCTUnwrap(summary.totals.first { $0.key == .protein })
        XCTAssertEqual(protein.knownAmount, 10, "200 g at 10 g per 100 g, half eaten")
        XCTAssertEqual(protein.incompleteContributions, 1, "never complete, never zero")
        // A nutrient no component knows stays unknown, not zero.
        let fat = try XCTUnwrap(summary.totals.first { $0.key == .fatTotal })
        XCTAssertNil(fat.knownAmount)
        XCTAssertEqual(fat.incompleteContributions, 1)
        // A day without a recipe has the same version (v8 for every day, #344).
        XCTAssertEqual(FoodIntakeSummary(contributions: [known]).summaryVersion, "food-intake-summary-v8")
        XCTAssertEqual(FoodIntakeSummary.version, "food-intake-summary-v8")
    }

    // MARK: Fixtures

    /// Every mixture version these tests build counts as written with its binding.
    private static let bound: Set<LogItemVersionID> = Set([300, 34, 36, 38, 40, 44].map {
        try! LedgerID(String(format: "00000000-0000-0000-0000-%012x", $0))
    })

    private func id<Tag>(_ number: Int) throws -> LedgerID<Tag> {
        try LedgerID(String(format: "00000000-0000-0000-0000-%012x", number))
    }

    private func recipeLine(_ number: Int, position: Int) throws -> RecipeLine {
        try RecipeLine(lineID: id(number), position: position,
                       ingredient: RecipeIngredientBinding(productVersionID: id(100), resolutionVersionID: id(101)),
                       amount: PositiveQuantity(value: 120, unit: .grams))
    }

    private func recipeVersion(lines: [RecipeLine]? = nil, yield: RecipeYield = .none) throws -> RecipeVersion {
        try RecipeVersion(recipeVersionID: id(200), recipeID: id(201), ordinal: VersionOrdinal(1), name: LedgerText("Green smoothie"),
                          lines: lines ?? [recipeLine(1, position: 0)], yield: yield, state: .active, createdAt: date)
    }

    private func mixtureVersion(share: Double, resolution: ResolutionVersionID? = nil, item: LogItemID? = nil, version: Int = 300,
                                components: [LogItemVersionID]? = nil) throws -> LogItemVersion {
        try LogItemVersion(logItemVersionID: id(version), logItemID: item ?? id(301), ordinal: VersionOrdinal(1), occurredAt: date,
                           reportingDate: LedgerText("2023-11-14"), composition: .mixture(components ?? [id(302)]),
                           edibleQuantity: PositiveQuantity(value: share, unit: .count),
                           originalResolutionVersionID: resolution, effectiveResolutionVersionID: resolution, createdAt: date)
    }

    private func productVersion(original: ResolutionVersionID?, effective: ResolutionVersionID?) throws -> LogItemVersion {
        try LogItemVersion(logItemVersionID: id(400), logItemID: id(401), ordinal: VersionOrdinal(1), occurredAt: date,
                           reportingDate: LedgerText("2023-11-14"), composition: .product(id(402)),
                           edibleQuantity: PositiveQuantity(value: 120, unit: .grams),
                           originalResolutionVersionID: original, effectiveResolutionVersionID: effective, createdAt: date)
    }

    private func productVersion(item: LogItemID, version: Int, occurredAt: Date? = nil) throws -> LogItemVersion {
        try LogItemVersion(logItemVersionID: id(version), logItemID: item, ordinal: VersionOrdinal(1), occurredAt: occurredAt ?? date,
                           reportingDate: LedgerText("2023-11-14"), composition: .product(id(402)),
                           edibleQuantity: PositiveQuantity(value: 120, unit: .grams),
                           originalResolutionVersionID: id(403), effectiveResolutionVersionID: id(403), createdAt: date)
    }

    private func binding(_ mixture: LogItemVersion, recipe: RecipeVersion, portion: RecipePortion) throws -> RecipeLogBinding {
        guard case let .mixture(ids) = mixture.composition else { throw FoodLedgerValidationError.invalidBasis }
        return try RecipeLogBinding(mixtureLogItemVersionID: mixture.logItemVersionID, recipeVersionID: recipe.recipeVersionID,
                                    portion: portion, components: ids.map {
                                        try RecipeLogComponent(componentLogItemVersionID: $0, lineID: recipe.lines[0].lineID, changedFromRecipe: false)
                                    })
    }

    private func component(grams: Double, protein: Double) throws -> FoodIntakeContribution {
        FoodIntakeContribution(quantity: try PositiveQuantity(value: grams, unit: .grams), basis: .per100Grams, nutrients: try nutrients(protein: protein))
    }

    private func nutrients(protein: Double) throws -> NutrientSet {
        let provenance = NutrientProvenance(sourceKind: .manualDeclaration, sourceID: try ExternalIdentifier("physical_package"),
                                            sourceReleaseID: try ExternalIdentifier("package:fixture-v1"), capturedAt: date)
        return try NutrientSet(entries: NutrientKey.allCases.map { key in
            guard key == .protein else { return try NutrientEntry(key: key, value: .unknown(.notDeclared)) }
            return try NutrientEntry(key: key, value: .measured(ExactNutrientValue(amount: protein, unit: key.canonicalUnit,
                sourceValue: .exact(SourceExactNutrientValue(amount: protein, unit: LedgerText(key.canonicalUnit.rawValue), basis: .per100Grams)),
                provenance: [provenance])))
        })
    }
}

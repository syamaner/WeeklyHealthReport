import FoodLedgerDomain
import XCTest

/// `food-intake-summary-v8` (docs/food-intake-summary-v8.md, #344): only a contribution that adds a
/// known amount marks a total as including estimates. Synthetic values only.
final class FoodIntakeSummaryV8Tests: XCTestCase {
    /// What a synthetic contribution states for protein; every other key is unknown.
    private enum Protein {
        case measured(Double), augmented(Double), bounded, unknown, absent
    }

    private static let provenance = [NutrientProvenance(sourceKind: .exactProductDataset, sourceID: try! ExternalIdentifier("synthetic"),
                                                        sourceReleaseID: try! ExternalIdentifier("synthetic:v1"),
                                                        recordID: try! ExternalIdentifier("test"))]

    private func exact(_ amount: Double) throws -> ExactNutrientValue {
        try ExactNutrientValue(amount: amount, unit: .grams,
            sourceValue: .exact(SourceExactNutrientValue(amount: amount, unit: LedgerText("g"), basis: .per100Grams)),
            provenance: Self.provenance)
    }

    private func nutrients(_ protein: Protein) throws -> NutrientSet? {
        let value: NutrientValue?
        switch protein {
        case let .measured(amount): value = .measured(try exact(amount))
        case let .augmented(amount): value = .augmented(try exact(amount))
        case .bounded:
            value = .bounded(try NutrientBounds(lower: 1, upper: 2, lowerClosed: true, upperClosed: true, origin: .measured, unit: .grams,
                sourceValue: .bounded(SourceBoundedNutrientValue(lower: 1, upper: 2, lowerClosed: true, upperClosed: true,
                                                                 unit: LedgerText("g"), basis: .per100Grams)),
                provenance: Self.provenance))
        case .unknown: value = .unknown(.notDeclared)
        case .absent: return nil
        }
        return try NutrientSet(entries: NutrientKey.allCases.map { key in
            try NutrientEntry(key: key, value: key == .protein ? value! : .unknown(.notDeclared))
        })
    }

    private func entry(_ protein: Protein, estimated: Bool = false, grams: Double = 100,
                       basis: ResolutionBasis = .per100Grams) throws -> FoodIntakeContribution {
        FoodIntakeContribution(quantity: try PositiveQuantity(value: grams, unit: .grams), basis: basis,
                               nutrients: try nutrients(protein), quantityIsEstimate: estimated)
    }

    private func protein(_ contributions: [FoodIntakeContribution]) throws -> FoodIntakeTotal {
        try XCTUnwrap(FoodIntakeSummary(contributions: contributions).totals.first { $0.key == .protein })
    }

    func testTheVersionIsV8ForEverySummaryAndTheEarlierVersionsKeepTheirNames() throws {
        XCTAssertEqual(FoodIntakeSummary.version, "food-intake-summary-v8")
        XCTAssertEqual(FoodIntakeSummary.v6, "food-intake-summary-v6")
        XCTAssertEqual(FoodIntakeSummary.v7, "food-intake-summary-v7")
        XCTAssertEqual(FoodIntakeSummary(contributions: []).summaryVersion, FoodIntakeSummary.version)
        XCTAssertEqual(FoodIntakeSummary(contributions: [try entry(.measured(5))]).summaryVersion, FoodIntakeSummary.version)
        let recipe = FoodIntakeContribution.recipe(components: [try entry(.measured(5))], share: try PositiveQuantity(value: 1, unit: .count))
        XCTAssertEqual(FoodIntakeSummary(contributions: [recipe]).summaryVersion, FoodIntakeSummary.version)
    }

    /// R2: nothing known never includes estimates, whatever the quantity.
    func testAnEstimatedAmountWithoutAKnownValueNeverMarksTheTotal() throws {
        let cases: [(String, FoodIntakeContribution)] = [
            ("unknown", try entry(.unknown, estimated: true)),
            ("bounded", try entry(.bounded, estimated: true)),
            ("absent", try entry(.absent, estimated: true)),
            ("unscalable", try entry(.measured(5), estimated: true, basis: .unknown)),
            ("unscalable augmented", try entry(.augmented(5), estimated: true, basis: .per100Millilitres))
        ]
        for (name, contribution) in cases {
            let total = try protein([contribution])
            XCTAssertNil(total.knownAmount, name)
            XCTAssertEqual(total.incompleteContributions, 1, name)
            XCTAssertFalse(total.includesEstimates, name)
        }
    }

    /// R1: a known amount from an estimated quantity, an augmented value or a calculated value marks it.
    func testAKnownAmountMarksTheTotalWhenItIsAnEstimate() throws {
        XCTAssertTrue(try protein([try entry(.measured(5), estimated: true)]).includesEstimates)
        XCTAssertTrue(try protein([try entry(.augmented(5))]).includesEstimates)
        XCTAssertFalse(try protein([try entry(.measured(5))]).includesEstimates)
    }

    /// Mixed partial totals: the flag follows the known part only.
    func testAPartialTotalIncludesEstimatesOnlyFromItsKnownPart() throws {
        let unknownEstimate = try protein([try entry(.unknown, estimated: true), try entry(.measured(5))])
        XCTAssertEqual(unknownEstimate.knownAmount, 5)
        XCTAssertEqual(unknownEstimate.incompleteContributions, 1)
        XCTAssertFalse(unknownEstimate.includesEstimates, "the estimated entry adds nothing known")

        let knownEstimate = try protein([try entry(.measured(5), estimated: true), try entry(.bounded)])
        XCTAssertEqual(knownEstimate.knownAmount, 5)
        XCTAssertEqual(knownEstimate.incompleteContributions, 1)
        XCTAssertTrue(knownEstimate.includesEstimates)

        let both = try protein([try entry(.unknown, estimated: true), try entry(.augmented(2)), try entry(.measured(3))])
        XCTAssertEqual(both.knownAmount, 5)
        XCTAssertTrue(both.includesEstimates, "the augmented value is in the known part")
    }

    /// Complete totals read the same under the v6 rule and v8: every contribution added a known amount.
    func testACompleteTotalIsUnchangedFromTheV6Rule() throws {
        let kinds: [Protein] = [.measured(4), .augmented(3)]
        for first in kinds { for second in kinds { for firstEstimated in [false, true] { for secondEstimated in [false, true] {
            let contributions = [try entry(first, estimated: firstEstimated), try entry(second, estimated: secondEstimated)]
            let total = try protein(contributions)
            XCTAssertEqual(total.incompleteContributions, 0)
            XCTAssertEqual(total.includesEstimates, v6Flag(contributions))
        } } } }
    }

    /// R3: inside a recipe a component marks the recipe's part only when it adds a known amount.
    func testARecipeComponentMarksTheRecipeOnlyWithAKnownAmount() throws {
        let share = try PositiveQuantity(value: 0.5, unit: .count)
        let unknownEstimate = FoodIntakeContribution.recipe(components: [try entry(.unknown, estimated: true), try entry(.measured(10))],
                                                            share: share)
        let partial = try protein([unknownEstimate])
        XCTAssertEqual(partial.knownAmount, 5)
        XCTAssertEqual(partial.incompleteContributions, 1)
        XCTAssertFalse(partial.includesEstimates)

        let knownEstimate = FoodIntakeContribution.recipe(components: [try entry(.measured(10), estimated: true), try entry(.unknown)],
                                                          share: share)
        XCTAssertTrue(try protein([knownEstimate]).includesEstimates)

        let nothingKnown = FoodIntakeContribution.recipe(components: [try entry(.bounded, estimated: true)], share: share)
        let none = try protein([nothingKnown, try entry(.measured(1))])
        XCTAssertEqual(none.knownAmount, 1)
        XCTAssertFalse(none.includesEstimates, "a recipe part with nothing known never marks the day")
    }

    /// R4: an overflow never includes estimates, in a day or inside a recipe.
    func testAnOverflowNeverIncludesEstimates() throws {
        let huge = try entry(.augmented(Double.greatestFiniteMagnitude), estimated: true, grams: Double.greatestFiniteMagnitude)
        let day = try protein([try entry(.measured(5), estimated: true), huge])
        XCTAssertTrue(day.overflowed); XCTAssertNil(day.knownAmount); XCTAssertFalse(day.includesEstimates)
        let recipe = FoodIntakeContribution.recipe(components: [try entry(.measured(5), estimated: true), huge],
                                                   share: try PositiveQuantity(value: 1, unit: .count))
        let inRecipe = try protein([recipe])
        XCTAssertTrue(inRecipe.overflowed); XCTAssertFalse(inRecipe.includesEstimates)
    }

    /// The v8 consequence over every combination of up to three synthetic entries, with and without a
    /// recipe around them: including estimates implies a known amount.
    func testIncludingEstimatesAlwaysImpliesAKnownAmount() throws {
        let kinds: [Protein] = [.measured(4), .augmented(3), .bounded, .unknown, .absent]
        var options: [FoodIntakeContribution] = []
        for kind in kinds { for estimated in [false, true] { options.append(try entry(kind, estimated: estimated)) } }
        options.append(try entry(.measured(4), estimated: true, basis: .unknown))
        let share = try PositiveQuantity(value: 2, unit: .count)
        var checked = 0
        for a in options { for b in options { for c in options {
            for contributions in [[a, b, c], [a, .recipe(components: [b, c], share: share)]] {
                for total in FoodIntakeSummary(contributions: contributions).totals where total.includesEstimates {
                    XCTAssertNotNil(total.knownAmount)
                }
                checked += 1
            }
        } } }
        XCTAssertEqual(checked, 2 * options.count * options.count * options.count)
    }

    /// The v6 flag for plain (non-recipe) contributions, as `food-intake-summary-v6` computed it: an
    /// estimated quantity counted once the value scaled and the key was present, known or not.
    private func v6Flag(_ contributions: [FoodIntakeContribution]) -> Bool {
        contributions.contains { contribution in
            guard FoodIntakeSummary.scale(quantity: contribution.quantity, basis: contribution.basis) != nil,
                  let value = contribution.nutrients?.entries.first(where: { $0.key == .protein })?.value else { return false }
            if contribution.quantityIsEstimate { return true }
            switch value {
            case .measured: return NutrientDerivation.isCalculated(value)
            case .augmented: return true
            case .bounded, .unknown: return false
            }
        }
    }
}

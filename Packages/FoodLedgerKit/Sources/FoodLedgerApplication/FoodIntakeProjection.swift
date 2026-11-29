import Foundation
import FoodLedgerDomain

public enum FoodIntakeProjectionError: Error { case competingVersions, unsupportedMixture, missingReference }

public struct FoodIntakeLogRow: Sendable {
    public let logItemID: LogItemID
    public let logItemVersionID: LogItemVersionID
    public let occurredAt: Date
    public let name: String
    public let quantity: PositiveQuantity
    public let sourceIDs: [String]
    public let totals: [FoodIntakeTotal]
    /// When the entry was removed (the removing version's creation time); nil for current entries.
    /// In memory only; nothing new is persisted.
    public let removedAt: Date?
    /// Energy for the amount when the source states it only as an upper bound ("less than"):
    /// shown as a bound on the Food Log row, never as an exact amount or zero. The day total
    /// still counts it as incomplete, as before.
    public var energyUpperBound: FoodEnergyUpperBound? = nil
    /// The entry is plain water (`PlainWaterReference.isPlainWater`). Its own `totals` keep the
    /// reference's exact zeros; the day summary leaves them out (`food-intake-summary-v6`, #304).
    public var isPlainWater: Bool = false
    /// The amount as entered (the count of a count entry), for the amount line "3 pieces · about
    /// 150 g" (count-portion-estimate-v1). Defaults to the edible quantity.
    public var enteredAmount: PositiveQuantity? = nil
    /// How the amount was obtained, derived from the stored records (C7). Never stored.
    public var quantityMethod: FoodQuantityMethod = .direct
    /// Whether the entry was counted in servings (pasted label or source serving).
    public var amountIsServings: Bool = false
    /// A logged recipe (recipes v1): its recipe version, binding and components. Nil otherwise.
    public var recipe: FoodIntakeRecipeRow? = nil

    /// The D14 food item predicate (`FoodIntakeContribution.countsAsFoodItem`) over this row.
    public var countsAsFoodItem: Bool {
        FoodIntakeContribution.countsAsFoodItem(isPlainWater: isPlainWater, recipeComponentsPlainWater: recipe?.components.map(\.isPlainWater))
    }
}

/// The recipe facts of a recipe row. `quantity` on the row is the share as a count.
public struct FoodIntakeRecipeRow: Sendable {
    public let recipeVersion: RecipeVersion
    public let binding: RecipeLogBinding
    /// One row per component, in the binding's order: its batch amount as logged, and totals of
    /// its contribution at the share eaten.
    public let components: [FoodIntakeLogRow]
}

/// An energy upper bound scaled to the amount eaten, with whether the stored value is calculated.
public struct FoodEnergyUpperBound: Equatable, Sendable {
    public let kcal: Double
    public let closed: Bool
    public let isCalculated: Bool
    public init(kcal: Double, closed: Bool, isCalculated: Bool) {
        self.kcal = kcal; self.closed = closed; self.isCalculated = isCalculated
    }

    /// The bound for one contribution: a bounded energy value with an upper end and no lower end,
    /// on a basis the quantity scales against. Nil for anything else.
    public static func of(_ contribution: FoodIntakeContribution) -> FoodEnergyUpperBound? {
        guard let entry = contribution.nutrients?.entries.first(where: { $0.key == .energyConsumed }),
              case let .bounded(bounds) = entry.value, bounds.lower == nil, let upper = bounds.upper,
              // "Less than 0" admits no amount: shown as unknown, never as a bound or zero.
              upper > 0 || bounds.upperClosed,
              let scale = FoodIntakeSummary.scale(quantity: contribution.quantity, basis: contribution.basis) else { return nil }
        let kcal = upper * scale
        guard kcal.isFinite else { return nil }
        return FoodEnergyUpperBound(kcal: kcal, closed: bounds.upperClosed, isCalculated: NutrientDerivation.isCalculated(entry.value))
    }
}

public struct FoodIntakeProjection: Sendable {
    public let summary: FoodIntakeSummary
    public let rows: [FoodIntakeLogRow]
    public let removedRows: [FoodIntakeLogRow]

    /// `recipes` names logged recipes; a day holding a recipe entry needs them (missing reference
    /// otherwise). Recipe components are never entries: each counts once, inside its recipe.
    public init(records: LedgerMutation, reportingDate: String, recipes: RecipeMutation = RecipeMutation()) throws {
        let superseded = Set(records.logItemVersions.compactMap(\.supersedesLogItemVersionID))
        let components = RecipeComponentExclusion.componentLogItemIDs(records.logItemVersions)
        let heads = records.logItemVersions.filter { !superseded.contains($0.logItemVersionID) && !components.contains($0.logItemID) }
        let grouped = Dictionary(grouping: heads, by: \.logItemID)
        guard grouped.values.allSatisfy({ !$0.contains(where: { $0.reportingDate.value == reportingDate }) || $0.count == 1 }) else { throw FoodIntakeProjectionError.competingVersions }
        let current = heads.filter { $0.reportingDate.value == reportingDate }
            .sorted { $0.occurredAt == $1.occurredAt ? $0.logItemID.rawValue < $1.logItemID.rawValue : $0.occurredAt < $1.occurredAt }
        var contributions: [FoodIntakeContribution] = []
        var rows: [FoodIntakeLogRow] = []
        var removedRows: [FoodIntakeLogRow] = []
        for head in current {
            let log: LogItemVersion
            let removed: Bool
            if case let .removed(reference) = head.composition {
                guard let original = records.logItemVersions.first(where: { $0.logItemVersionID == reference }) else {
                    throw FoodIntakeProjectionError.missingReference
                }
                try head.validateRemovalTransition(predecessor: original)
                log = original; removed = true
            } else { log = head; removed = false }
            if case .mixture = log.composition {
                let recipeRow = try Self.recipeRow(log, head: head, removed: removed, records: records, recipes: recipes)
                if !removed { contributions.append(recipeRow.contribution) }
                if removed { removedRows.append(recipeRow.row) } else { rows.append(recipeRow.row) }
                continue
            }
            let entry = try Self.productRow(log, head: head, removed: removed, records: records)
            if !removed { contributions.append(entry.contribution) }
            if removed { removedRows.append(entry.row) } else { rows.append(entry.row) }
        }
        summary = FoodIntakeSummary(contributions: contributions)
        self.rows = rows
        self.removedRows = removedRows
    }

    /// One product entry: its row (own totals) and its day contribution (plain water flagged).
    static func productRow(_ log: LogItemVersion, head: LogItemVersion, removed: Bool,
                           records: LedgerMutation) throws -> (row: FoodIntakeLogRow, contribution: FoodIntakeContribution) {
        guard case let .product(productID) = log.composition else { throw FoodIntakeProjectionError.unsupportedMixture }
        guard let product = records.productVersions.first(where: { $0.productVersionID == productID }) else {
            throw FoodIntakeProjectionError.missingReference
        }
        let version = records.resolutionVersions.first { $0.resolutionVersionID == log.effectiveResolutionVersionID }
        let resolution = version.flatMap { version in records.resolutions.first { $0.resolutionID == version.resolutionID } }
        let conversion = log.quantityConversionVersionID.flatMap { id in
            records.quantityConversions.first { $0.quantityConversionVersionID == id }
        }
        // count-portion-estimate-v1 (C6): one estimate rule over the stored records
        // (`food-intake-summary-v6`).
        let contribution = FoodIntakeContribution(quantity: log.edibleQuantity, basis: resolution?.basis ?? .unknown, nutrients: version?.nutrients,
                                                  quantityIsEstimate: FoodQuantityEstimate.isEstimate(log, conversion: conversion))
        let isPlainWater = version.map(PlainWaterReference.isPlainWater) ?? false
        let sources = Set((version?.nutrients.entries ?? []).flatMap { $0.value.provenance }.map { $0.sourceID.value })
        let entered = FoodConfirmationService.lastEnteredAmount(log, conversion: conversion)
        let row = FoodIntakeLogRow(logItemID: log.logItemID, logItemVersionID: head.logItemVersionID, occurredAt: log.occurredAt,
                                     name: product.name.value, quantity: log.edibleQuantity, sourceIDs: sources.sorted(),
                                     totals: FoodIntakeSummary(contributions: [contribution]).totals,
                                     removedAt: removed ? head.createdAt : nil,
                                     energyUpperBound: FoodEnergyUpperBound.of(contribution),
                                     isPlainWater: isPlainWater,
                                     enteredAmount: try? PositiveQuantity(value: entered.value, unit: entered.unit),
                                     quantityMethod: FoodQuantityMethod.of(log, conversion: conversion),
                                     amountIsServings: FoodAmountServings.isServings(enteredUnit: entered.unit, conversion: conversion,
                                         sourceID: Self.sourceID(version, records: records), basis: resolution?.basis))
        return (row, FoodIntakeContribution(quantity: contribution.quantity, basis: contribution.basis, nutrients: contribution.nutrients,
                                            quantityIsEstimate: contribution.quantityIsEstimate, isPlainWater: isPlainWater))
    }

    /// One logged recipe (recipes v1 section 5): one row whose totals are the interval-preserving
    /// sum of its components at the share, and one day contribution. A mixture without a recipe
    /// binding is not a recipe and fails as before (`unsupportedMixture`).
    static func recipeRow(_ log: LogItemVersion, head: LogItemVersion, removed: Bool, records: LedgerMutation,
                          recipes: RecipeMutation) throws -> (row: FoodIntakeLogRow, contribution: FoodIntakeContribution) {
        guard case let .mixture(componentIDs) = log.composition else { throw FoodIntakeProjectionError.unsupportedMixture }
        let versions = Dictionary(records.logItemVersions.map { ($0.logItemVersionID, $0) }, uniquingKeysWith: { first, _ in first })
        let bindings = Dictionary(records.recipeLogBindings.map { ($0.mixtureLogItemVersionID, $0) }, uniquingKeysWith: { first, _ in first })
        guard let binding = RecipeComponentExclusion.binding(for: log, versions: versions, bindings: bindings),
              binding.components.map(\.componentLogItemVersionID) == componentIDs else {
            throw FoodIntakeProjectionError.unsupportedMixture
        }
        guard let recipe = recipes.recipeVersions.first(where: { $0.recipeVersionID == binding.recipeVersionID }) else {
            throw FoodIntakeProjectionError.missingReference
        }
        let share = log.edibleQuantity
        var parts: [FoodIntakeContribution] = []
        var componentRows: [FoodIntakeLogRow] = []
        for id in componentIDs {
            guard let component = versions[id] else { throw FoodIntakeProjectionError.missingReference }
            let entry = try productRow(component, head: component, removed: false, records: records)
            parts.append(entry.contribution)
            var row = entry.row
            // The component's own "less than" energy bound, scaled by the share like its values.
            let bound = row.energyUpperBound.flatMap { bound -> FoodEnergyUpperBound? in
                let kcal = bound.kcal * share.value
                return kcal.isFinite ? FoodEnergyUpperBound(kcal: kcal, closed: bound.closed, isCalculated: bound.isCalculated) : nil
            }
            row = FoodIntakeLogRow(logItemID: row.logItemID, logItemVersionID: row.logItemVersionID, occurredAt: row.occurredAt,
                                   name: row.name, quantity: row.quantity, sourceIDs: row.sourceIDs,
                                   // The single-entry rule, as on a plain water product row: a plain water
                                   // ingredient's own row shows its exact zeros (D11). Only the recipe's sum
                                   // leaves them out, as the day total does for plain water entries.
                                   totals: FoodIntakeSummary(contributions: [.recipe(components: [Self.singleEntry(entry.contribution)],
                                                                                     share: share)]).totals,
                                   removedAt: nil, energyUpperBound: bound, isPlainWater: row.isPlainWater, enteredAmount: row.enteredAmount,
                                   quantityMethod: row.quantityMethod, amountIsServings: row.amountIsServings)
            componentRows.append(row)
        }
        let contribution = FoodIntakeContribution.recipe(components: parts, share: share)
        // A recipe of plain water only is not a food item (D14): its own row shows what a plain water
        // row shows, the reference's exact zeros, by the single-entry rule. The day contribution is
        // unchanged, so totals and the plain water total are as before.
        let ownTotals = contribution.countsAsFoodItem ? contribution
            : FoodIntakeContribution.recipe(components: parts.map(Self.singleEntry), share: share)
        var row = FoodIntakeLogRow(logItemID: log.logItemID, logItemVersionID: head.logItemVersionID, occurredAt: log.occurredAt,
                                   name: recipe.name.value, quantity: share, sourceIDs: Array(Set(componentRows.flatMap(\.sourceIDs))).sorted(),
                                   totals: FoodIntakeSummary(contributions: [ownTotals]).totals,
                                   removedAt: removed ? head.createdAt : nil, energyUpperBound: Self.recipeEnergyUpperBound(componentRows),
                                   enteredAmount: share)
        row.recipe = FoodIntakeRecipeRow(recipeVersion: recipe, binding: binding, components: componentRows)
        return (row, contribution)
    }

    /// The contribution without the day aggregation's plain water flag, for one entry's own totals.
    static func singleEntry(_ contribution: FoodIntakeContribution) -> FoodIntakeContribution {
        FoodIntakeContribution(quantity: contribution.quantity, basis: contribution.basis, nutrients: contribution.nutrients,
                               quantityIsEstimate: contribution.quantityIsEstimate)
    }

    /// The recipe's energy as an upper bound, the rule ordinary entries follow: when no component
    /// leaves energy unknown and at least one states only an upper bound, the bound is the known
    /// energies plus the bounds (interval addition); a plain water ingredient's energy is its exact zero. Closed only when every bound is; calculated
    /// when any bound is. Nil otherwise, so a recipe never shows a bound it cannot support.
    static func recipeEnergyUpperBound(_ components: [FoodIntakeLogRow]) -> FoodEnergyUpperBound? {
        var kcal = 0.0, closed = true, calculated = false, bounded = false
        for component in components {
            if let bound = component.energyUpperBound {
                kcal += bound.kcal; closed = closed && bound.closed; calculated = calculated || bound.isCalculated; bounded = true
            } else if let energy = component.totals.first(where: { $0.key == .energyConsumed }), energy.incompleteContributions == 0,
                      let known = energy.knownAmount {
                kcal += known
            } else { return nil }
        }
        guard bounded, kcal.isFinite else { return nil }
        return FoodEnergyUpperBound(kcal: kcal, closed: closed, isCalculated: calculated)
    }

    /// Whether any head on the date (current or removed) is a mixture: the food daily export keeps
    /// blocking such a day until its recipe version (phase 4), exactly as it blocks a mixture today.
    public static func holdsMixtureEntry(records: LedgerMutation, reportingDate: String) -> Bool {
        let superseded = Set(records.logItemVersions.compactMap(\.supersedesLogItemVersionID))
        let components = RecipeComponentExclusion.componentLogItemIDs(records.logItemVersions)
        return records.logItemVersions.contains { head in
            guard !superseded.contains(head.logItemVersionID), !components.contains(head.logItemID),
                  head.reportingDate.value == reportingDate else { return false }
            if case .mixture = head.composition { return true }
            if case let .removed(reference) = head.composition,
               let original = records.logItemVersions.first(where: { $0.logItemVersionID == reference }),
               case .mixture = original.composition { return true }
            return false
        }
    }

    /// The source ID of the entry's nutrition release, for the shared servings predicate.
    /// The decision candidate's release, as Recent and the saved entry read it: the selected
    /// decision of the effective resolution, else its first decision.
    static func sourceID(_ version: NutritionResolutionVersion?, records: LedgerMutation) -> String? {
        guard let version, let release = decisionCandidateReleaseID(version, records: records) else { return nil }
        return records.sourceReleases.first { $0.sourceReleaseID == release }?.sourceID.value
    }

    public static func decisionCandidateReleaseID(_ version: NutritionResolutionVersion, records: LedgerMutation) -> ExternalIdentifier? {
        let decision = records.candidateDecisions.first { version.decisionIDs.contains($0.candidateDecisionID) && $0.outcome == .selected }
            ?? records.candidateDecisions.first { version.decisionIDs.contains($0.candidateDecisionID) }
        return decision?.candidate.sourceReleaseID
    }
}

/// Completed local days preceding an injected instant. An unreadable day has no
/// summary; an empty day has a summary with zero entries and unknown nutrients.
public struct FoodIntakeDayPreview: Sendable {
    public let date: Date
    public let summary: FoodIntakeSummary?

    public static func pastWeek(records: LedgerMutation, now: Date, calendar: Calendar,
                                recipes: RecipeMutation = RecipeMutation()) -> [Self] {
        let today = calendar.startOfDay(for: now)
        return (1...7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let projection = try? FoodIntakeProjection(records: records, reportingDate: FoodReportingDay.key(for: day, calendar: calendar),
                                                       recipes: recipes)
            return Self(date: day, summary: projection?.summary)
        }
    }
}

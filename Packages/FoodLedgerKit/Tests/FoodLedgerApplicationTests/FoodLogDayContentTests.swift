import Foundation
import FoodLedgerApplication
import FoodLedgerDomain
import XCTest

final class FoodLogDayContentTests: XCTestCase {
    private typealias F = FoodLogFixtures

    private func content(_ logs: [LogItemVersion], estimates: Set<LogItemID> = []) throws -> FoodLogDayContent {
        var records = try F.records()
        records.logItemVersions = logs
        let projection = try FoodIntakeProjection(records: records, reportingDate: F.day)
        return FoodLogDayContent(projection: projection, reportingDate: F.day, estimates: estimates)
    }

    func testStripHasFiveNutrientsWithFibreAndNeverWater() throws {
        let day = try content([F.log(800, version: 801, product: 13, resolution: 15)])
        XCTAssertEqual(FoodLogDayContent.stripKeys, [.energyConsumed, .protein, .carbohydrates, .fatTotal, .fiber])
        XCTAssertEqual(FoodLogDayContent.entryFlagKeys, [.energyConsumed, .protein, .carbohydrates, .fatTotal],
                       "per-entry flags stay F3 (#288)")
        XCTAssertEqual(try XCTUnwrap(day.totals).map(\.key), FoodLogDayContent.stripKeys)
        XCTAssertFalse(FoodLogDayContent.stripKeys.contains(.water))
    }

    func testKnownMinimumWhenOneEntryLacksANutrientAndUnknownWhenNoneHasIt() throws {
        let day = try content([
            F.log(800, version: 801, product: 13, resolution: 15, occurredAt: F.date),
            F.log(810, version: 811, occurredAt: F.date.addingTimeInterval(60))
        ])
        let totals = try XCTUnwrap(day.totals)
        let fat = try XCTUnwrap(totals.first { $0.key == .fatTotal })
        XCTAssertEqual(fat.knownAmount, 7.5)
        XCTAssertEqual(fat.incompleteContributions, 1, "a known minimum")
        let protein = try XCTUnwrap(totals.first { $0.key == .protein })
        XCTAssertEqual(protein.knownAmount, 30)
        XCTAssertEqual(protein.incompleteContributions, 0)

        let unknownFat = try content([F.log(810, version: 811)])
        XCTAssertNil(try XCTUnwrap(unknownFat.totals).first { $0.key == .fatTotal }?.knownAmount, "unknown, never zero")
    }

    /// #288 (F10): fibre is a strip total with the same known-minimum and unknown rules.
    func testFibreIsAKnownMinimumWhenOneEntryLacksItAndUnknownWhenNoneHasIt() throws {
        let day = try content([
            F.log(800, version: 801, product: 13, resolution: 15, occurredAt: F.date),
            F.log(810, version: 811, occurredAt: F.date.addingTimeInterval(60))
        ])
        let fibre = try XCTUnwrap(day.totals?.first { $0.key == .fiber })
        XCTAssertEqual(fibre.knownAmount, 15)
        XCTAssertEqual(fibre.incompleteContributions, 1, "a known minimum")

        let complete = try XCTUnwrap(try content([F.log(800, version: 801, product: 13, resolution: 15)]).totals?.first { $0.key == .fiber })
        XCTAssertEqual(complete.knownAmount, 15)
        XCTAssertEqual(complete.incompleteContributions, 0)

        let unknown = try XCTUnwrap(try content([F.log(810, version: 811)]).totals?.first { $0.key == .fiber })
        XCTAssertNil(unknown.knownAmount, "unknown, never 0 g")
        XCTAssertEqual(unknown.incompleteContributions, 1)
    }

    /// #373 (F12): parts of fat are their own day totals with the strip's rules; none is derived
    /// from fat or from another part, and the strip itself keeps its five columns.
    func testFatDetailsAreStatedTotalsWithKnownMinimumAndUnknown() throws {
        XCTAssertEqual(FoodLogDayContent.fatDetailKeys, [.fatSaturated, .fatMonounsaturated, .fatPolyunsaturated])
        XCTAssertFalse(FoodLogDayContent.stripKeys.contains { FoodLogDayContent.fatDetailKeys.contains($0) })

        let complete = try content([F.log(800, version: 801, product: 13, resolution: 15)])
        let details = try XCTUnwrap(complete.fatDetails)
        XCTAssertEqual(details.map(\.key), FoodLogDayContent.fatDetailKeys)
        XCTAssertEqual(details[0].knownAmount, 3)
        XCTAssertEqual(details[0].incompleteContributions, 0)
        XCTAssertEqual(details[1].knownAmount, 2.25)
        XCTAssertNil(details[2].knownAmount, "polyunsaturated fat not stated: unknown, never 0 g and never fat minus the rest")
        XCTAssertEqual(details[2].incompleteContributions, 1)

        let partial = try XCTUnwrap(try content([
            F.log(800, version: 801, product: 13, resolution: 15, occurredAt: F.date),
            F.log(810, version: 811, occurredAt: F.date.addingTimeInterval(60))
        ]).fatDetails)
        XCTAssertEqual(partial[0].knownAmount, 3)
        XCTAssertEqual(partial[0].incompleteContributions, 1, "a known minimum")

        let unknown = try XCTUnwrap(try content([F.log(810, version: 811)]).fatDetails)
        XCTAssertTrue(unknown.allSatisfy { $0.knownAmount == nil }, "unknown, never zero")
    }

    func testEmptyDayHasNoTotals() throws {
        let day = try content([])
        XCTAssertNil(day.totals)
        XCTAssertNil(day.fatDetails)
        XCTAssertTrue(day.entries.isEmpty)
        XCTAssertTrue(day.removed.isEmpty)
    }

    func testRemovedOnlyDayHasNoTotalsAndListsRemovedRowsWithRemovalTime() throws {
        let removedAt = F.date.addingTimeInterval(3600)
        let day = try content([
            F.log(800, version: 801),
            F.log(800, version: 802, ordinal: 2, supersedes: 801, removed: 801, createdAt: removedAt)
        ])
        XCTAssertNil(day.totals)
        XCTAssertTrue(day.entries.isEmpty)
        XCTAssertEqual(day.removed.count, 1)
        XCTAssertEqual(day.removed.first?.removedAt, removedAt)
        XCTAssertEqual(day.removed.first?.name, "Fixture food")
    }

    func testRemovedRowsAreListedButExcludedFromTotals() throws {
        let day = try content([
            F.log(800, version: 801, product: 13, resolution: 15),
            F.log(810, version: 811),
            F.log(810, version: 812, ordinal: 2, supersedes: 811, removed: 811)
        ])
        XCTAssertEqual(day.entries.map(\.name), ["Oats"])
        XCTAssertEqual(day.removed.map(\.name), ["Fixture food"])
        XCTAssertEqual(try XCTUnwrap(day.totals).first { $0.key == .protein }?.knownAmount, 15)
    }

    func testPerEntryUnknownKeysEstimateAndEnergy() throws {
        let estimateID: LogItemID = try F.id(810, LogItemTag.self)
        let day = try content([
            F.log(800, version: 801, product: 13, resolution: 15),
            F.log(810, version: 811, occurredAt: F.date.addingTimeInterval(60)),
            F.log(820, version: 821, unit: .millilitres, occurredAt: F.date.addingTimeInterval(120))
        ], estimates: [estimateID])
        XCTAssertEqual(day.entries[0].unknownKeys, [])
        XCTAssertEqual(day.entries[0].energyKcal, 300)
        XCTAssertFalse(day.entries[0].isEstimate)
        XCTAssertEqual(day.entries[1].unknownKeys, [.fatTotal])
        XCTAssertTrue(day.entries[1].isEstimate)
        // mL against per 100 g cannot be scaled: every strip nutrient is unknown, energy included.
        XCTAssertEqual(day.entries[2].unknownKeys, FoodLogDayContent.entryFlagKeys)
        XCTAssertFalse(day.entries.contains { $0.unknownKeys.contains(.fiber) }, "fibre is never a per-entry flag (F10)")
        XCTAssertNil(day.entries[2].energyKcal)
        let energy = try XCTUnwrap(day.totals?.first { $0.key == .energyConsumed })
        XCTAssertEqual(energy.incompleteContributions, 1)
    }

    func testEntriesOrderByTimeThenLogItemID() throws {
        let day = try content([
            F.log(820, version: 821, occurredAt: F.date),
            F.log(800, version: 801, product: 13, resolution: 15, occurredAt: F.date.addingTimeInterval(60)),
            F.log(810, version: 811, occurredAt: F.date)
        ])
        XCTAssertEqual(day.entries.map(\.logItemID.rawValue), [
            try F.id(810, LogItemTag.self).rawValue, try F.id(820, LogItemTag.self).rawValue, try F.id(800, LogItemTag.self).rawValue
        ])
    }

    /// Review fix 2: an estimated weight labels the row even when the saved decisions do not.
    func testEstimatedWeightLabelsTheRowOnce() throws {
        let declaration = try EdibleWeightDeclaration(basis: .estimated, total: PositiveQuantity(value: 150, unit: .grams), originalInput: nil)
        let estimateID: LogItemID = try F.id(800, LogItemTag.self)
        let day = try content([F.log(800, version: 801, declaration: declaration)], estimates: [estimateID])
        XCTAssertTrue(day.entries[0].isEstimate)
        XCTAssertTrue(try XCTUnwrap(day.totals).first { $0.key == .protein }?.includesEstimates == true)
        let unflagged = try content([F.log(800, version: 801, declaration: declaration)])
        XCTAssertTrue(unflagged.entries[0].isEstimate, "the contribution alone raises the flag")
    }
}

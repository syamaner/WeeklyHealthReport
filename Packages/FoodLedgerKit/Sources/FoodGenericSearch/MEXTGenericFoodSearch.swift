import CryptoKit
import Foundation
import FoodLedgerApplication
import FoodLedgerDomain

public enum MEXTSearchError: Error, Equatable { case missingCorpus, hashMismatch, invalidCorpus }

/// Reviewed Japanese composition records from 日本食品標準成分表（八訂）増補2023年
/// (docs/japan-food-catalogue-v1.md). Retrieval aliases never change source identity or values.
/// Values MEXT prints in brackets are its own estimates (推定値) and keep that label in each
/// value's provenance; trace and undetermined values stay unknown.
///
/// The ranking is the Taiwan catalogue's (`TFDAGenericFoodSearch`), kept as a separate copy so a
/// change to one catalogue's retrieval can never move the other's settled results.
public final class MEXTGenericFoodSearch: GenericFoodSearching, @unchecked Sendable {
    public static let sourceID = "mext-japan"
    public static let matcherVersion = "mext-reviewed-ranking-v1"
    public static let corpusSHA256 = "0453c5a067f242c038bb9e87399f86b3d17d76765555f8b62e6bc77cf5295e37"
    /// The citation MEXT asks applications to show (日本食品標準成分表・資源に関する取組, 食品成分データの利用及び引用について).
    public static let citation = "日本食品標準成分表（八訂）増補2023年から引用"
    private let corpus: MEXTCorpus
    private let release: SourceRelease
    private let ids: any LedgerIDGenerating

    public convenience init(ids: any LedgerIDGenerating) throws {
        guard let url = Bundle.module.url(forResource: "mext-generic-v1", withExtension: "json", subdirectory: "Resources") else {
            throw MEXTSearchError.missingCorpus
        }
        try self.init(corpusURL: url, ids: ids)
    }

    public init(corpusURL: URL, ids: any LedgerIDGenerating) throws {
        let data = try Data(contentsOf: corpusURL)
        guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == Self.corpusSHA256 else {
            throw MEXTSearchError.hashMismatch
        }
        corpus = try JSONDecoder().decode(MEXTCorpus.self, from: data)
        guard corpus.schema == "mext-generic-v1", corpus.projectionVersion == "mext-projection-v1",
              corpus.aliasPolicy == "mext-reviewed-names-v1", !corpus.records.isEmpty,
              Set(corpus.records.map(\.id)).count == corpus.records.count,
              corpus.records.allSatisfy({ $0.nutrients.values.allSatisfy { $0.amount.isFinite && $0.amount >= 0 } }),
              // Every projected key must be a ledger nutrient, so none is silently dropped.
              corpus.records.allSatisfy({ $0.nutrients.keys.allSatisfy { NutrientKey(rawValue: $0) != nil } }),
              let date = ISO8601DateFormatter().date(from: corpus.snapshotDate + "T00:00:00Z") else {
            throw MEXTSearchError.invalidCorpus
        }
        release = try SourceRelease(sourceReleaseID: ExternalIdentifier(Self.sourceID + ":projection:\(Self.corpusSHA256)"),
            sourceID: ExternalIdentifier(Self.sourceID), releasedAt: date, artifactHash: SHA256Digest(corpus.workbookSHA256),
            schemaVersion: LedgerText(corpus.schema), pipelineVersion: LedgerText(corpus.projectionVersion + ":" + corpus.aliasPolicy),
            licence: LedgerText("MEXT food composition data, free to use with citation · https://www.mext.go.jp/a_menu/syokuhinseibun/index.htm"),
            attribution: LedgerText("\(Self.citation). 文部科学省 (MEXT), Standard Tables of Food Composition in Japan 2020 (Eighth Revised Edition), Updated and Enlarged 2023, data updated 2026-03-27. Reviewed projection and translations; no MEXT endorsement. https://www.mext.go.jp/a_menu/syokuhinseibun/mext_00001.html"),
            manifestHash: SHA256Digest(Self.corpusSHA256))
        self.ids = ids
    }

    public var recordCount: Int { corpus.records.count }
    /// The adapter's own release, as its routes cite it.
    public var sourceRelease: SourceRelease { release }

    public func search(_ request: GenericFoodSearchRequest) throws -> GenericFoodSearchOutcome {
        let evidence = try request.captureEvidence ?? CaptureEvidence(evidenceID: ids.makeID(EvidenceTag.self),
            kind: .genericSearch, capturedAt: request.capturedAt, locale: request.locale,
            captureMethod: LedgerText("typed_generic_food_search"), captureMethodVersion: LedgerText(Self.matcherVersion),
            originalPayload: .text(request.text))
        let retained = [evidence] + request.additionalEvidence
        guard Set(retained.map(\.evidenceID)).count == retained.count else { throw FoodLedgerValidationError.duplicateValue("search evidence") }
        func miss() -> GenericFoodSearchOutcome {
            .noResult(GenericFoodNoResultRoute(evidence: evidence, additionalEvidence: request.additionalEvidence))
        }
        let parsed = request.parsedQuery
        guard request.interpretation.allowsDiscovery,
              Set(parsed.attributes.keys).isSubset(of: ["preparation", "sweetening", "preservation", "fat_descriptor"]) else { return miss() }
        // Broad raw/cooked states are checked against source metadata. Cooking methods
        // and every other descriptor remain lexical requirements, never silently dropped.
        let words = GenericFoodSearchTerms.tokens([request.retrievalText, parsed.attributes["sweetening"],
            parsed.attributes["preservation"], parsed.attributes["fat_descriptor"]].compactMap { $0 }.joined(separator: " "))
        let terms = words.subtracting(["raw", "uncooked", "cooked"])
        guard !terms.isEmpty else { return miss() }
        let ranked = try corpus.records.compactMap { record -> (MEXTRecord, Double, Bool)? in
            let identity = try Self.identity(record)
            guard Self.accepts(request.identity, identity: identity),
                  FoodPreparationDiscoveryPolicy.accepts(requested: request.identity.preparation, actual: identity.preparation,
                    sourceName: record.name, query: parsed) else { return nil }
            let forms = GenericFoodSearchTerms.tokens(record.name).intersection(["frozen", "dried", "salted"])
            // Match one reviewed name at a time, not a bag assembled from unrelated synonyms.
            let names = record.aliases.map { GenericFoodSearchTerms.tokens($0).subtracting(["raw", "uncooked", "cooked"]) }
            let matches = names.filter { !($0.isEmpty) && terms.isSubset(of: $0) }
            // An exact reviewed name can express the form in Japanese or romanisation.
            // Partial matches still need the explicit English form qualifier.
            guard forms.isSubset(of: words) || matches.contains(terms) else { return nil }
            guard let best = matches.min(by: { $0.count < $1.count }) else { return nil }
            return (record, Double(terms.count) / Double(best.count), terms == best)
        }.sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            return a.0.id < b.0.id
        }.prefix(10)
        guard !ranked.isEmpty else { return miss() }
        let matches = try ranked.map { record, score, exact in
            GenericFoodMatch(candidate: try candidate(record, score: score, evidenceIDs: retained.map(\.evidenceID)), isExactName: exact)
        }
        let first = matches[0].candidate.candidate
        return .confirmation(GenericFoodConfirmationRoute(confirmation: try PopulatedFoodConfirmation(
            evidence: retained, sourceReleases: [release], candidates: matches.map(\.candidate),
            expectedIdentity: first.identity, expectedEdibleQuantity: .unknown), matches: matches))
    }

    private func candidate(_ record: MEXTRecord, score: Double, evidenceIDs: [EvidenceID]) throws -> PopulatedFoodCandidate {
        let recordID = try ExternalIdentifier("mext:" + record.id)
        let nutrients = try NutrientSet(entries: NutrientKey.allCases.map { key in
            guard let value = record.nutrients[key.rawValue] else { return try NutrientEntry(key: key, value: .unknown(.notDeclared)) }
            guard value.unit == key.canonicalUnit.rawValue else { throw MEXTSearchError.invalidCorpus }
            let original = try SourceExactNutrientValue(amount: value.amount, unit: LedgerText(value.unit), basis: .per100Grams)
            let provenance = try NutrientProvenance(sourceKind: .genericCompositionDataset,
                sourceID: release.sourceID, sourceReleaseID: release.sourceReleaseID, recordID: recordID,
                responseHash: SHA256Digest(corpus.sheetXMLSHA256),
                manifestReference: LedgerText("\(corpus.sheet)!\(value.sourceColumn)\(value.sourceRow);food=\(record.id);field=\(value.sourceField);literal=\(value.literal);mext_estimate=\(value.estimated);projection=\(Self.corpusSHA256)"))
            return try NutrientEntry(key: key, value: .augmented(ExactNutrientValue(amount: value.amount,
                unit: key.canonicalUnit, sourceValue: .exact(original), provenance: [provenance])))
        })
        let identity = try Self.identity(record)
        let stateLabel = identity.preparation.kind == .raw && !record.name.lowercased().contains("raw") ? ", raw" : ""
        let estimated = NutrientKey.allCases.filter { record.nutrients[$0.rawValue]?.estimated == true }
        var notes = ["Japan composition estimate. Review variety, ingredients and preparation; this is not an exact vendor, restaurant or packaged-product recipe.",
                     "Source food: \(record.sourceName)" + (record.notes.isEmpty ? "." : ". \(record.notes)"),
                     "Per 100 g edible portion. Energy is MEXT's kcal; carbohydrate is 炭水化物 (by difference, including fibre). Trace and undetermined values, sugars and saturated fat remain unknown; serving weights remain unknown."]
        if !estimated.isEmpty {
            let names = estimated.map { $0.rawValue.replacingOccurrences(of: "_", with: " ") }.joined(separator: ", ")
            notes.append("MEXT's own estimates (推定値, printed in brackets in the source): \(names).")
        }
        return try PopulatedFoodCandidate(candidate: ProviderNeutralCandidate(sourceReleaseID: release.sourceReleaseID,
            recordID: recordID, identity: identity,
            edibleQuantity: .known(PositiveQuantity(value: 100, unit: .grams), conversionVersionID: nil),
            nutrients: nutrients, evidenceIDs: evidenceIDs,
            matchMetadata: CandidateMatchMetadata(methodVersion: LedgerText(Self.matcherVersion), score: score,
                materialDifferences: try notes.map { try LedgerText($0) }, libraryAliases: [])),
            name: LedgerText(record.name + stateLabel + " · " + record.sourceName),
            variant: LedgerText("MEXT · Japan composition estimate · per 100 g edible portion"), itemClass: .food, packFacts: PackFacts())
    }

    private static func identity(_ record: MEXTRecord) throws -> DecisiveIdentity {
        guard ["raw", "cooked", "unknown"].contains(record.preparation), let kind = PreparationKind(rawValue: record.preparation) else {
            throw MEXTSearchError.invalidCorpus
        }
        return try DecisiveIdentity(preparation: PreparationState(kind: kind), bone: .unknown, skin: .unknown,
            drained: .unknown, packingMedium: .unknown, fortification: .unknown, servingBasis: .per100Grams)
    }

    private static func accepts(_ query: GenericFoodIdentityQuery, identity: DecisiveIdentity) -> Bool {
        func same<T: Equatable>(_ expected: T?, _ actual: T) -> Bool { expected == nil || expected == actual }
        return same(query.bone, identity.bone) && same(query.skin, identity.skin) && same(query.drained, identity.drained)
            && same(query.packingMedium, identity.packingMedium) && same(query.fortification, identity.fortification)
            && same(query.servingBasis, identity.servingBasis) && query.edibleQuantity == nil
            && query.saltState == nil && query.formulation == nil
    }
}

private struct MEXTCorpus: Decodable {
    let schema, projectionVersion, aliasPolicy, snapshotDate, workbookSHA256, sheet, sheetXMLSHA256: String
    let records: [MEXTRecord]
}
private struct MEXTRecord: Decodable {
    let id, name, sourceName, notes, preparation: String
    let aliases: [String]
    let nutrients: [String: MEXTNutrient]
}
private struct MEXTNutrient: Decodable {
    let amount: Double
    let unit, sourceField, sourceColumn, literal: String
    let sourceRow: Int
    let estimated: Bool
}

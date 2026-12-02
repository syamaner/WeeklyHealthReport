import Foundation
import FoodLedgerApplication
import FoodLedgerDomain

/// A synthetic Japanese label photo entry (docs/label-photo-ai-japan-v1.md): one 100g当たり column
/// with the five mandatory rows, a printed 0 for 飽和脂肪酸, a 糖質 row read but not stored, salt
/// only (sodium converts under `salt_to_sodium_v1`) and a printed serving line 1袋(45g). Nothing
/// here was read from a photo or a model.
enum LabelPhotoJapanFixtures {
    typealias J = LabelPhotoJapanManifest
    typealias M = LabelPhotoManifest
    static let imageBytes = Data("synthetic prepared Japanese label photo bytes, never a real photo".utf8)
    static let wireText = #"{"declined":false,"decline_reasons":[],"language":"ja","serving_size_text":"1袋(45g)","servings_per_pack_text":"unknown","headers":[],"rows":[],"estimate_statement":{"scope":"none","rows":[]}}"#
    static let capturedAt = Date(timeIntervalSince1970: 1_700_001_000)
    static let hex64 = String(repeating: "cd", count: 32)

    static func sha(_ data: Data) throws -> String { try LedgerFixtures.digester.sha256(data).value }
    static func imageSHA() throws -> String { try sha(imageBytes) }

    static func cell(_ row: String, _ nutrient: String, _ label: String, _ printed: String, _ decimal: String, _ unit: String,
                     parent: String? = nil, comparator: String = "=") -> PastedLabelManifest.Candidate.Cell {
        PastedLabelManifest.Candidate.Cell(rowID: row, parentRowID: parent, nutrient: nutrient, printedLabel: label, headerID: "h1",
            basis: "per_100g", printedText: printed, comparator: comparator, decimalText: decimal, unit: unit, canonicalUnit: unit,
            servingConversion: "not_applicable")
    }

    static let baseCells = [
        cell("energy_kcal", "energy_kcal", "エネルギー", "２５０ｋｃａｌ", "250", "kcal"),
        cell("protein", "protein", "たんぱく質", "5.2g", "5.2", "g"),
        cell("fat", "fat", "脂質", "10.1g", "10.1", "g"),
        cell("saturates", "saturates", "飽和脂肪酸", "0g", "0", "g", parent: "fat"),
        cell("carbohydrate", "carbohydrate", "炭水化物", "34.6g", "34.6", "g"),
        cell("row_6", "unrecognised", "糖質", "30.1g", "30.1", "g", parent: "carbohydrate"),
        cell("salt", "salt", "食塩相当量", "0.6g", "0.6", "g"),
    ]

    /// The same table printed per 1袋(45g) instead of per 100 g.
    static var perServingCells: [PastedLabelManifest.Candidate.Cell] {
        baseCells.map { cell in
            PastedLabelManifest.Candidate.Cell(rowID: cell.rowID, parentRowID: cell.parentRowID, nutrient: cell.nutrient,
                printedLabel: cell.printedLabel, headerID: cell.headerID, basis: "per_serving", printedText: cell.printedText,
                comparator: cell.comparator, decimalText: cell.decimalText, unit: cell.unit, canonicalUnit: cell.canonicalUnit,
                servingConversion: "45g")
        }
    }

    /// Per 100 g with a printed serving line 1袋(45g); or, with `perServing`, the mapping's output for
    /// a 1袋(45g)当たり column with no serving line: the serving size is the header's printed weight,
    /// recorded as such (`serving_size_from_header: h1`), and no separate serving record is supplied.
    static func candidate(cells: [PastedLabelManifest.Candidate.Cell] = baseCells, perServing: Bool = false,
                          servingsPerPackNotRead: Bool = false) throws -> PastedLabelManifest.Candidate {
        var warnings = ["not_stored_row: row_6"]
        if perServing { warnings.append(J.servingSizeFromHeaderPrefix + "h1") }
        if servingsPerPackNotRead { warnings.append(J.servingsPerPackNotReadPrefix + "'1袋に2～3食分'") }
        return PastedLabelManifest.Candidate(route: "C", inputSHA256: try imageSHA(), declined: false, declineReasons: [], wouldMarkReady: true,
            language: "ja", servingSize: perServing ? .init(printedText: "1袋(45g)当たり", decimalText: "45", unit: "g", canonicalUnit: "g")
                                                    : .init(printedText: "1袋(45g)", decimalText: "45", unit: "g", canonicalUnit: "g"),
            servingsPerPack: nil,
            headers: [perServing ? .init(headerID: "h1", printedText: "1袋(45g)当たり", basis: "per_serving", servingConversion: "45g")
                                 : .init(headerID: "h1", printedText: "100g当たり", basis: "per_100g", servingConversion: nil)],
            cells: perServing ? perServingCells : cells, warnings: warnings)
    }

    /// The mapping's structured read details for the same fixture options.
    static func details(perServing: Bool = false, servingsPerPackNotRead: Bool = false,
                        unread: [J.UnreadCell] = []) -> J.ReadDetails {
        J.ReadDetails(unreadCells: unread, unreadServingsPerPack: servingsPerPackNotRead ? "1袋に2～3食分" : nil,
                      servingSizeFromHeader: perServing ? "h1" : nil)
    }

    static let sodium = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
        sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.6", operandUnit: "g_salt", factorText: "2.5",
        intermediateText: "240.000000", storedText: "240.0")

    static let region = M.Region(x: "0.1", y: "0.2", w: "0.05", h: "0.03")

    /// Every cell and the serving line found, except protein (not found).
    static func locations(_ candidate: PastedLabelManifest.Candidate, details: J.ReadDetails = .empty,
                          overriding: [String: LabelPhotoAttention.Location] = [:]) -> M.Locations {
        var items = candidate.cells.map { M.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
        if candidate.servingSize != nil { items.append("serving_size") }
        if candidate.servingsPerPack != nil || details.unreadServingsPerPack != nil { items.append("servings_per_pack") }
        let defaults: [String: LabelPhotoAttention.Location] = ["protein@h1": .notFound]
        let records = items.map { item -> M.Location in
            let status = overriding[item] ?? defaults[item] ?? .found
            return M.Location(item: item, status: status, region: status == .found ? region : nil)
        }
        return M.Locations(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: ["ja-JP", "en-US"], records: records)
    }

    static func request() -> M.Request {
        M.Request(model: "google/gemini-4-argon", endpoint: "google-vertex/us", reasoningLimit: 500, maxOutputTokens: 2_400,
                  instructionVersion: J.instructionVersion, instructionSHA256: hex64, wireSchemaVersion: J.wireSchemaVersion,
                  wireSchemaSHA256: hex64,
                  catalogueCheck: .init(at: 1_700_000_500_000, slug: "google/gemini-4-argon", endpoint: "google-vertex/us",
                                        inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002",
                                        completionPrice: "0.00001"))
    }

    static func response(wire: String = wireText) throws -> M.Response {
        M.Response(model: "google/gemini-4-argon", provider: "Google", generationID: "gen-synthetic-ja-0001", finishReason: "stop", attempts: 1,
                   usage: .init(promptTokens: 2_300, completionTokens: 700, reasoningTokens: nil, costUSD: "0.0112"),
                   requestedAt: 1_700_000_600_000, completedAt: 1_700_000_610_000, wireText: wire, wireSHA256: try sha(Data(wire.utf8)))
    }

    static func image() throws -> M.Image {
        .init(sha256: try imageSHA(), byteCount: imageBytes.count, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8")
    }

    /// The manifest with its attention computed from its own locations and resolved (checked unless overridden).
    static func manifest(candidate: PastedLabelManifest.Candidate? = nil, locations: M.Locations? = nil,
                         corrections: [PastedLabelManifest.Correction] = [],
                         resolutions: [String: LabelPhotoAttention.Resolution] = [:], attention: [J.Attention]? = nil,
                         conversions: [PastedLabelManifest.Conversion] = [sodium], checksFailed: [M.FailedCheck] = [],
                         estimate: J.EstimateStatement = .none, request: M.Request? = nil,
                         servingBasis: ResolutionBasis = .per100Grams, details: J.ReadDetails = .empty,
                         enteredConversions: [PastedLabelManifest.Conversion] = [], correctionItems: [String]? = nil) throws -> J {
        // By default each correction binds the cell it names, the unread cell of its nutrient, or its line.
        let bindings = correctionItems ?? corrections.map { correction in
            if let row = correction.rowID { return M.cellItem(rowID: row, headerID: correction.headerID) }
            if let unread = details.unreadCells.first(where: { $0.headerID == correction.headerID
                && ($0.nutrient == correction.nutrient || ($0.nutrient == "salt" && correction.nutrient == "sodium")) }) {
                return unread.item
            }
            return correction.nutrient
        }
        let candidate = try candidate ?? self.candidate()
        let locations = locations ?? self.locations(candidate, details: details)
        func build(_ attention: [J.Attention]) throws -> J {
            J(image: try image(), request: request ?? self.request(), response: try response(),
              identityMapping: try .init(fortificationAnswer: .no, servingBasis: servingBasis), candidate: candidate, locations: locations,
              storedHeaderID: "h1", conversions: conversions, flagsShown: [], checksFailed: checksFailed, corrections: corrections,
              attention: attention, estimateStatement: estimate, enteredConversions: enteredConversions, readDetails: details,
              correctionItems: bindings, name: "Synthetic rice crackers", brand: "Synthetic Seika")
        }
        if let attention { return try build(attention) }
        let findings = try LabelPhotoJapanSource.attention(try build([]))
        return try build(findings.items.map { J.Attention(item: $0.id, reasons: $0.reasons, resolution: resolutions[$0.id] ?? .checked,
                                                          at: 1_700_000_900_000) })
    }

    static func input(_ manifest: J, attachment: AttachmentDescriptor? = nil) throws -> PopulatedFoodConfirmation {
        try LabelPhotoJapanSource.confirmation(manifest: manifest, imageEvidenceID: LedgerFixtures.id(9_301, EvidenceTag.self),
            manifestEvidenceID: LedgerFixtures.id(9_300, EvidenceTag.self), attachment: attachment, capturedAt: capturedAt,
            locale: LedgerText("ja_JP"), encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
            conversions: GoldenPastedLabelConversions())
    }

    static func verify(_ input: PopulatedFoodConfirmation) -> Bool {
        LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
                                    conversions: GoldenPastedLabelConversions())
    }

    /// The input with the manifest evidence's text replaced and every hash rebound to it, so only a
    /// content rule can refuse it (the v1 fixture's rebinding, with the Japan pipeline).
    static func rebound(_ input: PopulatedFoodConfirmation, manifest: J) throws -> PopulatedFoodConfirmation {
        let data = try LedgerFixtures.encoder.encode(manifest)
        let hash = try LedgerFixtures.digester.sha256(data)
        let old = input.evidence[0], image = input.evidence[1], release = input.sourceReleases[0]
        let evidence = try CaptureEvidence(evidenceID: old.evidenceID, kind: old.kind, capturedAt: old.capturedAt, locale: old.locale,
            captureMethod: old.captureMethod, captureMethodVersion: old.captureMethodVersion,
            originalPayload: .text(LedgerText(String(decoding: data, as: UTF8.self))), byteHash: hash)
        let newRelease = try SourceRelease(sourceReleaseID: ExternalIdentifier("label-photo-ai:" + hash.value), sourceID: release.sourceID,
            releasedAt: release.releasedAt, artifactHash: release.artifactHash, schemaVersion: release.schemaVersion,
            pipelineVersion: LedgerText(LabelPhotoJapanSource.pipeline(manifest)), licence: release.licence, attribution: release.attribution,
            manifestHash: hash)
        let source = input.candidates[0]
        let neutral = try ProviderNeutralCandidate(sourceReleaseID: newRelease.sourceReleaseID,
            recordID: ExternalIdentifier("label-photo-ai:" + hash.value + "#header=" + manifest.storedHeaderID),
            identity: source.candidate.identity, edibleQuantity: source.candidate.edibleQuantity,
            nutrients: try LabelPhotoFixtures.relink(source.candidate.nutrients, release: newRelease.sourceReleaseID, hash: hash),
            evidenceIDs: source.candidate.evidenceIDs)
        let candidate = try PopulatedFoodCandidate(candidate: neutral, name: source.name, brand: source.brand, itemClass: source.itemClass)
        return try PopulatedFoodConfirmation(evidence: [evidence, image], sourceReleases: [newRelease], candidates: [candidate],
            expectedIdentity: neutral.identity, expectedEdibleQuantity: neutral.edibleQuantity)
    }

    static func value(_ input: PopulatedFoodConfirmation, _ key: NutrientKey) -> NutrientValue? {
        input.candidates[0].candidate.nutrients.entries.first { $0.key == key }?.value
    }
}

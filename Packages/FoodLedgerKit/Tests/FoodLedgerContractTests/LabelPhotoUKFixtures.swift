import Foundation
import FoodLedgerApplication
import FoodLedgerDomain

/// A synthetic UK English label photo entry (docs/label-photo-ai-uk-v1.md): a `Per 100g` column with
/// the mandatory rows (no kJ row, so energy is kcal only), a printed 0 for saturates, a `<0.5g` sugars
/// bound, a `Trace` fibre row kept as not declared, salt only (sodium converts under
/// `salt_to_sodium_v1`) and a printed serving line `30g`. With `prepared`, an as-prepared per 100
/// column `h0` is printed before it. Nothing here was read from a photo, a model or Open Food Facts.
enum LabelPhotoUKFixtures {
    typealias UK = LabelPhotoUKManifest
    typealias M = LabelPhotoManifest
    static let imageBytes = Data("synthetic prepared UK label photo bytes, never a real photo".utf8)
    /// The answer the candidate was mapped from: its headers with their states and a row for every
    /// read or not-declared cell.
    static func wireText(prepared: Bool = false, preparedState: String = "as_prepared", soldState: String = "as_sold",
                         intake: String? = nil, soldText: String = "Per 100g", madeText: String = "Per 100g as prepared") -> String {
        func value(_ header: String, _ text: String, _ declared: String = "value") -> String {
            #"{"header_id":"\#(header)","printed_text":"\#(text)","declared":"\#(declared)"}"#
        }
        func row(_ label: String, _ nutrient: String, _ values: [String], parent: String = "none") -> String {
            #"{"printed_label":"\#(label)","nutrient":"\#(nutrient)","parent_nutrient":"\#(parent)","values":[\#(values.joined(separator: ","))]}"#
        }
        let made = #"{"header_id":"h0","printed_text":"\#(madeText)","basis":"per_100g","state":"\#(preparedState)"}"#
        let sold = #"{"header_id":"h1","printed_text":"\#(soldText)","basis":"per_100g","state":"\#(soldState)"}"#
        let ri = intake.map { #"{"header_id":"h3","printed_text":"\#($0)","basis":"reference_intake","state":"unstated"}"# }
        let rows = [
            row("Energy", "energy_kcal", (prepared ? [value("h0", "48kcal")] : []) + [value("h1", "250kcal")]),
            row("Fat", "fat", (prepared ? [value("h0", "1.0g")] : []) + [value("h1", "10.1g")]),
            row("of which saturates", "saturates", [value("h1", "0g")], parent: "fat"),
            row("Carbohydrate", "carbohydrate", [value("h1", "34.6g")]),
            row("of which sugars", "sugars", [value("h1", "<0.5g", "bound")], parent: "carbohydrate"),
            row("Fibre", "fibre", [value("h1", "Trace", "not_declared")]),
            row("Protein", "protein", [value("h1", "5.2g")]),
            row("Salt", "salt", [value("h1", "0.6g")]),
        ]
        let headers = (prepared ? [made] : []) + [sold] + (ri.map { [$0] } ?? [])
        return #"{"declined":false,"decline_reasons":[],"language":"en","serving_size_text":"30g","servings_per_pack_text":"unknown","headers":[\#(headers.joined(separator: ","))],"rows":[\#(rows.joined(separator: ","))]}"#
    }
    static let capturedAt = Date(timeIntervalSince1970: 1_700_001_000)
    static let hex64 = String(repeating: "ab", count: 32)

    static func sha(_ data: Data) throws -> String { try LedgerFixtures.digester.sha256(data).value }
    static func imageSHA() throws -> String { try sha(imageBytes) }

    static func cell(_ row: String, _ nutrient: String, _ label: String, _ printed: String, _ decimal: String, _ unit: String,
                     header: String = "h1", parent: String? = nil, comparator: String = "=") -> PastedLabelManifest.Candidate.Cell {
        PastedLabelManifest.Candidate.Cell(rowID: row, parentRowID: parent, nutrient: nutrient, printedLabel: label, headerID: header,
            basis: "per_100g", printedText: printed, comparator: comparator, decimalText: decimal, unit: unit, canonicalUnit: unit,
            servingConversion: "not_applicable")
    }

    static let baseCells = [
        cell("energy_kcal", "energy_kcal", "Energy", "250kcal", "250", "kcal"),
        cell("fat", "fat", "Fat", "10.1g", "10.1", "g"),
        cell("saturates", "saturates", "of which saturates", "0g", "0", "g", parent: "fat"),
        cell("carbohydrate", "carbohydrate", "Carbohydrate", "34.6g", "34.6", "g"),
        cell("sugars", "sugars", "of which sugars", "<0.5g", "0.5", "g", parent: "carbohydrate", comparator: "<"),
        cell("protein", "protein", "Protein", "5.2g", "5.2", "g"),
        cell("salt", "salt", "Salt", "0.6g", "0.6", "g"),
    ]

    static var preparedCells: [PastedLabelManifest.Candidate.Cell] {
        [cell("energy_kcal", "energy_kcal", "Energy", "48kcal", "48", "kcal", header: "h0"), cell("fat", "fat", "Fat", "1.0g", "1.0", "g", header: "h0")]
    }

    static func candidate(prepared: Bool = false, intake: String? = nil, soldText: String = "Per 100g",
                          madeText: String = "Per 100g as prepared") throws -> PastedLabelManifest.Candidate {
        let sold = PastedLabelManifest.Candidate.Header(headerID: "h1", printedText: soldText, basis: "per_100g", servingConversion: nil)
        let made = PastedLabelManifest.Candidate.Header(headerID: "h0", printedText: madeText, basis: "per_100g", servingConversion: nil)
        return PastedLabelManifest.Candidate(route: "C", inputSHA256: try imageSHA(), declined: false, declineReasons: [], wouldMarkReady: true,
            language: "en", servingSize: .init(printedText: "30g", decimalText: "30", unit: "g", canonicalUnit: "g"), servingsPerPack: nil,
            headers: (prepared ? [made, sold] : [sold])
                + (intake.map { [.init(headerID: "h3", printedText: $0, basis: "reference_intake", servingConversion: nil)] } ?? []), cells: prepared ? preparedCells + baseCells : baseCells, warnings: [])
    }

    static func details(prepared: Bool = false, intake: Bool = false) -> UK.ReadDetails {
        UK.ReadDetails(unreadCells: [], notDeclaredCells: [.init(rowID: "fibre", headerID: "h1", nutrient: "fibre", printedLabel: "Fibre", printedValue: "Trace")],
                       unreadServingsPerPack: nil,
                       headerStates: (prepared ? [.init(headerID: "h0", state: "as_prepared")] : []) + [.init(headerID: "h1", state: "as_sold")]
                           + (intake ? [.init(headerID: "h3", state: "unstated")] : []))
    }

    static let sodium = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1", ruleVersion: "pasted-label-conversions-v1",
        sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.6", operandUnit: "g_salt", factorText: "2.5",
        intermediateText: "240.000000", storedText: "240.0")

    static let region = M.Region(x: "0.1", y: "0.2", w: "0.05", h: "0.03")

    static func locations(_ candidate: PastedLabelManifest.Candidate) -> M.Locations {
        var items = candidate.cells.map { M.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
        if candidate.servingSize != nil { items.append("serving_size") }
        return M.Locations(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: UK.locatorLanguages,
                           records: items.map { M.Location(item: $0, status: .found, region: region) })
    }

    static func request() -> M.Request {
        let route = LabelPhotoRoute.v3Global
        return M.Request(model: route.model, endpoint: route.endpoint, reasoningLimit: 500, maxOutputTokens: route.maxOutputTokens,
                         instructionVersion: UK.instructionVersion, instructionSHA256: hex64, wireSchemaVersion: UK.wireSchemaVersion,
                         wireSchemaSHA256: hex64,
                         catalogueCheck: .init(at: 1_700_000_500_000, slug: route.model, endpoint: route.endpoint,
                                               inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000004",
                                               completionPrice: "0.00002"))
    }

    static func response(wireText: String = wireText()) throws -> M.Response {
        M.Response(model: "google/gemini-4-argon", provider: "Google", generationID: "gen-synthetic-uk-0001", finishReason: "stop", attempts: 1,
                   usage: .init(promptTokens: 2_300, completionTokens: 700, reasoningTokens: nil, costUSD: "0.0232"),
                   requestedAt: 1_700_000_600_000, completedAt: 1_700_000_610_000, wireText: wireText, wireSHA256: try sha(Data(wireText.utf8)))
    }

    static func image() throws -> M.Image {
        .init(sha256: try imageSHA(), byteCount: imageBytes.count, pixelWidth: 1_200, pixelHeight: 900, jpegQuality: "0.8")
    }

    /// The manifest with its attention computed from its own locations, each item checked.
    static func manifest(prepared: Bool = false, storedHeaderID: String = "h1", details: UK.ReadDetails? = nil,
                         conversions: [PastedLabelManifest.Conversion] = [sodium],
                         servingBasis: ResolutionBasis = .per100Grams, wireText: String? = nil, intake: String? = nil,
                         soldText: String = "Per 100g", madeText: String = "Per 100g as prepared") throws -> UK {
        let candidate = try candidate(prepared: prepared, intake: intake, soldText: soldText, madeText: madeText)
        let wireText = wireText ?? self.wireText(prepared: prepared, intake: intake, soldText: soldText, madeText: madeText)
        let details = details ?? self.details(prepared: prepared, intake: intake != nil)
        func build(_ attention: [UK.Attention]) throws -> UK {
            UK(image: try image(), request: request(), response: try response(wireText: wireText),
               identityMapping: try .init(fortificationAnswer: .no, servingBasis: servingBasis), candidate: candidate,
               locations: locations(candidate), storedHeaderID: storedHeaderID, conversions: conversions, flagsShown: [], checksFailed: [],
               corrections: [], attention: attention, readDetails: details, correctionItems: [], name: "Synthetic oat biscuits",
               brand: "Synthetic Bakery")
        }
        let findings = try LabelPhotoUKSource.attention(try build([]))
        return try build(findings.items.map { UK.Attention(item: $0.id, reasons: $0.reasons, resolution: .checked, at: 1_700_000_900_000) })
    }

    static func input(_ manifest: LabelPhotoUKEvidenceManifest) throws -> PopulatedFoodConfirmation {
        try LabelPhotoUKSource.confirmation(evidenceManifest: manifest, imageEvidenceID: LedgerFixtures.id(9_601, EvidenceTag.self),
            manifestEvidenceID: LedgerFixtures.id(9_600, EvidenceTag.self), attachment: nil, capturedAt: capturedAt,
            locale: LedgerText("en_GB"), encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
            conversions: GoldenPastedLabelConversions())
    }

    static func input(_ manifest: UK) throws -> PopulatedFoodConfirmation { try input(.v1(manifest)) }

    static func verify(_ input: PopulatedFoodConfirmation) -> Bool {
        LabelSourceAdmission.verify(input, candidate: input.candidates[0], encoder: LedgerFixtures.encoder, digester: LedgerFixtures.digester,
                                    conversions: GoldenPastedLabelConversions(), replay: UncalledJapanReplay())
    }

    static func value(_ input: PopulatedFoodConfirmation, _ key: NutrientKey) -> NutrientValue? {
        input.candidates[0].candidate.nutrients.entries.first { $0.key == key }?.value
    }
}

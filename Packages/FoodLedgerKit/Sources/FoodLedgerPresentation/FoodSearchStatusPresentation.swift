import FoodLedgerApplication
import FoodLedgerDomain

/// Native display copy from accepted orchestration facts, never inferred provider activity.
public struct FoodSearchStatusPresentation: Equatable, Sendable {
    public let title: String
    public let summary: String
    public let details: [String]
    public let isSearching: Bool

    public init(reports: [FoodSearchStageReport], pending: FoodSearchStage?, stopped: Bool, services: FoodSearchServiceAvailability? = nil,
                configuredStages: [FoodSearchStage] = [.local, .onlineDatabase, .gemini]) {
        let count = reports.flatMap(\.addedCandidateIDs).count
        let online = reports.filter { $0.stage != .local }.flatMap(\.addedCandidateIDs).count
        let matches = "\(count) \(count == 1 ? "match" : "matches")"
        isSearching = pending != nil && !stopped
        if stopped {
            title = "Search stopped"
            summary = "\(matches) kept"
        } else if let pending {
            switch pending {
            case .local: title = "Searching on-device foods…"
            case .onlineDatabase: title = "Searching Open Food Facts…"
            case .gemini: title = "Checking web nutrition with Gemini…"
            }
            summary = count == 0 ? "Looking for a match" : "\(matches) ready to choose"
        } else {
            title = "Search finished"
            if let failed = reports.last(where: { $0.failure != nil }), let failure = failed.failure {
                summary = "\(Self.name(failed.stage)): \(Self.failureLabel(failure)) · \(matches) kept"
            } else if let last = reports.last, last.stage != .local, last.addedCandidateIDs.isEmpty {
                summary = "\(matches) · " + (last.hasSourceLinks || last.sourceReviewFailure != nil
                    ? "Web nutrition not verified" : "No extra matches from \(Self.name(last.stage))")
            } else {
                summary = matches + (online > 0 ? " · \(online) added online" : " · on device")
            }
        }
        // Omit providers that are not composed, while always retaining actual
        // activity/failures if a caller supplies historical reports.
        details = [FoodSearchStage.local, .onlineDatabase, .gemini].filter { stage in
            configuredStages.contains(stage) || pending == stage || reports.contains { $0.stage == stage }
        }.map { stage in
            let result: String
            if pending == stage && !stopped { result = "Searching" }
            else if let report = reports.first(where: { $0.stage == stage }) {
                if let failure = report.failure {
                    result = Self.failureLabel(failure)
                } else if report.addedCandidateIDs.isEmpty {
                    if let failure = report.sourceReviewFailure {
                        switch failure {
                        case .unsupportedSource: result = "Source found; website not supported"
                        case .invalidContent: result = "Source nutrition could not be verified"
                        case .unavailable: result = "Source page unavailable"
                        case .timedOut: result = "Source check timed out"
                        case .quotaExceeded: result = "Source check limit reached"
                        }
                    } else { result = report.hasSourceLinks ? "Source links found; no verified nutrition added" : "No extra matches" }
                } else {
                    let count = report.addedCandidateIDs.count
                    result = "\(count) \(stage == .local ? "" : "new ")\(count == 1 ? "match" : "matches")"
                }
            } else if stopped { result = pending == stage ? "Stopped" : "Not searched" }
            else if let services, stage != .local {
                let access = stage == .gemini ? services.gemini : services.onlineDatabase
                switch access {
                case .disabled: result = "Off"
                case .unavailable: result = stage == .gemini ? "Key needs validation" : "Unavailable"
                case .ready: result = "Not searched"
                }
            } else { result = "Not searched" }
            return "\(Self.name(stage)): \(result)"
        }
    }

    public static func failureLabel(_ failure: FoodSearchEnrichmentError) -> String {
        switch failure {
        case .credentialRejected: "Key needs validation"
        case .quotaExceeded: "Usage limit reached"
        case .permissionDenied: "Access unavailable"
        case .timedOut: "Search timed out"
        case .connectionFailed: "Connection failed"
        case .requestRejected: "Request rejected"
        case .invalidResponse: "Response could not be read"
        case .invalidQuery: "Search terms not accepted"
        case .unavailable: "Unavailable"
        }
    }

    public static func recoveryMessage(_ failure: FoodSearchEnrichmentError, stage: FoodSearchStage) -> String {
        let service = name(stage)
        switch failure {
        case .timedOut: return "\(service) timed out. You can search again."
        case .connectionFailed: return "\(service) could not connect. Check your connection and search again."
        case .unavailable: return "\(service) could not complete the search. You can try again."
        case .credentialRejected: return "\(service) rejected the API key. Revalidate it in Settings."
        case .permissionDenied: return "\(service) refused access. Check your provider permissions."
        case .quotaExceeded: return "\(service) reached a usage limit. Check your provider quota before searching again."
        case .requestRejected: return "\(service) rejected the request or model. Check provider availability before searching again."
        case .invalidResponse: return "\(service) returned a response the app could not read. No nutrition was added from it."
        case .invalidQuery: return "\(service) did not accept these search terms. Review the description."
        }
    }

    public static func isRetryable(_ failure: FoodSearchEnrichmentError) -> Bool {
        switch failure {
        case .timedOut, .connectionFailed, .unavailable: true
        default: false
        }
    }

    public static func name(_ stage: FoodSearchStage) -> String {
        switch stage { case .local: "On-device foods"; case .onlineDatabase: "Open Food Facts"; case .gemini: "Gemini" }
    }
}

/// Only material selection cautions belong in a compact result row.
public enum FoodSearchResultText {
    /// "UK reference · cooked · 248 kcal for 150 g", formatted from structured application facts.
    public static func summaryLine(_ summary: FoodSearchResultSummary) -> String {
        var parts = [family(summary.family)]
        if summary.preparation != .unknown, summary.preparation != .named { parts.append(preparation(summary.preparation)) }
        switch summary.energy {
        case let .forAmount(kcal, quantity):
            parts.append("\(FoodDisplayNumber.kcal(Double(kcal))) kcal for \(FoodDisplayNumber.quantity(quantity.value, unit: quantity.unit == .millilitres ? "mL" : "g"))")
        case let .basisOnly(basis):
            let label = basisLabel(basis) + (summary.family == .packagedProduct ? " on label" : "")
            // Stated energy per 100 g or per 100 mL (#308); unknown shows the basis alone, never 0.
            if let kcal = summary.basisEnergyKcal {
                parts.append("\(FoodDisplayNumber.kcal(Double(kcal))) kcal \(label)")
            } else {
                parts.append(label)
            }
        }
        return parts.joined(separator: " · ")
    }

    /// Confirm's source line names the source with the search row's words ("US reference"),
    /// so one food never has two source names (#308). A generic estimate stays labelled as an
    /// estimate; a source outside the closed families keeps the plain "Generic food estimate".
    public static func confirmSourceName(family: FoodSearchResultSummary.SourceFamily, isGenericEstimate: Bool) -> String? {
        guard isGenericEstimate else { return nil }
        if family == .otherSource { return "Generic food estimate" }
        return "\(self.family(family)) · estimate"
    }
    /// The spoken form of a "·"-joined source line: VoiceOver reads "French reference, estimate".
    public static func spokenSourceLine(_ line: String) -> String {
        line.replacingOccurrences(of: " · ", with: ", ")
    }
    /// Import v1 section 6, A1 item 5: a Your food database entry whose known values come from more
    /// than one release says so on Confirm.
    public static let mixedSources = "Nutrients from more than one source"

    /// The per-nutrient sources behind Confirm's details for a Your food database entry, or nil for
    /// any other candidate or a single-source entry. Automatic matches are named as such (decision 9).
    public static func databaseNutrientSources(_ candidate: PopulatedFoodCandidate, releases: [SourceRelease]) -> [String]? {
        guard FoodSearchResultSummary.family(candidate: candidate.candidate, releases: releases) == .yourFoodDatabase else { return nil }
        let known = candidate.candidate.nutrients.entries.filter { !$0.value.provenance.isEmpty }
        guard Set(known.flatMap { $0.value.provenance.map(\.sourceReleaseID) }).count > 1 else { return nil }
        return known.map { entry in
            let kind = entry.value.provenance.first?.sourceKind
            let source = switch kind {
            case .manualDeclaration?: "your label"
            case .exactProductDataset?: "Open Food Facts product, automatic match"
            case .genericCompositionDataset?: "generic food, automatic match"
            case .approvedEstimate?: "estimate you approved"
            default: "other source"
            }
            return "\(FoodLogText.label(entry.key)): \(source)"
        }
    }

    /// Import v2 (owner decision 3, 13 November 2026) and #490: the Confirm line for a Your food
    /// database entry or a barcode (Open Food Facts) product whose resolved values were scaled from a
    /// per-serving panel, one per serving size; empty for any other candidate. `nutrients` are the
    /// values Confirm shows (a correction or a reopened entry's, when present), so a value the user
    /// replaced no longer counts.
    public static func scaledServingNotes(_ candidate: PopulatedFoodCandidate, nutrients: NutrientSet? = nil,
                                          releases: [SourceRelease]) -> [String] {
        let family = FoodSearchResultSummary.family(candidate: candidate.candidate, releases: releases)
        guard family == .yourFoodDatabase || family == .packagedProduct else { return [] }
        return PersonalFoodDatabaseCandidateBuilder.scaledServings((nutrients ?? candidate.candidate.nutrients).entries)
            .map(OpenFoodFactsServingText.databaseEntryNote)
    }

    /// A search row's title. A record referenced by a Your food database entry and offered as its
    /// own row reads "Generic: <name>" (import v1 section 5); every other row is its name.
    public static func rowTitle(_ match: GenericFoodMatch) -> String {
        match.personalDatabase?.isGenericReference == true ? "Generic: \(match.candidate.name.value)" : match.candidate.name.value
    }
    public static func family(_ family: FoodSearchResultSummary.SourceFamily) -> String {
        switch family {
        case .ukReference: "UK reference"
        case .usReference: "US reference"
        case .taiwanReference: "Taiwan reference"
        case .japanReference: "Japan reference"
        case .frenchReference: "French reference"
        case .packagedProduct: "Packaged product"
        case .webSource: "Web source"
        case .yourFoods: "Your foods"
        case .yourFoodDatabase: "Your food database"
        case .otherSource: "Other source"
        }
    }
    public static func preparation(_ kind: PreparationKind) -> String {
        switch kind {
        case .asSold: "as sold"
        case .raw: "raw"
        case .cooked: "cooked"
        case .reheated: "reheated"
        case .named: "as described"
        case .unknown: "preparation not stated"
        }
    }
    /// Chip label for the preparation constraint, capitalised as a control label ("Cooked").
    public static func preparationChip(_ kind: PreparationKind?) -> String {
        guard let kind else { return "Any preparation" }
        let text = preparation(kind)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    public static func amount(_ quantity: ParsedFoodQuery.Quantity) -> String {
        let unit = quantity.unit.lowercased() == "ml" ? "mL" : quantity.unit == "count" ? FoodAmountNoun.count(quantity.value) : quantity.unit
        return quantity.value.formatted() + " " + unit
    }
    public static func basisLabel(_ basis: ResolutionBasis) -> String {
        switch basis {
        case .per100Grams: "per 100 g"
        case .per100Millilitres: "per 100 mL"
        case let .perServing(quantity): "per serving (\(quantity.value.formatted()) \(FoodAmountNoun.unit(quantity.unit, value: quantity.value)))"
        case let .perUnit(quantity): "per unit (\(quantity.value.formatted()) \(FoodAmountNoun.unit(quantity.unit, value: quantity.value)))"
        case let .named(label, _): "per \(label.value)"
        case .unknown: "basis not specified"
        }
    }
    /// One visible line when the search text was interpreted beyond what was typed
    /// ("100% cacao" searched as chocolate, cocoa-percent-policy-v1).
    public static func interpretationNote(_ query: ParsedFoodQuery?) -> String? {
        query.flatMap(CocoaPercentPolicy.searchedAsNote(query:))
    }

    public static func caution(query: ParsedFoodQuery?, candidate: PopulatedFoodCandidate,
                               requestedPreparation: PreparationKind?, isRecipe: Bool) -> String? {
        if isRecipe { return "Representative recipe · cooked serving weight unknown" }
        guard let query else { return nil }
        var notes: [String] = []
        if let literal = query.attributes["unspecified_percent"] { notes.append("\(literal)% meaning needs review") }
        let requested = Set(GenericFoodRankingPolicy.literalTerms(query.food ?? query.original))
        let actual = Set(GenericFoodRankingPolicy.literalTerms(candidate.name.value))
        if requested.contains("greek"), requested.contains("style") != actual.contains("style") {
            notes.append(actual.contains("style") ? "Greek-style alternative" : "Greek yoghurt alternative")
        }
        if let percent = query.attributes["fat_percent"] {
            if let fat = FoodQueryCandidateAssessment.fatPer100Grams(candidate) {
                notes.append(FoodQueryCandidateAssessment.matchesFat(query: query, candidate: candidate)
                    ? "\(fat.formatted()) g fat / 100 g"
                    : "\(fat.formatted()) g fat / 100 g · requested \(percent)% fat")
            } else { notes.append("Requested \(percent)% fat not verified") }
        }
        if let cocoa = CocoaPercentPolicy.caution(query: query, candidate: candidate) { notes.append(cocoa) }
        if let preparation = requestedPreparation ?? FoodQueryPreparationPolicy.kind(for: query), preparation != .unknown,
           candidate.candidate.identity.preparation.kind == .unknown {
            notes.append("\(preparation.rawValue.capitalized) preparation not verified")
        }
        return notes.isEmpty ? nil : notes.joined(separator: " · ")
    }
}

import Foundation
import FoodLedgerDomain

public enum PastedLabelConfirmationError: Error, Equatable, Sendable {
    /// Name is required (section 2.2).
    case nameMissing
    /// The nutrient has no ledger key, or a printed cell the ledger cannot use as it stands.
    case notCorrectable(String)
    /// The value is not plain decimal text in the nutrient's ledger unit with `=`, `<` or `<=`.
    case invalidValue(String)
    /// The reading's pipeline is not the admitted one for its manifest version (reader v3 8.4.5).
    case pipelineMismatch(String)
    /// The arrangement was not offered on the basis sheet.
    case notOffered(String)
    /// The reading policy's identity mapping is not the one manifests record (identity v1); no
    /// manifest records identity v2 before its contract (#371 P5).
    case identityNotRecordable(String)
    /// The column is not one the person may switch to (docs/confirm-column-choice-v1.md 15.3), or no
    /// column converter is wired.
    case columnNotOffered(String)
}

/// The identity fields the user enters on the label text screen (section 2.2).
public struct PastedLabelDetails: Equatable, Sendable {
    public let name: String
    public let brand: String?
    public let fortification: PastedLabelIdentity.FortificationAnswer
    public init(name: String, brand: String? = nil, fortification: PastedLabelIdentity.FortificationAnswer = .unanswered) {
        self.name = name; self.brand = brand; self.fortification = fortification
    }
}

/// The confirmation builder (sections 2.3, 3.2, 6.1 and 6.5). It maps a usable reading and the
/// user's inputs to a `pasted-nutrition-label-v1` manifest, then to the shared Confirm input
/// through `PastedLabelSource.confirmation`, so the values written are exactly the values save
/// and reopen verify. It never saves: the only save is the user's Log on Confirm.
///
/// - G3 to G6 are flags recorded in `flags_shown`; they never block Log.
/// - Unknown values stay unknown; corrections and entries are explicit user records stamped
///   by the injected clock.
public struct PastedLabelConfirmation: Sendable {
    private let ids: any LedgerIDGenerating
    private let clock: any LedgerClock
    private let encoder: any CanonicalEncoding
    private let digester: any Digesting
    private let conversions: (any PastedLabelConversionChecking)?
    private let policy: PastedLabelReadingPolicy
    private let columnConversions: (any PastedLabelColumnConverting)?

    /// `policy` defaults to `.product`; its launch scope is what new manifests record (#371 P2b seam).
    /// `columnConversions` computes a switched column's conversions (column choice 15.1); without it
    /// no switch is offered.
    public init(ids: any LedgerIDGenerating, clock: any LedgerClock, encoder: any CanonicalEncoding,
                digester: any Digesting, conversions: (any PastedLabelConversionChecking)?, policy: PastedLabelReadingPolicy = .product,
                columnConversions: (any PastedLabelColumnConverting)? = nil) {
        self.ids = ids; self.clock = clock; self.encoder = encoder; self.digester = digester; self.conversions = conversions
        self.policy = policy; self.columnConversions = columnConversions
    }

    /// Whether this builder can switch columns (a converter is wired).
    public var switchesColumns: Bool { columnConversions != nil }

    // MARK: Column choice (docs/confirm-column-choice-v1.md sections 8.4 and 15)

    /// The review of the column the person chose on Confirm, stamped now by the injected clock. The
    /// fixed rule's column again gives the unswitched review (no choice, today's manifest); any other
    /// must be offered (15.3). Flags are the reading's gate flags less those a calculated value of
    /// the new column satisfies, as for a new reading. Basis choice and warnings are kept.
    public func switchColumn(to headerID: String, in review: PastedLabelReview) throws -> PastedLabelReview {
        let reading = review.reading
        let candidate = reading.candidate
        guard let converter = columnConversions else { throw PastedLabelConfirmationError.columnNotOffered(headerID) }
        let starting = PastedLabelSource.fixedRuleHeaderID(candidate)
        let offered = LabelColumnOptions.offeredHeaderIDs(candidate)
        guard offered.contains(headerID) else { throw PastedLabelConfirmationError.columnNotOffered(headerID) }
        let conversions = headerID == starting ? reading.conversions : converter.conversions(for: candidate, headerID: headerID)
        let calculated = Set(conversions.map(\.nutrient))
        let flags = (reading.gate?.flags ?? review.flags).filter { flag in
            guard let nutrient = flag.nutrient, calculated.contains(nutrient) else { return true }
            return !(flag.code == PastedLabelCodes.requiredRowMissing || flag.headerID == headerID)
        }
        guard headerID != starting else {
            return PastedLabelReview(pastedText: review.pastedText, reading: reading, storedHeaderID: headerID, flags: flags,
                                     warningCodes: review.warningCodes, basisChoice: review.basisChoice)
        }
        let choice = LabelColumnChoice(headerID: headerID, offered: offered, at: PastedLabelBasisChoice.milliseconds(clock.now()))
        return PastedLabelReview(pastedText: review.pastedText, reading: reading, storedHeaderID: headerID, flags: flags,
                                 warningCodes: review.warningCodes, basisChoice: review.basisChoice, columnChoice: choice,
                                 columnConversions: conversions)
    }

    // MARK: Corrections and entries

    /// The record for a value the user corrected or entered on Confirm, stamped now. A value
    /// that replaces a recognised cell (printed, or the printed source of a calculated value) is
    /// `corrected` and keeps that cell; a row that was not read is `entered`. `nutrient` is a
    /// reader key (`protein`, `sodium`) or `serving_size`.
    public func correction(_ nutrient: String, value: PastedLabelManifest.Correction.Value,
                           in review: PastedLabelReview) throws -> PastedLabelManifest.Correction {
        let candidate = review.reading.candidate
        let stored = review.storedHeaderID
        if nutrient == PastedLabelManifest.Correction.servingsPerPack {
            // Fillable only when the label prints no servings-per-pack line (G6); never a correction.
            guard candidate.servingsPerPack == nil else { throw PastedLabelConfirmationError.notCorrectable(nutrient) }
            guard value.comparator == "=", value.unit == "count", let count = PastedLabelSource.amount(value.decimalText), count > 0 else {
                throw PastedLabelConfirmationError.invalidValue(nutrient)
            }
            return .init(kind: .entered, nutrient: nutrient, rowID: nil, headerID: stored, recognised: nil, corrected: value, at: clock.now())
        }
        if nutrient == PastedLabelManifest.Correction.servingSize {
            guard value.comparator == "=", ["g", "ml"].contains(value.unit),
                  PastedLabelSource.quantity(value.decimalText, unit: value.unit) != nil else {
                throw PastedLabelConfirmationError.invalidValue(nutrient)
            }
            // Any stored column: per serving it sets the basis (section 6.3); per 100 g or ml it
            // only feeds `pasted-label-serving-v2` servings and never changes a nutrient.
            guard candidate.headers.contains(where: { $0.headerID == stored }) else {
                throw PastedLabelConfirmationError.notCorrectable(nutrient)
            }
            if PastedLabelSource.servingQuantity(candidate.servingSize) != nil, let printed = candidate.servingSize,
               let decimal = printed.decimalText, let unit = printed.unit {
                return .init(kind: .corrected, nutrient: nutrient, rowID: nil, headerID: stored,
                             recognised: .init(printedText: printed.printedText, decimalText: decimal, unit: unit, comparator: "="),
                             corrected: value, at: clock.now())
            }
            return .init(kind: .entered, nutrient: nutrient, rowID: nil, headerID: stored, recognised: nil, corrected: value, at: clock.now())
        }
        guard let key = PastedLabelSource.ledgerKeys[nutrient] else { throw PastedLabelConfirmationError.notCorrectable(nutrient) }
        guard value.unit == key.canonicalUnit.rawValue, ["=", "<", "<="].contains(value.comparator),
              PastedLabelSource.amount(value.decimalText) != nil else {
            throw PastedLabelConfirmationError.invalidValue(nutrient)
        }
        let column = candidate.cells.filter { $0.headerID == stored && $0.basis != "reference_intake" && $0.canonicalUnit != "%" }
        let printed = column.filter { $0.nutrient == nutrient }
        let cell: PastedLabelManifest.Candidate.Cell?
        if !printed.isEmpty {
            // Ambiguous or in another unit: the ledger stores it as unknown, and the value is not
            // a recognised cell the user can correct.
            guard printed.count == 1, printed[0].canonicalUnit == key.canonicalUnit.rawValue else {
                throw PastedLabelConfirmationError.notCorrectable(nutrient)
            }
            cell = printed[0]
        } else if let conversion = review.conversions.first(where: { $0.nutrient == nutrient }) {
            cell = column.first { $0.rowID == conversion.sourceRowID && $0.headerID == conversion.sourceHeaderID }
            guard cell != nil else { throw PastedLabelConfirmationError.notCorrectable(nutrient) }
        } else {
            cell = nil
        }
        guard let cell else {
            return .init(kind: .entered, nutrient: nutrient, rowID: nil, headerID: stored, recognised: nil, corrected: value, at: clock.now())
        }
        return .init(kind: .corrected, nutrient: nutrient, rowID: cell.rowID, headerID: stored,
                     recognised: .init(printedText: cell.printedText, decimalText: cell.decimalText, unit: cell.unit, comparator: cell.comparator),
                     corrected: value, at: clock.now())
    }

    // MARK: Manifest and Confirm input

    /// The flags still shown at Log: the review's flags less any row, cell or serving line the
    /// user has since entered or corrected.
    public static func flagsShown(_ review: PastedLabelReview, corrections: [PastedLabelManifest.Correction]) -> [PastedLabelManifest.Flag] {
        let resolved = Set(corrections.map(\.nutrient))
        return review.flags.filter { flag in
            if let nutrient = flag.nutrient {
                return !(resolved.contains(nutrient) && (flag.headerID == nil || flag.headerID == review.storedHeaderID))
            }
            return !(flag.code == PastedLabelCodes.requiredServingDeclarationMissing && resolved.contains(flag.concerns)
                     && [PastedLabelManifest.Correction.servingSize, PastedLabelManifest.Correction.servingsPerPack].contains(flag.concerns))
        }.map { PastedLabelManifest.Flag(code: $0.code, concerns: $0.concerns) }
    }

    /// The manifest the user is logging, built from the reading as shown, never re-read: v1 for
    /// printed bases, v2 when the user chose them (reader v3 section 8.4.5), v3 when the person
    /// switched columns (column choice 15.2). Each reading's pipeline must be the admitted one for its
    /// manifest version, or nothing is built.
    public func manifest(_ review: PastedLabelReview, details: PastedLabelDetails,
                         corrections: [PastedLabelManifest.Correction], capturedAt: Date? = nil) throws -> PastedLabelEvidenceManifest {
        guard policy.identity.rawValue == PastedLabelIdentity.version else {
            throw PastedLabelConfirmationError.identityNotRecordable(policy.identity.rawValue)
        }
        let name = details.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw PastedLabelConfirmationError.nameMissing }
        let brand = details.brand?.trimmingCharacters(in: .whitespacesAndNewlines)
        let reading = review.reading
        let version = review.columnChoice != nil ? PastedLabelManifestV3.version
            : (review.basisChoice == nil ? PastedLabelManifest.version : PastedLabelManifestV2.version)
        guard PastedLabelSource.admittedPipelines[version]?.contains(reading.pipeline) == true else {
            throw PastedLabelConfirmationError.pipelineMismatch(reading.pipeline)
        }
        func build(_ identity: PastedLabelManifest.IdentityMapping) -> PastedLabelEvidenceManifest {
            let flags = Self.flagsShown(review, corrections: corrections)
            let basisRecords = review.basisChoice.map { choice in
                reading.candidate.headers.filter { $0.basis != "reference_intake" }.map {
                    PastedLabelManifestV2.BasisChoice(headerID: $0.headerID, basis: $0.basis, offered: choice.offered,
                                                      at: capturedAt.map { min(choice.at, PastedLabelBasisChoice.milliseconds($0)) } ?? choice.at)
                }
            }
            if let column = review.columnChoice {
                // Never later than its evidence, as for the basis choice (review of #284).
                let stamped = LabelColumnChoice(headerID: column.headerID, offered: column.offered,
                                                at: capturedAt.map { min(column.at, PastedLabelBasisChoice.milliseconds($0)) } ?? column.at)
                return .v3(PastedLabelManifestV3(pastedText: review.pastedText, pastedTextSHA256: reading.textSHA256,
                    parserVersion: reading.versions.parser, gateVersion: reading.versions.gate,
                    arithmeticVersion: reading.versions.arithmetic, conversionVersion: reading.versions.conversion,
                    labelFormat: reading.format, launchScope: policy.launchScope, identityMapping: identity,
                    candidate: reading.candidate, storedHeaderID: review.storedHeaderID, conversions: review.conversions,
                    flagsShown: flags, corrections: corrections, warningsShown: review.warningCodes, name: name, brand: brand,
                    basisChoices: basisRecords, columnChoice: stamped))
            }
            guard let records = basisRecords else {
                return .v1(PastedLabelManifest(pastedText: review.pastedText, pastedTextSHA256: reading.textSHA256,
                    parserVersion: reading.versions.parser, gateVersion: reading.versions.gate,
                    arithmeticVersion: reading.versions.arithmetic, conversionVersion: reading.versions.conversion,
                    labelFormat: reading.format, launchScope: policy.launchScope, identityMapping: identity,
                    candidate: reading.candidate, storedHeaderID: review.storedHeaderID, conversions: reading.conversions,
                    flagsShown: flags, corrections: corrections, warningsShown: review.warningCodes, name: name, brand: brand))
            }
            return .v2(PastedLabelManifestV2(pastedText: review.pastedText, pastedTextSHA256: reading.textSHA256,
                parserVersion: reading.versions.parser, gateVersion: reading.versions.gate,
                arithmeticVersion: reading.versions.arithmetic, conversionVersion: reading.versions.conversion,
                labelFormat: reading.format, launchScope: policy.launchScope, identityMapping: identity,
                candidate: reading.candidate, storedHeaderID: review.storedHeaderID, conversions: reading.conversions,
                flagsShown: flags, corrections: corrections, warningsShown: review.warningCodes, name: name, brand: brand,
                basisChoices: records))
        }
        // The identity's serving basis is the stored column's basis, which a serving-size entry
        // can settle (section 6.3); the basis rule reads only headers and corrections.
        let provisional = build(try .init(fortificationAnswer: details.fortification, servingBasis: .per100Grams))
        let basis = try PastedLabelSource.storedBasis(provisional)
        return build(try .init(fortificationAnswer: details.fortification, servingBasis: basis))
    }

    /// Reader v3 section 8.4.8: the review of the option the user chose on the basis sheet, with
    /// the choice stamped now by the injected clock, truncated to whole milliseconds.
    public func choose(_ arrangement: PastedLabelBasisOptions.Arrangement,
                       in request: PastedLabelBasisChoiceRequest) throws -> PastedLabelReview {
        guard let review = request.review(choosing: arrangement, at: PastedLabelBasisChoice.milliseconds(clock.now())) else {
            throw PastedLabelConfirmationError.notOffered(arrangement.identifier)
        }
        return review
    }

    /// The shared Confirm input for the manifest, with fresh evidence captured now.
    public func confirmation(_ review: PastedLabelReview, details: PastedLabelDetails,
                             corrections: [PastedLabelManifest.Correction], locale: LedgerText) throws -> PopulatedFoodConfirmation {
        // One clock read: if the clock moved backwards since the choice, `at` is re-stamped to the
        // capture so the record is never later than its evidence (review of #284).
        let now = clock.now()
        let manifest = try manifest(review, details: details, corrections: corrections, capturedAt: now)
        return try PastedLabelSource.confirmation(manifest: manifest, evidenceID: ids.makeID(EvidenceTag.self),
            capturedAt: now, locale: locale, encoder: encoder, digester: digester, conversions: conversions)
    }
}

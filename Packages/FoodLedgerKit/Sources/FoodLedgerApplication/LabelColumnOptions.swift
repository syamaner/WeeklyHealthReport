import Foundation
import FoodLedgerDomain

/// The amount columns a label prints, for Confirm's "Read from" row (docs/confirm-column-choice-v1.md
/// sections 5 and 8.1). Pure: built from the stored candidate, the stored column and the route's weight
/// rule, with no reading, mapping or verification re-run. The selected column is the stored one: the
/// fixed rule's (`PastedLabelStoredColumn.headerID(for:)`) for a new reading, the column the person
/// switched to (P2, section 15), or the saved column for a re-log or a reopened entry. The offered list
/// (`offeredHeaderIDs`) is also what verification recomputes for a recorded switch (15.3, 15.4).
public struct LabelColumnOptions: Equatable, Sendable {
    /// How a per-serving column's declared weight is found (5.2 and 5.6).
    public enum WeightRule: Equatable, Sendable {
        /// Pasted text (offline and AI readers) and the Taiwan label photo: the label's serving size,
        /// only when the label has exactly one per-serving column.
        case labelServingSize
        /// The Japanese label photo: the header's own exact weight only, never a serving line's.
        case headerOwnWeight
        /// The UK label photo: the header's own exact weight under the UK rule
        /// (docs/label-photo-ai-uk-v1.md section 5), never a serving line's.
        case ukHeaderOwnWeight
    }

    /// Why a per-serving column has no declared weight (5.3).
    public enum WeightNotStatedReason: Equatable, Sendable {
        /// No serving size was read (or, on the Japan route, the header prints no exact weight).
        case notRead
        /// Two or more per-serving columns: the label's serving size cannot be given to one of them.
        case notAttributable
    }

    public enum ServingWeight: Equatable, Sendable {
        case stated(PositiveQuantity)
        /// The label's serving size printed as approximate or as a range ("about 30g", "25-30g"):
        /// shown with "about" so the row never makes it look exact. Scaling is unchanged.
        case approximate(PositiveQuantity)
        case notStated(WeightNotStatedReason)
    }

    public enum Basis: Equatable, Sendable {
        case per100Grams
        case per100Millilitres
        case perServing(ServingWeight)
    }

    public struct Option: Equatable, Sendable, Identifiable {
        public let headerID: String
        public let basis: Basis
        /// The header as printed; empty for a column whose basis the person chose (unheaded table).
        public let printedHeader: String
        /// The reader keys of the values printed in this column, in printed order (5.4).
        public let printedNutrients: [String]
        /// False when the column fails the per-column usability rule (5.8, 15.3): shown disabled
        /// with its reason, never offered.
        public let isUsable: Bool
        public var id: String { headerID }
    }

    /// Every amount column in printed order; the reference-intake column is never one.
    public let options: [Option]
    /// The column the values come from.
    public let selectedHeaderID: String
    /// The stored column's basis was chosen by the person (an unheaded table, reader v3 section 3.3).
    public let basisChosenByYou: Bool
    /// The manifest records a serving-size correction or entry, so the serving the amount uses is the
    /// person's exact weight (14.6), whichever column is selected.
    public let servingSizeCorrected: Bool
    /// The label's printed serving size when it reads as approximate or a range (14.6) and the person
    /// has not corrected or entered it; nil otherwise. Independent of which columns are printed, so a
    /// per-100-only label logged in servings keeps its "about" too.
    public let approximateServing: PositiveQuantity?

    public var selected: Option? { options.first { $0.headerID == selectedHeaderID } }
    public var others: [Option] { options.filter { $0.headerID != selectedHeaderID } }

    /// The amount bases, closed: reference intake is never an amount column.
    static let amountBases: Set<String> = ["per_100g", "per_100ml", "per_serving"]

    /// - Parameters:
    ///   - storedBasis: the stored column's resolution basis, when known. The selected column's
    ///     weight is read from it, so the row always names the weight its values are actually
    ///     scaled by, including a serving size the person corrected or entered.
    ///   - servingSizeCorrected: the manifest records a serving-size correction or entry. Without
    ///     one, a selected per-serving column scaled by an approximate printed serving size reads
    ///     "about"; with one, the person's exact weight is shown as stated.
    ///   - startingHeaderID: the column the fixed rule stores, which is always usable (16.9). On
    ///     pasted text the reader declines a reading whose starting column fails the usability rule,
    ///     so 15.3 holds without it; the photo readers keep such a column, and returning to it writes
    ///     today's v1 record, so the builder allows it and Confirm must offer it.
    public init?(candidate: PastedLabelManifest.Candidate, storedHeaderID: String, storedBasis: ResolutionBasis?,
                 weightRule: WeightRule, basisChosenByYou: Bool = false, servingSizeCorrected: Bool = false,
                 startingHeaderID: String? = nil) {
        let amount = candidate.headers.filter { Self.amountBases.contains($0.basis) }
        guard amount.contains(where: { $0.headerID == storedHeaderID }) else { return nil }
        let perServingCount = amount.filter { $0.basis == "per_serving" }.count
        options = amount.map { header in
            let basis: Basis
            switch header.basis {
            case "per_100g": basis = .per100Grams
            case "per_100ml": basis = .per100Millilitres
            default:
                if header.headerID == storedHeaderID, let storedBasis, case let .perServing(quantity) = storedBasis {
                    // The weight the values are scaled by. An uncorrected printed serving size read as
                    // approximate keeps "about"; the person's correction or entry is exact.
                    if quantity.unit == .count {
                        // A switched column among two or more per-serving columns beside a read
                        // serving size is per 1 count because the size cannot be attributed (15.4).
                        let unattributed = weightRule == .labelServingSize && perServingCount > 1
                            && PastedLabelSource.servingQuantity(candidate.servingSize) != nil
                        basis = .perServing(.notStated(unattributed ? .notAttributable : .notRead))
                    } else if !servingSizeCorrected, weightRule == .labelServingSize, Self.isApproximate(candidate.servingSize),
                              PastedLabelSource.servingQuantity(candidate.servingSize) == quantity {
                        basis = .perServing(.approximate(quantity))
                    } else {
                        basis = .perServing(.stated(quantity))
                    }
                } else {
                    basis = .perServing(Self.weight(header, candidate: candidate, perServingCount: perServingCount, rule: weightRule))
                }
            }
            let nutrients = candidate.cells.filter { $0.headerID == header.headerID && $0.basis != "reference_intake" }.map(\.nutrient)
            var seen = Set<String>()
            return Option(headerID: header.headerID, basis: basis, printedHeader: header.printedText,
                          printedNutrients: nutrients.filter { seen.insert($0).inserted },
                          isUsable: header.headerID == startingHeaderID || !Self.tooLittleRead(candidate, headerID: header.headerID))
        }
        selectedHeaderID = storedHeaderID
        self.basisChosenByYou = basisChosenByYou
        self.servingSizeCorrected = servingSizeCorrected
        approximateServing = !servingSizeCorrected && weightRule == .labelServingSize && Self.isApproximate(candidate.servingSize)
            ? PastedLabelSource.servingQuantity(candidate.servingSize) : nil
    }

    // MARK: Usability (5.8, 15.3)

    /// Parser v3's `too_little_read` constants (reader v3 section 3.7), copied because the application
    /// never imports parsing; a drift test pins them to the parser's.
    public static let taiwanMandatoryRows = ["energy_kcal", "protein", "fat", "saturates", "trans_fat", "carbohydrate", "sugars", "sodium"]
    public static let tooLittleReadMinimum = 5
    /// The language under which parser v3 applies `too_little_read`; any other keeps every column.
    static let tooLittleReadLanguage = "zh-Hant"

    /// Whether a column would fail the reading's own usability threshold were it the stored one: on a
    /// Traditional Chinese label, fewer than 5 of the 8 Taiwan mandatory rows printed in that column
    /// (a kJ cell counts as energy; a calculated value is never a cell).
    public static func tooLittleRead(_ candidate: PastedLabelManifest.Candidate, headerID: String) -> Bool {
        guard candidate.language == tooLittleReadLanguage else { return false }
        let read = Set(candidate.cells.filter { $0.headerID == headerID }.map { $0.nutrient == "energy_kj" ? "energy_kcal" : $0.nutrient })
        return taiwanMandatoryRows.filter(read.contains).count < tooLittleReadMinimum
    }

    /// Sections 5.3 and 15.4: a switched per-serving column among two or more per-serving columns
    /// cannot take the label's serving size, so its basis is per 1 count and verification refuses a
    /// correction of the printed size. Confirm does not offer that correction (an entry, when no size
    /// was read, stays offered). The same condition as `PastedLabelSource.storedBasis`.
    public static func servingSizeNotAttributable(_ manifest: PastedLabelEvidenceManifest) -> Bool {
        guard manifest.columnChoice != nil else { return false }
        let headers = manifest.candidate.headers
        return headers.first { $0.headerID == manifest.storedHeaderID }?.basis == "per_serving"
            && headers.filter { $0.basis == "per_serving" }.count > 1
    }

    /// Whether a usable serving size (a positive amount in g or ml) was read: the test the builder
    /// uses to make a serving-size record a correction rather than an entry.
    public static func servingSizeRead(_ manifest: PastedLabelEvidenceManifest) -> Bool {
        PastedLabelSource.servingQuantity(manifest.candidate.servingSize) != nil
    }

    /// The columns a person may choose, in printed order: every amount header that passes the
    /// usability rule. Recorded as `column_choice.offered` and recomputed by verification.
    public static func offeredHeaderIDs(_ candidate: PastedLabelManifest.Candidate) -> [String] {
        candidate.headers.filter { amountBases.contains($0.basis) && !tooLittleRead(candidate, headerID: $0.headerID) }.map(\.headerID)
    }

    /// The columns the person may switch to now: usable and not selected.
    public var switchable: [Option] { others.filter(\.isUsable) }

    /// The weight of a per-serving column that is not the stored one (5.2 and 5.3).
    static func weight(_ header: PastedLabelManifest.Candidate.Header, candidate: PastedLabelManifest.Candidate,
                       perServingCount: Int, rule: WeightRule) -> ServingWeight {
        switch rule {
        case .headerOwnWeight:
            let own = LabelPhotoJapanSource.storedServingWeight(candidate: candidate, storedHeaderID: header.headerID)
            return PastedLabelSource.servingQuantity(own).map(ServingWeight.stated) ?? .notStated(.notRead)
        case .ukHeaderOwnWeight:
            let own = LabelPhotoUKSource.storedServingWeight(candidate: candidate, storedHeaderID: header.headerID)
            return PastedLabelSource.servingQuantity(own).map(ServingWeight.stated) ?? .notStated(.notRead)
        case .labelServingSize:
            let size = PastedLabelSource.servingQuantity(candidate.servingSize)
            guard let size else { return .notStated(.notRead) }
            guard perServingCount == 1 else { return .notStated(.notAttributable) }
            return isApproximate(candidate.servingSize) ? .approximate(size) : .stated(size)
        }
    }

    /// Whether a printed serving size may be approximate. Conservative and version-free: shown as
    /// exact only when a serving reading (v2, contract 6.3, or v3, reader v3 section 5.6) reads it as
    /// exact and neither reads it as approximate or a range. A line neither can locate ("Per slice
    /// (about 30g)") is never shown as exact.
    static func isApproximate(_ size: PastedLabelManifest.Candidate.ServingSize?) -> Bool {
        guard let size else { return false }
        let readings = [PastedLabelServingPolicy.exactness(size), PastedLabelServingPolicy.exactnessV3(size)]
        let doubtful = readings.contains { reading in
            switch reading {
            case .approximate, .range: true
            case .exact, .unmatched: false
            }
        }
        return doubtful || !readings.contains(.exact)
    }

    /// The options for Confirm's selected candidate on any label route (pasted text, Taiwan photo,
    /// Japan photo), or nil for every other source.
    public static func confirmation(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> LabelColumnOptions? {
        let basis = candidate.candidate.identity.servingBasis
        let servingSize = PastedLabelManifest.Correction.servingSize
        if let pasted = PastedLabelValueOrigins.manifest(input, candidate: candidate) {
            return Self.pasted(pasted, storedBasis: basis)
        }
        let isPhoto = input.sourceReleases.contains { $0.sourceReleaseID == candidate.candidate.sourceReleaseID
            && $0.sourceID.value == LabelPhotoSource.sourceID }
        guard isPhoto else { return nil }
        // A switched photo (16.2) reads its v2 members here: the options are of the stored candidate,
        // and the selected column is the stored one either way. The starting column stays usable
        // however sparse it is, as the builders allow a return to it (16.9).
        if let photo = LabelPhotoSource.manifest(input, candidate: candidate)?.members {
            return LabelColumnOptions(candidate: photo.candidate, storedHeaderID: photo.storedHeaderID, storedBasis: basis,
                                      weightRule: .labelServingSize,
                                      servingSizeCorrected: photo.corrections.contains { $0.nutrient == servingSize },
                                      startingHeaderID: PastedLabelSource.fixedRuleHeaderID(photo.candidate))
        }
        if let japan = LabelPhotoJapanSource.manifest(input, candidate: candidate) {
            return LabelColumnOptions(candidate: japan.candidate, storedHeaderID: japan.storedHeaderID, storedBasis: basis,
                                      weightRule: .headerOwnWeight,
                                      servingSizeCorrected: japan.corrections.contains { $0.nutrient == servingSize },
                                      startingHeaderID: PastedLabelSource.fixedRuleHeaderID(japan.candidate))
        }
        // UK (docs/label-photo-ai-uk-v1.md U4): the options are the as-sold projection's, so an
        // as-prepared column is never an option.
        if let uk = LabelPhotoUKSource.manifest(input, candidate: candidate) {
            let sold = LabelPhotoUKSource.soldCandidate(uk.candidate, details: uk.readDetails)
            return LabelColumnOptions(candidate: sold, storedHeaderID: uk.storedHeaderID, storedBasis: basis,
                                      weightRule: .ukHeaderOwnWeight,
                                      servingSizeCorrected: uk.corrections.contains { $0.nutrient == servingSize },
                                      startingHeaderID: PastedLabelSource.fixedRuleHeaderID(sold))
        }
        return nil
    }

    /// The options of a pasted-label manifest whose stored column is scaled by `storedBasis`: one
    /// derivation for Confirm, the saved entry and the misread report (test 9).
    public static func pasted(_ manifest: PastedLabelEvidenceManifest, storedBasis: ResolutionBasis?) -> LabelColumnOptions? {
        LabelColumnOptions(candidate: manifest.candidate, storedHeaderID: manifest.storedHeaderID, storedBasis: storedBasis,
                           weightRule: .labelServingSize, basisChosenByYou: manifest.basisOrigin.isChosen,
                           servingSizeCorrected: manifest.corrections.contains { $0.nutrient == PastedLabelManifest.Correction.servingSize })
    }
}

extension FoodConfirmationState {
    /// The label columns of the selected candidate, for the "Read from" row; nil off the label routes.
    public var labelColumnOptions: LabelColumnOptions? { LabelColumnOptions.confirmation(input, candidate: selectedCandidate) }
}

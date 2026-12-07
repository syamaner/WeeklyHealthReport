import Foundation
import FoodLedgerDomain

/// The amount columns a label prints, for Confirm's "Read from" row (docs/confirm-column-choice-v1.md
/// sections 5 and 8.1). Pure: built from the stored candidate, the stored column and the route's weight
/// rule, with no reading, mapping or verification re-run. P1 lists the columns read only; the starting
/// column is the stored one, chosen by the fixed rule (`PastedLabelStoredColumn.headerID(for:)` for a
/// new reading, the saved column for a re-log or a reopened entry). Nothing here is persisted.
public struct LabelColumnOptions: Equatable, Sendable {
    /// How a per-serving column's declared weight is found (5.2 and 5.6).
    public enum WeightRule: Equatable, Sendable {
        /// Pasted text (offline and AI readers) and the Taiwan label photo: the label's serving size,
        /// only when the label has exactly one per-serving column.
        case labelServingSize
        /// The Japanese label photo: the header's own exact weight only, never a serving line's.
        case headerOwnWeight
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
        public var id: String { headerID }
    }

    /// Every amount column in printed order; the reference-intake column is never one.
    public let options: [Option]
    /// The column the values come from.
    public let selectedHeaderID: String
    /// The stored column's basis was chosen by the person (an unheaded table, reader v3 section 3.3).
    public let basisChosenByYou: Bool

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
    public init?(candidate: PastedLabelManifest.Candidate, storedHeaderID: String, storedBasis: ResolutionBasis?,
                 weightRule: WeightRule, basisChosenByYou: Bool = false, servingSizeCorrected: Bool = false) {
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
                        basis = .perServing(.notStated(.notRead))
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
                          printedNutrients: nutrients.filter { seen.insert($0).inserted })
        }
        selectedHeaderID = storedHeaderID
        self.basisChosenByYou = basisChosenByYou
    }

    /// The weight of a per-serving column that is not the stored one (5.2 and 5.3).
    static func weight(_ header: PastedLabelManifest.Candidate.Header, candidate: PastedLabelManifest.Candidate,
                       perServingCount: Int, rule: WeightRule) -> ServingWeight {
        switch rule {
        case .headerOwnWeight:
            let own = LabelPhotoJapanSource.storedServingWeight(candidate: candidate, storedHeaderID: header.headerID)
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
            return LabelColumnOptions(candidate: pasted.candidate, storedHeaderID: pasted.storedHeaderID, storedBasis: basis,
                                      weightRule: .labelServingSize, basisChosenByYou: pasted.basisOrigin.isChosen,
                                      servingSizeCorrected: pasted.corrections.contains { $0.nutrient == servingSize })
        }
        let isPhoto = input.sourceReleases.contains { $0.sourceReleaseID == candidate.candidate.sourceReleaseID
            && $0.sourceID.value == LabelPhotoSource.sourceID }
        guard isPhoto else { return nil }
        if let photo = LabelPhotoServingPolicy.manifest(input, candidate: candidate) {
            return LabelColumnOptions(candidate: photo.candidate, storedHeaderID: photo.storedHeaderID, storedBasis: basis,
                                      weightRule: .labelServingSize,
                                      servingSizeCorrected: photo.corrections.contains { $0.nutrient == servingSize })
        }
        if let japan = LabelPhotoJapanSource.manifest(input, candidate: candidate) {
            return LabelColumnOptions(candidate: japan.candidate, storedHeaderID: japan.storedHeaderID, storedBasis: basis,
                                      weightRule: .headerOwnWeight)
        }
        return nil
    }
}

extension FoodConfirmationState {
    /// The label columns of the selected candidate, for the "Read from" row; nil off the label routes.
    public var labelColumnOptions: LabelColumnOptions? { LabelColumnOptions.confirmation(input, candidate: selectedCandidate) }
}

import Foundation
import FoodLedgerDomain

/// Consumer-owned port (J7): salt the person entered for an unread 食塩相当量 cell, converted to
/// sodium by the frozen `salt_to_sodium_v1` (2.5). The conformer lives beside the frozen rule in
/// `FoodLabelPhotoReading`; the application never computes it. Nil when the text is not an amount.
public protocol LabelSaltToSodiumConverting: Sendable {
    func sodium(fromSaltText decimalText: String, comparator: String, sourceHeaderID: String,
                sourceRowID: String) -> PastedLabelManifest.Conversion?
    /// R2 (docs/label-photo-ai-japan-ranges-v1.md section 5): a printed 食塩相当量 range converted end by
    /// end, the lower end with `>=` (rounded down) and the upper with `<=` (rounded up), so the sodium
    /// range is never narrower than the salt range. A separate method, so the typed-salt path above
    /// keeps refusing `>=`. Nil when either end is not an amount.
    func sodiumRange(lowerText: String, upperText: String, sourceHeaderID: String,
                     sourceRowID: String) -> (lower: PastedLabelManifest.Conversion, upper: PastedLabelManifest.Conversion)?
}

extension LabelSaltToSodiumConverting {
    /// A converter that predates printed ranges converts none: a salt range then stays unconverted and
    /// cannot be checked (Confirm offers Enter a value and Leave unknown).
    public func sodiumRange(lowerText: String, upperText: String, sourceHeaderID: String,
                            sourceRowID: String) -> (lower: PastedLabelManifest.Conversion, upper: PastedLabelManifest.Conversion)? { nil }
}

/// What Confirm shows for one Japanese label photo read, and the person's resolutions so far
/// (docs/label-photo-ai-japan-v1.md J2 and section 6). A value: every action returns a new review.
/// Nothing here saves.
public struct LabelPhotoJapanReview: Equatable, Sendable {
    public let reading: LabelPhotoReading
    public let image: LabelPhotoManifest.Image
    public let request: LabelPhotoManifest.Request
    public let response: LabelPhotoManifest.Response
    public let locations: LabelPhotoManifest.Locations
    public let storedHeaderID: String
    public let flags: [PastedLabelManifest.Flag]
    public let checksFailed: [LabelPhotoManifest.FailedCheck]
    /// Every value to check, from the same rule the verifier recomputes.
    public internal(set) var findings: LabelPhotoAttentionJapan.Findings
    public internal(set) var resolutions: [String: LabelPhotoJapanManifest.Attention]
    public internal(set) var corrections: [PastedLabelManifest.Correction]
    /// The item each correction is bound to, index for index (the manifest's `correction_items`).
    public internal(set) var correctionItems: [String] = []
    /// J7: salt entered for an unread 食塩相当量 cell, as its frozen conversion, keyed by item.
    public internal(set) var enteredConversions: [String: PastedLabelManifest.Conversion] = [:]
    /// Confirm column choice (docs/confirm-column-choice-v1.md 16.2): the person's switch to a column
    /// other than the fixed rule's. Nil on every unswitched review, which builds today's v1 manifest.
    public internal(set) var columnChoice: LabelColumnChoice?
    /// The chosen column's own admitted conversions after a switch; nil otherwise.
    var columnConversions: [PastedLabelManifest.Conversion]?
    /// R2 (docs/label-photo-ai-japan-ranges-v1.md): the sodium range calculated from each salt range of
    /// the stored column whose sodium is calculated, keyed by item. Recorded only for a checked item.
    public internal(set) var rangeConversions: [String: LabelPhotoJapanManifestV3.RangeConversion] = [:]

    init(reading: LabelPhotoReading, image: LabelPhotoManifest.Image, request: LabelPhotoManifest.Request,
         response: LabelPhotoManifest.Response, locations: LabelPhotoManifest.Locations, storedHeaderID: String,
         flags: [PastedLabelManifest.Flag], checksFailed: [LabelPhotoManifest.FailedCheck], findings: LabelPhotoAttentionJapan.Findings) {
        self.reading = reading; self.image = image; self.request = request; self.response = response; self.locations = locations
        self.storedHeaderID = storedHeaderID; self.flags = flags; self.checksFailed = checksFailed; self.findings = findings
        resolutions = [:]; corrections = []
    }

    /// The items still needing the person, in order. Log is enabled only when this is empty.
    public var unresolved: [String] { LabelPhotoAttentionJapan.unresolved(findings, resolutions: resolutions.mapValues(\.resolution)) }
    public var canLog: Bool { unresolved.isEmpty }

    /// What the Japan mapping read beyond the candidate's shape (unread cells and lines).
    public var details: LabelPhotoJapanManifest.ReadDetails { reading.japanDetails ?? .empty }

    /// J8: what the label says about estimates.
    public var estimateStatement: LabelPhotoJapanManifest.EstimateStatement { reading.estimateStatement ?? .none }
    /// J6: the cells that printed an exact 0 (Confirm shows the zero note when any exist).
    public var printedZeroCells: [String] { LabelPhotoJapanManifest.printedZeroCells(reading.candidate) }
    /// J5: the 糖質 rows, shown as "Read, not stored".
    public var readNotStoredRows: [String] {
        var seen: [String] = []
        for cell in reading.candidate.cells where LabelPhotoJapanManifest.isToushitsu(cell.printedLabel) && !seen.contains(cell.rowID) {
            seen.append(cell.rowID)
        }
        return seen
    }

    func cell(_ item: String) -> PastedLabelManifest.Candidate.Cell? {
        reading.candidate.cells.first { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) == item }
    }

    /// Nutrient and column pairs left unknown, read cells and unread cells alike.
    var leftUnknownColumns: Set<String> {
        Set(resolutions.values.filter { $0.resolution == .leftUnknown }.compactMap { record in
            cell(record.item).map { $0.nutrient + "@" + $0.headerID } ?? unreadCell(record.item).map { $0.nutrient + "@" + $0.headerID }
        })
    }

    func isLeftUnknown(_ conversion: PastedLabelManifest.Conversion) -> Bool {
        let unknown = leftUnknownColumns
        let source = reading.candidate.cells.first { $0.rowID == conversion.sourceRowID && $0.headerID == conversion.sourceHeaderID }
        return source.map { unknown.contains($0.nutrient + "@" + $0.headerID) } == true
            || unknown.contains(conversion.nutrient + "@" + conversion.sourceHeaderID)
    }

    public var conversionsShown: [PastedLabelManifest.Conversion] { storedConversions.filter { !isLeftUnknown($0) } }
    /// The stored column's conversions: the reading's for the fixed rule's column, the chosen
    /// column's own after a switch (16.3).
    public var storedConversions: [PastedLabelManifest.Conversion] { columnConversions ?? reading.conversions }

    /// Whether the person checked a value or left one unknown, or made any correction or entry: what
    /// a column switch clears (16.3), so Confirm asks first.
    public var hasChecks: Bool { resolutions.values.contains { $0.resolution == .checked || $0.resolution == .leftUnknown } }
    public var hasCorrections: Bool { !corrections.isEmpty || !enteredConversions.isEmpty }

    /// The weight a per-serving stored column is stored per, as Confirm shows it (nil: per 1 count, or a
    /// per 100 column): the same rule as projection and verification, with the serving line's current
    /// resolution.
    public var storedServingWeight: PastedLabelManifest.Candidate.ServingSize? {
        LabelPhotoJapanSource.storedServingWeight(candidate: reading.candidate, storedHeaderID: storedHeaderID)
    }

    /// The one rule for the person's serving size: it may be corrected or entered only when the
    /// stored column is per 100 g or 100 ml, where the serving size is a conversion option. A
    /// per-serving stored column's basis is fixed by the mapping alone, so its serving line is only
    /// checked or left unknown.
    public var servingSizeEditable: Bool {
        LabelPhotoJapanSource.servingSizeEditable(candidate: reading.candidate, storedHeaderID: storedHeaderID)
    }

    /// A serving line the label does not print at all (neither read nor unread).
    func isUnprintedLine(_ item: String) -> Bool {
        switch item {
        case PastedLabelManifest.Correction.servingSize: reading.candidate.servingSize == nil
        case PastedLabelManifest.Correction.servingsPerPack: reading.candidate.servingsPerPack == nil && details.unreadServingsPerPack == nil
        default: false
        }
    }

    /// The nutrient and column of a cell item, read or unread.
    func row(_ item: String) -> (nutrient: String, headerID: String)? {
        if let cell = cell(item) { return (cell.nutrient, cell.headerID) }
        return unreadCell(item).map { ($0.nutrient, $0.headerID) }
    }

    /// Every cell item of a nutrient in a column, read and unread.
    func rows(_ nutrient: String, _ headerID: String) -> [String] {
        reading.candidate.cells.filter { $0.nutrient == nutrient && $0.headerID == headerID }
            .map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
            + details.unreadCells.filter { $0.nutrient == nutrient && $0.headerID == headerID }.map(\.item)
    }

    /// The unread cell behind an item (J7), if it is one.
    func unreadCell(_ item: String) -> LabelPhotoJapanManifest.UnreadCell? {
        cell(item) == nil ? details.unreadCells.first { $0.item == item } : nil
    }

    /// One correction per item, bound explicitly: a new one replaces the item's old one, and nil removes it.
    mutating func replaceCorrection(for item: String, with correction: PastedLabelManifest.Correction?) {
        if let index = correctionItems.firstIndex(of: item) {
            correctionItems.remove(at: index)
            corrections.remove(at: index)
        }
        if let correction {
            correctionItems.append(item)
            corrections.append(correction)
        }
    }
}

// MARK: Read-only accessors for Confirm's presentation (J3)

extension LabelPhotoJapanReview {
    /// The printed ranges read (docs/label-photo-ai-japan-ranges-v1.md R4), in unread-cell order.
    public var rangeCells: [LabelPhotoJapanManifestV3.RangeCell] { reading.japanRanges ?? [] }

    /// The printed range behind an unread item, or nil.
    public func rangeCell(_ item: String) -> LabelPhotoJapanManifestV3.RangeCell? { rangeCells.first { $0.item == item } }

    /// Whether a salt range item's sodium is calculated in this review's stored column (R2).
    public func rangeConvertsToSodium(_ item: String) -> Bool {
        guard let range = rangeCell(item), let unread = unreadCell(item) else { return false }
        return LabelPhotoJapanManifestV3.convertsToSodium(range, unread: unread, candidate: reading.candidate, details: details,
                                                          storedHeaderID: storedHeaderID)
    }

    /// The read cell behind an item, or nil.
    public func readCell(_ item: String) -> PastedLabelManifest.Candidate.Cell? { cell(item) }

    /// The printed but unread cell behind an item (J7), or nil.
    public func unreadCellItem(_ item: String) -> LabelPhotoJapanManifest.UnreadCell? { unreadCell(item) }

    /// The person's correction or entry bound to an item, or nil.
    public func correction(for item: String) -> PastedLabelManifest.Correction? {
        correctionItems.firstIndex(of: item).map { corrections[$0] }
    }

    /// The conversion a read cell is the source of (食塩相当量 feeding sodium), or nil.
    public func conversion(fromSource item: String) -> PastedLabelManifest.Conversion? {
        guard let cell = cell(item) else { return nil }
        return storedConversions.first { $0.sourceRowID == cell.rowID && $0.sourceHeaderID == cell.headerID }
    }

    /// Whether the label prints this serving line not at all (neither read nor unread).
    public func isUnprintedServingLine(_ item: String) -> Bool { isUnprintedLine(item) }

    /// The 糖質 rows' items (J5), each shown as "Read, not stored".
    public var readNotStoredItems: [String] {
        let rows = Set(readNotStoredRows)
        return reading.candidate.cells.filter { rows.contains($0.rowID) }.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
    }
}

/// The Japanese label photo Confirm builder (docs/label-photo-ai-japan-v1.md sections 6 and 7):
/// as `LabelPhotoConfirmation`, with the Japan attention set and manifest, and no bulk action: each
/// item is checked, corrected, entered or left unknown on its own. It never saves.
public struct LabelPhotoJapanConfirmation: Sendable {
    private let clock: any LedgerClock
    private let encoder: any CanonicalEncoding
    private let digester: any Digesting
    private let conversions: (any PastedLabelConversionChecking)?
    private let saltConverter: (any LabelSaltToSodiumConverting)?
    private let columnConversions: (any PastedLabelColumnConverting)?
    private let replay: (any LabelPhotoJapanReplaying)?

    /// `columnConversions` computes a switched column's conversions (docs/confirm-column-choice-v1.md
    /// 16.1); without it no switch is offered. `replay` is the reader's Japan path, which the verifier
    /// replays for a read with a printed range (docs/label-photo-ai-japan-ranges-v1.md 7.3); without it
    /// such a read cannot be logged (closed by default), and nothing else calls it.
    public init(clock: any LedgerClock, encoder: any CanonicalEncoding, digester: any Digesting,
                conversions: (any PastedLabelConversionChecking)?, saltConverter: (any LabelSaltToSodiumConverting)? = nil,
                columnConversions: (any PastedLabelColumnConverting)? = nil, replay: (any LabelPhotoJapanReplaying)? = nil) {
        self.clock = clock; self.encoder = encoder; self.digester = digester; self.conversions = conversions
        self.saltConverter = saltConverter; self.columnConversions = columnConversions; self.replay = replay
    }

    private var now: Int64 { PastedLabelBasisChoice.milliseconds(clock.now()) }

    /// Whether this builder can switch columns (a converter is wired).
    public var switchesColumns: Bool { columnConversions != nil }

    /// The review of the column the person chose, from the same reading: nothing is read or sent
    /// again (docs/confirm-column-choice-v1.md 16.3). Every resolution, correction, entry and entered
    /// salt conversion is cleared, the attention set is recomputed for the new column, and the
    /// conversions are the new column's, admitted by the Japan rule. The fixed rule's column again
    /// gives the unswitched review; any other must be offered (15.3).
    public func switchColumn(to headerID: String, in review: LabelPhotoJapanReview) throws -> LabelPhotoJapanReview {
        let candidate = review.reading.candidate
        guard let converter = columnConversions, let starting = PastedLabelSource.fixedRuleHeaderID(candidate),
              starting == review.reading.storedHeaderID else {
            throw LabelPhotoConfirmationError.columnNotOffered(headerID)
        }
        let offered = LabelColumnOptions.offeredHeaderIDs(candidate)
        guard headerID == starting || offered.contains(headerID) else { throw LabelPhotoConfirmationError.columnNotOffered(headerID) }
        var next = LabelPhotoJapanReview(reading: review.reading, image: review.image, request: review.request, response: review.response,
                                         locations: review.locations, storedHeaderID: headerID, flags: review.flags,
                                         checksFailed: review.checksFailed, findings: .init(items: [], checks: []))
        if headerID != starting {
            next.columnChoice = LabelColumnChoice(headerID: headerID, offered: offered, at: max(review.response.completedAt, now))
            let details = review.details
            next.columnConversions = converter.conversions(for: candidate, headerID: headerID).filter {
                LabelPhotoJapanSource.conversionAdmitted(target: $0.nutrient, headerID: headerID, candidate: candidate, details: details)
            }
        }
        let provisional = try manifest(next, details: PastedLabelDetails(name: "provisional"), attention: [])
        next.findings = try LabelPhotoJapanSource.attention(provisional)
        next.rangeConversions = rangeConversions(next)
        return next
    }

    /// R2: each salt range of the stored column whose sodium is calculated, through the salt port's range
    /// method (never the typed-salt method). Empty without a converter.
    func rangeConversions(_ review: LabelPhotoJapanReview) -> [String: LabelPhotoJapanManifestV3.RangeConversion] {
        guard let saltConverter else { return [:] }
        var out: [String: LabelPhotoJapanManifestV3.RangeConversion] = [:]
        for range in review.rangeCells where review.rangeConvertsToSodium(range.item) {
            guard let unread = review.unreadCellItem(range.item),
                  let ends = saltConverter.sodiumRange(lowerText: range.lowerText, upperText: range.upperText,
                                                       sourceHeaderID: unread.headerID, sourceRowID: unread.rowID) else { continue }
            out[range.item] = .init(item: range.item, lower: ends.lower, upper: ends.upper)
        }
        return out
    }

    public func review(reading: LabelPhotoReading, image: PreparedLabelImage, reply: LabelPhotoWireReply,
                       request: LabelPhotoManifest.Request, locations: LabelPhotoManifest.Locations) throws -> LabelPhotoJapanReview {
        guard reading.format == .japan else { throw LabelPhotoConfirmationError.mismatch("format") }
        guard reading.isUsable, let stored = reading.storedHeaderID else {
            throw LabelPhotoConfirmationError.notUsable(reading.hardDeclines)
        }
        guard reading.imageSHA256 == image.sha256, reading.candidate.inputSHA256 == image.sha256 else {
            throw LabelPhotoConfirmationError.mismatch("image")
        }
        guard reply.wireText.utf8.count <= LabelPhotoManifest.maximumWireBytes else { throw LabelPhotoConfirmationError.mismatch("wire") }
        let response = LabelPhotoManifest.Response(model: reply.model, provider: reply.provider, generationID: reply.generationID,
            finishReason: reply.finishReason, attempts: reply.attempts, usage: reply.usage, requestedAt: reply.requestedAt,
            completedAt: reply.completedAt, wireText: reply.wireText, wireSHA256: try digester.sha256(Data(reply.wireText.utf8)).value)
        let flags = (reading.gate?.flags ?? []).map { PastedLabelManifest.Flag(code: $0.code, concerns: $0.concerns) }
        let failed = reading.checks.filter { $0.status == .fail }
            .map { LabelPhotoManifest.FailedCheck(name: $0.name, basis: $0.basis, nutrient: $0.nutrient, child: $0.child) }
        let review = LabelPhotoJapanReview(reading: reading, image: image.manifestImage, request: request, response: response,
                                           locations: locations, storedHeaderID: stored, flags: flags, checksFailed: failed,
                                           findings: .init(items: [], checks: []))
        let provisional = try manifest(review, details: PastedLabelDetails(name: "provisional"), attention: [])
        let findings = try LabelPhotoJapanSource.attention(provisional)
        var built = LabelPhotoJapanReview(reading: reading, image: review.image, request: request, response: response, locations: locations,
                                          storedHeaderID: stored, flags: flags, checksFailed: failed, findings: findings)
        built.rangeConversions = rangeConversions(built)
        return built
    }

    /// "Matches the photo" on one item. On a printed range it stores the range (R5); a salt range whose
    /// sodium is calculated needs its range conversion, so without a converter it cannot be checked.
    public func check(_ item: String, in review: LabelPhotoJapanReview) throws -> LabelPhotoJapanReview {
        if review.rangeConvertsToSodium(item), review.rangeConversions[item] == nil { throw LabelPhotoConfirmationError.notCorrectable(item) }
        return try resolve(item, .checked, correction: nil, in: review)
    }

    /// "Leave unknown": the value, and every value of its nutrient in its column, is stored unknown.
    /// Refused while another row of that nutrient in that column holds the person's correction or
    /// entry (left unknown wins, so the two cannot both be logged); the person resolves that row first.
    public func leaveUnknown(_ item: String, in review: LabelPhotoJapanReview) throws -> LabelPhotoJapanReview {
        if let (nutrient, header) = review.row(item),
           review.rows(nutrient, header).contains(where: { $0 != item && [.corrected, .entered].contains(review.resolutions[$0]?.resolution) }) {
            throw LabelPhotoConfirmationError.notCorrectable(item)
        }
        return try resolve(item, .leftUnknown, correction: nil, in: review)
    }

    /// "Correct": the person's value for a cell of the stored column or the serving size line.
    public func correct(_ item: String, value: PastedLabelManifest.Correction.Value,
                        in review: LabelPhotoJapanReview) throws -> LabelPhotoJapanReview {
        if item == PastedLabelManifest.Correction.servingSize, !review.servingSizeEditable {
            throw LabelPhotoConfirmationError.notCorrectable(item)
        }
        // A row whose nutrient is left unknown in its column takes no value (left unknown wins).
        if let (nutrient, header) = review.row(item),
           review.rows(nutrient, header).contains(where: { review.resolutions[$0]?.resolution == .leftUnknown }) {
            throw LabelPhotoConfirmationError.notCorrectable(item)
        }
        // J7: a printed but unread value (a range) may be entered by the person, in the stored column,
        // in the nutrient's ledger unit; it replaces nothing. No number is ever taken from the range.
        // Only when no row of that nutrient in the column was read, and no other row supplies it.
        if let unread = review.unreadCell(item) {
            guard review.findings.items.contains(where: { $0.id == item }) else { throw LabelPhotoConfirmationError.notAnItem(item) }
            let readSibling = review.reading.candidate.cells.contains { $0.headerID == unread.headerID && $0.nutrient == unread.nutrient }
            let otherEntry = review.rows(unread.nutrient, unread.headerID)
                .contains { $0 != item && [.corrected, .entered].contains(review.resolutions[$0]?.resolution) }
            guard !readSibling, !otherEntry else { throw LabelPhotoConfirmationError.notCorrectable(item) }
            if unread.nutrient == "salt" { return try enterSalt(item, unread: unread, value: value, in: review) }
            guard unread.headerID == review.storedHeaderID, let key = PastedLabelSource.ledgerKeys[unread.nutrient] else {
                throw LabelPhotoConfirmationError.notCorrectable(item)
            }
            guard value.unit == key.canonicalUnit.rawValue, ["=", "<", "<="].contains(value.comparator),
                  PastedLabelSource.amount(value.decimalText) != nil else {
                throw LabelPhotoConfirmationError.invalidValue(item)
            }
            let entry = PastedLabelManifest.Correction(kind: .entered, nutrient: unread.nutrient, rowID: nil, headerID: review.storedHeaderID,
                                                       recognised: nil, corrected: value, at: clock.now())
            return try resolve(item, .entered, correction: entry, in: review)
        }
        let correction = try LabelPhotoConfirmation.correction(item, value: value, candidate: review.reading.candidate,
                                                               storedHeaderID: review.storedHeaderID, at: clock.now(),
                                                               conversions: review.storedConversions)
        guard review.findings.items.contains(where: { $0.id == item }) else {
            // Only a serving line the label does not print takes a value without being an item.
            guard review.isUnprintedLine(item) else { throw LabelPhotoConfirmationError.notAnItem(item) }
            var updated = review
            updated.replaceCorrection(for: item, with: correction)
            return updated
        }
        return try resolve(item, correction.kind == .entered ? .entered : .corrected, correction: correction, in: review)
    }

    /// Fills a serving line the label does not print (the pasted rule). A printed line, read or
    /// unread, is an attention item: its value goes through `correct`, which resolves it.
    public func enter(_ line: String, value: PastedLabelManifest.Correction.Value,
                      in review: LabelPhotoJapanReview) throws -> LabelPhotoJapanReview {
        let candidate = review.reading.candidate
        if review.findings.items.contains(where: { $0.id == line }) { return try correct(line, value: value, in: review) }
        guard review.isUnprintedLine(line), line != PastedLabelManifest.Correction.servingSize || review.servingSizeEditable else {
            throw LabelPhotoConfirmationError.notCorrectable(line)
        }
        var updated = review
        updated.replaceCorrection(for: line, with: try LabelPhotoConfirmation.correction(line, value: value, candidate: candidate,
                                                                                        storedHeaderID: review.storedHeaderID, at: clock.now()))
        return updated
    }

    /// J7: salt (g) for an unread 食塩相当量 cell, when no sodium row is printed in the stored column:
    /// converted by the frozen `salt_to_sodium_v1` into an entered sodium value bound to that row.
    private func enterSalt(_ item: String, unread: LabelPhotoJapanManifest.UnreadCell, value: PastedLabelManifest.Correction.Value,
                           in review: LabelPhotoJapanReview) throws -> LabelPhotoJapanReview {
        let column = review.storedHeaderID
        let candidate = review.reading.candidate
        let sodiumPrinted = candidate.cells.contains { $0.headerID == column && $0.nutrient == "sodium" }
            || review.details.unreadCells.contains { $0.headerID == column && $0.nutrient == "sodium" }
        guard unread.headerID == column, !sodiumPrinted, let saltConverter else { throw LabelPhotoConfirmationError.notCorrectable(item) }
        guard value.unit == "g", ["=", "<", "<="].contains(value.comparator), PastedLabelSource.amount(value.decimalText) != nil,
              let record = saltConverter.sodium(fromSaltText: value.decimalText, comparator: value.comparator, sourceHeaderID: column,
                                                sourceRowID: unread.rowID) else {
            throw LabelPhotoConfirmationError.invalidValue(item)
        }
        let entry = PastedLabelManifest.Correction(kind: .entered, nutrient: "sodium", rowID: nil, headerID: column, recognised: nil,
            corrected: .init(decimalText: record.storedText, unit: "mg", comparator: record.comparator ?? "="), at: clock.now())
        var updated = try resolve(item, .entered, correction: entry, in: review)
        updated.enteredConversions[item] = record
        return updated
    }

    private func resolve(_ item: String, _ resolution: LabelPhotoAttention.Resolution, correction: PastedLabelManifest.Correction?,
                         in review: LabelPhotoJapanReview) throws -> LabelPhotoJapanReview {
        guard let found = review.findings.items.first(where: { $0.id == item }) else { throw LabelPhotoConfirmationError.notAnItem(item) }
        var updated = review
        updated.enteredConversions[item] = nil
        updated.replaceCorrection(for: item, with: correction)
        updated.resolutions[item] = LabelPhotoJapanManifest.Attention(item: item, reasons: found.reasons, resolution: resolution, at: now)
        return updated
    }

    /// The manifest as logged, of the version the review calls for: v1 without a column choice (exactly
    /// today's bytes), v2 with one (16.2). The choice is stamped between the reply and the capture.
    public func evidenceManifest(_ review: LabelPhotoJapanReview, details: PastedLabelDetails,
                                 capturedAt: Date? = nil) throws -> LabelPhotoJapanEvidenceManifest {
        let members = try manifest(review, details: details, capturedAt: capturedAt)
        let captured = capturedAt.map(PastedLabelBasisChoice.milliseconds)
        let choice = review.columnChoice.map { choice in
            LabelColumnChoice(headerID: choice.headerID, offered: choice.offered,
                              at: max(review.response.completedAt, captured.map { min(choice.at, $0) } ?? choice.at))
        }
        // docs/label-photo-ai-japan-ranges-v1.md 7: v3 if and only if a range was read; a range conversion is
        // recorded only for its checked salt range.
        let records = review.rangeCells.compactMap { range in
            review.resolutions[range.item]?.resolution == .checked ? review.rangeConversions[range.item] : nil
        }
        return LabelPhotoJapanEvidenceManifest(members, columnChoice: choice, rangeCells: review.rangeCells, rangeConversions: records)
    }

    /// The manifest's v1 members as logged. Refused while any item is unresolved. After a switch they
    /// are written inside v2 (`evidenceManifest`), never alone.
    public func manifest(_ review: LabelPhotoJapanReview, details: PastedLabelDetails, capturedAt: Date? = nil) throws -> LabelPhotoJapanManifest {
        let unresolved = review.unresolved
        guard unresolved.isEmpty else { throw LabelPhotoConfirmationError.unresolved(unresolved) }
        let captured = capturedAt.map(PastedLabelBasisChoice.milliseconds)
        let records = review.findings.items.compactMap { item -> LabelPhotoJapanManifest.Attention? in
            guard let record = review.resolutions[item.id] else { return nil }
            let at = max(review.response.completedAt, captured.map { min(record.at, $0) } ?? record.at)
            return LabelPhotoJapanManifest.Attention(item: record.item, reasons: record.reasons, resolution: record.resolution, at: at)
        }
        return try manifest(review, details: details, attention: records)
    }

    private func manifest(_ review: LabelPhotoJapanReview, details: PastedLabelDetails,
                          attention: [LabelPhotoJapanManifest.Attention]) throws -> LabelPhotoJapanManifest {
        let name = details.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LabelPhotoConfirmationError.nameMissing }
        let brand = details.brand?.trimmingCharacters(in: .whitespacesAndNewlines)
        func build(_ identity: PastedLabelManifest.IdentityMapping) -> LabelPhotoJapanManifest {
            LabelPhotoJapanManifest(image: review.image, request: review.request, response: review.response, identityMapping: identity,
                candidate: review.reading.candidate, locations: review.locations, storedHeaderID: review.storedHeaderID,
                conversions: review.conversionsShown, flagsShown: review.flags, checksFailed: review.checksFailed,
                corrections: review.corrections, attention: attention, estimateStatement: review.estimateStatement,
                enteredConversions: review.findings.items.compactMap { review.enteredConversions[$0.id] }, readDetails: review.details,
                correctionItems: review.correctionItems,
                name: name, brand: brand)
        }
        let provisional = build(try .init(fortificationAnswer: details.fortification, servingBasis: .per100Grams))
        let basis = try PastedLabelSource.storedBasis(LabelPhotoJapanSource.projection(provisional, columnChoice: review.columnChoice))
        return build(try .init(fortificationAnswer: details.fortification, servingBasis: basis))
    }

    /// Display input while items are unresolved: each unresolved item shown as left unknown. Log
    /// builds its input with `confirmation`, which refuses an unresolved review.
    public func preview(_ review: LabelPhotoJapanReview, details: PastedLabelDetails, imageEvidenceID: EvidenceID,
                        manifestEvidenceID: EvidenceID, locale: LedgerText) throws -> PopulatedFoodConfirmation {
        // Each unresolved item is shown as left unknown; where that is refused (a sibling row of its
        // nutrient holds the person's value) it is shown pending as checked, which for such an item (an
        // unread row) is still unknown. The preview never applies a conflicting resolution.
        var shown = review
        for item in review.unresolved {
            if let unknown = try? leaveUnknown(item, in: shown) { shown = unknown } else { shown = try check(item, in: shown) }
        }
        return try confirmation(shown, details: details, imageEvidenceID: imageEvidenceID, manifestEvidenceID: manifestEvidenceID,
                                attachment: nil, locale: locale)
    }

    /// The shared Confirm input for Log, verified with the save verifier before it is returned.
    public func confirmation(_ review: LabelPhotoJapanReview, details: PastedLabelDetails, imageEvidenceID: EvidenceID,
                             manifestEvidenceID: EvidenceID, attachment: AttachmentDescriptor?,
                             locale: LedgerText) throws -> PopulatedFoodConfirmation {
        let now = max(clock.now(), Date(timeIntervalSince1970: TimeInterval(review.response.completedAt) / 1_000))
        let manifest = try evidenceManifest(review, details: details, capturedAt: now)
        let input = try LabelPhotoJapanSource.confirmation(evidenceManifest: manifest, imageEvidenceID: imageEvidenceID,
            manifestEvidenceID: manifestEvidenceID, attachment: attachment, capturedAt: now, locale: locale, encoder: encoder,
            digester: digester, conversions: conversions, replay: replay)
        guard let candidate = input.candidates.first,
              LabelSourceAdmission.verify(input, candidate: candidate, encoder: encoder, digester: digester, conversions: conversions,
                                          replay: replay) else {
            throw LabelPhotoConfirmationError.notVerified
        }
        return input
    }
}

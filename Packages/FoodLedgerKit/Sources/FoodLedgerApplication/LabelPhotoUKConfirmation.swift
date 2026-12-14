import Foundation
import FoodLedgerDomain

/// What Confirm shows for one UK English label photo read, and the person's resolutions so far
/// (docs/label-photo-ai-uk-v1.md U2 and section 6). A value: every action returns a new review.
/// Nothing here saves.
public struct LabelPhotoUKReview: Equatable, Sendable {
    public let reading: LabelPhotoReading
    public let image: LabelPhotoManifest.Image
    public let request: LabelPhotoManifest.Request
    public let response: LabelPhotoManifest.Response
    public let locations: LabelPhotoManifest.Locations
    public let storedHeaderID: String
    public let flags: [PastedLabelManifest.Flag]
    public let checksFailed: [LabelPhotoManifest.FailedCheck]
    /// Every value to check, from the same rule the verifier recomputes.
    public internal(set) var findings: LabelPhotoAttentionUK.Findings
    public internal(set) var resolutions: [String: LabelPhotoUKManifest.Attention]
    public internal(set) var corrections: [PastedLabelManifest.Correction]
    /// The item each correction is bound to, index for index (the manifest's `correction_items`).
    public internal(set) var correctionItems: [String] = []
    /// Salt entered for an unread salt cell, as its frozen conversion, keyed by item.
    public internal(set) var enteredConversions: [String: PastedLabelManifest.Conversion] = [:]
    /// Confirm column choice (docs/confirm-column-choice-v1.md 16.2): the person's switch to a column
    /// other than the fixed rule's. Nil on every unswitched review, which builds today's v1 manifest.
    public internal(set) var columnChoice: LabelColumnChoice?
    /// The chosen column's own admitted conversions after a switch; nil otherwise.
    var columnConversions: [PastedLabelManifest.Conversion]?

    init(reading: LabelPhotoReading, image: LabelPhotoManifest.Image, request: LabelPhotoManifest.Request,
         response: LabelPhotoManifest.Response, locations: LabelPhotoManifest.Locations, storedHeaderID: String,
         flags: [PastedLabelManifest.Flag], checksFailed: [LabelPhotoManifest.FailedCheck], findings: LabelPhotoAttentionUK.Findings) {
        self.reading = reading; self.image = image; self.request = request; self.response = response; self.locations = locations
        self.storedHeaderID = storedHeaderID; self.flags = flags; self.checksFailed = checksFailed; self.findings = findings
        resolutions = [:]; corrections = []
    }

    /// The items still needing the person, in order. Log is enabled only when this is empty.
    public var unresolved: [String] { LabelPhotoAttentionUK.unresolved(findings, resolutions: resolutions.mapValues(\.resolution)) }
    public var canLog: Bool { unresolved.isEmpty }

    /// What the UK mapping read beyond the candidate's shape (unread and not-declared cells, an unread
    /// pack line, header states).
    public var details: LabelPhotoUKManifest.ReadDetails { reading.ukDetails ?? .empty }

    /// The as-sold projection the stored column and the offered columns are chosen from (U4).
    public var soldCandidate: PastedLabelManifest.Candidate { LabelPhotoUKSource.soldCandidate(reading.candidate, details: details) }
    /// U3: the as-sold cells that printed an exact 0 (Confirm shows the zero note when a stored one did).
    public var printedZeroCells: [String] { LabelPhotoUKManifest.printedZeroCells(reading.candidate, details: details) }
    /// U3: the cells printed as `Trace`, `Tr`, a dash or "negligible": shown as "Not declared", never stored.
    public var notDeclaredCells: [LabelPhotoUKManifest.Cell] { details.notDeclaredCells }
    /// U4: the columns printed as prepared: shown as "As prepared, not stored", never offered.
    public var preparedHeaderIDs: Set<String> { details.preparedHeaderIDs }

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
        LabelPhotoUKSource.storedServingWeight(candidate: reading.candidate, storedHeaderID: storedHeaderID)
    }

    /// The one rule for the person's serving size: it may be corrected or entered only when the
    /// stored column is per 100 g or 100 ml, where the serving size is a conversion option. A
    /// per-serving stored column's basis is fixed by the mapping alone, so its serving line is only
    /// checked or left unknown.
    public var servingSizeEditable: Bool {
        LabelPhotoUKSource.servingSizeEditable(candidate: reading.candidate, storedHeaderID: storedHeaderID)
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

    /// The unread cell behind an item, if it is one.
    func unreadCell(_ item: String) -> LabelPhotoUKManifest.Cell? {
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

// MARK: Read-only accessors for Confirm's presentation (U3)

extension LabelPhotoUKReview {
    /// The read cell behind an item, or nil.
    public func readCell(_ item: String) -> PastedLabelManifest.Candidate.Cell? { cell(item) }

    /// The printed but unread cell behind an item, or nil.
    public func unreadCellItem(_ item: String) -> LabelPhotoUKManifest.Cell? { unreadCell(item) }

    /// The person's correction or entry bound to an item, or nil.
    public func correction(for item: String) -> PastedLabelManifest.Correction? {
        correctionItems.firstIndex(of: item).map { corrections[$0] }
    }

    /// The conversion a read cell is the source of (salt feeding sodium), or nil.
    public func conversion(fromSource item: String) -> PastedLabelManifest.Conversion? {
        guard let cell = cell(item) else { return nil }
        return storedConversions.first { $0.sourceRowID == cell.rowID && $0.sourceHeaderID == cell.headerID }
    }

    /// Whether the label prints this serving line not at all (neither read nor unread).
    public func isUnprintedServingLine(_ item: String) -> Bool { isUnprintedLine(item) }

    /// The not-declared cell behind an item (`Trace`, `Tr`, a dash or "negligible"), or nil.
    public func notDeclaredCell(_ item: String) -> LabelPhotoUKManifest.Cell? { details.notDeclaredCells.first { $0.item == item } }

    /// Whether the person may enter their own value for a not-declared cell (U3 implementation note,
    /// 12.3): only in the stored column, only when it is the one row of its nutrient printed there
    /// (read, unread or not declared), and only for a ledger nutrient, or for salt when sodium may be
    /// calculated from it (`salt_to_sodium_v1`, the UK conversion admission). The cell stays not
    /// declared on the label; the entry is the person's value, never a zero and never an item.
    public func acceptsEntry(forNotDeclared item: String) -> Bool {
        LabelPhotoUKSource.notDeclaredEntryAllowed(item, candidate: reading.candidate, details: details, storedHeaderID: storedHeaderID)
    }

    /// The unit the person's value for a not-declared cell is entered in: grams for salt (stored as
    /// calculated sodium), else the nutrient's ledger unit; nil when no entry is accepted.
    public func entryUnit(forNotDeclared item: String) -> String? {
        guard acceptsEntry(forNotDeclared: item), let cell = notDeclaredCell(item) else { return nil }
        return cell.nutrient == "salt" ? "g" : PastedLabelSource.ledgerKeys[cell.nutrient]?.canonicalUnit.rawValue
    }
}

/// The UK English label photo Confirm builder (docs/label-photo-ai-uk-v1.md sections 6 and 7): as
/// `LabelPhotoJapanConfirmation`, with the UK attention set and manifest, and no bulk action (U2): each
/// item is checked, corrected, entered or left unknown on its own. It never saves.
public struct LabelPhotoUKConfirmation: Sendable {
    private let clock: any LedgerClock
    private let encoder: any CanonicalEncoding
    private let digester: any Digesting
    private let conversions: (any PastedLabelConversionChecking)?
    private let saltConverter: (any LabelSaltToSodiumConverting)?
    private let columnConversions: (any PastedLabelColumnConverting)?

    /// `columnConversions` computes a switched column's conversions (docs/confirm-column-choice-v1.md
    /// 16.1); without it no switch is offered.
    public init(clock: any LedgerClock, encoder: any CanonicalEncoding, digester: any Digesting,
                conversions: (any PastedLabelConversionChecking)?, saltConverter: (any LabelSaltToSodiumConverting)? = nil,
                columnConversions: (any PastedLabelColumnConverting)? = nil) {
        self.clock = clock; self.encoder = encoder; self.digester = digester; self.conversions = conversions
        self.saltConverter = saltConverter; self.columnConversions = columnConversions
    }

    private var now: Int64 { PastedLabelBasisChoice.milliseconds(clock.now()) }

    /// Whether this builder can switch columns (a converter is wired).
    public var switchesColumns: Bool { columnConversions != nil }

    /// The review of the column the person chose, from the same reading: nothing is read or sent
    /// again (docs/confirm-column-choice-v1.md 16.3). Every resolution, correction, entry and entered
    /// salt conversion is cleared, the attention set is recomputed for the new column, and the
    /// conversions are the new column's, admitted by the UK rule. Only as-sold columns are offered
    /// (U4): the offered list and the fixed rule are the frozen ones on the as-sold projection. The
    /// fixed rule's column again gives the unswitched review; any other must be offered (15.3).
    public func switchColumn(to headerID: String, in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
        let candidate = review.reading.candidate
        let sold = review.soldCandidate
        guard let converter = columnConversions, let starting = PastedLabelSource.fixedRuleHeaderID(sold),
              starting == review.reading.storedHeaderID else {
            throw LabelPhotoConfirmationError.columnNotOffered(headerID)
        }
        let offered = LabelColumnOptions.offeredHeaderIDs(sold)
        guard headerID == starting || offered.contains(headerID) else { throw LabelPhotoConfirmationError.columnNotOffered(headerID) }
        var next = LabelPhotoUKReview(reading: review.reading, image: review.image, request: review.request, response: review.response,
                                         locations: review.locations, storedHeaderID: headerID, flags: review.flags,
                                         checksFailed: review.checksFailed, findings: .init(items: [], checks: []))
        if headerID != starting {
            next.columnChoice = LabelColumnChoice(headerID: headerID, offered: offered, at: max(review.response.completedAt, now))
            let details = review.details
            next.columnConversions = converter.conversions(for: candidate, headerID: headerID).filter {
                LabelPhotoUKSource.conversionAdmitted(target: $0.nutrient, headerID: headerID, candidate: candidate, details: details)
            }
        }
        let provisional = try manifest(next, details: PastedLabelDetails(name: "provisional"), attention: [])
        next.findings = try LabelPhotoUKSource.attention(provisional)
        return next
    }

    public func review(reading: LabelPhotoReading, image: PreparedLabelImage, reply: LabelPhotoWireReply,
                       request: LabelPhotoManifest.Request, locations: LabelPhotoManifest.Locations) throws -> LabelPhotoUKReview {
        guard reading.format == .uk else { throw LabelPhotoConfirmationError.mismatch("format") }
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
        let review = LabelPhotoUKReview(reading: reading, image: image.manifestImage, request: request, response: response,
                                           locations: locations, storedHeaderID: stored, flags: flags, checksFailed: failed,
                                           findings: .init(items: [], checks: []))
        let provisional = try manifest(review, details: PastedLabelDetails(name: "provisional"), attention: [])
        let findings = try LabelPhotoUKSource.attention(provisional)
        return LabelPhotoUKReview(reading: reading, image: review.image, request: request, response: response, locations: locations,
                                     storedHeaderID: stored, flags: flags, checksFailed: failed, findings: findings)
    }

    /// "Matches the photo" on one item.
    public func check(_ item: String, in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
        try resolve(item, .checked, correction: nil, in: review)
    }

    /// "Leave unknown": the value, and every value of its nutrient in its column, is stored unknown.
    /// Refused while another row of that nutrient in that column holds the person's correction or
    /// entry (left unknown wins, so the two cannot both be logged); the person resolves that row first.
    public func leaveUnknown(_ item: String, in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
        if let (nutrient, header) = review.row(item),
           review.rows(nutrient, header).contains(where: { $0 != item && [.corrected, .entered].contains(review.resolutions[$0]?.resolution) }) {
            throw LabelPhotoConfirmationError.notCorrectable(item)
        }
        return try resolve(item, .leftUnknown, correction: nil, in: review)
    }

    /// "Correct": the person's value for a cell of the stored column or the serving size line.
    public func correct(_ item: String, value: PastedLabelManifest.Correction.Value,
                        in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
        if item == PastedLabelManifest.Correction.servingSize, !review.servingSizeEditable {
            throw LabelPhotoConfirmationError.notCorrectable(item)
        }
        // A row whose nutrient is left unknown in its column takes no value (left unknown wins).
        if let (nutrient, header) = review.row(item),
           review.rows(nutrient, header).contains(where: { review.resolutions[$0]?.resolution == .leftUnknown }) {
            throw LabelPhotoConfirmationError.notCorrectable(item)
        }
        // A printed but unread value (`0,5g`, a range) may be entered by the person, in the stored column,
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
                      in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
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

    /// The person's own value for a not-declared cell (U3 implementation note, 12.3): an entry bound to
    /// that cell, in the nutrient's ledger unit (salt in grams, stored as sodium calculated by the frozen
    /// `salt_to_sodium_v1`). It resolves no item, because a not-declared cell is none, so Log still waits
    /// for every item. A new value replaces the person's earlier one for that cell.
    public func enter(notDeclared item: String, value: PastedLabelManifest.Correction.Value,
                      in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
        guard let cell = review.notDeclaredCell(item), review.acceptsEntry(forNotDeclared: item) else {
            throw LabelPhotoConfirmationError.notCorrectable(item)
        }
        guard ["=", "<", "<="].contains(value.comparator), PastedLabelSource.amount(value.decimalText) != nil else {
            throw LabelPhotoConfirmationError.invalidValue(item)
        }
        let column = review.storedHeaderID
        var updated = review
        if cell.nutrient == "salt" {
            guard value.unit == "g", let saltConverter,
                  let record = saltConverter.sodium(fromSaltText: value.decimalText, comparator: value.comparator, sourceHeaderID: column,
                                                    sourceRowID: cell.rowID) else {
                throw LabelPhotoConfirmationError.invalidValue(item)
            }
            let entry = PastedLabelManifest.Correction(kind: .entered, nutrient: "sodium", rowID: nil, headerID: column, recognised: nil,
                corrected: .init(decimalText: record.storedText, unit: "mg", comparator: record.comparator ?? "="), at: clock.now())
            updated.replaceCorrection(for: item, with: entry)
            updated.enteredConversions[item] = record
            return updated
        }
        guard let key = PastedLabelSource.ledgerKeys[cell.nutrient], value.unit == key.canonicalUnit.rawValue else {
            throw LabelPhotoConfirmationError.invalidValue(item)
        }
        updated.replaceCorrection(for: item, with: PastedLabelManifest.Correction(kind: .entered, nutrient: cell.nutrient, rowID: nil,
            headerID: column, recognised: nil, corrected: value, at: clock.now()))
        updated.enteredConversions[item] = nil
        return updated
    }

    /// Removes the person's value for a not-declared cell: the nutrient is unknown again.
    public func removeEntry(notDeclared item: String, in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
        guard review.notDeclaredCell(item) != nil else { throw LabelPhotoConfirmationError.notCorrectable(item) }
        var updated = review
        updated.replaceCorrection(for: item, with: nil)
        updated.enteredConversions[item] = nil
        return updated
    }

    /// Salt (g) for an unread salt cell, when no sodium row is printed (read, unread or not declared)
    /// in the stored column:
    /// converted by the frozen `salt_to_sodium_v1` into an entered sodium value bound to that row.
    private func enterSalt(_ item: String, unread: LabelPhotoUKManifest.Cell, value: PastedLabelManifest.Correction.Value,
                           in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
        let column = review.storedHeaderID
        let candidate = review.reading.candidate
        let admitted = LabelPhotoUKSource.conversionAdmitted(target: "sodium", headerID: column, candidate: candidate, details: review.details)
        guard unread.headerID == column, admitted, let saltConverter else { throw LabelPhotoConfirmationError.notCorrectable(item) }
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
                         in review: LabelPhotoUKReview) throws -> LabelPhotoUKReview {
        guard let found = review.findings.items.first(where: { $0.id == item }) else { throw LabelPhotoConfirmationError.notAnItem(item) }
        var updated = review
        updated.enteredConversions[item] = nil
        updated.replaceCorrection(for: item, with: correction)
        updated.resolutions[item] = LabelPhotoUKManifest.Attention(item: item, reasons: found.reasons, resolution: resolution, at: now)
        return updated
    }

    /// The manifest as logged, of the version the review calls for: v1 without a column choice (exactly
    /// today's bytes), v2 with one (16.2). The choice is stamped between the reply and the capture.
    public func evidenceManifest(_ review: LabelPhotoUKReview, details: PastedLabelDetails,
                                 capturedAt: Date? = nil) throws -> LabelPhotoUKEvidenceManifest {
        let members = try manifest(review, details: details, capturedAt: capturedAt)
        let captured = capturedAt.map(PastedLabelBasisChoice.milliseconds)
        let choice = review.columnChoice.map { choice in
            LabelColumnChoice(headerID: choice.headerID, offered: choice.offered,
                              at: max(review.response.completedAt, captured.map { min(choice.at, $0) } ?? choice.at))
        }
        return LabelPhotoUKEvidenceManifest(members, columnChoice: choice)
    }

    /// The manifest's v1 members as logged. Refused while any item is unresolved. After a switch they
    /// are written inside v2 (`evidenceManifest`), never alone.
    public func manifest(_ review: LabelPhotoUKReview, details: PastedLabelDetails, capturedAt: Date? = nil) throws -> LabelPhotoUKManifest {
        let unresolved = review.unresolved
        guard unresolved.isEmpty else { throw LabelPhotoConfirmationError.unresolved(unresolved) }
        let captured = capturedAt.map(PastedLabelBasisChoice.milliseconds)
        let records = review.findings.items.compactMap { item -> LabelPhotoUKManifest.Attention? in
            guard let record = review.resolutions[item.id] else { return nil }
            let at = max(review.response.completedAt, captured.map { min(record.at, $0) } ?? record.at)
            return LabelPhotoUKManifest.Attention(item: record.item, reasons: record.reasons, resolution: record.resolution, at: at)
        }
        return try manifest(review, details: details, attention: records)
    }

    private func manifest(_ review: LabelPhotoUKReview, details: PastedLabelDetails,
                          attention: [LabelPhotoUKManifest.Attention]) throws -> LabelPhotoUKManifest {
        let name = details.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LabelPhotoConfirmationError.nameMissing }
        let brand = details.brand?.trimmingCharacters(in: .whitespacesAndNewlines)
        func build(_ identity: PastedLabelManifest.IdentityMapping) -> LabelPhotoUKManifest {
            LabelPhotoUKManifest(image: review.image, request: review.request, response: review.response, identityMapping: identity,
                candidate: review.reading.candidate, locations: review.locations, storedHeaderID: review.storedHeaderID,
                conversions: review.conversionsShown, flagsShown: review.flags, checksFailed: review.checksFailed,
                corrections: review.corrections, attention: attention,
                enteredConversions: (review.findings.items.map(\.id) + review.notDeclaredCells.map(\.item))
                    .compactMap { review.enteredConversions[$0] }, readDetails: review.details,
                correctionItems: review.correctionItems,
                name: name, brand: brand)
        }
        let provisional = build(try .init(fortificationAnswer: details.fortification, servingBasis: .per100Grams))
        let basis = try PastedLabelSource.storedBasis(LabelPhotoUKSource.projection(provisional, columnChoice: review.columnChoice))
        return build(try .init(fortificationAnswer: details.fortification, servingBasis: basis))
    }

    /// Display input while items are unresolved: each unresolved item shown as left unknown. Log
    /// builds its input with `confirmation`, which refuses an unresolved review.
    public func preview(_ review: LabelPhotoUKReview, details: PastedLabelDetails, imageEvidenceID: EvidenceID,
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
    public func confirmation(_ review: LabelPhotoUKReview, details: PastedLabelDetails, imageEvidenceID: EvidenceID,
                             manifestEvidenceID: EvidenceID, attachment: AttachmentDescriptor?,
                             locale: LedgerText) throws -> PopulatedFoodConfirmation {
        let now = max(clock.now(), Date(timeIntervalSince1970: TimeInterval(review.response.completedAt) / 1_000))
        let manifest = try evidenceManifest(review, details: details, capturedAt: now)
        let input = try LabelPhotoUKSource.confirmation(evidenceManifest: manifest, imageEvidenceID: imageEvidenceID,
            manifestEvidenceID: manifestEvidenceID, attachment: attachment, capturedAt: now, locale: locale, encoder: encoder,
            digester: digester, conversions: conversions)
        // A UK record is routed to the UK verifier and never calls the Japan replay port
        // (docs/label-photo-ai-japan-ranges-v1.md 7.3), so none is passed.
        guard let candidate = input.candidates.first,
              LabelSourceAdmission.verify(input, candidate: candidate, encoder: encoder, digester: digester, conversions: conversions,
                                          replay: nil) else {
            throw LabelPhotoConfirmationError.notVerified
        }
        return input
    }
}

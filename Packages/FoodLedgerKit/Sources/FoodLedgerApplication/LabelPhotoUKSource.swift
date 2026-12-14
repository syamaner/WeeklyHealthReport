import Foundation
import FoodLedgerDomain

/// The ledger records a `label-photo-ai-uk-v1` (or `-v2`) manifest stands for, and their verification
/// (docs/label-photo-ai-uk-v1.md sections 4, 5 and 7). The UK twin of `LabelPhotoJapanSource`: the same
/// source ID and release shape (so values export as `label_checked_by_you`), its own manifest,
/// versions, attention rule and serving method. As-prepared columns are dropped first (the as-sold
/// projection, U4); the frozen pasted rules then derive the stored column, basis, offered columns,
/// nutrients, conversions and servings from that projection, called not copied. Verification reads
/// the stored manifest and never re-runs the mapping, the gate or the checks. It rejects Taiwan and
/// Japan evidence, and their verifiers reject this route's.
public enum LabelPhotoUKSource {
    public static let sourceID = LabelPhotoSource.sourceID
    /// The routes a UK manifest may name (append-only): route v3, current when UK was built.
    public static let admittedRoutes: [LabelPhotoRoute.Route] = [LabelPhotoRoute.v3Global]

    /// `<route>:<model>@<endpoint>:<instruction>:<mapping>:<gate>:<arithmetic>:<jurisdiction>:<consistency>:<conversion>:<serving>:<locator>:<attention>`.
    public static func pipeline(_ manifest: LabelPhotoUKManifest) -> String {
        [manifest.routeVersion, manifest.request.model + "@" + manifest.request.endpoint, manifest.request.instructionVersion,
         manifest.mappingVersion, manifest.gateVersion, manifest.arithmeticVersion, manifest.arithmeticJurisdiction,
         manifest.consistencyVersion, manifest.conversionVersion, manifest.servingVersion, manifest.locations.locatorVersion,
         manifest.attentionVersion].joined(separator: ":")
    }

    /// Closed and append-only: the pipelines a UK manifest may name. Pinned by a test.
    public static let admittedPipelines: [String] = LabelPhotoSource.admittedLocatorVersions.flatMap { locator in
        admittedRoutes.map { route in
            [route.version, route.model + "@" + route.endpoint, LabelPhotoUKManifest.instructionVersion,
             LabelPhotoUKManifest.mappingVersion, LabelPhotoUKManifest.gateVersion, LabelPhotoUKManifest.arithmeticVersion,
             LabelPhotoUKManifest.arithmeticJurisdiction, LabelPhotoManifest.consistencyVersion, LabelPhotoUKManifest.conversionVersion,
             LabelPhotoUKManifest.servingVersion, locator, LabelPhotoAttentionUK.version].joined(separator: ":")
        }
    }

    /// The release schema of a stored UK manifest of either version
    /// (`label-photo-ai-uk-v1:uk_nutrition_declaration`, or `-v2` after a switch).
    public static func schemaVersion(_ manifest: LabelPhotoUKEvidenceManifest) -> String {
        manifest.version + ":" + manifest.members.labelFormat
    }

    // MARK: The as-sold projection (U4)

    /// The candidate without its as-prepared headers and their cells: what the frozen stored-column,
    /// basis and offered-column rules see, in the mapping and the verifier alike, so they can never
    /// store or offer a prepared column (the frozen `headerID` takes the first per 100 header whatever
    /// its state).
    public static func soldCandidate(_ candidate: PastedLabelManifest.Candidate,
                                     details: LabelPhotoUKManifest.ReadDetails) -> PastedLabelManifest.Candidate {
        let prepared = details.preparedHeaderIDs
        guard !prepared.isEmpty else { return candidate }
        return PastedLabelManifest.Candidate(route: candidate.route, inputSHA256: candidate.inputSHA256, declined: candidate.declined,
            declineReasons: candidate.declineReasons, wouldMarkReady: candidate.wouldMarkReady, language: candidate.language,
            servingSize: candidate.servingSize, servingsPerPack: candidate.servingsPerPack,
            headers: candidate.headers.filter { !prepared.contains($0.headerID) },
            cells: candidate.cells.filter { !prepared.contains($0.headerID) }, warnings: candidate.warnings)
    }

    /// The columns a person may switch to: the frozen rule on the as-sold projection.
    public static func offeredHeaderIDs(_ candidate: PastedLabelManifest.Candidate, details: LabelPhotoUKManifest.ReadDetails) -> [String] {
        LabelColumnOptions.offeredHeaderIDs(soldCandidate(candidate, details: details))
    }

    /// The fixed rule's column: the frozen rule on the as-sold projection.
    public static func fixedRuleHeaderID(_ candidate: PastedLabelManifest.Candidate, details: LabelPhotoUKManifest.ReadDetails) -> String? {
        PastedLabelSource.fixedRuleHeaderID(soldCandidate(candidate, details: details))
    }

    /// As `LabelPhotoJapanSource.projection`, on the as-sold projection: a value left unknown takes
    /// every cell of its nutrient in its column out, with any conversion from those cells, and a
    /// left-unknown row wins for its nutrient in its column, read or unread. With a recorded column
    /// choice it is a pasted v3 carrying the choice; a chosen per-portion column keeps rule A (its
    /// own header weight), so the other per-portion columns are left out.
    static func projection(_ manifest: LabelPhotoUKManifest, columnChoice: LabelColumnChoice? = nil) -> PastedLabelEvidenceManifest {
        let leftUnknown = Set(manifest.attention.filter { $0.resolution == .leftUnknown }.map(\.item))
        let candidate = soldCandidate(manifest.candidate, details: manifest.readDetails)
        let unknownInColumn = leftUnknownColumns(manifest)
        let chosenPerServing = columnChoice != nil
            && candidate.headers.first { $0.headerID == manifest.storedHeaderID }?.basis == "per_serving"
        let leftOut = Set(chosenPerServing
            ? candidate.headers.filter { $0.basis == "per_serving" && $0.headerID != manifest.storedHeaderID }.map(\.headerID) : [])
        let headers = candidate.headers.filter { !leftOut.contains($0.headerID) }
        let cells = candidate.cells.filter { !unknownInColumn.contains($0.nutrient + "@" + $0.headerID) && !leftOut.contains($0.headerID) }
        let kept = Set(cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) })
        let projected = PastedLabelManifest.Candidate(route: candidate.route, inputSHA256: candidate.inputSHA256, declined: candidate.declined,
            declineReasons: candidate.declineReasons, wouldMarkReady: candidate.wouldMarkReady, language: candidate.language,
            servingSize: projectedServingSize(manifest, lineLeftUnknown: leftUnknown.contains(PastedLabelManifest.Correction.servingSize)),
            servingsPerPack: leftUnknown.contains(PastedLabelManifest.Correction.servingsPerPack) ? nil : candidate.servingsPerPack,
            headers: headers, cells: cells, warnings: candidate.warnings)
        let conversions = manifest.conversions.filter { kept.contains(LabelPhotoManifest.cellItem(rowID: $0.sourceRowID, headerID: $0.sourceHeaderID)) }
        return LabelPhotoSource.pastedProjection(of: manifest.image.sha256, gateVersion: manifest.gateVersion,
            arithmeticVersion: manifest.arithmeticVersion, conversionVersion: manifest.conversionVersion, labelFormat: manifest.labelFormat,
            launchScope: manifest.launchScope, identityMapping: manifest.identityMapping, candidate: projected,
            storedHeaderID: manifest.storedHeaderID, conversions: conversions, flagsShown: manifest.flagsShown,
            corrections: manifest.corrections, warningsShown: manifest.warningsShown, name: manifest.name, brand: manifest.brand,
            columnChoice: columnChoice)
    }

    /// Section 4, Salt: one rule for every conversion in a column (salt to sodium, kJ to kcal),
    /// mirroring Japan's in full: admitted only when its target is printed nowhere in that column
    /// (read, unread or not declared) and exactly one row of its source nutrient is printed there
    /// (read, unread or not declared, any unit). A `Trace` sodium row means no sodium from salt.
    public static func conversionAdmitted(target: String, headerID: String, candidate: PastedLabelManifest.Candidate,
                                          details: LabelPhotoUKManifest.ReadDetails) -> Bool {
        guard let rule = PastedLabelSource.rules.values.first(where: { $0.nutrient == target }) else { return false }
        let printed = { (nutrient: String) in
            candidate.cells.filter { $0.headerID == headerID && $0.nutrient == nutrient && $0.basis != "reference_intake" }.count
                + details.unreadCells.filter { $0.headerID == headerID && $0.nutrient == nutrient }.count
                + details.notDeclaredCells.filter { $0.headerID == headerID && $0.nutrient == nutrient }.count
        }
        return printed(rule.nutrient) == 0 && printed(rule.sourceNutrient) == 1
    }

    /// The per-portion stored column's weight as the basis (rule A, Japan section 5): its header's own
    /// exact weight, else none (per 1 count). A serving line's weight is never borrowed.
    public static func storedServingWeight(candidate: PastedLabelManifest.Candidate,
                                           storedHeaderID: String) -> PastedLabelManifest.Candidate.ServingSize? {
        guard let header = candidate.headers.first(where: { $0.headerID == storedHeaderID }), header.basis == "per_serving",
              let exact = LabelPhotoUKManifest.exactServingMass(header.printedText) else { return nil }
        return .init(printedText: header.printedText, decimalText: exact.number, unit: exact.unit,
                     canonicalUnit: LabelPhotoUKManifest.canonicalUnit(exact.unit))
    }

    /// Whether the person's serving size may be recorded: only beside a per 100 g or ml stored column.
    public static func servingSizeEditable(candidate: PastedLabelManifest.Candidate, storedHeaderID: String) -> Bool {
        guard let header = candidate.headers.first(where: { $0.headerID == storedHeaderID }) else { return false }
        return header.basis == "per_100g" || header.basis == "per_100ml"
    }

    static func projectedServingSize(_ manifest: LabelPhotoUKManifest, lineLeftUnknown: Bool) -> PastedLabelManifest.Candidate.ServingSize? {
        let stored = manifest.candidate.headers.first { $0.headerID == manifest.storedHeaderID }
        if stored?.basis == "per_serving" {
            return storedServingWeight(candidate: manifest.candidate, storedHeaderID: manifest.storedHeaderID)
        }
        return lineLeftUnknown ? nil : manifest.candidate.servingSize
    }

    /// The nutrient and column pairs a left-unknown resolution makes unknown (read and unread rows).
    static func leftUnknownColumns(_ manifest: LabelPhotoUKManifest) -> Set<String> {
        Set(leftUnknownPairs(manifest).map { $0.nutrient + "@" + $0.headerID })
    }

    static func leftUnknownPairs(_ manifest: LabelPhotoUKManifest) -> [(nutrient: String, headerID: String)] {
        let leftUnknown = Set(manifest.attention.filter { $0.resolution == .leftUnknown }.map(\.item))
        let read = manifest.candidate.cells.filter { leftUnknown.contains(LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID)) }
            .map { ($0.nutrient, $0.headerID) }
        let unread = manifest.readDetails.unreadCells.filter { leftUnknown.contains($0.item) }.map { ($0.nutrient, $0.headerID) }
        return (read + unread).map { (nutrient: $0.0, headerID: $0.1) }
    }

    /// The locator's records with one `not_found` record for a printed but unread servings-per-pack
    /// line, which has no value for the locator to look for (the Japan rule).
    public static func locationsWithUnreadLines(_ locations: LabelPhotoManifest.Locations, candidate: PastedLabelManifest.Candidate,
                                                details: LabelPhotoUKManifest.ReadDetails) -> LabelPhotoManifest.Locations {
        let line = PastedLabelManifest.Correction.servingsPerPack
        guard details.unreadServingsPerPack != nil, candidate.servingsPerPack == nil,
              !locations.records.contains(where: { $0.item == line }) else { return locations }
        return LabelPhotoManifest.Locations(locatorVersion: locations.locatorVersion, visionRevision: locations.visionRevision,
                                            languages: locations.languages,
                                            records: locations.records + [.init(item: line, status: .notFound, region: nil)])
    }

    // MARK: Attention

    /// The attention set the stored locations, flags and failed checks yield under
    /// `label-photo-attention-uk-v1`: every candidate cell (as-prepared and %RI cells included) and
    /// printed serving line has exactly one location record, and nothing else has one.
    public static func attention(_ manifest: LabelPhotoUKManifest) throws -> LabelPhotoAttentionUK.Findings {
        var byItem: [String: LabelPhotoManifest.Location] = [:]
        for record in manifest.locations.records {
            guard byItem.updateValue(record, forKey: record.item) == nil else { throw LabelPhotoSourceError.invalidManifest("location twice") }
            switch (record.status, record.region) {
            case (.found, let region?) where region.isInsideUnitSquare: break
            case (.notFound, nil), (.ambiguous, nil): break
            default: throw LabelPhotoSourceError.invalidManifest("region")
            }
        }
        let candidate = manifest.candidate
        var expected = candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) }
        if candidate.servingSize != nil { expected.append(PastedLabelManifest.Correction.servingSize) }
        if candidate.servingsPerPack != nil || manifest.readDetails.unreadServingsPerPack != nil {
            expected.append(PastedLabelManifest.Correction.servingsPerPack)
        }
        guard Set(expected).count == expected.count, Set(expected) == Set(byItem.keys) else {
            throw LabelPhotoSourceError.invalidManifest("locations")
        }
        let cells = candidate.cells.map { cell -> LabelPhotoAttention.Cell in
            let item = LabelPhotoManifest.cellItem(rowID: cell.rowID, headerID: cell.headerID)
            return LabelPhotoAttention.Cell(id: item, nutrient: cell.nutrient, basis: cell.basis, known: true, location: byItem[item]!.status)
        }
        let lines = [PastedLabelManifest.Correction.servingSize, PastedLabelManifest.Correction.servingsPerPack].compactMap { id in
            byItem[id].map { LabelPhotoAttention.ServingLine(id: id, location: $0.status) }
        }
        let flagged = Set(manifest.flagsShown.compactMap { LabelReading.Flag(code: $0.code, concerns: $0.concerns).nutrient })
        let failed = manifest.checksFailed.map { LabelPhotoAttention.FailedCheck(name: $0.name, basis: $0.basis, nutrient: $0.nutrient, child: $0.child) }
        return LabelPhotoAttentionUK.items(cells: cells,
                                           itemCells: LabelPhotoAttentionUK.itemCells(candidate, details: manifest.readDetails,
                                                                                      storedHeaderID: manifest.storedHeaderID),
                                           unreadItems: LabelPhotoAttentionUK.unreadItems(candidate, details: manifest.readDetails),
                                           servingLines: lines, gateFlaggedNutrients: flagged, failedChecks: failed)
    }

    /// The stored attention records equal the recomputed set exactly, each resolved, and every
    /// resolution agrees with the corrections.
    static func checkAttention(_ manifest: LabelPhotoUKManifest, evidence: CaptureEvidence) throws {
        guard manifest.checksFailed.allSatisfy({ LabelPhotoSource.checkNames.contains($0.name) }) else {
            throw LabelPhotoSourceError.invalidManifest("check name")
        }
        let findings = try attention(manifest)
        guard manifest.attention.map(\.item) == findings.items.map(\.id),
              manifest.attention.map(\.reasons) == findings.items.map(\.reasons),
              manifest.warningsShown == manifest.checksFailed.map(\.warningCode) else {
            throw LabelPhotoSourceError.invalidManifest("attention")
        }
        let captured = PastedLabelBasisChoice.milliseconds(evidence.capturedAt)
        for record in manifest.attention {
            guard manifest.response.completedAt <= record.at, record.at <= captured else {
                throw LabelPhotoSourceError.invalidManifest("attention time")
            }
        }
        try checkCorrectionBindings(manifest)
    }

    /// Whether the person may enter a value for a not-declared cell (U3 implementation note, 12.3): it is
    /// in the stored column (as sold), it is the only row of its nutrient printed there (read, unread or
    /// not declared), and its nutrient is a ledger key, or salt when the UK conversion admission lets
    /// sodium be calculated from it. The builder and the verifier ask this one rule.
    public static func notDeclaredEntryAllowed(_ item: String, candidate: PastedLabelManifest.Candidate,
                                               details: LabelPhotoUKManifest.ReadDetails, storedHeaderID: String) -> Bool {
        guard let cell = details.notDeclaredCells.first(where: { $0.item == item }), cell.headerID == storedHeaderID,
              !details.preparedHeaderIDs.contains(cell.headerID) else { return false }
        let printed = candidate.cells.filter { $0.headerID == cell.headerID && $0.nutrient == cell.nutrient && $0.basis != "reference_intake" }.count
            + details.unreadCells.filter { $0.headerID == cell.headerID && $0.nutrient == cell.nutrient }.count
            + details.notDeclaredCells.filter { $0.headerID == cell.headerID && $0.nutrient == cell.nutrient }.count
        guard printed == 1 else { return false }
        if cell.nutrient == "salt" {
            return conversionAdmitted(target: "sodium", headerID: cell.headerID, candidate: candidate, details: details)
        }
        return PastedLabelSource.ledgerKeys[cell.nutrient] != nil
    }

    /// Every correction is bound, by `correction_items`, to exactly one item and agrees with it (the
    /// Japan rule): a read cell's names that cell; an unread cell's is an entry of its nutrient (sodium
    /// for an unread salt row) in its column; a serving line's names the line. A not-declared cell is no
    /// item, but the person may enter a value for it (12.3): its entry names that nutrient (sodium for
    /// salt) in the stored column, under `notDeclaredEntryAllowed`, with no resolution, and nothing else
    /// supplies that nutrient there.
    static func checkCorrectionBindings(_ manifest: LabelPhotoUKManifest) throws {
        guard manifest.correctionItems.count == manifest.corrections.count,
              Set(manifest.correctionItems).count == manifest.correctionItems.count else {
            throw LabelPhotoSourceError.invalidManifest("correction bindings")
        }
        let cells = Dictionary(uniqueKeysWithValues: manifest.candidate.cells.map {
            (LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID), $0)
        })
        let unread = Dictionary(manifest.readDetails.unreadCells.map { ($0.item, $0) }, uniquingKeysWith: { first, _ in first })
        let resolutions = Dictionary(manifest.attention.map { ($0.item, $0.resolution) }, uniquingKeysWith: { first, _ in first })
        let lines = [PastedLabelManifest.Correction.servingSize, PastedLabelManifest.Correction.servingsPerPack]
        let notDeclared = Dictionary(manifest.readDetails.notDeclaredCells.map { ($0.item, $0) }, uniquingKeysWith: { first, _ in first })
        for (item, correction) in zip(manifest.correctionItems, manifest.corrections) {
            if cells[item] == nil, unread[item] == nil, let cell = notDeclared[item] {
                let others = zip(manifest.correctionItems, manifest.corrections).contains {
                    $0.0 != item && $0.1.nutrient == correction.nutrient && $0.1.headerID == correction.headerID
                }
                guard resolutions[item] == nil, correction.kind == .entered, correction.rowID == nil, correction.recognised == nil,
                      correction.headerID == manifest.storedHeaderID, correction.nutrient == enteredNutrient(cell), !others,
                      notDeclaredEntryAllowed(item, candidate: manifest.candidate, details: manifest.readDetails,
                                              storedHeaderID: manifest.storedHeaderID) else {
                    throw LabelPhotoSourceError.invalidManifest("not declared entry")
                }
                continue
            }
            let agrees: Bool
            if lines.contains(item) {
                agrees = correction.nutrient == item && correction.rowID == nil
            } else if let cell = cells[item] {
                agrees = correction.kind == .corrected && correction.rowID == cell.rowID && correction.headerID == cell.headerID
            } else if let cell = unread[item] {
                agrees = correction.kind == .entered && correction.rowID == nil && correction.recognised == nil
                    && correction.headerID == cell.headerID && correction.nutrient == enteredNutrient(cell)
            } else {
                agrees = false
            }
            guard agrees else { throw LabelPhotoSourceError.invalidManifest("correction binding") }
            switch resolutions[item] {
            case .corrected?: guard correction.kind == .corrected else { throw LabelPhotoSourceError.invalidManifest("corrected") }
            case .entered?: guard correction.kind == .entered else { throw LabelPhotoSourceError.invalidManifest("entered") }
            case .checked?, .leftUnknown?: throw LabelPhotoSourceError.invalidManifest("resolution without correction")
            case nil:
                let printed = item == PastedLabelManifest.Correction.servingSize ? manifest.candidate.servingSize != nil
                    : manifest.candidate.servingsPerPack != nil || manifest.readDetails.unreadServingsPerPack != nil
                guard lines.contains(item), !printed, correction.kind == .entered else {
                    throw LabelPhotoSourceError.invalidManifest("unbound correction")
                }
            }
        }
        let bound = Set(manifest.correctionItems)
        for record in manifest.attention where record.resolution == .corrected || record.resolution == .entered {
            guard bound.contains(record.item) else { throw LabelPhotoSourceError.invalidManifest("resolution without its correction") }
            if record.resolution == .entered, cells[record.item] != nil { throw LabelPhotoSourceError.invalidManifest("entered on a read cell") }
        }
    }

    /// Left unknown wins (the Japan rule): nothing may supply a left-unknown nutrient in its column,
    /// and nothing may be derived from it there. A left-unknown serving line takes no correction.
    static func checkLeftUnknown(_ manifest: LabelPhotoUKManifest) throws {
        let cells = Dictionary(uniqueKeysWithValues: manifest.candidate.cells.map {
            (LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID), $0)
        })
        for pair in leftUnknownPairs(manifest) {
            let (nutrient, header) = (pair.nutrient, pair.headerID)
            let derived = Set(PastedLabelSource.rules.values.filter { $0.sourceNutrient == nutrient }.map(\.nutrient))
            let sourceRows = Set(manifest.candidate.cells.filter { $0.headerID == header && $0.nutrient == nutrient }.map(\.rowID)
                                 + manifest.readDetails.unreadCells.filter { $0.headerID == header && $0.nutrient == nutrient }.map(\.rowID))
            let supplied = manifest.corrections.contains { $0.nutrient == nutrient && $0.headerID == header }
                || manifest.conversions.contains { $0.nutrient == nutrient && $0.sourceHeaderID == header }
            let derivedFrom = manifest.conversions.contains { $0.sourceHeaderID == header && (derived.contains($0.nutrient) || sourceRows.contains($0.sourceRowID)) }
                || manifest.enteredConversions.contains { $0.sourceHeaderID == header && (derived.contains($0.nutrient) || sourceRows.contains($0.sourceRowID)) }
                || manifest.corrections.contains { correction in
                    correction.headerID == header && derived.contains(correction.nutrient)
                        && correction.rowID.map { sourceRows.contains($0) } == true
                }
            guard !supplied, !derivedFrom else { throw LabelPhotoSourceError.invalidManifest("left unknown supplied") }
        }
        for record in manifest.attention where record.resolution == .leftUnknown && cells[record.item] == nil
            && !manifest.readDetails.unreadCells.contains(where: { $0.item == record.item }) {
            guard !manifest.corrections.contains(where: { $0.nutrient == record.item }) else {
                throw LabelPhotoSourceError.invalidManifest("left unknown line supplied")
            }
        }
    }

    /// The nutrient a value entered for an unread cell is stored as: sodium for an unread salt row
    /// (converted from the salt the person entered), else the cell's own nutrient.
    static func enteredNutrient(_ unread: LabelPhotoUKManifest.Cell) -> String {
        unread.nutrient == "salt" ? "sodium" : unread.nutrient
    }

    /// Salt entered for an unread salt cell (the Japan rule): each record is `salt_to_sodium_v1` from
    /// that unread row in the stored column, recomputed by the checker, with no sodium row printed
    /// (read, unread or not declared) in the column, bound to exactly one entered sodium correction.
    static func checkEnteredConversions(_ manifest: LabelPhotoUKManifest, checker: (any PastedLabelConversionChecking)?) throws {
        let unread = manifest.readDetails.unreadCells
        let notDeclared = manifest.readDetails.notDeclaredCells
        let resolutions = Dictionary(manifest.attention.map { ($0.item, $0.resolution) }, uniquingKeysWith: { first, _ in first })
        var sources: Set<String> = []
        for record in manifest.enteredConversions {
            let item = LabelPhotoManifest.cellItem(rowID: record.sourceRowID, headerID: record.sourceHeaderID)
            let column = record.sourceHeaderID
            let entries = zip(manifest.correctionItems, manifest.corrections).filter { $0.0 == item }.map(\.1)
            let otherSodium = zip(manifest.correctionItems, manifest.corrections).contains { $0.0 != item && $0.1.nutrient == "sodium"
                && $0.1.headerID == column }
            guard sources.insert(item).inserted, record.rule == "salt_to_sodium_v1", record.nutrient == "sodium",
                  record.ruleVersion == LabelPhotoUKManifest.conversionVersion, record.operandUnit == "g_salt", record.factorText == "2.5",
                  column == manifest.storedHeaderID,
                  // An unread salt cell the person resolved as entered, or a not-declared salt cell (no item, 12.3).
                  (unread.contains(where: { $0.item == item && $0.nutrient == "salt" }) && resolutions[item] == .entered)
                    || (notDeclared.contains(where: { $0.item == item && $0.nutrient == "salt" }) && resolutions[item] == nil),
                  conversionAdmitted(target: "sodium", headerID: column, candidate: manifest.candidate, details: manifest.readDetails),
                  !manifest.conversions.contains(where: { $0.nutrient == "sodium" && $0.sourceHeaderID == column }),
                  let checker, checker.storedTextMatches(record),
                  entries.count == 1, !otherSodium, let entry = entries.first, entry.kind == .entered, entry.rowID == nil, entry.recognised == nil,
                  entry.corrected.unit == "mg", entry.corrected.decimalText == record.storedText,
                  entry.corrected.comparator == (record.comparator ?? "=") else {
                throw LabelPhotoSourceError.invalidManifest("entered conversion")
            }
        }
        for cell in unread where cell.nutrient == "salt" && resolutions[cell.item] == .entered {
            guard sources.contains(cell.item) else { throw LabelPhotoSourceError.invalidManifest("entered salt without conversion") }
        }
        for cell in notDeclared where cell.nutrient == "salt" && manifest.correctionItems.contains(cell.item) {
            guard sources.contains(cell.item) else { throw LabelPhotoSourceError.invalidManifest("entered salt without conversion") }
        }
    }

    /// The mapping's whole-string rules, re-checked on the stored candidate and read details, never
    /// from warnings (the Japan 12.1 reopen rule): every read value is an exact printed amount; every
    /// not-declared cell prints a not-declared form; header bases agree with their printed text, no
    /// header names two bases, every header has exactly one state, at least one is as sold and the
    /// stored column is never as prepared; per-portion weights are each header's own exact weight;
    /// a read servings-per-pack line is an exact count; at least one row label is English (U6).
    static func checkUKRecords(_ manifest: LabelPhotoUKManifest, mappingColumn: String? = nil) throws {
        let candidate = manifest.candidate
        let details = manifest.readDetails
        let mappingColumn = mappingColumn ?? manifest.storedHeaderID
        let headers = Dictionary(candidate.headers.map { ($0.headerID, $0) }, uniquingKeysWith: { first, _ in first })
        guard Set(candidate.headers.map(\.headerID)).count == candidate.headers.count,
              candidate.headers.allSatisfy({ LabelPhotoUKManifest.isAdmittedWireID($0.headerID) }) else {
            throw LabelPhotoSourceError.invalidManifest("headers")
        }
        // Header states: exactly one per candidate header, in header order.
        guard details.headerStates.map(\.headerID) == candidate.headers.map(\.headerID) else {
            throw LabelPhotoSourceError.invalidManifest("header states")
        }
        // U4: a header whose printed text names a preparation is as prepared, never only self-declared.
        guard zip(candidate.headers, details.headerStates).allSatisfy({ header, state in
            state.state == LabelPhotoUKManifest.effectiveState(printedText: header.printedText, state: state.state)
        }) else {
            throw LabelPhotoSourceError.invalidManifest("header names a preparation")
        }
        let prepared = details.preparedHeaderIDs
        let soldAmount = candidate.headers.filter { $0.basis != "reference_intake" && !prepared.contains($0.headerID) }
        guard !soldAmount.isEmpty, !prepared.contains(manifest.storedHeaderID) else {
            throw LabelPhotoSourceError.invalidManifest("as prepared stored")
        }
        try checkWireRowsAccountedFor(manifest)
        for cell in candidate.cells {
            guard let exact = LabelPhotoUKManifest.exactValue(cell.printedText, printedLabel: cell.printedLabel, nutrient: cell.nutrient),
                  exact.comparator == cell.comparator, exact.decimalText == cell.decimalText, exact.unit == cell.unit,
                  LabelPhotoUKManifest.canonicalUnit(exact.unit) == cell.canonicalUnit,
                  LabelPhotoUKManifest.wireNutrients.contains(cell.nutrient), LabelPhotoUKManifest.isAdmittedWireID(cell.rowID) else {
                throw LabelPhotoSourceError.invalidManifest("value text")
            }
        }
        for header in candidate.headers {
            guard !LabelPhotoUKManifest.namesTwoBases(header.printedText) else { throw LabelPhotoSourceError.invalidManifest("two bases") }
            guard !LabelPhotoUKManifest.isAdultReferenceAmountColumn(printedText: header.printedText, basis: header.basis) else {
                throw LabelPhotoSourceError.invalidManifest("adult reference column")
            }
            switch header.basis {
            case "per_100g", "per_100ml":
                guard LabelPhotoUKManifest.exactPer100Basis(header.printedText) == header.basis else {
                    throw LabelPhotoSourceError.invalidManifest("per 100 basis")
                }
            case "per_serving", "reference_intake":
                guard LabelPhotoUKManifest.printedBasis(header.printedText) == nil else {
                    throw LabelPhotoSourceError.invalidManifest("per serving basis")
                }
            default: break
            }
        }
        if let pack = candidate.servingsPerPack {
            guard let exact = LabelPhotoUKManifest.exactServingsPerPack(pack.printedText), exact.number == pack.decimalText,
                  exact.approximate == pack.approximate else {
                throw LabelPhotoSourceError.invalidManifest("servings per pack text")
            }
        }
        for cell in candidate.cells {
            guard let header = headers[cell.headerID], header.basis == cell.basis,
                  (cell.basis == "reference_intake") == (cell.canonicalUnit == "%"),
                  cell.servingConversion == (cell.basis == "per_serving" ? (header.servingConversion ?? "unknown") : "not_applicable") else {
                throw LabelPhotoSourceError.invalidManifest("cell and header")
            }
        }
        // Rule A: each per-portion column's weight is its header's own exact weight, else none; the
        // serving line has an amount beside a per-portion stored column only when it states that weight.
        let lineQuantity = candidate.servingSize.flatMap { size in size.decimalText.flatMap { d in size.unit.map { d + $0 } } }
        for header in candidate.headers where header.basis == "per_serving" {
            let exact = LabelPhotoUKManifest.exactServingMass(header.printedText).map { $0.number + $0.unit }
            guard header.servingConversion == exact else { throw LabelPhotoSourceError.invalidManifest("serving weight") }
            if header.headerID == mappingColumn, let lineQuantity {
                let agrees = exact.map { LabelPhotoJapanManifest.sameMass(lineQuantity, $0) } ?? false
                guard agrees else { throw LabelPhotoSourceError.invalidManifest("serving size against its column") }
            }
        }
        if let size = candidate.servingSize, size.decimalText != nil || size.unit != nil || size.canonicalUnit != nil {
            guard let exact = LabelPhotoUKManifest.exactServingMass(size.printedText), size.decimalText == exact.number,
                  size.unit == exact.unit, size.canonicalUnit == (exact.unit == "g" ? "g" : "ml") else {
                throw LabelPhotoSourceError.invalidManifest("serving size text")
            }
        }
        for correction in manifest.corrections where correction.nutrient == PastedLabelManifest.Correction.servingSize {
            guard servingSizeEditable(candidate: candidate, storedHeaderID: manifest.storedHeaderID) else {
                throw LabelPhotoSourceError.invalidManifest("serving size beside a per-serving column")
            }
            if let recognised = correction.recognised {
                guard let line = candidate.servingSize, recognised.printedText == line.printedText, recognised.decimalText == line.decimalText,
                      recognised.unit == line.unit else {
                    throw LabelPhotoSourceError.invalidManifest("serving size recognised")
                }
            }
        }
        // Read details: every unread and not-declared cell in a declared amount column, once, never
        // also another kind of cell, with an admitted ID and a wire nutrient; not-declared text is a
        // not-declared form; an unread pack line only when none was read.
        let readItems = Set(candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) })
        let extra = details.unreadCells + details.notDeclaredCells
        guard Set(extra.map(\.item)).count == extra.count,
              extra.allSatisfy({ cell in
                  LabelPhotoUKManifest.isAdmittedWireID(cell.rowID) && headers[cell.headerID].map({ $0.basis != "reference_intake" }) == true
                      && !readItems.contains(cell.item) && LabelPhotoUKManifest.wireNutrients.contains(cell.nutrient)
              }),
              details.notDeclaredCells.allSatisfy({ LabelPhotoUKManifest.isNotDeclared($0.printedValue) }),
              details.unreadServingsPerPack == nil || candidate.servingsPerPack == nil else {
            throw LabelPhotoSourceError.invalidManifest("read details")
        }
        let labels = candidate.cells.map(\.printedLabel) + extra.map(\.printedLabel)
        guard labels.contains(where: LabelPhotoUKManifest.isEnglishRowLabel) else { throw LabelPhotoSourceError.invalidManifest("not English") }
        guard LabelPhotoUKManifest.wireLanguages.contains(candidate.language) else { throw LabelPhotoSourceError.invalidManifest("language") }
        guard (manifest.conversions + manifest.enteredConversions).allSatisfy({ conversion in
            conversionAdmitted(target: conversion.nutrient, headerID: conversion.sourceHeaderID, candidate: candidate, details: details)
        }) else {
            throw LabelPhotoSourceError.invalidManifest("conversion not admitted")
        }
        guard manifest.printedZeroCells == LabelPhotoUKManifest.printedZeroCells(candidate, details: details) else {
            throw LabelPhotoSourceError.invalidManifest("printed zero cells")
        }
    }

    /// Every printed labelled row of the stored answer is accounted for: no value names a column the
    /// answer never declared, and each labelled row (by the mapping's row IDs) is a read, unread or
    /// not-declared cell in an as-sold amount column. Each candidate header is the answer's header of
    /// that ID, with its printed text, basis and state (as prepared when the text names a
    /// preparation), and a header the candidate leaves out is one the mapping leaves out. Read from
    /// the retained wire text, whose hash the release binds. (`LabelPhotoWireUK` sits in the reading
    /// target above this layer, so the same fields are read here with `JSONSerialization`.)
    static func checkWireRowsAccountedFor(_ manifest: LabelPhotoUKManifest) throws {
        guard let object = try? JSONSerialization.jsonObject(with: Data(manifest.response.wireText.utf8)) as? [String: Any],
              let wireHeaders = object["headers"] as? [[String: Any]], let rows = object["rows"] as? [[String: Any]] else {
            throw LabelPhotoSourceError.invalidManifest("wire rows")
        }
        let details = manifest.readDetails
        var first: [String: [String: Any]] = [:]
        var order: [String] = []
        for header in wireHeaders {
            guard let id = header["header_id"] as? String, header["printed_text"] is String, header["basis"] is String,
                  header["state"] is String else { throw LabelPhotoSourceError.invalidManifest("wire headers") }
            if first[id] == nil { first[id] = header; order.append(id) }
        }
        let states = Dictionary(details.headerStates.map { ($0.headerID, $0.state) }, uniquingKeysWith: { a, _ in a })
        for header in manifest.candidate.headers {
            guard let wire = first[header.headerID], let printed = wire["printed_text"] as? String, let state = wire["state"] as? String,
                  printed == header.printedText, wire["basis"] as? String == header.basis,
                  states[header.headerID] == LabelPhotoUKManifest.effectiveState(printedText: printed, state: state) else {
                throw LabelPhotoSourceError.invalidManifest("header against the answer")
            }
        }
        let kept = Set(manifest.candidate.headers.map(\.headerID))
        for id in order where !kept.contains(id) {
            guard let wire = first[id], let printed = wire["printed_text"] as? String, let basis = wire["basis"] as? String else { continue }
            var leftOut: Bool
            switch basis {
            case "per_100g", "per_100ml": leftOut = LabelPhotoUKManifest.exactPer100Basis(printed) != basis
            case "per_serving", "reference_intake": leftOut = LabelPhotoUKManifest.printedBasis(printed) != nil
            default: leftOut = true
            }
            leftOut = leftOut || LabelPhotoUKManifest.isAdultReferenceAmountColumn(printedText: printed, basis: basis)
            guard leftOut else { throw LabelPhotoSourceError.invalidManifest("header left out") }
        }
        let declared = Set(order)
        let prepared = details.preparedHeaderIDs
        let amount = Set(manifest.candidate.headers.filter { $0.basis != "reference_intake" && !prepared.contains($0.headerID) }.map(\.headerID))
        let accounted = Set(manifest.candidate.cells.filter { amount.contains($0.headerID) }.map(\.rowID)
                            + (details.unreadCells + details.notDeclaredCells).filter { amount.contains($0.headerID) }.map(\.rowID))
        var seen: [String: Int] = [:]
        // The not-declared cells the mapping makes from this answer (12.3, Codex review fold): a labelled
        // row's value declared `not_declared` whose text is a not-declared form, in a kept amount column.
        let candidateBases = Dictionary(manifest.candidate.headers.map { ($0.headerID, $0.basis) }, uniquingKeysWith: { first, _ in first })
        var notDeclared: [LabelPhotoUKManifest.Cell] = []
        for (index, row) in rows.enumerated() {
            guard let label = row["printed_label"] as? String, let nutrient = row["nutrient"] as? String,
                  let values = row["values"] as? [[String: Any]] else { throw LabelPhotoSourceError.invalidManifest("wire rows") }
            guard values.allSatisfy({ ($0["header_id"] as? String).map(declared.contains) == true }) else {
                throw LabelPhotoSourceError.invalidManifest("value for an undeclared column")
            }
            let base = nutrient != "unrecognised" ? nutrient : "row_\(index + 1)"
            seen[base, default: 0] += 1
            let rowID = seen[base] == 1 ? base : "\(base)_\(seen[base]!)"
            let printed = !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard !printed || accounted.contains(rowID) else { throw LabelPhotoSourceError.invalidManifest("printed row not accounted for") }
            guard printed else { continue }
            for value in values {
                guard value["declared"] as? String == "not_declared", let headerID = value["header_id"] as? String,
                      let text = value["printed_text"] as? String, LabelPhotoUKManifest.isNotDeclared(text),
                      let basis = candidateBases[headerID], basis != "reference_intake" else { continue }
                notDeclared.append(.init(rowID: rowID, headerID: headerID, nutrient: nutrient, printedLabel: label, printedValue: text))
            }
        }
        // Exactly those, in answer order: a not-declared cell (and so any entry bound to one) is never
        // invented, relabelled, given other text or taken from a value the answer declared.
        guard details.notDeclaredCells == notDeclared else { throw LabelPhotoSourceError.invalidManifest("not declared cells against the answer") }
    }

    // MARK: Building

    /// The confirmation input for a UK manifest of either version the person is logging (v2 when the
    /// person switched columns). Nothing is committed here.
    public static func confirmation(evidenceManifest stored: LabelPhotoUKEvidenceManifest, imageEvidenceID: EvidenceID,
                                    manifestEvidenceID: EvidenceID, attachment: AttachmentDescriptor?, capturedAt: Date,
                                    locale: LedgerText, encoder: any CanonicalEncoding, digester: any Digesting,
                                    conversions: (any PastedLabelConversionChecking)?) throws -> PopulatedFoodConfirmation {
        let manifest = stored.members
        let manifestData = try encoder.encode(stored)
        guard isCanonical(manifestData, encoder: encoder) else { throw LabelPhotoSourceError.invalidManifest("canonical bytes") }
        let manifestHash = try digester.sha256(manifestData)
        let imageHash = try SHA256Digest(manifest.image.sha256)
        let image = try CaptureEvidence(evidenceID: imageEvidenceID, kind: .packageImage, capturedAt: capturedAt, locale: locale,
            captureMethod: LedgerText(LabelPhotoSource.imageCaptureMethod), captureMethodVersion: LedgerText(manifest.image.preparationVersion),
            originalPayload: .descriptor(LedgerText(manifest.image.mediaType)), byteHash: imageHash, attachment: attachment)
        let evidence = try CaptureEvidence(evidenceID: manifestEvidenceID, kind: .packageImage, capturedAt: capturedAt, locale: locale,
            captureMethod: LedgerText(LabelPhotoSource.manifestCaptureMethod), captureMethodVersion: LedgerText(stored.version),
            originalPayload: .text(LedgerText(String(decoding: manifestData, as: UTF8.self))), byteHash: manifestHash)
        let release = try SourceRelease(sourceReleaseID: ExternalIdentifier(sourceID + ":" + manifestHash.value),
            sourceID: ExternalIdentifier(sourceID), releasedAt: capturedAt, artifactHash: imageHash,
            schemaVersion: LedgerText(schemaVersion(stored)), pipelineVersion: LedgerText(pipeline(manifest)),
            licence: LedgerText(LabelPhotoSource.licence), attribution: LedgerText(LabelPhotoSource.attribution), manifestHash: manifestHash)
        let candidate = try expectedCandidate(manifest: stored, release: release, evidence: evidence, image: image,
                                              digester: digester, conversions: conversions)
        return try PopulatedFoodConfirmation(evidence: [evidence, image], sourceReleases: [release], candidates: [candidate],
            expectedIdentity: candidate.candidate.identity, expectedEdibleQuantity: candidate.candidate.edibleQuantity)
    }

    // MARK: Verification

    /// Save and reopen verification against the stored UK manifest.
    public static func verify(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate, encoder: any CanonicalEncoding,
                              digester: any Digesting, conversions: (any PastedLabelConversionChecking)?) -> Bool {
        let source = candidate.candidate
        guard let release = input.sourceReleases.first(where: { $0.sourceReleaseID == source.sourceReleaseID }),
              release.sourceID.value == sourceID, source.evidenceIDs.count == 2,
              let evidence = input.evidence.first(where: { $0.evidenceID == source.evidenceIDs[0] }),
              let image = input.evidence.first(where: { $0.evidenceID == source.evidenceIDs[1] }),
              evidence.kind == .packageImage, evidence.captureMethod.value == LabelPhotoSource.manifestCaptureMethod,
              LabelPhotoUKEvidenceManifest.isVersion(evidence.captureMethodVersion.value), evidence.attachment == nil,
              case let .text(payload) = evidence.originalPayload else { return false }
        let data = Data(payload.value.utf8)
        guard let hash = try? digester.sha256(data), evidence.byteHash == hash, release.manifestHash == hash,
              isCanonical(data, encoder: encoder), let manifest = LabelPhotoUKEvidenceManifest.decode(data),
              manifest.version == evidence.captureMethodVersion.value,
              let expected = try? expectedCandidate(manifest: manifest, release: release, evidence: evidence, image: image,
                                                    digester: digester, conversions: conversions) else { return false }
        return expected == candidate
    }

    /// Canonical bytes only: a strict manifest that re-encodes to exactly itself.
    public static func isCanonical(_ data: Data, encoder: any CanonicalEncoding) -> Bool {
        guard let manifest = LabelPhotoUKEvidenceManifest.decode(data), let encoded = try? encoder.encode(manifest) else { return false }
        return encoded == data
    }

    /// The candidate a manifest yields, after checking the release, evidence and image it is bound to.
    static func expectedCandidate(manifest stored: LabelPhotoUKEvidenceManifest, release: SourceRelease, evidence: CaptureEvidence,
                                  image: CaptureEvidence, digester: any Digesting,
                                  conversions: (any PastedLabelConversionChecking)?) throws -> PopulatedFoodCandidate {
        let manifest = stored.members
        let hash = release.manifestHash
        let wire = Data(manifest.response.wireText.utf8)
        guard release.sourceID.value == sourceID, release.sourceReleaseID.value == sourceID + ":" + hash.value,
              release.schemaVersion.value == schemaVersion(stored),
              admittedPipelines.contains(pipeline(manifest)), release.pipelineVersion.value == pipeline(manifest),
              release.licence.value == LabelPhotoSource.licence, release.attribution.value == LabelPhotoSource.attribution,
              release.releasedAt == evidence.capturedAt, release.artifactHash.value == manifest.image.sha256,
              manifest.labelFormat == LabelPhotoUKManifest.labelFormat, manifest.launchScope == LabelPhotoUKManifest.launchScope,
              manifest.arithmeticJurisdiction == LabelPhotoUKManifest.arithmeticJurisdiction,
              manifest.servingVersion == LabelPhotoUKManifest.servingVersion, manifest.attentionVersion == LabelPhotoAttentionUK.version,
              manifest.consistencyVersion == LabelPhotoManifest.consistencyVersion,
              manifest.candidate.route == "C", manifest.candidate.inputSHA256 == manifest.image.sha256, !manifest.candidate.declined,
              wire.count <= LabelPhotoManifest.maximumWireBytes, (try digester.sha256(wire)).value == manifest.response.wireSHA256,
              manifest.response.attempts >= 1, manifest.response.completedAt >= manifest.response.requestedAt,
              manifest.request.model == manifest.request.catalogueCheck.slug,
              manifest.request.wireSchemaVersion == LabelPhotoUKManifest.wireSchemaVersion,
              manifest.image.mediaType == LabelPhotoManifest.mediaType,
              manifest.request.endpoint == manifest.request.catalogueCheck.endpoint,
              admittedRoutes.contains(where: { $0 == LabelPhotoRoute.route(for: manifest.request) }),
              LabelPhotoRoute.route(for: manifest.request)?.version == manifest.routeVersion,
              manifest.locations.languages == LabelPhotoUKManifest.locatorLanguages else {
            throw LabelPhotoSourceError.invalidManifest("release")
        }
        guard image.kind == .packageImage, image.captureMethod.value == LabelPhotoSource.imageCaptureMethod,
              image.captureMethodVersion.value == manifest.image.preparationVersion,
              image.captureMethodVersion.value == LabelPhotoManifest.preparationVersion, image.capturedAt == evidence.capturedAt,
              image.originalPayload == .descriptor(try LedgerText(LabelPhotoManifest.mediaType)),
              image.byteHash?.value == manifest.image.sha256,
              image.attachment.map({ $0.sha256.value == manifest.image.sha256 && $0.byteCount == manifest.image.byteCount
                  && $0.mediaKind.value == LabelPhotoManifest.mediaType }) ?? true else {
            throw LabelPhotoSourceError.invalidManifest("image")
        }
        guard LabelPhotoSource.admittedLocatorVersions.contains(manifest.locations.locatorVersion) else {
            throw LabelPhotoSourceError.invalidManifest("locator")
        }
        let sold = soldCandidate(manifest.candidate, details: manifest.readDetails)
        try checkUKRecords(manifest, mappingColumn: stored.columnChoice == nil ? nil : PastedLabelSource.fixedRuleHeaderID(sold))
        try checkAttention(manifest, evidence: evidence)
        try checkLeftUnknown(manifest)
        try checkEnteredConversions(manifest, checker: conversions)
        // The column choice is checked on the as-sold projection: `offered` is the frozen rule's list
        // of as-sold columns, and a prepared column can never be the choice (U4, test 7).
        try LabelPhotoSource.checkColumnChoice(stored.columnChoice, candidate: sold, storedHeaderID: manifest.storedHeaderID,
                                               answeredAt: manifest.response.completedAt, evidence: evidence)
        let projected = projection(manifest, columnChoice: stored.columnChoice)
        let basis: ResolutionBasis
        do { basis = try PastedLabelSource.storedBasis(projected) } catch { throw LabelPhotoSourceError.invalidManifest("stored column") }
        guard manifest.identityMapping.isCoherent(servingBasis: basis) else { throw LabelPhotoSourceError.invalidManifest("identity") }
        let pasted = try PastedLabelSource.expectedNutrients(manifest: projected, basis: basis, hash: hash, release: release,
                                                             evidence: evidence, conversions: conversions)
        let nutrients = try LabelPhotoSource.relabel(pasted)
        let neutral = try ProviderNeutralCandidate(sourceReleaseID: release.sourceReleaseID,
            recordID: ExternalIdentifier(sourceID + ":" + hash.value + "#header=" + manifest.storedHeaderID),
            identity: manifest.identityMapping.identity, edibleQuantity: try PastedLabelSource.edibleQuantity(basis), nutrients: nutrients,
            evidenceIDs: [evidence.evidenceID, image.evidenceID])
        return try PopulatedFoodCandidate(candidate: neutral, name: LedgerText(manifest.name),
            brand: manifest.brand.map { try LedgerText($0) }, itemClass: manifest.identityMapping.itemClass)
    }

    /// The UK manifest's v1 members bound to a candidate through its manifest evidence, for the
    /// serving method and the saved entry.
    static func manifest(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> LabelPhotoUKManifest? {
        evidenceManifest(input, candidate: candidate)?.members
    }

    /// The UK manifest of either version bound to a candidate through its manifest evidence.
    public static func evidenceManifest(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> LabelPhotoUKEvidenceManifest? {
        guard let evidence = input.evidence.first(where: { candidate.candidate.evidenceIDs.contains($0.evidenceID)
                  && LabelPhotoUKEvidenceManifest.isVersion($0.captureMethodVersion.value) }),
              case let .text(payload) = evidence.originalPayload,
              let manifest = LabelPhotoUKEvidenceManifest.decode(Data(payload.value.utf8)),
              manifest.version == evidence.captureMethodVersion.value else { return nil }
        return manifest
    }

    /// Whether the candidate's evidence names one of this route's manifest versions.
    public static func hasUKEvidence(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> Bool {
        input.evidence.contains { candidate.candidate.evidenceIDs.contains($0.evidenceID)
            && LabelPhotoUKEvidenceManifest.isVersion($0.captureMethodVersion.value) }
    }

    /// On reopen the immutable source candidate keeps the manifest's name, brand and class.
    public static func restoredSourceCandidate(_ input: PopulatedFoodConfirmation,
                                               candidate: PopulatedFoodCandidate) throws -> PopulatedFoodCandidate {
        let source = candidate.candidate
        guard source.evidenceIDs.count == 2, let evidence = input.evidence.first(where: { $0.evidenceID == source.evidenceIDs[0] }),
              case let .text(payload) = evidence.originalPayload,
              let manifest = LabelPhotoUKEvidenceManifest.decode(Data(payload.value.utf8))?.members else {
            throw LabelPhotoSourceError.invalidManifest("evidence")
        }
        return try PopulatedFoodCandidate(candidate: source, name: LedgerText(manifest.name),
            brand: manifest.brand.map { try LedgerText($0) }, itemClass: manifest.identityMapping.itemClass)
    }
}

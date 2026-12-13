import Foundation
import FoodLedgerDomain

/// The ledger records a `label-photo-ai-japan-v1` manifest stands for, and their verification
/// (docs/label-photo-ai-japan-v1.md sections 5 and 7). The Japan twin of `LabelPhotoSource`: the
/// same source ID and release shape (so values export as `label_checked_by_you`), its own manifest,
/// versions, attention rule and estimate states. The stored manifest is projected onto the pasted
/// manifest's shape (in memory only) and the frozen pasted rules derive the stored basis,
/// nutrients, conversions and servings from it, called not copied. Verification of a v1 or v2 record
/// reads the stored manifest and never re-runs the mapping, the gate or the checks; a v3 record (a
/// printed range) is also replayed through the reader's Japan path behind `LabelPhotoJapanReplaying`
/// (docs/label-photo-ai-japan-ranges-v1.md 7.2 item 5 and 7.3). It rejects Taiwan v1 evidence, and the
/// Taiwan verifier rejects this route's.
public enum LabelPhotoJapanSource {
    public static let sourceID = LabelPhotoSource.sourceID
    /// The routes a Japan manifest may name (append-only): the route sent when Japan shipped, and
    /// route v3 after OpenRouter delisted the model on `google-vertex/us` (label-photo-ai-prefill-v1.md 17.23).
    public static let admittedRoutes: [LabelPhotoRoute.Route] = [LabelPhotoRoute.v2US, LabelPhotoRoute.v3Global]

    /// `<route>:<model>@<endpoint>:<instruction>:<mapping>:<gate>:<arithmetic>:<jurisdiction>:<consistency>:<conversion>:<serving>:<locator>:<attention>`.
    public static func pipeline(_ manifest: LabelPhotoJapanManifest) -> String {
        [manifest.routeVersion, manifest.request.model + "@" + manifest.request.endpoint, manifest.request.instructionVersion,
         manifest.mappingVersion, manifest.gateVersion, manifest.arithmeticVersion, manifest.arithmeticJurisdiction,
         manifest.consistencyVersion, manifest.conversionVersion, manifest.servingVersion, manifest.locations.locatorVersion,
         manifest.attentionVersion].joined(separator: ":")
    }

    /// Closed and append-only: the pipelines a Japan manifest may name. Pinned by a test. The mapping v2
    /// entries (docs/label-photo-ai-japan-ranges-v1.md section 7) follow the v1 ones; mapping v2 is admitted
    /// only inside a v3 manifest and v3 only with mapping v2 (`checkRangePairing`).
    public static let admittedPipelines: [String] = [LabelPhotoJapanManifest.mappingVersion, LabelPhotoJapanManifestV3.mappingVersion]
        .flatMap { mapping in
            LabelPhotoSource.admittedLocatorVersions.flatMap { locator in
                admittedRoutes.map { route in
                    [route.version, route.model + "@" + route.endpoint, LabelPhotoJapanManifest.instructionVersion,
                     mapping, LabelPhotoJapanManifest.gateVersion, LabelPhotoJapanManifest.arithmeticVersion,
                     LabelPhotoJapanManifest.arithmeticJurisdiction, LabelPhotoManifest.consistencyVersion, LabelPhotoJapanManifest.conversionVersion,
                     LabelPhotoJapanManifest.servingVersion, locator, LabelPhotoAttentionJapan.version].joined(separator: ":")
                }
            }
        }

    /// `label-photo-ai-japan-v1:japan_nutrition_labelling`.
    public static func schemaVersion(_ manifest: LabelPhotoJapanManifest) -> String { manifest.version + ":" + manifest.labelFormat }

    /// The release schema of a stored Japan manifest of either version (docs/confirm-column-choice-v1.md 16.2).
    public static func schemaVersion(_ manifest: LabelPhotoJapanEvidenceManifest) -> String {
        manifest.version + ":" + manifest.members.labelFormat
    }

    // MARK: Projection onto the pasted shape

    /// As `LabelPhotoSource.projection`: a value left unknown takes every cell of its nutrient in
    /// its column out, with any conversion from those cells. A left-unknown row of a nutrient wins,
    /// read or unread: if any row of it in a column is left unknown, the nutrient is unknown there
    /// (two read rows of one nutrient are ambiguous, and so unknown, as in v1).
    ///
    /// With a recorded column choice (docs/confirm-column-choice-v1.md 16.4) it is a pasted v3 carrying
    /// the choice. A chosen per-serving column keeps rule A (its own header weight, never the label's
    /// serving size), so the projection keeps only that column among the per-serving columns: the
    /// shared rule then gives it its own weight instead of 15.4's unattributed per 1 count, which
    /// answers a question rule A never asks. The left-out columns hold no stored value either way.
    static func projection(_ manifest: LabelPhotoJapanManifest, columnChoice: LabelColumnChoice? = nil) -> PastedLabelEvidenceManifest {
        let leftUnknown = Set(manifest.attention.filter { $0.resolution == .leftUnknown }.map(\.item))
        let candidate = manifest.candidate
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

    /// One rule for every conversion in a column (salt to sodium, kJ to kcal): admitted only when its
    /// target is printed nowhere in that column (read or unread) and exactly one row of its source
    /// nutrient is printed there (read or unread, any unit). Two 食塩相当量 rows mean no sodium from salt.
    public static func conversionAdmitted(target: String, headerID: String, candidate: PastedLabelManifest.Candidate,
                                          details: LabelPhotoJapanManifest.ReadDetails) -> Bool {
        guard let rule = PastedLabelSource.rules.values.first(where: { $0.nutrient == target }) else { return false }
        let printed = { (nutrient: String) in
            candidate.cells.filter { $0.headerID == headerID && $0.nutrient == nutrient && $0.basis != "reference_intake" }.count
                + details.unreadCells.filter { $0.headerID == headerID && $0.nutrient == nutrient }.count
        }
        return printed(rule.nutrient) == 0 && printed(rule.sourceNutrient) == 1
    }

    /// The per-serving stored column's weight as the basis (v1, rule A): its header's own exact weight,
    /// else none (per 1 count). A serving line's weight is never borrowed. Projection, verification and
    /// the builder all use it.
    public static func storedServingWeight(candidate: PastedLabelManifest.Candidate,
                                           storedHeaderID: String) -> PastedLabelManifest.Candidate.ServingSize? {
        guard let header = candidate.headers.first(where: { $0.headerID == storedHeaderID }), header.basis == "per_serving",
              let exact = LabelPhotoJapanManifest.exactServingMass(header.printedText) else { return nil }
        return .init(printedText: header.printedText, decimalText: exact.number, unit: exact.unit,
                     canonicalUnit: LabelPhotoJapanManifest.canonicalUnit(exact.unit))
    }

    /// Whether the person's serving size may be recorded: only beside a per 100 g or ml stored column.
    public static func servingSizeEditable(candidate: PastedLabelManifest.Candidate, storedHeaderID: String) -> Bool {
        guard let header = candidate.headers.first(where: { $0.headerID == storedHeaderID }) else { return false }
        return header.basis == "per_100g" || header.basis == "per_100ml"
    }

    /// In memory only, the serving size the shared basis rule reads: for a per-serving stored column,
    /// `storedServingWeight` (so the basis is the column's weight, or per 1 count); for a per 100 column,
    /// the printed line unless the person left it unknown.
    static func projectedServingSize(_ manifest: LabelPhotoJapanManifest, lineLeftUnknown: Bool) -> PastedLabelManifest.Candidate.ServingSize? {
        let stored = manifest.candidate.headers.first { $0.headerID == manifest.storedHeaderID }
        if stored?.basis == "per_serving" {
            return storedServingWeight(candidate: manifest.candidate, storedHeaderID: manifest.storedHeaderID)
        }
        return lineLeftUnknown ? nil : manifest.candidate.servingSize
    }

    /// The nutrient and column pairs a left-unknown resolution makes unknown (read and unread rows).
    static func leftUnknownColumns(_ manifest: LabelPhotoJapanManifest) -> Set<String> {
        let leftUnknown = Set(manifest.attention.filter { $0.resolution == .leftUnknown }.map(\.item))
        let read = manifest.candidate.cells.filter { leftUnknown.contains(LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID)) }
            .map { $0.nutrient + "@" + $0.headerID }
        let unread = manifest.readDetails.unreadCells.filter { leftUnknown.contains($0.item) }.map { $0.nutrient + "@" + $0.headerID }
        return Set(read + unread)
    }

    /// The locator's records with one `not_found` record for a printed but unread servings-per-pack
    /// line (J7), which has no value for the locator to look for. The attention rule expects exactly
    /// one record per printed line, so without it the read could not be confirmed. Records the
    /// locator already made are kept unchanged; nothing is added when the line was read.
    public static func locationsWithUnreadLines(_ locations: LabelPhotoManifest.Locations, candidate: PastedLabelManifest.Candidate,
                                                details: LabelPhotoJapanManifest.ReadDetails) -> LabelPhotoManifest.Locations {
        let line = PastedLabelManifest.Correction.servingsPerPack
        guard details.unreadServingsPerPack != nil, candidate.servingsPerPack == nil,
              !locations.records.contains(where: { $0.item == line }) else { return locations }
        return LabelPhotoManifest.Locations(locatorVersion: locations.locatorVersion, visionRevision: locations.visionRevision,
                                            languages: locations.languages,
                                            records: locations.records + [.init(item: line, status: .notFound, region: nil)])
    }

    // MARK: Attention

    /// The attention set the stored locations, flags and failed checks yield under
    /// `label-photo-attention-japan-v1`: every candidate cell and printed serving line has exactly
    /// one location record, and nothing else has one.
    public static func attention(_ manifest: LabelPhotoJapanManifest) throws -> LabelPhotoAttentionJapan.Findings {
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
        // A printed but unread servings-per-pack line is still a printed line: it needs its own resolution.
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
        return LabelPhotoAttentionJapan.items(cells: cells,
                                              itemCells: LabelPhotoAttentionJapan.itemCells(candidate, details: manifest.readDetails,
                                                                                           storedHeaderID: manifest.storedHeaderID),
                                              unreadItems: LabelPhotoAttentionJapan.unreadItems(candidate, details: manifest.readDetails), servingLines: lines, gateFlaggedNutrients: flagged, failedChecks: failed)
    }

    /// The stored attention records equal the recomputed set exactly, each resolved, and every
    /// resolution agrees with the corrections.
    static func checkAttention(_ manifest: LabelPhotoJapanManifest, evidence: CaptureEvidence) throws {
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

    /// Every correction is bound, by `correction_items`, to exactly one item, and agrees with it:
    /// a read cell's correction names that cell (`corrected`, or the calculated nutrient for a
    /// conversion source); an unread cell's is an entry of its nutrient (sodium for an unread
    /// 食塩相当量) in its column, replacing nothing; a serving line's names the line. A bound attention
    /// item is resolved `corrected` or `entered` to match the correction's kind, and every item so
    /// resolved has exactly one correction. Only a serving line the label does not print may take an
    /// entry without being an attention item.
    static func checkCorrectionBindings(_ manifest: LabelPhotoJapanManifest) throws {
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
        for (item, correction) in zip(manifest.correctionItems, manifest.corrections) {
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
                // Not an attention item: only an entry for a serving line the label does not print.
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

    /// A value left unknown stays unknown, and a left-unknown row wins for its whole nutrient in its
    /// column, read or unread: nothing may supply that nutrient there (no correction, entry or
    /// conversion), and nothing may be derived from it there (a left-unknown 食塩相当量 row means no
    /// sodium from salt in that column: no conversion, no entered conversion and no correction bound
    /// to a salt row). A left-unknown serving line takes no correction.
    static func checkLeftUnknown(_ manifest: LabelPhotoJapanManifest) throws {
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

    /// The nutrient and column pairs left unknown, from read and unread rows.
    static func leftUnknownPairs(_ manifest: LabelPhotoJapanManifest) -> [(nutrient: String, headerID: String)] {
        let leftUnknown = Set(manifest.attention.filter { $0.resolution == .leftUnknown }.map(\.item))
        let read = manifest.candidate.cells.filter { leftUnknown.contains(LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID)) }
            .map { ($0.nutrient, $0.headerID) }
        let unread = manifest.readDetails.unreadCells.filter { leftUnknown.contains($0.item) }.map { ($0.nutrient, $0.headerID) }
        return (read + unread).map { (nutrient: $0.0, headerID: $0.1) }
    }

    /// The mapping's whole-string rules, re-checked on the stored candidate, never from warnings:
    /// every read value is an exact printed amount (with its unit, or the one its label prints); every
    /// per 100 header is an exact per 100 expression and no per-serving header is one; a read
    /// servings-per-pack line is an exact count; Japan's mandatory rows are present (read or unread)
    /// and a salt row prints 食塩相当量. Script and supplement-marker checks need the frozen gate tables,
    /// which this layer cannot read, so they are not re-run on reopen (as the v1 verifier, 17.1).
    ///
    /// `mappingColumn` is the column the mapping treated as stored, the fixed rule's: the stored one
    /// on a v1 record, and still the fixed rule's after a recorded switch (column choice 16.4).
    static func checkMappingRules(_ manifest: LabelPhotoJapanManifest, mappingColumn: String? = nil) throws {
        let candidate = manifest.candidate
        let mappingColumn = mappingColumn ?? manifest.storedHeaderID
        try checkWireRowsAccountedFor(manifest)
        for cell in candidate.cells {
            guard let exact = LabelPhotoJapanManifest.exactValue(cell.printedText, printedLabel: cell.printedLabel, nutrient: cell.nutrient),
                  exact.comparator == cell.comparator, exact.decimalText == cell.decimalText, exact.unit == cell.unit,
                  LabelPhotoJapanManifest.canonicalUnit(exact.unit) == cell.canonicalUnit else {
                throw LabelPhotoSourceError.invalidManifest("value text")
            }
        }
        for header in candidate.headers {
            // The mapper's printed-basis rule: a header printing a basis the model contradicts is refused.
            if let printed = LabelPhotoJapanManifest.printedBasis(header.printedText), printed != header.basis {
                throw LabelPhotoSourceError.invalidManifest("printed basis")
            }
            switch header.basis {
            case "per_100g", "per_100ml":
                guard LabelPhotoJapanManifest.exactPer100Basis(header.printedText) == header.basis else {
                    throw LabelPhotoSourceError.invalidManifest("per 100 basis")
                }
            case "per_serving":
                guard LabelPhotoJapanManifest.exactPer100Basis(header.printedText) == nil else {
                    throw LabelPhotoSourceError.invalidManifest("per serving basis")
                }
            default: break
            }
        }
        if let pack = candidate.servingsPerPack {
            guard let exact = LabelPhotoJapanManifest.exactServingsPerPack(pack.printedText), exact.number == pack.decimalText,
                  exact.approximate == pack.approximate else {
                throw LabelPhotoSourceError.invalidManifest("servings per pack text")
            }
        }
        // Cell and header agree (the frozen validation, mirrored): every cell's column is declared once,
        // with the cell's basis; a percentage only in a reference column; a per-serving cell carries its
        // column's weight (or `unknown`), every other cell `not_applicable`.
        let headers = Dictionary(candidate.headers.map { ($0.headerID, $0) }, uniquingKeysWith: { first, _ in first })
        guard Set(candidate.headers.map(\.headerID)).count == candidate.headers.count else {
            throw LabelPhotoSourceError.invalidManifest("headers")
        }
        for cell in candidate.cells {
            guard let header = headers[cell.headerID], header.basis == cell.basis,
                  (cell.basis == "reference_intake") == (cell.canonicalUnit == "%"),
                  cell.servingConversion == (cell.basis == "per_serving" ? (header.servingConversion ?? "unknown") : "not_applicable") else {
                throw LabelPhotoSourceError.invalidManifest("cell and header")
            }
        }
        // Mirrors the mapping (rule A): each per-serving column's weight is its header's own exact weight,
        // else none, never a line's; the line has an amount beside a per-serving stored column only when
        // it states that column header's exact weight.
        let lineQuantity = candidate.servingSize.flatMap { size in size.decimalText.flatMap { d in size.unit.map { d + $0 } } }
        for header in candidate.headers where header.basis == "per_serving" {
            let exact = LabelPhotoJapanManifest.exactServingMass(header.printedText).map { $0.number + $0.unit }
            guard header.servingConversion == exact else { throw LabelPhotoSourceError.invalidManifest("serving weight") }
            if header.headerID == mappingColumn, let lineQuantity {
                let agrees = exact.map { LabelPhotoJapanManifest.sameMass(lineQuantity, $0) } ?? false
                guard agrees else { throw LabelPhotoSourceError.invalidManifest("serving size against its column") }
            }
        }
        // The person's serving size: only beside a per 100 stored column, and a correction names the
        // printed serving line itself (its text, amount and unit), never a header.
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
        guard manifest.readDetails.servingSizeFromHeader == nil else {
            throw LabelPhotoSourceError.invalidManifest("serving size made from a header")
        }
        let amount = Set(candidate.headers.filter { $0.basis != "reference_intake" }.map(\.headerID))
        let present = Set(candidate.cells.filter { amount.contains($0.headerID) }.map(\.nutrient)
                          + manifest.readDetails.unreadCells.filter { amount.contains($0.headerID) }.map(\.nutrient))
        let saltLabels = candidate.cells.filter { $0.nutrient == "salt" }.map(\.printedLabel)
            + manifest.readDetails.unreadCells.filter { $0.nutrient == "salt" }.map(\.printedLabel)
        guard LabelPhotoJapanManifest.requiredRows.allSatisfy(present.contains),
              saltLabels.contains(where: { $0.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
                  .contains(LabelPhotoJapanManifest.saltLabel) }) else {
            throw LabelPhotoSourceError.invalidManifest("mandatory rows")
        }
    }

    /// Every printed labelled row of the stored answer is accounted for: no value names a column the
    /// answer never declared, and each labelled row (by the mapping's row IDs) is a read or unread cell
    /// in an amount column. Read from the retained wire text, whose hash the release already binds.
    static func checkWireRowsAccountedFor(_ manifest: LabelPhotoJapanManifest) throws {
        guard let object = try? JSONSerialization.jsonObject(with: Data(manifest.response.wireText.utf8)) as? [String: Any],
              let wireHeaders = object["headers"] as? [[String: Any]], let rows = object["rows"] as? [[String: Any]] else {
            throw LabelPhotoSourceError.invalidManifest("wire rows")
        }
        let declared = Set(wireHeaders.compactMap { $0["header_id"] as? String })
        let amount = Set(manifest.candidate.headers.filter { $0.basis != "reference_intake" }.map(\.headerID))
        let accounted = Set(manifest.candidate.cells.filter { amount.contains($0.headerID) }.map(\.rowID)
                            + manifest.readDetails.unreadCells.filter { amount.contains($0.headerID) }.map(\.rowID))
        var seen: [String: Int] = [:]
        for (index, row) in rows.enumerated() {
            guard let label = row["printed_label"] as? String, let nutrient = row["nutrient"] as? String,
                  let values = row["values"] as? [[String: Any]] else { throw LabelPhotoSourceError.invalidManifest("wire rows") }
            guard values.allSatisfy({ ($0["header_id"] as? String).map(declared.contains) == true }) else {
                throw LabelPhotoSourceError.invalidManifest("value for an undeclared column")
            }
            let effective = LabelPhotoJapanManifest.isToushitsu(label) ? "unrecognised" : nutrient
            let base = effective != "unrecognised" ? effective : "row_\(index + 1)"
            seen[base, default: 0] += 1
            let rowID = seen[base] == 1 ? base : "\(base)_\(seen[base]!)"
            let printed = !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard !printed || accounted.contains(rowID) else { throw LabelPhotoSourceError.invalidManifest("printed row not accounted for") }
        }
    }

    /// The nutrient a value entered for an unread cell is stored as: sodium for an unread 食塩相当量
    /// (converted from the salt the person entered), else the cell's own nutrient.
    static func enteredNutrient(_ unread: LabelPhotoJapanManifest.UnreadCell) -> String {
        unread.nutrient == "salt" ? "sodium" : unread.nutrient
    }

    /// J7, salt entered for an unread 食塩相当量 cell: each record is `salt_to_sodium_v1` from that
    /// unread row in the stored column, recomputed by the frozen rule through the checker, with no
    /// sodium row printed (read or not) in the column; the row is resolved `entered`, and exactly one
    /// entered sodium correction there carries the record's stored text and comparator. An unread salt
    /// row resolved `entered` has exactly one record.
    static func checkEnteredConversions(_ manifest: LabelPhotoJapanManifest, checker: (any PastedLabelConversionChecking)?) throws {
        let unread = manifest.readDetails.unreadCells
        let resolutions = Dictionary(manifest.attention.map { ($0.item, $0.resolution) }, uniquingKeysWith: { first, _ in first })
        var sources: Set<String> = []
        for record in manifest.enteredConversions {
            let item = LabelPhotoManifest.cellItem(rowID: record.sourceRowID, headerID: record.sourceHeaderID)
            let column = record.sourceHeaderID
            let sodiumPrinted = manifest.candidate.cells.contains { $0.headerID == column && $0.nutrient == "sodium" }
                || unread.contains { $0.headerID == column && $0.nutrient == "sodium" }
            // The one correction bound to the unread salt item, and no other sodium correction in the column.
            let entries = zip(manifest.correctionItems, manifest.corrections).filter { $0.0 == item }.map(\.1)
            let otherSodium = zip(manifest.correctionItems, manifest.corrections).contains { $0.0 != item && $0.1.nutrient == "sodium"
                && $0.1.headerID == column }
            guard sources.insert(item).inserted, record.rule == "salt_to_sodium_v1", record.nutrient == "sodium",
                  record.ruleVersion == LabelPhotoJapanManifest.conversionVersion, record.operandUnit == "g_salt", record.factorText == "2.5",
                  column == manifest.storedHeaderID, unread.contains(where: { $0.item == item && $0.nutrient == "salt" }),
                  resolutions[item] == .entered, !sodiumPrinted,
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
    }

    /// J5, J6 and J8 on the stored manifest: no 糖質 row carries a nutrient, the printed-zero cells
    /// are exactly the candidate's, and named estimate rows are rows of the candidate (read or
    /// unread). A printed sodium row, even unread, means salt is never converted to sodium there.
    static func checkJapanRecords(_ manifest: LabelPhotoJapanManifest, mappingColumn: String? = nil) throws {
        let unread = manifest.readDetails.unreadCells
        // Structured read details: every ID admitted, each unread cell in a declared amount column,
        // once, not also a read cell, with a wire nutrient; an unread pack line only when none was read.
        let headers = Dictionary(manifest.candidate.headers.map { ($0.headerID, $0) }, uniquingKeysWith: { first, _ in first })
        let readItems = Set(manifest.candidate.cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) })
        guard manifest.candidate.headers.allSatisfy({ LabelPhotoJapanManifest.isAdmittedWireID($0.headerID) }),
              Set(unread.map(\.item)).count == unread.count,
              unread.allSatisfy({ cell in
                  LabelPhotoJapanManifest.isAdmittedWireID(cell.rowID) && headers[cell.headerID].map({ $0.basis != "reference_intake" }) == true
                      && !readItems.contains(cell.item) && LabelPhotoJapanManifest.wireNutrients.contains(cell.nutrient)
              }),
              manifest.readDetails.unreadServingsPerPack == nil || manifest.candidate.servingsPerPack == nil else {
            throw LabelPhotoSourceError.invalidManifest("read details")
        }
        guard (manifest.conversions + manifest.enteredConversions).allSatisfy({ conversion in
            conversionAdmitted(target: conversion.nutrient, headerID: conversion.sourceHeaderID, candidate: manifest.candidate,
                               details: manifest.readDetails)
        }) else {
            throw LabelPhotoSourceError.invalidManifest("conversion not admitted")
        }
        guard manifest.candidate.cells.allSatisfy({ !LabelPhotoJapanManifest.isToushitsu($0.printedLabel) || $0.nutrient == "unrecognised" }),
              unread.allSatisfy({ !LabelPhotoJapanManifest.isToushitsu($0.printedLabel) || $0.nutrient == "unrecognised" }) else {
            throw LabelPhotoSourceError.invalidManifest("toushitsu stored")
        }
        try checkMappingRules(manifest, mappingColumn: mappingColumn)
        guard manifest.printedZeroCells == LabelPhotoJapanManifest.printedZeroCells(manifest.candidate) else {
            throw LabelPhotoSourceError.invalidManifest("printed zero cells")
        }
        // Any stored serving amount is the exact weight its printed text states (the whitelist), with or
        // without a warning; a serving size taken from a header is exactly that header's.
        if let size = manifest.candidate.servingSize, size.decimalText != nil || size.unit != nil || size.canonicalUnit != nil {
            guard let exact = LabelPhotoJapanManifest.exactServingMass(size.printedText), size.decimalText == exact.number,
                  size.unit == exact.unit, size.canonicalUnit == (exact.unit == "g" ? "g" : "ml") else {
                throw LabelPhotoSourceError.invalidManifest("serving size text")
            }
        }
        let rows = Set(manifest.candidate.cells.map(\.rowID) + unread.map(\.rowID))
        guard manifest.estimateStatement.rowIDs.allSatisfy(rows.contains) else {
            throw LabelPhotoSourceError.invalidManifest("estimate rows")
        }
    }

    // MARK: Building

    /// The confirmation input for a Japan manifest the person is logging (the v1 shape: manifest
    /// evidence, image evidence, release and candidate). Nothing is committed here.
    public static func confirmation(manifest: LabelPhotoJapanManifest, imageEvidenceID: EvidenceID, manifestEvidenceID: EvidenceID,
                                    attachment: AttachmentDescriptor?, capturedAt: Date, locale: LedgerText,
                                    encoder: any CanonicalEncoding, digester: any Digesting,
                                    conversions: (any PastedLabelConversionChecking)?) throws -> PopulatedFoodConfirmation {
        try confirmation(evidenceManifest: .v1(manifest), imageEvidenceID: imageEvidenceID, manifestEvidenceID: manifestEvidenceID,
                         attachment: attachment, capturedAt: capturedAt, locale: locale, encoder: encoder, digester: digester,
                         conversions: conversions, replay: nil)
    }

    /// As above for a manifest of either version: v2 when the person switched columns (16.2).
    public static func confirmation(evidenceManifest stored: LabelPhotoJapanEvidenceManifest, imageEvidenceID: EvidenceID,
                                    manifestEvidenceID: EvidenceID, attachment: AttachmentDescriptor?, capturedAt: Date,
                                    locale: LedgerText, encoder: any CanonicalEncoding, digester: any Digesting,
                                    conversions: (any PastedLabelConversionChecking)?,
                                    replay: (any LabelPhotoJapanReplaying)?) throws -> PopulatedFoodConfirmation {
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
                                              digester: digester, conversions: conversions, replay: replay)
        return try PopulatedFoodConfirmation(evidence: [evidence, image], sourceReleases: [release], candidates: [candidate],
            expectedIdentity: candidate.candidate.identity, expectedEdibleQuantity: candidate.candidate.edibleQuantity)
    }

    // MARK: Verification

    /// Save and reopen verification against the stored Japan manifest. A v3 record is also replayed through
    /// `replay` (ranges contract 7.2 item 5); without it a v3 record is refused. v1 and v2 never call it.
    public static func verify(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate, encoder: any CanonicalEncoding,
                              digester: any Digesting, conversions: (any PastedLabelConversionChecking)?,
                              replay: (any LabelPhotoJapanReplaying)?) -> Bool {
        let source = candidate.candidate
        guard let release = input.sourceReleases.first(where: { $0.sourceReleaseID == source.sourceReleaseID }),
              release.sourceID.value == sourceID, source.evidenceIDs.count == 2,
              let evidence = input.evidence.first(where: { $0.evidenceID == source.evidenceIDs[0] }),
              let image = input.evidence.first(where: { $0.evidenceID == source.evidenceIDs[1] }),
              evidence.kind == .packageImage, evidence.captureMethod.value == LabelPhotoSource.manifestCaptureMethod,
              LabelPhotoJapanEvidenceManifest.isVersion(evidence.captureMethodVersion.value), evidence.attachment == nil,
              case let .text(payload) = evidence.originalPayload else { return false }
        let data = Data(payload.value.utf8)
        // The evidence names the manifest's own version: v1 bytes never verify as v2, nor v2 as v1.
        guard let hash = try? digester.sha256(data), evidence.byteHash == hash, release.manifestHash == hash,
              isCanonical(data, encoder: encoder), let manifest = LabelPhotoJapanEvidenceManifest.decode(data),
              manifest.version == evidence.captureMethodVersion.value,
              let expected = try? expectedCandidate(manifest: manifest, release: release, evidence: evidence, image: image,
                                                    digester: digester, conversions: conversions, replay: replay) else { return false }
        return expected == candidate
    }

    /// Canonical bytes only: a strict manifest that re-encodes to exactly itself.
    public static func isCanonical(_ data: Data, encoder: any CanonicalEncoding) -> Bool {
        guard let manifest = LabelPhotoJapanEvidenceManifest.decode(data), let encoded = try? encoder.encode(manifest) else { return false }
        return encoded == data
    }

    /// The candidate a manifest yields, after checking the release, evidence and image it is bound to.
    static func expectedCandidate(manifest stored: LabelPhotoJapanEvidenceManifest, release: SourceRelease, evidence: CaptureEvidence,
                                  image: CaptureEvidence, digester: any Digesting,
                                  conversions: (any PastedLabelConversionChecking)?,
                                  replay: (any LabelPhotoJapanReplaying)?) throws -> PopulatedFoodCandidate {
        let manifest = stored.members
        let hash = release.manifestHash
        let wire = Data(manifest.response.wireText.utf8)
        guard release.sourceID.value == sourceID, release.sourceReleaseID.value == sourceID + ":" + hash.value,
              release.schemaVersion.value == schemaVersion(stored),
              admittedPipelines.contains(pipeline(manifest)), release.pipelineVersion.value == pipeline(manifest),
              release.licence.value == LabelPhotoSource.licence, release.attribution.value == LabelPhotoSource.attribution,
              release.releasedAt == evidence.capturedAt, release.artifactHash.value == manifest.image.sha256,
              manifest.labelFormat == LabelPhotoJapanManifest.labelFormat, manifest.launchScope == LabelPhotoJapanManifest.launchScope,
              manifest.arithmeticJurisdiction == LabelPhotoJapanManifest.arithmeticJurisdiction,
              manifest.servingVersion == LabelPhotoJapanManifest.servingVersion, manifest.attentionVersion == LabelPhotoAttentionJapan.version,
              manifest.consistencyVersion == LabelPhotoManifest.consistencyVersion,
              manifest.candidate.route == "C", manifest.candidate.inputSHA256 == manifest.image.sha256, !manifest.candidate.declined,
              LabelPhotoJapanManifest.wireLanguages.contains(manifest.candidate.language),
              wire.count <= LabelPhotoManifest.maximumWireBytes, (try digester.sha256(wire)).value == manifest.response.wireSHA256,
              manifest.response.attempts >= 1, manifest.response.completedAt >= manifest.response.requestedAt,
              manifest.request.model == manifest.request.catalogueCheck.slug,
              manifest.request.wireSchemaVersion == LabelPhotoJapanManifest.wireSchemaVersion,
              manifest.image.mediaType == LabelPhotoManifest.mediaType,
              manifest.request.endpoint == manifest.request.catalogueCheck.endpoint,
              admittedRoutes.contains(where: { $0 == LabelPhotoRoute.route(for: manifest.request) }),
              LabelPhotoRoute.route(for: manifest.request)?.version == manifest.routeVersion,
              manifest.locations.languages == LabelPhotoJapanManifest.locatorLanguages else {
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
        try checkJapanRecords(manifest, mappingColumn: stored.columnChoice == nil ? nil : PastedLabelSource.fixedRuleHeaderID(manifest.candidate))
        try checkAttention(manifest, evidence: evidence)
        try checkLeftUnknown(manifest)
        try checkEnteredConversions(manifest, checker: conversions)
        try LabelPhotoSource.checkColumnChoice(stored.columnChoice, candidate: manifest.candidate, storedHeaderID: manifest.storedHeaderID,
                                               answeredAt: manifest.response.completedAt, evidence: evidence)
        try checkRangePairing(stored)
        try checkReplay(stored, replay: replay)
        try checkRanges(stored, checker: conversions)
        let projected = projection(manifest, columnChoice: stored.columnChoice)
        let basis: ResolutionBasis
        do { basis = try PastedLabelSource.storedBasis(projected) } catch { throw LabelPhotoSourceError.invalidManifest("stored column") }
        guard manifest.identityMapping.isCoherent(servingBasis: basis) else { throw LabelPhotoSourceError.invalidManifest("identity") }
        let pasted = try PastedLabelSource.expectedNutrients(manifest: projected, basis: basis, hash: hash, release: release,
                                                             evidence: evidence, conversions: conversions)
        // J8: the estimate statement is kept in the manifest and shown on Confirm only; the values
        // stay panel declarations exactly as without one.
        // Printed ranges (docs/label-photo-ai-japan-ranges-v1.md 7): added after the frozen derivation.
        let nutrients = try rangeNutrients(try LabelPhotoSource.relabel(pasted), stored: stored, basis: basis, hash: hash,
                                           release: release, evidence: evidence)
        let neutral = try ProviderNeutralCandidate(sourceReleaseID: release.sourceReleaseID,
            recordID: ExternalIdentifier(sourceID + ":" + hash.value + "#header=" + manifest.storedHeaderID),
            identity: manifest.identityMapping.identity, edibleQuantity: try PastedLabelSource.edibleQuantity(basis), nutrients: nutrients,
            evidenceIDs: [evidence.evidenceID, image.evidenceID])
        return try PopulatedFoodCandidate(candidate: neutral, name: LedgerText(manifest.name),
            brand: manifest.brand.map { try LedgerText($0) }, itemClass: manifest.identityMapping.itemClass)
    }

    // MARK: Printed ranges (docs/label-photo-ai-japan-ranges-v1.md sections 7 and 7.2)

    /// 7.2 item 5 and the pipeline rule: mapping v2 only inside v3, and v3 only with mapping v2 and at
    /// least one range cell. v1 or v2 bytes relabelled as v3, or v3 relabelled as v1 or v2, fail here
    /// or in the strict codecs.
    static func checkRangePairing(_ stored: LabelPhotoJapanEvidenceManifest) throws {
        switch stored {
        case .v3(let manifest):
            guard manifest.members.mappingVersion == LabelPhotoJapanManifestV3.mappingVersion, !manifest.rangeCells.isEmpty else {
                throw LabelPhotoSourceError.invalidManifest("range pairing")
            }
        case .v1, .v2:
            guard stored.members.mappingVersion == LabelPhotoJapanManifest.mappingVersion else {
                throw LabelPhotoSourceError.invalidManifest("range pairing")
            }
        }
    }

    /// 7.2 item 5, v3 only: the reader's Japan path replayed on the retained wire text (whose hash the release
    /// binds) with the image hash as input. The replay must succeed with mapping v2 and at least one range,
    /// and the stored read must equal it exactly: the candidate (every member), the read details, the
    /// estimate statement, the range cells, the mapping version, the flags shown and the failed checks.
    /// Locations, conversions and the stored column stay under the existing rules, because the locator and
    /// the person's column choice decide them. Without the port a v3 record is refused (fails closed).
    static func checkReplay(_ stored: LabelPhotoJapanEvidenceManifest, replay: (any LabelPhotoJapanReplaying)?) throws {
        guard case .v3 = stored else { return }
        let manifest = stored.members
        guard let replay, let read = replay.replayJapan(wireText: manifest.response.wireText, imageSHA256: manifest.image.sha256),
              // A hard-declined, gate-skipped or headerless read is never confirmed (the builder refuses it).
              read.isUsable, read.format == .japan, read.imageSHA256 == manifest.image.sha256,
              read.versions.mapping == LabelPhotoJapanManifestV3.mappingVersion, let ranges = read.japanRanges, !ranges.isEmpty else {
            throw LabelPhotoSourceError.invalidManifest("replay")
        }
        let flags = (read.gate?.flags ?? []).map { PastedLabelManifest.Flag(code: $0.code, concerns: $0.concerns) }
        let failed = read.checks.filter { $0.status == .fail }
            .map { LabelPhotoManifest.FailedCheck(name: $0.name, basis: $0.basis, nutrient: $0.nutrient, child: $0.child) }
        guard manifest.candidate == read.candidate, manifest.readDetails == read.japanDetails,
              manifest.estimateStatement == read.estimateStatement, stored.rangeCells == ranges,
              manifest.mappingVersion == read.versions.mapping, manifest.flagsShown == flags, manifest.checksFailed == failed else {
            throw LabelPhotoSourceError.invalidManifest("replay differs")
        }
    }

    /// 7.2 items 3 and 4 (items 1 and 2 hold by the replay). Each range conversion names a salt range in the
    /// stored column whose sodium is calculated, uses `>=` below and `<=` above, and passes the frozen
    /// checker; one exists if and only if that salt range is resolved `checked`.
    static func checkRanges(_ stored: LabelPhotoJapanEvidenceManifest, checker: (any PastedLabelConversionChecking)?) throws {
        let manifest = stored.members
        let ranges = stored.rangeCells, records = stored.rangeConversions
        guard case .v3 = stored else { return }
        let unread = Dictionary(manifest.readDetails.unreadCells.map { ($0.item, $0) }, uniquingKeysWith: { first, _ in first })
        let resolutions = Dictionary(manifest.attention.map { ($0.item, $0.resolution) }, uniquingKeysWith: { first, _ in first })
        func converts(_ range: LabelPhotoJapanManifestV3.RangeCell) -> Bool {
            guard let cell = unread[range.item] else { return false }
            return LabelPhotoJapanManifestV3.convertsToSodium(range, unread: cell, candidate: manifest.candidate, details: manifest.readDetails,
                                                              storedHeaderID: manifest.storedHeaderID)
        }
        guard Set(records.map(\.item)).count == records.count else { throw LabelPhotoSourceError.invalidManifest("range conversions") }
        for record in records {
            guard let range = ranges.first(where: { $0.item == record.item }), let cell = unread[record.item], converts(range),
                  resolutions[record.item] == .checked,
                  rangeEnd(record.lower, cell: cell, operand: range.lowerText, comparator: ">="),
                  rangeEnd(record.upper, cell: cell, operand: range.upperText, comparator: "<="),
                  let checker, checker.storedTextMatches(record.lower), checker.storedTextMatches(record.upper),
                  let lower = PastedLabelSource.amount(record.lower.storedText), let upper = PastedLabelSource.amount(record.upper.storedText),
                  lower < upper else {
                throw LabelPhotoSourceError.invalidManifest("range conversion")
            }
        }
        for range in ranges where converts(range) && resolutions[range.item] == .checked {
            guard records.contains(where: { $0.item == range.item }) else {
                throw LabelPhotoSourceError.invalidManifest("checked salt range without conversion")
            }
        }
    }

    /// One end of a salt range conversion: the frozen rule from that unread row, the end's own text and
    /// comparator, with outward rounding.
    static func rangeEnd(_ record: PastedLabelManifest.Conversion, cell: LabelPhotoJapanManifest.UnreadCell, operand: String,
                         comparator: String) -> Bool {
        record.rule == "salt_to_sodium_v1" && record.nutrient == "sodium" && record.ruleVersion == LabelPhotoJapanManifest.conversionVersion
            && record.operandUnit == "g_salt" && record.factorText == "2.5" && record.sourceHeaderID == cell.headerID
            && record.sourceRowID == cell.rowID && record.operandText == operand && record.comparator == comparator
            && record.rounding == "outward"
    }

    /// Section 7, stored value: each range item resolved `checked` in the stored column sets its nutrient
    /// to a closed two-sided bound with the label's two figures (measured, `user_verified_panel`, the
    /// fixed reference); sodium from a salt range takes the two converted ends with the source in
    /// `g_salt` and the `salt_to_sodium_v1` transform. The frozen rules are copied: a nutrient printed on
    /// two rows of the column stays unknown, even when the other row was read (never that row's value),
    /// unless the person entered or corrected it (their value is stored), and a range in another unit than
    /// the nutrient's stays as derived (unknown).
    static func rangeNutrients(_ nutrients: NutrientSet, stored: LabelPhotoJapanEvidenceManifest, basis: ResolutionBasis,
                               hash: SHA256Digest, release: SourceRelease, evidence: CaptureEvidence) throws -> NutrientSet {
        let manifest = stored.members
        guard case .v3 = stored else { return nutrients }
        let column = manifest.storedHeaderID
        let resolutions = Dictionary(manifest.attention.map { ($0.item, $0.resolution) }, uniquingKeysWith: { first, _ in first })
        var bounds: [NutrientKey: NutrientValue] = [:]
        var printedTwice: Set<NutrientKey> = []
        for range in stored.rangeCells where resolutions[range.item] == .checked {
            guard let cell = manifest.readDetails.unreadCells.first(where: { $0.item == range.item }), cell.headerID == column else { continue }
            let reference = "manifest-sha256=\(hash.value);header=\(cell.headerID);row=\(cell.rowID);literal=\(range.printedText)"
            let key: NutrientKey, lower: String, upper: String, sourceUnit: String
            var transforms: [NutrientTransform] = []
            if cell.nutrient == "salt" {
                // Salt beside printed sodium (or in another unit) has no conversion and stores nothing.
                guard let record = stored.rangeConversions.first(where: { $0.item == range.item }) else { continue }
                key = .sodium; lower = record.lower.storedText; upper = record.upper.storedText; sourceUnit = record.lower.operandUnit
                transforms = [NutrientTransform(transformID: try LedgerText(record.lower.rule),
                                                transformVersion: try LedgerText(record.lower.ruleVersion))]
            } else {
                guard let ledgerKey = PastedLabelSource.ledgerKeys[cell.nutrient] else { continue }
                let printed = manifest.candidate.cells.filter { $0.headerID == column && $0.nutrient == cell.nutrient && $0.basis != "reference_intake" }
                    .count + manifest.readDetails.unreadCells.filter { $0.headerID == column && $0.nutrient == cell.nutrient }.count
                guard printed == 1 else { printedTwice.insert(ledgerKey); continue }
                guard range.canonicalUnit == ledgerKey.canonicalUnit.rawValue else { continue }
                key = ledgerKey; lower = range.lowerText; upper = range.upperText; sourceUnit = ledgerKey.canonicalUnit.rawValue
            }
            guard let low = PastedLabelSource.amount(lower), let high = PastedLabelSource.amount(upper),
                  let sourceLow = PastedLabelSource.amount(range.lowerText), let sourceHigh = PastedLabelSource.amount(range.upperText),
                  bounds[key] == nil else { throw LabelPhotoSourceError.invalidManifest("range value") }
            let provenance = try NutrientProvenance(sourceKind: .userVerifiedPanel, sourceID: ExternalIdentifier(sourceID),
                sourceReleaseID: release.sourceReleaseID, evidenceID: evidence.evidenceID, capturedAt: evidence.capturedAt,
                manifestReference: LedgerText(reference), transforms: transforms)
            let source = try SourceBoundedNutrientValue(lower: sourceLow, upper: sourceHigh, lowerClosed: true, upperClosed: true,
                                                        unit: LedgerText(sourceUnit), basis: basis)
            bounds[key] = .bounded(try NutrientBounds(lower: low, upper: high, lowerClosed: true, upperClosed: true, origin: .measured,
                                                      unit: key.canonicalUnit, sourceValue: .bounded(source), provenance: [provenance]))
        }
        guard !bounds.isEmpty || !printedTwice.isEmpty else { return nutrients }
        return try NutrientSet(entries: nutrients.entries.map { entry in
            // Printed twice: a label-derived value gives way to unknown; a person's entry or correction
            // (`manual_declaration`) is never discarded.
            if printedTwice.contains(entry.key), bounds[entry.key] == nil,
               !entry.value.provenance.contains(where: { $0.sourceKind == .manualDeclaration }) {
                return try NutrientEntry(key: entry.key, value: .unknown(.noCompatibleSource))
            }
            guard let bound = bounds[entry.key] else { return entry }
            // The derivation left it unknown: a range row is never a cell, and nothing else supplies it.
            guard case .unknown = entry.value else { throw LabelPhotoSourceError.invalidManifest("range beside a value") }
            return try NutrientEntry(key: entry.key, value: bound)
        })
    }

    /// The manifest bound to a candidate through its first evidence, if it is a Japan manifest: its
    /// v1 members for either version, which the frozen `label-photo-serving-japan-v1` reads
    /// (docs/confirm-column-choice-v1.md 16.5).
    static func manifest(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> LabelPhotoJapanManifest? {
        evidenceManifest(input, candidate: candidate)?.members
    }

    /// The Japan manifest of either version bound to a candidate through its manifest evidence.
    public static func evidenceManifest(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> LabelPhotoJapanEvidenceManifest? {
        guard let evidence = input.evidence.first(where: { candidate.candidate.evidenceIDs.contains($0.evidenceID)
                  && LabelPhotoJapanEvidenceManifest.isVersion($0.captureMethodVersion.value) }),
              case let .text(payload) = evidence.originalPayload,
              let manifest = LabelPhotoJapanEvidenceManifest.decode(Data(payload.value.utf8)),
              manifest.version == evidence.captureMethodVersion.value else { return nil }
        return manifest
    }

    /// Whether the candidate's evidence names one of this route's manifest versions.
    public static func hasJapanEvidence(_ input: PopulatedFoodConfirmation, candidate: PopulatedFoodCandidate) -> Bool {
        input.evidence.contains { candidate.candidate.evidenceIDs.contains($0.evidenceID)
            && LabelPhotoJapanEvidenceManifest.isVersion($0.captureMethodVersion.value) }
    }

    /// On reopen the immutable source candidate keeps the manifest's name, brand and class.
    public static func restoredSourceCandidate(_ input: PopulatedFoodConfirmation,
                                               candidate: PopulatedFoodCandidate) throws -> PopulatedFoodCandidate {
        let source = candidate.candidate
        guard source.evidenceIDs.count == 2, let evidence = input.evidence.first(where: { $0.evidenceID == source.evidenceIDs[0] }),
              case let .text(payload) = evidence.originalPayload,
              let manifest = LabelPhotoJapanEvidenceManifest.decode(Data(payload.value.utf8))?.members else {
            throw LabelPhotoSourceError.invalidManifest("evidence")
        }
        return try PopulatedFoodCandidate(candidate: source, name: LedgerText(manifest.name),
            brand: manifest.brand.map { try LedgerText($0) }, itemClass: manifest.identityMapping.itemClass)
    }
}

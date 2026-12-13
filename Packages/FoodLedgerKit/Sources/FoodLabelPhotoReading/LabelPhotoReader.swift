import Foundation
import FoodLedgerApplication
import NutritionLabelParsing

/// Adapter for the `LabelPhotoInterpreting` port (docs/label-photo-ai-prefill-v1.md 12.1, 12.6
/// and 17.1). On device and in order: the strict wire decode, `label-photo-wire-mapping-v1`,
/// format inference, gate v2 on the Taiwan format, `label-arithmetic-checks-v2` over the amount
/// bases and the `pasted-label-conversions-v1` conversions for the stored column. The frozen
/// rules are called, never copied (invariant 6). It never persists, decides or presents, and never
/// changes a value: G3 to G6 stay findings (Confirm turns them into flags), so the mapped
/// candidate is passed on, never the gate's withheld copy.
public struct LabelPhotoReader: LabelPhotoInterpreting {
    public static let versions = LabelPhotoReading.Versions(mapping: LabelPhotoWireMapping.version, gate: LabelDeclineGate.version,
                                                            arithmetic: LabelArithmeticChecksV2.version, conversion: PastedLabelConversions.version)

    /// The Japan read's versions (docs/label-photo-ai-japan-v1.md section 7).
    public static let japanVersions = LabelPhotoReading.Versions(mapping: LabelPhotoWireMappingJapan.version, gate: JapanLabelGate.version,
                                                                 arithmetic: LabelArithmeticChecksV2.version, conversion: PastedLabelConversions.version)
    /// The UK read's versions (docs/label-photo-ai-uk-v1.md section 7): the frozen gate v2, called
    /// with the UK format.
    public static let ukVersions = LabelPhotoReading.Versions(mapping: LabelPhotoWireMappingUK.version, gate: LabelDeclineGate.version,
                                                              arithmetic: LabelArithmeticChecksV2.version, conversion: PastedLabelConversions.version)
    /// A Japan read with a printed range (docs/label-photo-ai-japan-ranges-v1.md section 7): mapping v2.
    public static let japanRangeVersions = LabelPhotoReading.Versions(mapping: LabelPhotoWireMappingJapanV2.version, gate: JapanLabelGate.version,
                                                                      arithmetic: LabelArithmeticChecksV2.version, conversion: PastedLabelConversions.version)
    /// The Taiwan-branch decline for a candidate printing Japanese row words (Japan invariant 2).
    public static let japaneseLabelSigns = "japanese_label_signs"
    /// Japanese row words a Taiwan 營養標示 never prints: 相当量 (食塩相当量) or its normalised 相當量,
    /// 脂質 (Taiwan prints 脂肪) and たんぱく. A salt row alone is not a sign.
    static let japaneseRowWords = ["相当量", "相當量", "脂質", "たんぱく"]

    public init() {}

    public func reading(wireText: String, imageSHA256: String) -> LabelPhotoReading? {
        guard let wire = LabelPhotoWire.decode(wireText) else { return nil }
        return reading(LabelPhotoWireMapping.map(wire, inputSHA256: imageSHA256))
    }

    /// The read for the format the person chose (J3): Taiwan exactly as above, Japan under the
    /// Japan schema, mapping and gate. Format is never inferred for Japan.
    public func reading(wireText: String, imageSHA256: String, format: LabelPhotoFormat) -> LabelPhotoReading? {
        switch format {
        case .taiwan: return reading(wireText: wireText, imageSHA256: imageSHA256)
        case .japan:
            guard let wire = LabelPhotoWireJapan.decode(wireText) else { return nil }
            // Mapping v2: mapping v1 unchanged plus the range annotation (ranges contract section 5).
            let mapped = LabelPhotoWireMappingJapanV2.map(wire, inputSHA256: imageSHA256)
            return japanReading(mapped.v1, language: wire.language, ranges: mapped.rangeCells)
        case .uk:
            guard let wire = LabelPhotoWireUK.decode(wireText) else { return nil }
            return ukReading(LabelPhotoWireMappingUK.map(wire, inputSHA256: imageSHA256), language: wire.language)
        }
    }

    /// The UK read (docs/label-photo-ai-uk-v1.md sections 4, 5 and 9): format inference, gate v2 with
    /// the UK format, `label-arithmetic-checks-v2` under the UK jurisdiction and the frozen
    /// conversions, each called on the as-sold projection (U4), with the UK conversion-admission rule
    /// filtering the conversions. A UK read whose candidate infers anything but `.uk` declines
    /// (`hardDeclines`), so it never produces a Taiwan record. The reading's candidate keeps every
    /// header, as-prepared ones included, with the wire language string (U6).
    func ukReading(_ mapped: LabelPhotoWireMappingUK.Result, language: String) -> LabelPhotoReading {
        let candidate = mapped.candidate
        let sold = LabelPhotoWireMappingUK.soldCandidate(candidate, details: mapped.details)
        let format = LabelFormatInference.infer(sold)
        var gate: LabelReading.Gate?
        var checks: [LabelReading.Check] = []
        var conversions: [PastedLabelManifest.Conversion] = []
        let storedHeaderID = candidate.declined ? nil : PastedLabelStoredColumn.headerID(for: sold)
        let full = Self.candidate(candidate)
        if !candidate.declined, format == .uk {
            let report = LabelDeclineGate.apply(sold, format: .uk).report
            gate = LabelReading.Gate(format: LabelGateFormat.uk.rawValue, skipped: report.skipped?.rawValue,
                                     hardDeclines: report.hardDeclineCodes, flags: Self.flags(report, candidate: sold))
            let amountBases = sold.headers.filter { $0.basis != .referenceIntake }.map(\.basis.rawValue)
            checks = LabelArithmeticChecksV2.check(LabelArithmeticTable(sold, format: .uk), amountBases: amountBases).checks.map(Self.check)
            if let storedHeaderID {
                conversions = PastedLabelConversions.conversions(for: sold, storedHeaderID: storedHeaderID)
                    .filter { LabelPhotoUKSource.conversionAdmitted(target: $0.record.nutrient, headerID: storedHeaderID,
                                                                   candidate: full, details: mapped.details) }
                    .map { Self.conversion($0.record) }
            }
        }
        let projected = PastedLabelManifest.Candidate(route: full.route, inputSHA256: full.inputSHA256, declined: full.declined,
            declineReasons: full.declineReasons, wouldMarkReady: full.wouldMarkReady, language: language,
            servingSize: full.servingSize, servingsPerPack: full.servingsPerPack, headers: full.headers, cells: full.cells,
            warnings: full.warnings)
        return LabelPhotoReading(imageSHA256: candidate.inputSHA256, candidate: projected, inferredFormat: format.rawValue,
                                 gate: gate, checks: checks, conversions: conversions, storedHeaderID: storedHeaderID,
                                 versions: Self.ukVersions, format: .uk, ukDetails: mapped.details)
    }

    func japanReading(_ mapped: LabelPhotoWireMappingJapan.Result, language: String,
                      ranges: [LabelPhotoJapanManifestV3.RangeCell] = []) -> LabelPhotoReading {
        let candidate = mapped.candidate
        var gate: LabelReading.Gate?
        var checks: [LabelReading.Check] = []
        var conversions: [PastedLabelManifest.Conversion] = []
        let storedHeaderID = candidate.declined ? nil : PastedLabelStoredColumn.headerID(for: candidate)
        if !candidate.declined {
            let report = JapanLabelGate.evaluate(candidate, unreadCells: mapped.details.unreadCells,
                                                unreadLines: [mapped.details.unreadServingsPerPack].compactMap { $0 })
            gate = LabelReading.Gate(format: LabelPhotoFormat.japan.rawValue, skipped: report.skipped, hardDeclines: report.hardDeclineCodes,
                                     flags: report.skipped == nil ? report.flags : [])
            // `label-arithmetic-checks-v2` under the Taiwan jurisdiction (section 4), called not copied.
            let table = LabelArithmeticTable(jurisdiction: LabelPhotoJapanManifest.arithmeticJurisdiction, declined: candidate.declined,
                servingSize: candidate.servingSize.map { .init(decimalText: $0.decimalText, canonicalUnit: $0.canonicalUnit) },
                servingsPerPack: candidate.servingsPerPack.map { .init(decimalText: $0.decimalText, approximate: $0.approximate) },
                cells: candidate.cells.map(LabelArithmeticCell.init))
            let amountBases = candidate.headers.filter { $0.basis != .referenceIntake }.map(\.basis.rawValue)
            checks = LabelArithmeticChecksV2.check(table, amountBases: amountBases).checks.map(Self.check)
            if let storedHeaderID {
                // A printed target, even unread (ナトリウム 100～200mg), means no conversion to it
                // (section 4: sodium printed is stored as printed and salt is not converted).
                // Japan's conversion rule: no printed target (read or unread) and exactly one source row.
                let projectedCandidate = Self.candidate(candidate)
                conversions = PastedLabelConversions.conversions(for: candidate, storedHeaderID: storedHeaderID)
                    .filter { LabelPhotoJapanSource.conversionAdmitted(target: $0.record.nutrient, headerID: storedHeaderID,
                                                                       candidate: projectedCandidate, details: mapped.details) }
                    .map { Self.conversion($0.record) }
            }
        }
        var projected = Self.candidate(candidate)
        projected = PastedLabelManifest.Candidate(route: projected.route, inputSHA256: projected.inputSHA256, declined: projected.declined,
            declineReasons: projected.declineReasons, wouldMarkReady: projected.wouldMarkReady, language: language,
            servingSize: projected.servingSize, servingsPerPack: projected.servingsPerPack, headers: projected.headers, cells: projected.cells,
            warnings: projected.warnings)
        return LabelPhotoReading(imageSHA256: candidate.inputSHA256, candidate: projected, inferredFormat: LabelPhotoFormat.japan.rawValue,
                                 gate: gate, checks: checks, conversions: conversions, storedHeaderID: storedHeaderID,
                                 versions: ranges.isEmpty ? Self.japanVersions : Self.japanRangeVersions, format: .japan,
                                 estimateStatement: mapped.estimateStatement, japanDetails: mapped.details, japanRanges: ranges)
    }

    /// Whether a candidate's printed text holds a Japanese row word (after NFKC).
    static func showsJapaneseRowWords(_ candidate: LabelCaptureCandidate) -> Bool {
        var texts = candidate.headers.map(\.printedText) + candidate.cells.flatMap { [$0.printedLabel, $0.printedText] }
        if let serving = candidate.servingSize { texts.append(serving.printedText) }
        if let pack = candidate.servingsPerPack { texts.append(pack.printedText) }
        return texts.contains { text in
            let normalised = text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
            return japaneseRowWords.contains { normalised.contains($0) }
        }
    }

    func reading(_ candidate: LabelCaptureCandidate) -> LabelPhotoReading {
        let format = LabelFormatInference.infer(candidate)
        var gate: LabelReading.Gate?
        var checks: [LabelReading.Check] = []
        var conversions: [PastedLabelManifest.Conversion] = []
        let storedHeaderID = candidate.declined ? nil : PastedLabelStoredColumn.headerID(for: candidate)
        // Taiwan only in v1 (invariant 9): any other inferred format is declined by the reading.
        if !candidate.declined, format == .taiwan {
            let report = LabelDeclineGate.apply(candidate, format: .taiwan).report
            // Japan invariant 2: a Taiwan-format candidate printing Japanese row words declines, with
            // copy suggesting the Japanese label switch (J3).
            let signs = Self.showsJapaneseRowWords(candidate) ? [Self.japaneseLabelSigns] : []
            gate = LabelReading.Gate(format: LabelGateFormat.taiwan.rawValue, skipped: report.skipped?.rawValue,
                                     hardDeclines: report.hardDeclineCodes + signs, flags: Self.flags(report, candidate: candidate))
            let amountBases = candidate.headers.filter { $0.basis != .referenceIntake }.map(\.basis.rawValue)
            checks = LabelArithmeticChecksV2.check(LabelArithmeticTable(candidate, format: .taiwan), amountBases: amountBases).checks
                .map(Self.check)
            if let storedHeaderID {
                conversions = PastedLabelConversions.conversions(for: candidate, storedHeaderID: storedHeaderID).map { Self.conversion($0.record) }
            }
        }
        return LabelPhotoReading(imageSHA256: candidate.inputSHA256, candidate: Self.candidate(candidate), inferredFormat: format.rawValue,
                                 gate: gate, checks: checks, conversions: conversions, storedHeaderID: storedHeaderID, versions: Self.versions)
    }

    // MARK: Projection
    //
    // The same projection as the pasted route's `NutritionLabelTextReader` (pinned, in
    // `FoodLabelTextCapture`, which this target may not import): G3 to G6 with what each concerns,
    // check results, conversion records and the candidate on the pasted manifest's shape.

    static func flags(_ report: LabelGateReport, candidate: LabelCaptureCandidate) -> [LabelReading.Flag] {
        guard report.skipped == nil else { return [] }
        let reasons = Set(report.flags)
        let required = LabelDeclineGate.requiredRows[report.labelFormat] ?? []
        var byNutrient: [String: Set<String>] = [:]
        for cell in candidate.cells where cell.basis != .referenceIntake {
            byNutrient[cell.nutrient, default: []].insert(cell.headerID)
        }
        let per100 = candidate.headers.filter { $0.basis == .per100g || $0.basis == .per100ml }.map(\.headerID)
        var out: [LabelReading.Flag] = []
        if reasons.contains(.requiredRowMissing) {
            out += required.filter { byNutrient[$0] == nil }.map { .init(code: LabelGateReason.requiredRowMissing.rawValue, concerns: $0) }
        }
        if reasons.contains(.columnCountMismatch) {
            for row in required {
                guard let headers = byNutrient[row] else { continue }
                out += per100.filter { !headers.contains($0) }.map { .init(code: LabelGateReason.columnCountMismatch.rawValue, concerns: row + "@" + $0) }
            }
        }
        if reasons.contains(.requiredBasisMissing) {
            out.append(.init(code: LabelGateReason.requiredBasisMissing.rawValue, concerns: "per_100"))
        }
        if reasons.contains(.requiredServingDeclarationMissing) {
            if candidate.servingSize == nil {
                out.append(.init(code: LabelGateReason.requiredServingDeclarationMissing.rawValue, concerns: "serving_size"))
            }
            if candidate.servingsPerPack == nil {
                out.append(.init(code: LabelGateReason.requiredServingDeclarationMissing.rawValue, concerns: "servings_per_pack"))
            }
        }
        return out
    }

    static func check(_ result: LabelCheckResult) -> LabelReading.Check {
        let status: LabelReading.Check.Status = switch result.status {
        case .pass: .pass
        case .fail: .fail
        case .notCheckable: .notCheckable
        }
        return LabelReading.Check(name: result.name, basis: result.basis, nutrient: result.nutrient, child: result.child, status: status)
    }

    static func conversion(_ record: PastedLabelConversionRecord) -> PastedLabelManifest.Conversion {
        PastedLabelManifest.Conversion(nutrient: record.nutrient, rule: record.rule.rawValue, ruleVersion: record.ruleVersion,
            sourceHeaderID: record.sourceHeaderID, sourceRowID: record.sourceRowID, operandText: record.operandText,
            operandUnit: record.operandUnit, factorText: record.factorText, intermediateText: record.intermediateText,
            storedText: record.storedText, comparator: record.comparator?.rawValue, rounding: record.rounding)
    }

    static func candidate(_ candidate: LabelCaptureCandidate) -> PastedLabelManifest.Candidate {
        PastedLabelManifest.Candidate(route: candidate.route, inputSHA256: candidate.inputSHA256, declined: candidate.declined,
            declineReasons: candidate.declineReasons, wouldMarkReady: candidate.wouldMarkReady, language: candidate.language.rawValue,
            servingSize: candidate.servingSize.map {
                .init(printedText: $0.printedText, decimalText: $0.decimalText, unit: $0.unit, canonicalUnit: $0.canonicalUnit)
            },
            servingsPerPack: candidate.servingsPerPack.map {
                .init(printedText: $0.printedText, decimalText: $0.decimalText, approximate: $0.approximate)
            },
            headers: candidate.headers.map {
                .init(headerID: $0.headerID, printedText: $0.printedText, basis: $0.basis.rawValue, servingConversion: $0.servingConversion)
            },
            cells: candidate.cells.map {
                .init(rowID: $0.rowID, parentRowID: $0.parentRowID, nutrient: $0.nutrient, printedLabel: $0.printedLabel,
                      headerID: $0.headerID, basis: $0.basis.rawValue, printedText: $0.printedText, comparator: $0.comparator.rawValue,
                      decimalText: $0.decimalText, unit: $0.unit, canonicalUnit: $0.canonicalUnit, servingConversion: $0.servingConversion)
            },
            warnings: candidate.warnings)
    }
}

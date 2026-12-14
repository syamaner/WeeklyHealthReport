import FoodLabelPhotoReading
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerTestSupport
import Foundation
import XCTest

/// The person's own value for a not-declared UK cell (docs/label-photo-ai-uk-v1.md 12.3), end to end:
/// entered on Confirm, logged, reopened and verified again; a salt entry stored as sodium through
/// `entered_conversions`; a column switch dropping the entry; and forged entries the verifier refuses.
/// Synthetic tables only.
extension LabelPhotoUKEndToEndTests {
    /// The standard table with salt printed `Trace` in both amount columns: no salt is read, so the
    /// person may enter it and sodium is calculated from that entry.
    static var traceSalt: String {
        standard.replacingOccurrences(of: #""printed_text":"0.6g","declared":"value""#, with: #""printed_text":"Trace","declared":"not_declared""#)
            .replacingOccurrences(of: #""printed_text":"0.18g","declared":"value""#, with: #""printed_text":"Trace","declared":"not_declared""#)
    }

    func entered(_ text: String, _ item: String, _ decimal: String, _ unit: String = "g") throws -> LabelPhotoUKReview {
        let review = try review(try read(text), wireText: text)
        XCTAssertTrue(review.acceptsEntry(forNotDeclared: item), item)
        return try builder().enter(notDeclared: item, value: .init(decimalText: decimal, unit: unit, comparator: "="), in: review)
    }

    func confirmedManifest(_ review: LabelPhotoUKReview) throws -> LabelPhotoUKManifest {
        var review = review
        for item in review.unresolved { review = try builder().check(item, in: review) }
        return try builder().manifest(review, details: PastedLabelDetails(name: "Synthetic oat biscuits", brand: nil, fortification: .no))
    }

    /// Whether a (possibly forged) record is refused, at building the input or at admission.
    func refused(_ manifest: LabelPhotoUKManifest) -> Bool {
        guard let input = try? LabelPhotoUKSource.confirmation(evidenceManifest: .v1(manifest),
            imageEvidenceID: try! LedgerID("00000000-0000-0000-0000-000000009521"),
            manifestEvidenceID: try! LedgerID("00000000-0000-0000-0000-000000009520"), attachment: nil,
            capturedAt: Date(timeIntervalSince1970: 1_700_001_000), locale: try! LedgerText("en_GB"), encoder: encoder, digester: digester,
            conversions: Conversions()) else { return true }
        return !verify(input)
    }

    func rebuilt(_ m: LabelPhotoUKManifest, corrections: [PastedLabelManifest.Correction]? = nil, correctionItems: [String]? = nil,
                 attention: [LabelPhotoUKManifest.Attention]? = nil,
                 enteredConversions: [PastedLabelManifest.Conversion]? = nil) -> LabelPhotoUKManifest {
        LabelPhotoUKManifest(image: m.image, request: m.request, response: m.response, identityMapping: m.identityMapping, candidate: m.candidate,
                             locations: m.locations, storedHeaderID: m.storedHeaderID, conversions: m.conversions, flagsShown: m.flagsShown,
                             checksFailed: m.checksFailed, corrections: corrections ?? m.corrections, attention: attention ?? m.attention,
                             enteredConversions: enteredConversions ?? m.enteredConversions, readDetails: m.readDetails,
                             correctionItems: correctionItems ?? m.correctionItems, name: m.name, brand: m.brand)
    }

    // MARK: Log, reopen and verify again

    func testANotDeclaredEntryLogsReopensAndReverifies() throws {
        let input = try confirm(try entered(Self.standard, "fibre@h1", "1.2"))
        guard case let .measured(fibre) = try XCTUnwrap(value(input, .fiber)) else { return XCTFail("the entered fibre is stored") }
        XCTAssertEqual(fibre.amount, 1.2)
        let (service, saved) = try save(input)
        let reopened = try XCTUnwrap(try service.reopen(logItemID: saved.logItem.logItemID), "reopen verifies the stored record again")
        XCTAssertEqual(reopened.input.candidates[0].candidate.nutrients, input.candidates[0].candidate.nutrients)
        XCTAssertTrue(verify(reopened.input), "the reopened record verifies under the UK verifier")
        let manifest = try XCTUnwrap(LabelPhotoUKSource.evidenceManifest(reopened.input, candidate: reopened.input.candidates[0])).members
        XCTAssertEqual(manifest.correctionItems, ["fibre@h1"])
        XCTAssertFalse(manifest.attention.contains { $0.item == "fibre@h1" }, "an entry is never an item")
    }

    func testANotDeclaredSaltEntryIsStoredAsSodiumThroughEnteredConversions() throws {
        let review = try entered(Self.traceSalt, "salt@h1", "0.6")
        XCTAssertEqual(review.entryUnit(forNotDeclared: "salt@h1"), "g", "salt is entered as printed, in grams")
        let input = try confirm(review)
        guard case let .measured(sodium) = try XCTUnwrap(value(input, .sodium)) else { return XCTFail("sodium from the entered salt") }
        XCTAssertEqual(sodium.amount, 240)
        let manifest = try confirmedManifest(review)
        XCTAssertEqual(manifest.enteredConversions.map(\.rule), ["salt_to_sodium_v1"])
        XCTAssertEqual(manifest.enteredConversions.first?.sourceRowID, "salt")
        XCTAssertEqual(manifest.corrections.map(\.nutrient), ["sodium"])
        XCTAssertEqual(manifest.correctionItems, ["salt@h1"])
        XCTAssertEqual(try reopenedNutrients(input), input.candidates[0].candidate.nutrients, "verified on save and on reopen")
    }

    func testAColumnSwitchDropsANotDeclaredEntry() throws {
        let review = try entered(Self.standard, "fibre@h1", "1.2")
        XCTAssertTrue(review.hasCorrections, "an entry counts, so Confirm asks before a switch")
        let switched = try builder().switchColumn(to: "h2", in: review)
        XCTAssertFalse(switched.hasCorrections)
        XCTAssertNil(switched.correction(for: "fibre@h1"))
        XCTAssertNil(switched.correction(for: "fibre@h2"))
    }

    // MARK: Forged entries

    func testTheVerifierRefusesForgedNotDeclaredEntries() throws {
        let fibre = try confirmedManifest(try entered(Self.standard, "fibre@h1", "1.2"))
        XCTAssertFalse(refused(fibre), "the honest record verifies")
        // An entry given an attention resolution, as if it were an item.
        let resolved = rebuilt(fibre, attention: fibre.attention
            + [.init(item: "fibre@h1", reasons: [.unevaluatedLocale], resolution: .entered, at: fibre.attention[0].at)])
        XCTAssertTrue(refused(resolved), "a not-declared entry has no resolution")
        // The same entry moved to a column that is not stored.
        let entry = fibre.corrections[0]
        let moved = PastedLabelManifest.Correction(kind: .entered, nutrient: entry.nutrient, rowID: nil, headerID: "h2", recognised: nil,
                                                   corrected: entry.corrected, at: entry.at)
        XCTAssertTrue(refused(rebuilt(fibre, corrections: [moved], correctionItems: ["fibre@h2"])), "only the stored column")
        XCTAssertTrue(refused(rebuilt(fibre, corrections: [moved])), "the entry's column must be the stored one")

        let salt = try confirmedManifest(try entered(Self.traceSalt, "salt@h1", "0.6"))
        XCTAssertFalse(refused(salt), "the honest salt record verifies")
        // A second sodium for the same column, bound to the same cell.
        XCTAssertTrue(refused(rebuilt(salt, corrections: salt.corrections + salt.corrections,
                                      correctionItems: salt.correctionItems + salt.correctionItems)), "one sodium per column")
        // Entered salt with its conversion removed.
        XCTAssertTrue(refused(rebuilt(salt, enteredConversions: [])), "entered salt needs its conversion")
    }
}

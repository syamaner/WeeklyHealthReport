import XCTest
@testable import WeeklyHealthReport

final class DailyNotesTests: XCTestCase {
    // MARK: Keeping uploaded notes

    /// Months after the notes' day.
    private let afterwards = Date(timeIntervalSince1970: 1_800_000_000)

    private func merged(_ document: DailyNotesDocument, _ uploaded: [String]) throws -> [String] {
        try document.merging(uploaded: uploaded, into: document.snapshot(for: londonDay).notes, reportDate: londonDay.reportDate)
    }

    private func clearing(_ document: inout DailyNotesDocument) throws {
        try document.markVerified(snapshot: document.snapshot(for: londonDay), payloadSHA256: "invented", verifiedAt: time(20))
        document.cleanupVerifiedNotes(before: nextLondonDay)
    }

    func testClearedNotesAreKeptFromTheUploadedFile() throws {
        var document = try documentWithNotes(["First", "Second"])
        try clearing(&document)
        XCTAssertEqual(try merged(document, ["First", "Second"]), ["First", "Second"])

        // A note added on a later day joins the cleared ones; editing it replaces only itself.
        try document.beginDraft(for: londonDay, now: afterwards)
        try document.updateDraft(text: "Late", now: afterwards)
        try document.saveDraft(now: afterwards)
        XCTAssertEqual(try merged(document, ["First", "Second"]), ["First", "Second", "Late"])
        XCTAssertEqual(try merged(document, ["First", "Second", "Late"]), ["First", "Second", "Late"])
        let late = try XCTUnwrap(document.savedNotes(for: londonDay).first)
        try document.beginDraft(for: londonDay, editing: late.id, now: afterwards)
        try document.updateDraft(text: "Later", now: afterwards)
        try document.saveDraft(now: afterwards)
        XCTAssertEqual(try merged(document, ["First", "Second", "Late"]), ["First", "Second", "Later"])
    }

    func testARemovedNoteStaysRemovedUntilItIsWrittenAgain() throws {
        var document = try documentWithNotes(["Only"])
        try document.markVerified(snapshot: document.snapshot(for: londonDay), payloadSHA256: "invented", verifiedAt: time(20))
        try document.deleteNote(id: document.savedNotes(for: londonDay)[0].id, from: londonDay)
        document.cleanupVerifiedNotes(before: nextLondonDay)
        XCTAssertEqual(try merged(document, ["Only", "Other"]), ["Other"])

        let encoded = try JSONEncoder().encode(document)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("Only"), "the marker holds no note text")
        XCTAssertEqual(try JSONDecoder().decode(DailyNotesDocument.self, from: encoded), document)

        // A deletion made under one time zone counts for the date under any.
        let tokyo = DailyNoteDayID(reportDate: londonDay.reportDate, timeZoneIdentifier: "Asia/Tokyo")
        XCTAssertEqual(try document.merging(uploaded: ["Only"], into: document.snapshot(for: tokyo).notes, reportDate: tokyo.reportDate), [])

        try document.beginDraft(for: londonDay, now: afterwards)
        try document.updateDraft(text: "Only", now: afterwards)
        try document.saveDraft(now: afterwards)
        XCTAssertNil(document.days.first?.removedNoteDigests)

        // Once a file without it is verified, and after the days an export can reach, it goes.
        var expired = try documentWithNotes(["Old"])
        try expired.deleteNote(id: expired.savedNotes(for: londonDay)[0].id, from: londonDay)
        expired.cleanupVerifiedNotes(before: DailyNoteDayID(reportDate: "2099-01-01", timeZoneIdentifier: "Europe/London"))
        XCTAssertTrue(expired.days.isEmpty)
    }

    func testRemovingOneOfTwoIdenticalNotesRemovesOneUploadedCopy() throws {
        var document = try documentWithNotes(["Same", "Same"])
        try document.deleteNote(id: document.savedNotes(for: londonDay)[0].id, from: londonDay)
        XCTAssertEqual(try merged(document, ["Same", "Same"]), ["Same"])
    }

    func testANoteWrittenAgainUnderAnotherTimeZoneIsKept() throws {
        var document = try documentWithNotes(["Again"])
        try document.deleteNote(id: document.savedNotes(for: londonDay)[0].id, from: londonDay)
        let tokyo = DailyNoteDayID(reportDate: londonDay.reportDate, timeZoneIdentifier: "Asia/Tokyo")
        try document.beginDraft(for: tokyo, now: afterwards)
        try document.updateDraft(text: "Again", now: afterwards)
        try document.saveDraft(now: afterwards)
        XCTAssertTrue(document.days.allSatisfy { $0.removedNoteDigests == nil })
        XCTAssertEqual(try merged(document, ["Again"]), ["Again"])
    }

    func testTodayIsReadOnlyWhenItsNotesMayBeMissingHere() throws {
        XCTAssertFalse(DailyNotesDocument().todayMayLackUploadedNotes(for: londonDay))
        var document = try documentWithNotes(["Here"])
        XCTAssertFalse(document.todayMayLackUploadedNotes(for: londonDay))
        let west = DailyNoteDayID(reportDate: londonDay.reportDate, timeZoneIdentifier: "America/Los_Angeles")
        XCTAssertTrue(document.todayMayLackUploadedNotes(for: west), "held under another time zone")
        try clearing(&document)
        XCTAssertTrue(document.todayMayLackUploadedNotes(for: west), "cleared")
        XCTAssertTrue(document.todayMayLackUploadedNotes(for: londonDay))
        document.cleanupVerifiedNotes(before: DailyNoteDayID(reportDate: "2099-01-01", timeZoneIdentifier: "Europe/London"))
        XCTAssertTrue(document.days.isEmpty)
    }

    func testADocumentWithoutTheMarkerEncodesAsBefore() throws {
        let text = String(decoding: try JSONEncoder().encode(try documentWithNotes(["First"])), as: UTF8.self)
        XCTAssertFalse(text.contains("removedNoteDigests"))
    }

    func testMergedNotesNeverExceedAFilesLimit() throws {
        let document = try documentWithNotes(["Mine"])
        XCTAssertThrowsError(try merged(document, (1...20).map { "Uploaded \($0)" })) {
            XCTAssertEqual($0 as? UploadedNotesProblem, .tooMany)
        }
    }

    func testSaveTrimsEdgesPreservesUnicodeAndLineBreaksAndAllowsDuplicates() throws {
        var document = DailyNotesDocument()
        let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        try document.beginDraft(for: londonDay, id: firstID, now: time(8))
        try document.updateDraft(text: "  Felt energetic 🌤️\nEasy run.  ", now: time(9))
        let first = try document.saveDraft(now: time(10))

        let secondID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        try document.beginDraft(for: londonDay, id: secondID, now: time(11))
        try document.updateDraft(text: "Felt energetic 🌤️\nEasy run.", now: time(12))
        let second = try document.saveDraft(now: time(13))

        XCTAssertEqual(first.notes, ["Felt energetic 🌤️\nEasy run."])
        XCTAssertEqual(second.notes, [
            "Felt energetic 🌤️\nEasy run.",
            "Felt energetic 🌤️\nEasy run."
        ])
        XCTAssertEqual(document.savedNotes(for: londonDay).map(\.id), [firstID, secondID])
    }

    func testEditingPreservesPositionAndDeletionChangesRevision() throws {
        var document = try documentWithNotes(["First", "Second"])
        let firstID = document.savedNotes(for: londonDay)[0].id
        let originalRevision = document.snapshot(for: londonDay).revision

        try document.beginDraft(for: londonDay, editing: firstID, now: time(12))
        try document.updateDraft(text: "Edited", now: time(13))
        let edited = try document.saveDraft(now: time(14))
        XCTAssertEqual(edited.notes, ["Edited", "Second"])
        XCTAssertGreaterThan(edited.revision, originalRevision)

        let deleted = try document.deleteNote(id: firstID, from: londonDay)
        XCTAssertEqual(deleted.notes, ["Second"])
        XCTAssertGreaterThan(deleted.revision, edited.revision)
    }

    func testBlankDraftIsNotSaved() throws {
        var document = DailyNotesDocument()
        try document.beginDraft(for: londonDay, now: time(8))
        try document.updateDraft(text: " \n ", now: time(9))
        XCTAssertThrowsError(try document.saveDraft(now: time(10))) {
            XCTAssertEqual($0 as? DailyNotesError, .blankNote)
        }
        XCTAssertTrue(document.savedNotes(for: londonDay).isEmpty)
        XCTAssertNotNil(document.draft)
    }

    func testPerNoteLimitRejectsInputWithoutTruncatingDraft() throws {
        var document = DailyNotesDocument()
        try document.beginDraft(for: londonDay, now: time(8))
        let accepted = String(repeating: "a", count: 2_000)
        try document.updateDraft(text: accepted, now: time(9))
        XCTAssertThrowsError(
            try document.updateDraft(text: accepted + "b", now: time(10))
        ) {
            XCTAssertEqual($0 as? DailyNotesError, .noteTooLong)
        }
        XCTAssertEqual(document.draft?.text, accepted)
    }

    func testDailyCharacterAndNoteCountLimitsAreIndependent() throws {
        var characters = DailyNotesDocument()
        for index in 0..<10 {
            try add(String(repeating: Character(String(index)), count: 2_000), to: &characters)
        }
        try characters.beginDraft(for: londonDay, now: time(20))
        XCTAssertThrowsError(try characters.updateDraft(text: "x", now: time(21))) {
            XCTAssertEqual($0 as? DailyNotesError, .dayTooLong)
        }

        var count = DailyNotesDocument()
        for index in 0..<20 { try add("Note \(index)", to: &count) }
        try count.beginDraft(for: londonDay, now: time(20))
        try count.updateDraft(text: "One more", now: time(21))
        XCTAssertThrowsError(try count.saveDraft(now: time(22))) {
            XCTAssertEqual($0 as? DailyNotesError, .tooManyNotes)
        }
    }

    func testDraftMustBeExplicitlyCopiedAcrossDateAndLosesEditIdentity() throws {
        var document = try documentWithNotes(["Original"])
        let noteID = document.savedNotes(for: londonDay)[0].id
        try document.beginDraft(for: londonDay, editing: noteID, now: time(12))
        try document.updateDraft(text: "Edited yesterday", now: time(13))

        XCTAssertThrowsError(
            try document.beginDraft(for: tokyoDay, now: time(14))
        ) {
            XCTAssertEqual($0 as? DailyNotesError, .draftRecoveryRequired)
        }
        try document.copyRecoverableDraft(to: tokyoDay, now: time(15))
        XCTAssertEqual(document.draft?.dayID, tokyoDay)
        XCTAssertNil(document.draft?.editingNoteID)
        XCTAssertEqual(document.savedNotes(for: londonDay).map(\.text), ["Original"])
    }

    func testUnfinishedDraftMustBeResolvedBeforeEditingAnotherNote() throws {
        var document = try documentWithNotes(["First", "Second"])
        try document.beginDraft(for: londonDay, now: time(12))
        try document.updateDraft(text: "Unfinished", now: time(13))
        let secondID = document.savedNotes(for: londonDay)[1].id

        XCTAssertThrowsError(
            try document.beginDraft(for: londonDay, editing: secondID, now: time(14))
        ) {
            XCTAssertEqual($0 as? DailyNotesError, .unfinishedDraftExists)
        }
        XCTAssertEqual(document.draft?.text, "Unfinished")
    }

    func testVerifiedNotesCleanUpOnlyOnLaterDateAndKeepDraft() throws {
        var document = try documentWithNotes(["Exported"])
        let snapshot = document.snapshot(for: londonDay)
        try document.markVerified(
            snapshot: snapshot,
            payloadSHA256: "abc",
            verifiedAt: time(20)
        )
        try document.beginDraft(for: londonDay, now: time(21))
        try document.updateDraft(text: "Unfinished", now: time(22))

        XCTAssertTrue(document.cleanupVerifiedNotes(before: londonDay).isEmpty)
        XCTAssertEqual(document.savedNotes(for: londonDay).count, 1)
        XCTAssertEqual(document.cleanupVerifiedNotes(before: nextLondonDay), [londonDay])
        XCTAssertTrue(document.savedNotes(for: londonDay).isEmpty)
        XCTAssertEqual(document.draft?.text, "Unfinished")
    }

    func testPostVerificationMutationPreventsCleanup() throws {
        var document = try documentWithNotes(["Exported"])
        let snapshot = document.snapshot(for: londonDay)
        try document.markVerified(
            snapshot: snapshot,
            payloadSHA256: "abc",
            verifiedAt: time(20)
        )
        try add("Unsent", to: &document)

        XCTAssertTrue(document.cleanupVerifiedNotes(before: nextLondonDay).isEmpty)
        XCTAssertEqual(document.savedNotes(for: londonDay).map(\.text), ["Exported", "Unsent"])
    }

    func testStaleRevisionCannotBeMarkedVerified() throws {
        var document = try documentWithNotes(["First"])
        let stale = document.snapshot(for: londonDay)
        try add("Second", to: &document)
        XCTAssertThrowsError(
            try document.markVerified(
                snapshot: stale,
                payloadSHA256: "abc",
                verifiedAt: time(20)
            )
        ) {
            XCTAssertEqual($0 as? DailyNotesError, .staleRevision)
        }
    }

    private var londonDay: DailyNoteDayID {
        DailyNoteDayID(reportDate: "2026-09-08", timeZoneIdentifier: "Europe/London")
    }

    private var nextLondonDay: DailyNoteDayID {
        DailyNoteDayID(reportDate: "2026-09-09", timeZoneIdentifier: "Europe/London")
    }

    private var tokyoDay: DailyNoteDayID {
        DailyNoteDayID(reportDate: "2026-09-09", timeZoneIdentifier: "Asia/Tokyo")
    }

    private func time(_ hour: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(hour * 3_600))
    }

    private func add(_ text: String, to document: inout DailyNotesDocument) throws {
        try document.beginDraft(for: londonDay, now: time(document.savedNotes(for: londonDay).count))
        try document.updateDraft(text: text, now: time(1))
        try document.saveDraft(now: time(2))
    }

    private func documentWithNotes(_ texts: [String]) throws -> DailyNotesDocument {
        var document = DailyNotesDocument()
        for text in texts { try add(text, to: &document) }
        return document
    }
}

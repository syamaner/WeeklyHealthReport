import Foundation

enum DailyNotesPolicy {
    static let maximumNotesPerDay = 20
    static let maximumCharactersPerNote = 2_000
    static let maximumCharactersPerDay = 20_000
}

enum DailyNotesError: Error, Equatable {
    case blankNote
    case noteTooLong
    case tooManyNotes
    case dayTooLong
    case noteNotFound
    case draftRecoveryRequired
    case unfinishedDraftExists
    case noDraft
    case staleRevision
    case corruptStorage
}

/// Why the notes in an uploaded file could not be kept, so the file is not replaced.
enum UploadedNotesProblem: Error, Equatable, Hashable {
    /// Drive could not be read now.
    case unavailable
    /// Drive answered, but failed on this file.
    case notServed
    /// The file is not the one this phone last verified.
    case changed
    /// Together with the notes held here they exceed what one file may hold.
    case tooMany
}

struct DailyNoteDayID: Codable, Equatable, Hashable {
    let reportDate: String
    let timeZoneIdentifier: String

    init(reportDate: String, timeZoneIdentifier: String) {
        self.reportDate = reportDate
        self.timeZoneIdentifier = timeZoneIdentifier
    }

    init(window: DailyExportWindow) {
        reportDate = window.reportDate
        timeZoneIdentifier = window.timeZoneIdentifier
    }
}

struct DailyNote: Codable, Equatable, Identifiable {
    let id: UUID
    let dayID: DailyNoteDayID
    var text: String
    let createdAt: Date
    var updatedAt: Date
}

struct DailyNoteDraft: Codable, Equatable, Identifiable {
    let id: UUID
    var dayID: DailyNoteDayID
    var text: String
    var editingNoteID: UUID?
    let createdAt: Date
    var updatedAt: Date
}

struct VerifiedDailyNotesExport: Codable, Equatable {
    let revision: UInt64
    let payloadSHA256: String
    let verifiedAt: Date
}

struct DailyNoteDay: Codable, Equatable {
    let id: DailyNoteDayID
    var revision: UInt64
    var notes: [DailyNote]
    var verifiedExport: VerifiedDailyNotesExport?
    /// Digests of notes the person deleted or edited away, so an uploaded copy is not kept when the
    /// day's file is replaced. Absent when there are none, as in documents written before it existed.
    var removedNoteDigests: [String]? = nil
}

struct DailyNotesSnapshot: Equatable {
    let dayID: DailyNoteDayID
    let revision: UInt64
    let notes: [String]
}

struct DailyNotesDocument: Codable, Equatable {
    static let formatVersion = 1

    let version: Int
    var nextRevision: UInt64
    var days: [DailyNoteDay]
    var draft: DailyNoteDraft?

    init(
        nextRevision: UInt64 = 1,
        days: [DailyNoteDay] = [],
        draft: DailyNoteDraft? = nil
    ) {
        version = Self.formatVersion
        self.nextRevision = nextRevision
        self.days = days
        self.draft = draft
    }

    func snapshot(for dayID: DailyNoteDayID) -> DailyNotesSnapshot {
        guard let day = days.first(where: { $0.id == dayID }) else {
            return DailyNotesSnapshot(dayID: dayID, revision: 0, notes: [])
        }
        return DailyNotesSnapshot(
            dayID: dayID,
            revision: day.revision,
            notes: day.notes.map(\.text)
        )
    }

    /// Whether the file of a day that is still today may hold notes that this day's own record does
    /// not: they were cleaned up here, or they are under another time zone. After travelling west,
    /// today can be a date that had already ended.
    func todayMayLackUploadedNotes(for dayID: DailyNoteDayID) -> Bool {
        days.contains { $0.id.reportDate == dayID.reportDate && ($0.id != dayID || $0.notes.isEmpty) }
    }

    /// The notes for a file that replaces an uploaded one: the uploaded notes this phone no longer
    /// holds, unless the person removed them, then the notes held here.
    func merging(uploaded: [String], into local: [String], reportDate: String,
                 digest: (String) -> String = DailyNoteDigest.sha256) throws -> [String] {
        let removed = Set(days.filter { $0.id.reportDate == reportDate }.flatMap { $0.removedNoteDigests ?? [] })
        var held = local
        let kept = uploaded.filter { text in
            if let index = held.firstIndex(of: text) {
                held.remove(at: index)
                return false
            }
            return !removed.contains(digest(text))
        }
        let merged = kept + local
        guard merged.count <= DailyNotesPolicy.maximumNotesPerDay,
              merged.reduce(0, { $0 + $1.count }) <= DailyNotesPolicy.maximumCharactersPerDay else {
            throw UploadedNotesProblem.tooMany
        }
        return merged
    }

    func savedNotes(for dayID: DailyNoteDayID) -> [DailyNote] {
        days.first(where: { $0.id == dayID })?.notes ?? []
    }

    mutating func beginDraft(
        for dayID: DailyNoteDayID,
        editing noteID: UUID? = nil,
        id: UUID = UUID(),
        now: Date
    ) throws {
        if let draft {
            guard draft.dayID == dayID else {
                throw DailyNotesError.draftRecoveryRequired
            }
            guard noteID == nil || draft.editingNoteID == noteID else {
                throw DailyNotesError.unfinishedDraftExists
            }
            return
        }

        let existing: DailyNote?
        if let noteID {
            existing = savedNotes(for: dayID).first(where: { $0.id == noteID })
            guard existing != nil else { throw DailyNotesError.noteNotFound }
        } else {
            existing = nil
        }
        draft = DailyNoteDraft(
            id: id,
            dayID: dayID,
            text: existing?.text ?? "",
            editingNoteID: existing?.id,
            createdAt: now,
            updatedAt: now
        )
    }

    mutating func updateDraft(text: String, now: Date) throws {
        guard var draft else { throw DailyNotesError.noDraft }
        guard text.count <= DailyNotesPolicy.maximumCharactersPerNote else {
            throw DailyNotesError.noteTooLong
        }
        let existingCharacters = savedNotes(for: draft.dayID)
            .filter { $0.id != draft.editingNoteID }
            .reduce(0) { $0 + $1.text.count }
        guard existingCharacters + text.count <= DailyNotesPolicy.maximumCharactersPerDay else {
            throw DailyNotesError.dayTooLong
        }
        draft.text = text
        draft.updatedAt = now
        self.draft = draft
    }

    @discardableResult
    mutating func saveDraft(now: Date, digest: (String) -> String = DailyNoteDigest.sha256) throws -> DailyNotesSnapshot {
        guard let draft else { throw DailyNotesError.noDraft }
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw DailyNotesError.blankNote }
        guard text.count <= DailyNotesPolicy.maximumCharactersPerNote else {
            throw DailyNotesError.noteTooLong
        }

        let index = ensureDay(draft.dayID)
        if let noteID = draft.editingNoteID {
            guard let noteIndex = days[index].notes.firstIndex(where: { $0.id == noteID }) else {
                throw DailyNotesError.noteNotFound
            }
            let otherCharacters = days[index].notes.enumerated().reduce(0) { partial, entry in
                partial + (entry.offset == noteIndex ? 0 : entry.element.text.count)
            }
            guard otherCharacters + text.count <= DailyNotesPolicy.maximumCharactersPerDay else {
                throw DailyNotesError.dayTooLong
            }
            let previous = days[index].notes[noteIndex].text
            days[index].notes[noteIndex].text = text
            markRemoved(previous, at: index, digest: digest)
            days[index].notes[noteIndex].updatedAt = now
        } else {
            guard days[index].notes.count < DailyNotesPolicy.maximumNotesPerDay else {
                throw DailyNotesError.tooManyNotes
            }
            let currentCharacters = days[index].notes.reduce(0) { $0 + $1.text.count }
            guard currentCharacters + text.count <= DailyNotesPolicy.maximumCharactersPerDay else {
                throw DailyNotesError.dayTooLong
            }
            days[index].notes.append(DailyNote(
                id: draft.id,
                dayID: draft.dayID,
                text: text,
                createdAt: draft.createdAt,
                updatedAt: now
            ))
        }
        unmarkRemoved(text, at: index, digest: digest)
        bumpRevision(at: index)
        self.draft = nil
        return snapshot(for: draft.dayID)
    }

    @discardableResult
    mutating func deleteNote(id: UUID, from dayID: DailyNoteDayID,
                             digest: (String) -> String = DailyNoteDigest.sha256) throws -> DailyNotesSnapshot {
        guard let dayIndex = days.firstIndex(where: { $0.id == dayID }),
              let noteIndex = days[dayIndex].notes.firstIndex(where: { $0.id == id }) else {
            throw DailyNotesError.noteNotFound
        }
        let removed = days[dayIndex].notes.remove(at: noteIndex)
        markRemoved(removed.text, at: dayIndex, digest: digest)
        if draft?.editingNoteID == id {
            draft = nil
        }
        bumpRevision(at: dayIndex)
        return snapshot(for: dayID)
    }

    mutating func discardDraft() throws {
        guard draft != nil else { throw DailyNotesError.noDraft }
        draft = nil
    }

    mutating func copyRecoverableDraft(to dayID: DailyNoteDayID, now: Date) throws {
        guard var draft else { throw DailyNotesError.noDraft }
        guard draft.dayID != dayID else { return }
        draft.dayID = dayID
        draft.editingNoteID = nil
        draft.updatedAt = now
        try validateDraftCapacity(draft)
        self.draft = draft
    }

    mutating func markVerified(
        snapshot: DailyNotesSnapshot,
        payloadSHA256: String,
        verifiedAt: Date
    ) throws {
        guard let index = days.firstIndex(where: { $0.id == snapshot.dayID }) else {
            guard snapshot.revision == 0 && snapshot.notes.isEmpty else {
                throw DailyNotesError.staleRevision
            }
            clearRemoved(on: snapshot.dayID.reportDate)
            return
        }
        guard days[index].revision == snapshot.revision,
              days[index].notes.map(\.text) == snapshot.notes else {
            throw DailyNotesError.staleRevision
        }
        days[index].verifiedExport = VerifiedDailyNotesExport(
            revision: snapshot.revision,
            payloadSHA256: payloadSHA256,
            verifiedAt: verifiedAt
        )
        clearRemoved(on: snapshot.dayID.reportDate)
    }

    @discardableResult
    mutating func cleanupVerifiedNotes(before currentDayID: DailyNoteDayID) -> [DailyNoteDayID] {
        var cleaned: [DailyNoteDayID] = []
        for index in days.indices where days[index].id.reportDate < currentDayID.reportDate {
            guard let verified = days[index].verifiedExport,
                  verified.revision == days[index].revision else { continue }
            days[index].notes = []
            days[index].verifiedExport = nil
            bumpRevision(at: index)
            cleaned.append(days[index].id)
        }
        let oldestMarker = Self.dateString(daysBefore: Self.removedNoteRetentionDays, currentDayID)
        // An emptied record stays while its date can still be today in some time zone.
        let oldestToday = Self.dateString(daysBefore: 2, currentDayID)
        days.removeAll { day in
            day.notes.isEmpty && draft?.dayID != day.id && day.id.reportDate < oldestToday
                && (day.removedNoteDigests == nil || day.id.reportDate < oldestMarker)
        }
        return cleaned
    }

    private mutating func ensureDay(_ id: DailyNoteDayID) -> Int {
        if let index = days.firstIndex(where: { $0.id == id }) {
            return index
        }
        days.append(DailyNoteDay(id: id, revision: 0, notes: [], verifiedExport: nil))
        return days.count - 1
    }

    /// Longer than the furthest day an export can replace (60 days back).
    static let removedNoteRetentionDays = 62

    private static func dateString(daysBefore days: Int, _ dayID: DailyNoteDayID) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        let parts = dayID.reportDate.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let earlier = calendar.date(byAdding: .day, value: -days, to: date) else { return "" }
        return ExportDateText.date(earlier, calendar: calendar)
    }

    /// Also when an identical note stays: the uploaded copy of the removed one must not return.
    private mutating func markRemoved(_ text: String, at index: Int, digest: (String) -> String) {
        let value = digest(text)
        guard days[index].removedNoteDigests?.contains(value) != true else { return }
        days[index].removedNoteDigests = (days[index].removedNoteDigests ?? []) + [value]
    }

    /// The verified file of this date no longer holds the removed notes.
    private mutating func clearRemoved(on reportDate: String) {
        for index in days.indices where days[index].id.reportDate == reportDate { days[index].removedNoteDigests = nil }
    }

    private mutating func unmarkRemoved(_ text: String, at index: Int, digest: (String) -> String) {
        let value = digest(text)
        // A file is named by its date alone, so a removal counts for the date under any time zone.
        for other in days.indices where days[other].id.reportDate == days[index].id.reportDate {
            guard var digests = days[other].removedNoteDigests else { continue }
            digests.removeAll { $0 == value }
            days[other].removedNoteDigests = digests.isEmpty ? nil : digests
        }
    }

    private mutating func bumpRevision(at index: Int) {
        days[index].revision = nextRevision
        nextRevision += 1
        days[index].verifiedExport = nil
    }

    private func validateDraftCapacity(_ draft: DailyNoteDraft) throws {
        guard draft.text.count <= DailyNotesPolicy.maximumCharactersPerNote else {
            throw DailyNotesError.noteTooLong
        }
        let notes = savedNotes(for: draft.dayID)
        guard notes.count < DailyNotesPolicy.maximumNotesPerDay else {
            throw DailyNotesError.tooManyNotes
        }
        guard notes.reduce(0, { $0 + $1.text.count }) + draft.text.count
                <= DailyNotesPolicy.maximumCharactersPerDay else {
            throw DailyNotesError.dayTooLong
        }
    }
}

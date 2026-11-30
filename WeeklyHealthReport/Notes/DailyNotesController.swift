import CryptoKit
import Combine
import Foundation

@MainActor
final class DailyNotesController: ObservableObject {
    enum StorageState: Equatable {
        case available
        case protectedDataUnavailable
        case failed
    }

    @Published private(set) var document = DailyNotesDocument()
    @Published private(set) var currentDayID: DailyNoteDayID
    private var selectedDay: DailyNoteDayID?

    /// True while Home's today notes are open (#199, D11). The export's
    /// selection is kept in `selectedDay` and returns when unpinned.
    @Published private(set) var isPinnedToToday = false

    func selectReportDay(_ day: DailyNoteDayID?) {
        selectedDay = day
        activate()
    }

    /// Shows today's notes regardless of the export's selected day.
    func pinToday() {
        isPinnedToToday = true
        activate()
    }

    /// Restores the export's selected day.
    func unpinToday() {
        guard isPinnedToToday else { return }
        isPinnedToToday = false
        activate()
    }

    /// Today's saved-note count from the injected clock, independent of the selected day.
    var todayNoteCount: Int {
        document.savedNotes(for: Self.dayID(at: now(), calendar: calendar)).count
    }
    @Published private(set) var errorMessage: String?
    @Published private(set) var storageState: StorageState = .available

    var storageAvailable: Bool {
        storageState == .available && store.protectedDataAvailable
    }
    var storageStatusMessage: String? {
        switch storageState {
        case .available:
            return store.protectedDataAvailable ? nil : Self.protectedDataMessage
        case .protectedDataUnavailable:
            return Self.protectedDataMessage
        case .failed:
            return "Saved notes could not be opened. The file was left unchanged."
        }
    }

    var onSavedNotesMutation: ((DailyNotesSnapshot) -> Void)?

    var notes: [DailyNote] { document.savedNotes(for: currentDayID) }
    var currentDraft: DailyNoteDraft? {
        guard document.draft?.dayID == currentDayID else { return nil }
        return document.draft
    }
    var recoverableDraft: DailyNoteDraft? {
        guard document.draft?.dayID != currentDayID else { return nil }
        return document.draft
    }
    /// The empty-collection wording shared with Home's notes card.
    static let noNotesLabel = "None yet"
    var noteCountLabel: String {
        switch notes.count {
        case 0: Self.noNotesLabel
        case 1: "1 note"
        default: "\(notes.count) notes"
        }
    }

    private let store: any DailyNotesPersisting
    private var calendar: Calendar
    private let now: () -> Date
    private var draftSaveTask: Task<Void, Never>?
    private var persistedDocument: DailyNotesDocument?
    private var pendingDraftSave = false
    private static let protectedDataMessage =
        "Notes are temporarily unavailable while this device is locked. Unlock it, then retry."

    init(
        store: any DailyNotesPersisting,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.calendar = calendar
        self.now = now
        currentDayID = Self.dayID(at: now(), calendar: calendar)
        loadAndCleanUp()
    }

    deinit {
        draftSaveTask?.cancel()
    }

    func activate() {
        if storageState == .protectedDataUnavailable {
            retryStorageAccess()
        }
        flushDraft()
        let previousDayID = currentDayID
        let today = Self.dayID(at: now(), calendar: calendar)
        currentDayID = isPinnedToToday ? today : (selectedDay ?? today)
        cleanUpVerifiedPriorDays()
        if previousDayID != currentDayID {
            onSavedNotesMutation?(document.snapshot(for: currentDayID))
        }
    }

    @discardableResult
    func beginNewDraft() -> Bool {
        mutateAndPersistDraft { document in
            try document.beginDraft(for: currentDayID, now: now())
        }
    }

    @discardableResult
    func beginOrResumeDraft() -> Bool {
        guard requireStorageAccess() else { return false }
        if currentDraft != nil {
            errorMessage = nil
            return true
        }
        return beginNewDraft()
    }

    @discardableResult
    func beginEditing(noteID: UUID) -> Bool {
        mutateAndPersistDraft { document in
            try document.beginDraft(for: currentDayID, editing: noteID, now: now())
        }
    }

    @discardableResult
    func updateDraftText(_ text: String) -> Bool {
        guard requireStorageAccess() else { return false }
        if let rejection = applyDraftText(text) {
            errorMessage = rejection
            return false
        }
        return true
    }

    /// Applies the draft text, or returns why it was refused without changing the draft. It never
    /// publishes the refusal: the caller decides which surface shows it.
    private func applyDraftText(_ text: String) -> String? {
        var candidate = document
        do {
            try candidate.updateDraft(text: text, now: now())
            document = candidate
            pendingDraftSave = true
            errorMessage = nil
            scheduleDraftSave()
            return nil
        } catch {
            return Self.message(for: error)
        }
    }

    /// Appends a recognised transcript to the draft (#47). A refused draft update, such as an
    /// over-limit note, is returned for the speech review card to show and is not also set as
    /// `errorMessage`, so one event shows one error; the draft and the saved notes stay unchanged.
    /// Unavailable storage is still reported as before (it sets `errorMessage` and the storage status).
    func speechTranscriptRejection(_ transcript: String) -> String? {
        guard let draft = currentDraft else { return Self.message(for: DailyNotesError.noDraft) }
        let finalTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalTranscript.isEmpty else { return nil }
        let separator = draft.text.isEmpty || draft.text.last?.isWhitespace == true ? "" : " "
        guard requireStorageAccess() else { return errorMessage ?? "The transcript could not be added. Your draft was preserved." }
        return applyDraftText(draft.text + separator + finalTranscript)
    }

    /// A person's saved note, for automatic export's `localDataChange` opportunity
    /// (docs/background-export-v1-p3.md D8). Set by the app graph; it only forwards.
    var onNoteSaved: (() -> Void)?

    @discardableResult
    func saveDraft() -> Bool {
        let saved = mutateSavedNotes { document in
            try document.saveDraft(now: now())
        }
        if saved { onNoteSaved?() }
        return saved
    }

    @discardableResult
    func deleteNote(id: UUID) -> Bool {
        mutateSavedNotes { document in
            try document.deleteNote(id: id, from: currentDayID)
        }
    }

    @discardableResult
    func discardDraft() -> Bool {
        mutateAndPersistDraft { document in
            try document.discardDraft()
        }
    }

    @discardableResult
    func copyRecoverableDraftToToday() -> Bool {
        mutateAndPersistDraft { document in
            try document.copyRecoverableDraft(to: currentDayID, now: now())
        }
    }

    func flushDraft() {
        draftSaveTask?.cancel()
        draftSaveTask = nil
        guard pendingDraftSave else { return }
        guard storageAvailable else {
            if !store.protectedDataAvailable { markProtectedDataUnavailable() }
            return
        }
        do {
            try store.save(document)
            persistedDocument = document
            pendingDraftSave = false
            errorMessage = nil
        } catch {
            if !handleProtectedDataError(error) {
                errorMessage = "Draft could not be saved. The previous saved notes file was preserved."
            }
        }
    }

    func finishEditorDismissal() {
        guard let draft = currentDraft,
              let editingNoteID = draft.editingNoteID,
              notes.first(where: { $0.id == editingNoteID })?.text == draft.text else {
            flushDraft()
            return
        }
        _ = discardDraft()
    }

    @discardableResult
    func markVerified(snapshot: DailyNotesSnapshot, payload: Data) -> Bool {
        guard requireStorageAccess() else { return false }
        var candidate = document
        do {
            try candidate.markVerified(
                snapshot: snapshot,
                payloadSHA256: Self.sha256(payload),
                verifiedAt: now()
            )
            try store.save(candidate)
            document = candidate
            persistedDocument = candidate
            pendingDraftSave = false
            errorMessage = nil
            return true
        } catch DailyNotesError.staleRevision {
            errorMessage = "Drive verified an earlier note revision. Current notes were kept for another preview."
            return false
        } catch {
            if !handleProtectedDataError(error) {
                errorMessage = "Drive verified the export, but its note-cleanup marker could not be saved. Notes were kept."
            }
            return false
        }
    }

    func clearError() {
        errorMessage = nil
    }

    func protectedDataWillBecomeUnavailable() {
        flushDraft()
        markProtectedDataUnavailable()
    }

    func retryStorageAccess() {
        guard storageState == .protectedDataUnavailable,
              store.protectedDataAvailable else { return }
        do {
            let loaded = try store.load() ?? DailyNotesDocument()
            guard loaded.version == DailyNotesDocument.formatVersion else {
                throw DailyNotesError.corruptStorage
            }
            if pendingDraftSave {
                guard loaded == persistedDocument || loaded == document else {
                    storageState = .failed
                    errorMessage = "Saved notes changed while the draft was unavailable. Nothing was overwritten."
                    return
                }
                if loaded != document {
                    try store.save(document)
                }
                persistedDocument = document
                pendingDraftSave = false
            } else {
                let previousSnapshot = document.snapshot(for: currentDayID)
                document = loaded
                persistedDocument = loaded
                let restoredSnapshot = loaded.snapshot(for: currentDayID)
                if previousSnapshot != restoredSnapshot {
                    onSavedNotesMutation?(restoredSnapshot)
                }
            }
            storageState = .available
            errorMessage = nil
            cleanUpVerifiedPriorDays()
        } catch {
            if !handleProtectedDataError(error) {
                storageState = .failed
                errorMessage = "Saved notes could not be opened. The file was left unchanged."
            }
        }
    }

    private func mutateAndPersistDraft(
        _ mutation: (inout DailyNotesDocument) throws -> Void
    ) -> Bool {
        guard requireStorageAccess() else { return false }
        draftSaveTask?.cancel()
        var candidate = document
        do {
            try mutation(&candidate)
            try store.save(candidate)
            document = candidate
            persistedDocument = candidate
            pendingDraftSave = false
            errorMessage = nil
            return true
        } catch {
            if !handleProtectedDataError(error) { errorMessage = Self.message(for: error) }
            return false
        }
    }

    private func mutateSavedNotes(
        _ mutation: (inout DailyNotesDocument) throws -> DailyNotesSnapshot
    ) -> Bool {
        guard requireStorageAccess() else { return false }
        draftSaveTask?.cancel()
        var candidate = document
        do {
            let snapshot = try mutation(&candidate)
            try store.save(candidate)
            document = candidate
            persistedDocument = candidate
            pendingDraftSave = false
            errorMessage = nil
            onSavedNotesMutation?(snapshot)
            return true
        } catch {
            if !handleProtectedDataError(error) { errorMessage = Self.message(for: error) }
            return false
        }
    }

    private func scheduleDraftSave() {
        draftSaveTask?.cancel()
        draftSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.flushDraft()
        }
    }

    private func loadAndCleanUp() {
        do {
            let loaded = try store.load() ?? DailyNotesDocument()
            guard loaded.version == DailyNotesDocument.formatVersion else {
                throw DailyNotesError.corruptStorage
            }
            document = loaded
            persistedDocument = loaded
            cleanUpVerifiedPriorDays()
        } catch {
            if !handleProtectedDataError(error) {
                storageState = .failed
                errorMessage = "Saved notes could not be opened. The file was left unchanged."
            }
        }
    }

    private func cleanUpVerifiedPriorDays() {
        guard storageAvailable else { return }
        var candidate = document
        let cleaned = candidate.cleanupVerifiedNotes(before: Self.dayID(at: now(), calendar: calendar))
        guard !cleaned.isEmpty else { return }
        do {
            try store.save(candidate)
            document = candidate
            persistedDocument = candidate
        } catch {
            if !handleProtectedDataError(error) {
                errorMessage = "Verified prior-day notes could not be cleaned up and were kept."
            }
        }
    }

    private func markProtectedDataUnavailable() {
        storageState = .protectedDataUnavailable
        errorMessage = Self.protectedDataMessage
    }

    private func requireStorageAccess() -> Bool {
        if !store.protectedDataAvailable { markProtectedDataUnavailable() }
        return storageAvailable
    }

    @discardableResult
    private func handleProtectedDataError(_ error: Error) -> Bool {
        guard error is DailyNotesStorageError || !store.protectedDataAvailable else {
            return false
        }
        markProtectedDataUnavailable()
        return true
    }

    private static func dayID(at date: Date, calendar: Calendar) -> DailyNoteDayID {
        let window = try? DailyExportWindow.capture(at: date, calendar: calendar)
        return window.map(DailyNoteDayID.init) ?? DailyNoteDayID(
            reportDate: "unavailable",
            timeZoneIdentifier: calendar.timeZone.identifier
        )
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func message(for error: Error) -> String {
        switch error as? DailyNotesError {
        case .blankNote: "Enter some text before saving."
        case .noteTooLong: "A note can contain at most 2,000 characters."
        case .tooManyNotes: "Today already has the maximum of 20 saved notes."
        case .dayTooLong: "Today’s saved notes can contain at most 20,000 characters in total."
        case .noteNotFound: "That saved note is no longer available."
        case .draftRecoveryRequired: "Resolve the draft from another reporting date first."
        case .unfinishedDraftExists: "Save or discard the unfinished draft before editing another note."
        case .noDraft: "There is no unfinished draft."
        case .staleRevision: "The saved notes changed. Refresh and review them again."
        case .corruptStorage: "Saved notes could not be opened. The file was left unchanged."
        case nil: "Notes could not be saved. The previous saved notes file was preserved."
        }
    }
}

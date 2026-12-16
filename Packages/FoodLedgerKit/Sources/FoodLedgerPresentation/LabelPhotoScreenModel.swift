import FoodLedgerApplication
import FoodLedgerDomain
import SwiftUI

/// The Label photo screen (docs/label-photo-ai-prefill-v1.md 4.1, 7.1, 7.2 and 9, as amended by
/// docs/openrouter-single-consent-v1-amendment.md O1.4): the cropped photo as it will be sent, Name
/// and Brand (never sent) and the one Read label with AI action. Every send is an explicit tap with
/// Settings › OpenRouter turned on; Try again is a new tap. The photo stays in memory only and
/// leaves with the screen. There is no first-use sheet.
@MainActor
public final class LabelPhotoScreenModel: ObservableObject {
    /// Why Read label with AI is disabled before any tap (section 9), each with its 7.2 copy.
    public enum Blocker: Equatable, Sendable {
        /// The O1.4 blocked row (switch off, no key), in place of the earlier `turnedOff`, `noKey` and
        /// `keyNotValidated` blockers. A saved key not yet validated in this session does not block: the
        /// tap validates it first (docs/openrouter-key-first-use-v1-amendment.md K1.3).
        case openRouter(OpenRouterBlockedReason)
        case offline, dailyLimit, paused, routeUnavailable

        public var text: String {
            switch self {
            case let .openRouter(reason): OpenRouterBlockedText.text(reason)
            case .offline: LabelPhotoText.offline
            case .dailyLimit: LabelPhotoText.dailyLimit
            case .paused: LabelPhotoText.failedCostPaused
            case .routeUnavailable: LabelPhotoText.routeUnavailable
            }
        }

        /// The one-tap way out, if any.
        public var action: String? {
            switch self {
            case .openRouter: OpenRouterBlockedText.link
            case .offline: LabelPhotoText.pasteLabel
            case .dailyLimit, .paused, .routeUnavailable: nil
            }
        }
    }

    public enum KeyState: Equatable, Sendable {
        case missing, notValidated, valid

        /// Case for case, the application's key state (section 6).
        public var openRouter: OpenRouterKeyState {
            switch self {
            case .missing: .missing
            case .notValidated: .notValidated
            case .valid: .valid
            }
        }
    }

    public enum Phase: Equatable {
        case editing
        case reading
        case retrying(attempt: Int)
        /// The reasons shown with the photo kept, and Paste nutrition label and Search foods.
        case declined([String])
        case failed(String)
        /// A usable reading is held while the person enters the Name it is saved under; Confirm opens
        /// only from their Continue tap. The name is never sent, so it is not needed to read.
        case needsName
    }

    /// A usable reading waiting for a name, with the image it was read from.
    private enum PendingReading {
        case taiwan(LabelPhotoReview)
        case japan(LabelPhotoJapanReview)
        case uk(LabelPhotoUKReview)
    }

    /// Everything the screen reaches, injected by the composition root.
    public struct Environment {
        public let prepare: (Data, LabelCropRect) -> Result<PreparedLabelImage, LabelImagePreparationError>
        /// One read of the prepared image for the chosen format (the Label choice, UK U1).
        public let read: (PreparedLabelImage, LabelPhotoFormat, @escaping @Sendable (Int) -> Void) async -> LabelPhotoReadFlow.Outcome
        public let status: () async -> LabelPhotoReadSession.Status
        public let keyState: () -> KeyState
        public let isOnline: () -> Bool
        /// The gate's answer for a label photo read (Settings › OpenRouter), asked before every tap,
        /// so turning the switch off shows the blocked row and stops the next send (O1.2).
        public let consentOn: () -> Bool
        /// The shared first-use step (K1.2), awaited after the tap and before the read only while the key
        /// state is `notValidated`; the read is sent only when it answers `ready`.
        public let ensureKey: () async -> OpenRouterKeyReadiness
        public let makeConfirm: (LabelPhotoReview, PreparedLabelImage, PastedLabelDetails) throws -> LabelPhotoSourceModel
        /// Confirm for a Japanese label reading; nil when Japan reads are not wired (a Japan review is then unusable).
        public let makeJapanConfirm: ((LabelPhotoJapanReview, PreparedLabelImage, PastedLabelDetails) throws -> LabelPhotoSourceModel)?
        /// Confirm for a UK English label reading; nil when UK reads are not wired (a UK review is then unusable).
        public let makeUKConfirm: ((LabelPhotoUKReview, PreparedLabelImage, PastedLabelDetails) throws -> LabelPhotoSourceModel)?
        /// The Label choice as remembered on this device (Taiwan when nothing is stored), and its writer.
        public let labelFormat: () -> LabelPhotoFormat
        public let setLabelFormat: (LabelPhotoFormat) -> Void

        public init(prepare: @escaping (Data, LabelCropRect) -> Result<PreparedLabelImage, LabelImagePreparationError>,
                    read: @escaping (PreparedLabelImage, LabelPhotoFormat, @escaping @Sendable (Int) -> Void) async -> LabelPhotoReadFlow.Outcome,
                    status: @escaping () async -> LabelPhotoReadSession.Status, keyState: @escaping () -> KeyState, isOnline: @escaping () -> Bool,
                    consentOn: @escaping () -> Bool,
                    ensureKey: @escaping () async -> OpenRouterKeyReadiness = { .notValidated },
                    makeConfirm: @escaping (LabelPhotoReview, PreparedLabelImage, PastedLabelDetails) throws -> LabelPhotoSourceModel,
                    makeJapanConfirm: ((LabelPhotoJapanReview, PreparedLabelImage, PastedLabelDetails) throws -> LabelPhotoSourceModel)? = nil,
                    makeUKConfirm: ((LabelPhotoUKReview, PreparedLabelImage, PastedLabelDetails) throws -> LabelPhotoSourceModel)? = nil,
                    labelFormat: @escaping () -> LabelPhotoFormat = { .taiwan },
                    setLabelFormat: @escaping (LabelPhotoFormat) -> Void = { _ in }) {
            self.prepare = prepare; self.read = read; self.status = status; self.keyState = keyState; self.isOnline = isOnline
            self.consentOn = consentOn; self.ensureKey = ensureKey; self.makeConfirm = makeConfirm
            self.makeJapanConfirm = makeJapanConfirm; self.makeUKConfirm = makeUKConfirm
            self.labelFormat = labelFormat; self.setLabelFormat = setLabelFormat
        }
    }

    @Published public var name = ""
    @Published public var brand = ""
    @Published public private(set) var photo: Data?
    @Published public private(set) var crop: LabelCropRect = .whole
    @Published public private(set) var prepared: PreparedLabelImage?
    /// Why the crop cannot be sent (7.2), shown in place of the photo's caption.
    @Published public private(set) var preparationFailure: String?
    @Published public var cropping = false
    @Published public private(set) var cameraDenied = false
    @Published public private(set) var phase: Phase = .editing
    /// The day's admission and the session's route state; nil until first read, when nothing is
    /// claimed about the allowance and Read stays disabled.
    @Published public private(set) var status: LabelPhotoReadSession.Status?
    /// Confirm for a usable reading; the flow pushes it.
    @Published public var confirmSource: LabelPhotoSourceModel?
    /// The Label choice (UK U1, replacing the Japan J3 switch): the read's format. Taiwan when nothing is
    /// remembered, remembered on this device.
    @Published public private(set) var labelFormat: LabelPhotoFormat
    /// The format the latest read was made for, so its decline copy matches the Label it was read with.
    private var readFormat: LabelPhotoFormat = .taiwan
    /// A send attempted this tap, for the "Cancelled after sending" copy.
    private var readTask: Task<Void, Never>?
    /// Bumped whenever the photo is replaced or dropped, so a read that finishes late (after Back,
    /// Retake or a new photo on the visit's shared model) cannot change the screen or open Confirm
    /// with the earlier photo's reading (Qodo review of #454).
    private var photoGeneration = 0
    /// The usable reading held in `needsName`, with its image; dropped with the photo.
    private var pending: (reading: PendingReading, image: PreparedLabelImage)?
    /// The tap whose first-use key check is pending (K1.2), or nil. Cancel clears it at once, so the
    /// shared check may still finish in the background but its answer never starts a read.
    private var keyCheckTap: Int?
    private var taps = 0
    private var refreshes = 0
    private let environment: Environment

    public init(environment: Environment) {
        self.environment = environment
        labelFormat = environment.labelFormat()
    }

    /// The format the next read is for.
    public var format: LabelPhotoFormat { labelFormat }

    // MARK: State

    public var blocker: Blocker? {
        if let reason = OpenRouterAccess.blockedReason(consentOn: environment.consentOn(), keyState: environment.keyState().openRouter) {
            return .openRouter(reason)
        }
        if !environment.isOnline() { return .offline }
        guard let status else { return nil }
        if status.routeUnavailable { return .routeUnavailable }
        switch status.day {
        case .open: return nil
        case .limitReached, .unreadable: return .dailyLimit
        case .paused: return .paused
        }
    }

    public var isBusy: Bool {
        switch phase {
        case .reading, .retrying: true
        default: false
        }
    }

    /// Read label with AI: disabled with no photo, a blocking state, a read in flight, or a reading
    /// already waiting for its name. A name is not needed to read: it is never sent, and Confirm asks
    /// for it before it opens.
    public var canRead: Bool {
        prepared != nil && status != nil && blocker == nil && !isBusy && phase != .needsName
    }

    /// Whether the read section shows Read label with AI. After a failed read, Try again (the same new
    /// tap, for whichever Label is chosen) is the one primary action, so Read is not shown beside it;
    /// a reading waiting for its name has Continue to Confirm instead.
    public var showsReadButton: Bool { Self.showsReadButton(phase) }

    nonisolated static func showsReadButton(_ phase: Phase) -> Bool {
        switch phase {
        case .needsName, .failed: false
        default: true
        }
    }

    /// The Name, trimmed, is not empty: Continue to Confirm is enabled.
    public var hasName: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var progressText: String? {
        switch phase {
        case .reading: LabelPhotoText.reading
        case let .retrying(attempt): LabelPhotoText.retrying(attempt: attempt)
        default: nil
        }
    }

    // MARK: Actions

    /// Only the latest refresh publishes, so a slow earlier one (a stale read's, say) cannot put
    /// back an older count or blocker (Qodo review of #454).
    public func refresh() async {
        refreshes += 1
        let mine = refreshes
        let fetched = await environment.status()
        if mine == refreshes { status = fetched }
    }

    /// Back from Confirm (Retake, back, or a failed save): today's count is read again, so it is
    /// never one behind (#327 journey QA). Every read outcome refreshes it too (`finish`).
    public func returnedFromConfirm() async { await refresh() }

    /// A photo from the camera or the library: the crop screen opens over it.
    public func choose(_ data: Data) {
        dropRead()
        photo = data; crop = .whole; prepared = nil; preparationFailure = nil; phase = .editing; cameraDenied = false
        cropping = true
    }

    public func cameraWasDenied() { cameraDenied = true }

    /// Use crop: the photo is prepared now, so the screen shows exactly the bytes that would be sent.
    public func useCrop(_ rect: LabelCropRect) {
        guard let photo else { return }
        crop = rect
        cropping = false
        // A reading held for its name was for the earlier crop: it is dropped (Adjust crop).
        pending = nil
        switch environment.prepare(photo, rect) {
        case let .success(image): prepared = image; preparationFailure = nil
        case let .failure(error): prepared = nil; preparationFailure = LabelPhotoText.preparation(error)
        }
        phase = .editing
    }

    public func cancelCrop() {
        cropping = false
        if prepared == nil { photo = nil }
    }

    /// Retake or Choose another: the photo and any outcome are dropped.
    public func retake() {
        dropRead()
        photo = nil; prepared = nil; preparationFailure = nil; phase = .editing; confirmSource = nil
    }

    /// A setting the blockers read on demand changed (Settings › OpenRouter, say): redraw so the screen
    /// shows the current blocker, or none, without waiting for an unrelated change (Qodo review of #316).
    public func settingsChanged() { objectWillChange.send() }

    /// The Label choice, remembered on this device. Fixed while a read is under way (test 10); a
    /// declined or failed outcome, or a reading held for its name, is dropped, since it was for
    /// another label.
    public func setLabelFormat(_ format: LabelPhotoFormat) {
        guard !isBusy, format != labelFormat else { return }
        labelFormat = format
        environment.setLabelFormat(format)
        switch phase {
        case .declined, .failed: phase = .editing
        case .needsName: pending = nil; phase = .editing
        default: break
        }
    }

    /// Continue to Confirm with the reading held for a name, under the Name and Brand entered now.
    public func continueToConfirm() {
        guard phase == .needsName, hasName, let pending else { return }
        openConfirm(pending.reading, image: pending.image)
    }

    /// Read label with AI. There is no first-use sheet: Settings › OpenRouter is the consent (O1.4).
    public func readTapped() {
        // A blocker read on demand (the Settings switch, say) changes without publishing, so a
        // refused tap redraws the screen to show why instead of doing nothing (Qodo review of #316).
        guard canRead else { objectWillChange.send(); return }
        startRead()
    }

    /// Cancel during Reading or Retrying: stops at once; the session charges per E10.
    public func cancel() {
        readTask?.cancel()
        if keyCheckTap != nil {
            // Nothing beyond the key-only check was sent: back to editing now, not when it answers.
            keyCheckTap = nil
            readTask = nil
            phase = .editing
        }
    }

    /// Leave without saving: the photo and every answer are discarded from memory.
    public func leave() {
        dropRead()
        photo = nil; prepared = nil; confirmSource = nil; phase = .editing; name = ""; brand = ""
    }

    /// Stops any read under way and makes its late result stale.
    private func dropRead() {
        readTask?.cancel()
        readTask = nil
        keyCheckTap = nil
        pending = nil
        if phase == .needsName { phase = .editing }
        photoGeneration += 1
    }

    /// The details Confirm is built with: the Name and Brand as entered when it opens.
    private var currentDetails: PastedLabelDetails {
        PastedLabelDetails(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                           brand: brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : brand)
    }

    /// A usable reading: Confirm opens now when a name is entered, or the reading is held for one.
    private func hold(_ reading: PendingReading, image: PreparedLabelImage) {
        if hasName {
            openConfirm(reading, image: image)
        } else {
            pending = (reading, image)
            phase = .needsName
        }
    }

    private func openConfirm(_ reading: PendingReading, image: PreparedLabelImage) {
        pending = nil
        do {
            switch reading {
            case let .taiwan(review):
                confirmSource = try environment.makeConfirm(review, image, currentDetails)
            case let .japan(review):
                guard let make = environment.makeJapanConfirm else { throw LabelPhotoConfirmationError.notVerified }
                confirmSource = try make(review, image, currentDetails)
            case let .uk(review):
                guard let make = environment.makeUKConfirm else { throw LabelPhotoConfirmationError.notVerified }
                confirmSource = try make(review, image, currentDetails)
            }
            phase = .editing
        } catch {
            phase = .failed(LabelPhotoText.failedUnusable)
        }
    }

    private func startRead() {
        guard let image = prepared, canRead else { return }
        phase = .reading
        let read = environment.read, ensureKey = environment.ensureKey, format = format
        readFormat = format
        let needsKeyCheck = environment.keyState() == .notValidated
        let generation = photoGeneration
        taps += 1
        let tap = taps
        if needsKeyCheck { keyCheckTap = tap }
        // Only the current photo's read may show its retry attempt (Qodo review of #454).
        let progress: @Sendable (Int) -> Void = { [weak self] attempt in
            guard attempt > 1 else { return }
            Task { @MainActor in
                guard let self, self.photoGeneration == generation, self.isBusy else { return }
                self.phase = .retrying(attempt: attempt)
            }
        }
        readTask = Task { [weak self] in
            if needsKeyCheck {
                let readiness = await ensureKey()
                // Cancelled, retaken or replaced while the key was checked: this tap is over.
                guard let self, self.keyCheckTap == tap, self.photoGeneration == generation, !Task.isCancelled else { return }
                self.keyCheckTap = nil
                if let stop = Self.keyCheckStop(readiness) {
                    await self.finish(.failed(stop), image: image, generation: generation)
                    return
                }
                if readiness == .notValidated {
                    // The key check did not complete: nothing else is sent (K1.3).
                    self.readTask = nil
                    self.phase = .failed(OpenRouterBlockedText.keyNotValidated)
                    return
                }
            }
            let outcome = await read(image, format, progress)
            await self?.finish(outcome, image: image, generation: generation)
        }
    }

    /// A read's outcome. `generation` is the photo it was started for; a stale one only refreshes
    /// today's count, which the send may have changed.
    func finish(_ outcome: LabelPhotoReadFlow.Outcome, image: PreparedLabelImage,
                generation: Int? = nil) async {
        let current = { generation == nil || generation == self.photoGeneration }
        if current() { readTask = nil }
        await refresh()
        guard current() else { return }
        switch outcome {
        case let .review(review):
            hold(.taiwan(review), image: image)
        case let .japanReview(review):
            hold(.japan(review), image: image)
        case let .ukReview(review):
            hold(.uk(review), image: image)
        case let .declined(codes):
            phase = .declined(LabelPhotoText.declines(codes, format: readFormat))
        case .failed(.notPermitted) where isOpenRouterBlocked, .failed(.keyMissing) where isOpenRouterBlocked:
            // Nothing was sent: the blocked row alone says why (O1.2, O1.4).
            phase = .editing
            objectWillChange.send()
        case let .failed(failure):
            phase = .failed(LabelPhotoText.failure(failure))
        }
    }

    /// The read failure a first-use check that did not pass ends the tap with (K1.3): a refusal and a
    /// missing key show the blocked row, a rejected key the existing rejected-key copy.
    nonisolated static func keyCheckStop(_ readiness: OpenRouterKeyReadiness) -> LabelImageReadingFailure? {
        switch readiness {
        case .ready, .notValidated: nil
        case .notPermitted: .notPermitted
        case .noKey: .keyMissing
        case .rejected: .keyRejected
        }
    }

    private var isOpenRouterBlocked: Bool {
        if case .openRouter = blocker { return true }
        return false
    }
}

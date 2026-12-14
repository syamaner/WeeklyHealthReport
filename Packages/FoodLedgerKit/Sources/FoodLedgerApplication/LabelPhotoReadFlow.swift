import Foundation

/// One Read label with AI tap, end to end (docs/label-photo-ai-prefill-v1.md sections 3, 6, 7.2
/// and 9): the session's read of the prepared image, the reading of the answer, the on-device
/// locator, and Confirm's review. Pure orchestration over ports. The image was prepared before the
/// tap (`prepare`), so the bytes shown on the Label photo screen are exactly the bytes sent.
public struct LabelPhotoReadFlow: Sendable {
    public enum Outcome: Equatable, Sendable {
        /// A usable reading, ready for Confirm.
        case review(LabelPhotoReview)
        /// A usable Japanese label reading, ready for Confirm (docs/label-photo-ai-japan-v1.md section 6).
        case japanReview(LabelPhotoJapanReview)
        /// A usable UK English label reading, ready for Confirm (docs/label-photo-ai-uk-v1.md section 6).
        case ukReview(LabelPhotoUKReview)
        /// The model or the frozen rules declined: the codes, shown with the photo kept (7.2).
        case declined([String])
        /// Nothing to show (7.2).
        case failed(LabelImageReadingFailure)
    }

    let preparer: any LabelImagePreparing
    public let session: LabelPhotoReadSession
    let interpreter: any LabelPhotoInterpreting
    let locator: any LabelValueLocating
    let builder: LabelPhotoConfirmation
    /// The Japan read's locator (Vision `ja-JP` and `en-US`) and Confirm builder (Japan contract J3).
    /// Nil when Japan reads are not wired: a Japan read then fails before anything is sent.
    let japanLocator: (any LabelValueLocating)?
    let japanBuilder: LabelPhotoJapanConfirmation?
    /// The UK English read's locator (Vision `en-US` only, strict) and Confirm builder (UK contract U3).
    /// Nil when UK reads are not wired: a UK read then fails before anything is sent.
    let ukLocator: (any LabelValueLocating)?
    let ukBuilder: LabelPhotoUKConfirmation?

    public init(preparer: any LabelImagePreparing, session: LabelPhotoReadSession, interpreter: any LabelPhotoInterpreting,
                locator: any LabelValueLocating, builder: LabelPhotoConfirmation, japanLocator: (any LabelValueLocating)? = nil,
                japanBuilder: LabelPhotoJapanConfirmation? = nil, ukLocator: (any LabelValueLocating)? = nil,
                ukBuilder: LabelPhotoUKConfirmation? = nil) {
        self.preparer = preparer; self.session = session; self.interpreter = interpreter; self.locator = locator; self.builder = builder
        self.japanLocator = japanLocator; self.japanBuilder = japanBuilder; self.ukLocator = ukLocator; self.ukBuilder = ukBuilder
    }

    /// The crop as it will be sent, or why it cannot be (7.2 crop too small, photo too large).
    public func prepare(_ source: Data, crop: LabelCropRect) -> Result<PreparedLabelImage, LabelImagePreparationError> {
        do { return .success(try preparer.prepare(source, crop: crop)) } catch let error as LabelImagePreparationError {
            return .failure(error)
        } catch {
            return .failure(.unreadable)
        }
    }

    public func status() async -> LabelPhotoReadSession.Status { await session.status() }

    /// `format` is the person's Label choice (Japan J3, UK U1); Taiwan by default.
    public func read(_ image: PreparedLabelImage, format: LabelPhotoFormat = .taiwan,
                     progress: (@Sendable (Int) -> Void)? = nil) async -> Outcome {
        switch format {
        case .taiwan: break
        case .japan: return await readJapan(image, progress: progress)
        case .uk: return await readUK(image, progress: progress)
        }
        switch await session.read(image, progress: progress) {
        case let .failed(failure):
            return .failed(failure)
        case let .answered(reply, request):
            guard let reading = interpreter.reading(wireText: reply.wireText, imageSHA256: image.sha256) else {
                return .failed(.unreadableAnswer)
            }
            // The decline is decided by `hardDeclines`, unchanged; only its copy key differs when a Taiwan read
            // infers the UK format (`layout_not_supported_choose_uk_english`, UK contract U1 and section 6).
            guard reading.hardDeclines.isEmpty, reading.isUsable else {
                let keys = reading.declineCopyKeys
                return .declined(keys.isEmpty ? ["unreadable_table"] : keys)
            }
            if Task.isCancelled { return .failed(.cancelled) }
            // The locator never fails open: an error is a failed read, never values marked found.
            guard let locations = try? await locator.locate(image, candidate: reading.candidate),
                  let review = try? builder.review(reading: reading, image: image, reply: reply, request: request, locations: locations) else {
                return .failed(.failed)
            }
            return .review(review)
        }
    }

    /// The Japan read: the Japan attempt in the same session, the reader under the Japan schema,
    /// mapping and gate, the locator with the Japan Vision languages, then the Japan Confirm builder.
    /// Never a Taiwan record: a reading that is not for the Japan format is a failed read.
    private func readJapan(_ image: PreparedLabelImage, progress: (@Sendable (Int) -> Void)?) async -> Outcome {
        guard let japanLocator, let japanBuilder else { return .failed(.failed) }
        switch await session.read(image, format: .japan, progress: progress) {
        case let .failed(failure):
            return .failed(failure)
        case let .answered(reply, request):
            guard let reading = interpreter.reading(wireText: reply.wireText, imageSHA256: image.sha256, format: .japan),
                  reading.format == .japan else {
                return .failed(.unreadableAnswer)
            }
            let declines = reading.hardDeclines
            guard declines.isEmpty, reading.isUsable else { return .declined(declines.isEmpty ? ["unreadable_table"] : declines) }
            if Task.isCancelled { return .failed(.cancelled) }
            // The locator never fails open; a printed but unread servings-per-pack line has no value to
            // look for, so it is recorded not found (the attention rule expects one record per printed line).
            guard let located = try? await japanLocator.locate(image, candidate: reading.candidate),
                  let review = try? japanBuilder.review(reading: reading, image: image, reply: reply, request: request,
                      locations: LabelPhotoJapanSource.locationsWithUnreadLines(located, candidate: reading.candidate,
                                                                                details: reading.japanDetails ?? .empty)) else {
                return .failed(.failed)
            }
            return .japanReview(review)
        }
    }

    /// The UK English read (docs/label-photo-ai-uk-v1.md U1 and U3): the UK attempt in the same session,
    /// the reader under the UK schema, mapping and gate v2 `.uk`, the locator with exactly the UK Vision
    /// language (`en-US`), then the UK Confirm builder. Never a Taiwan or Japan record: a reading that
    /// is not for the UK format is a failed read.
    private func readUK(_ image: PreparedLabelImage, progress: (@Sendable (Int) -> Void)?) async -> Outcome {
        guard let ukLocator, let ukBuilder else { return .failed(.failed) }
        switch await session.read(image, format: .uk, progress: progress) {
        case let .failed(failure):
            return .failed(failure)
        case let .answered(reply, request):
            guard let reading = interpreter.reading(wireText: reply.wireText, imageSHA256: image.sha256, format: .uk),
                  reading.format == .uk else {
                return .failed(.unreadableAnswer)
            }
            let declines = reading.hardDeclines
            guard declines.isEmpty, reading.isUsable else { return .declined(declines.isEmpty ? ["unreadable_table"] : declines) }
            if Task.isCancelled { return .failed(.cancelled) }
            // The locator never fails open; a printed but unread servings-per-pack line has no value to
            // look for, so it is recorded not found (the attention rule expects one record per printed line).
            guard let located = try? await ukLocator.locate(image, candidate: reading.candidate),
                  let review = try? ukBuilder.review(reading: reading, image: image, reply: reply, request: request,
                      locations: LabelPhotoUKSource.locationsWithUnreadLines(located, candidate: reading.candidate,
                                                                             details: reading.ukDetails ?? .empty)) else {
                return .failed(.failed)
            }
            return .ukReview(review)
        }
    }
}

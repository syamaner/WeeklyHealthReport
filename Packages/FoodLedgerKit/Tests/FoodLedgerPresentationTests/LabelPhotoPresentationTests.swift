import Combine
import FoodLedgerApplication
import FoodLedgerDomain
@testable import FoodLedgerPresentation
import Foundation
import XCTest

/// The label photo screen and Confirm source models (docs/label-photo-ai-prefill-v1.md 4.1, 7, 9
/// and 14): synthetic fixtures and closures only; no network, no image framework.
@MainActor
final class LabelPhotoPresentationTests: XCTestCase {
    // MARK: Fixtures

    final class Clock: LedgerClock, @unchecked Sendable {
        var value = Date(timeIntervalSince1970: 1_792_900_000)
        func now() -> Date { value }
    }

    struct NoConversions: PastedLabelConversionChecking {
        func storedTextMatches(_ record: PastedLabelManifest.Conversion) -> Bool { false }
    }

    static let digester = SHA256Digester()
    static let imageBytes = Data("synthetic prepared label photo".utf8)
    static var image: PreparedLabelImage {
        try! PreparedLabelImageFactory.make(bytes: imageBytes, pixelWidth: 900, pixelHeight: 900, jpegQuality: "0.85", digester: digester)
    }

    static func cell(_ nutrient: String, _ label: String, _ header: String, _ printed: String, _ decimal: String, _ unit: String,
                     _ canonical: String) -> PastedLabelManifest.Candidate.Cell {
        .init(rowID: nutrient, parentRowID: nil, nutrient: nutrient, printedLabel: label, headerID: header,
              basis: header == "h1" ? "per_serving" : "per_100g", printedText: printed, comparator: "=", decimalText: decimal,
              unit: unit, canonicalUnit: canonical, servingConversion: header == "h1" ? "30公克" : "not_applicable")
    }

    static func candidate() -> PastedLabelManifest.Candidate {
        let cells = [
            cell("energy_kcal", "熱量", "h1", "111大卡", "111", "大卡", "kcal"), cell("energy_kcal", "熱量", "h2", "370大卡", "370", "大卡", "kcal"),
            cell("protein", "蛋白質", "h1", "1.6公克", "1.6", "公克", "g"), cell("protein", "蛋白質", "h2", "5.8公克", "5.8", "公克", "g"),
            cell("fat", "脂肪", "h1", "2.0公克", "2.0", "公克", "g"), cell("fat", "脂肪", "h2", "6.7公克", "6.7", "公克", "g"),
        ]
        return PastedLabelManifest.Candidate(route: "C", inputSHA256: image.sha256, declined: false, declineReasons: [], wouldMarkReady: true,
            language: "zh-Hant", servingSize: .init(printedText: "每一份量30公克", decimalText: "30", unit: "公克", canonicalUnit: "g"),
            servingsPerPack: nil,
            headers: [.init(headerID: "h1", printedText: "每份", basis: "per_serving", servingConversion: "30公克"),
                      .init(headerID: "h2", printedText: "每100公克", basis: "per_100g", servingConversion: nil)],
            cells: cells, warnings: [])
    }

    static func reading() -> LabelPhotoReading {
        LabelPhotoReading(imageSHA256: image.sha256, candidate: candidate(), inferredFormat: LabelPhotoReading.labelFormat,
            gate: .init(format: LabelPhotoReading.labelFormat, skipped: nil, hardDeclines: [], flags: []), checks: [], conversions: [],
            storedHeaderID: "h2",
            versions: .init(mapping: "label-photo-wire-mapping-v1", gate: "label-capture-decline-gate-v2",
                            arithmetic: "label-arithmetic-checks-v2", conversion: "pasted-label-conversions-v1"))
    }

    /// Protein per 100 g not found; everything else found.
    static func locations() -> LabelPhotoManifest.Locations {
        let items = candidate().cells.map { LabelPhotoManifest.cellItem(rowID: $0.rowID, headerID: $0.headerID) } + ["serving_size"]
        let region = LabelPhotoManifest.Region(x: "0.4", y: "0.3", w: "0.1", h: "0.05")
        return .init(locatorVersion: "label-photo-vision-locate-v3", visionRevision: 3, languages: ["zh-Hant", "en-US"], records: items.map {
            $0 == "protein@h2" ? .init(item: $0, status: .notFound, region: nil) : .init(item: $0, status: .found, region: region)
        })
    }

    static func request() -> LabelPhotoManifest.Request {
        .init(model: "google/gemini-4-argon", endpoint: "google-vertex", reasoningLimit: 500, maxOutputTokens: 1_200,
              instructionVersion: LabelPhotoManifest.instructionVersion, instructionSHA256: String(repeating: "a", count: 64),
              wireSchemaVersion: "label-photo-wire-schema-v1", wireSchemaSHA256: String(repeating: "b", count: 64),
              catalogueCheck: .init(at: 1_792_899_000_000, slug: "google/gemini-4-argon", endpoint: "google-vertex",
                                    inputModalities: ["text", "image"], zeroDataRetention: true, promptPrice: "0.000002", completionPrice: "0.00001"))
    }

    static func reply() -> LabelPhotoWireReply {
        .init(wireText: "{}", model: "google/gemini-4-argon", provider: "Google Vertex", generationID: "gen-1", finishReason: "stop",
              attempts: 1, usage: .init(promptTokens: 2_000, completionTokens: 600, reasoningTokens: nil, costUSD: "0.01"),
              requestedAt: 1_792_899_900_000, completedAt: 1_792_899_910_000)
    }

    let clock = Clock()
    var builder: LabelPhotoConfirmation {
        LabelPhotoConfirmation(clock: clock, encoder: FoundationCanonicalJSONEncoder(), digester: Self.digester, conversions: NoConversions())
    }

    func review() throws -> LabelPhotoReview {
        try builder.review(reading: Self.reading(), image: Self.image, reply: Self.reply(), request: Self.request(), locations: Self.locations())
    }

    func source(fortification: PastedLabelIdentity.FortificationAnswer = .no) throws -> LabelPhotoSourceModel {
        try LabelPhotoSourceModel(review: review(), imageBytes: Self.imageBytes,
            details: PastedLabelDetails(name: "Synthetic crackers", brand: nil, fortification: fortification), builder: builder,
            imageEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000009301"),
            manifestEvidenceID: try EvidenceID("00000000-0000-4000-8000-000000009300"), locale: try LedgerText("zh_TW"))
    }

    // MARK: Confirm source

    func testAnUnresolvedItemBlocksLogAndShowsInWords() throws {
        let model = try source()
        XCTAssertFalse(model.canLog)
        XCTAssertEqual(model.blocker, "Check the 1 highlighted value against the photo.")
        XCTAssertEqual(model.attentionSummary, "1 value needs your check before you can log.")
        let protein = try XCTUnwrap(model.rows.first { $0.id == "protein@h2" })
        XCTAssertEqual(protein.state, .notFound)
        XCTAssertEqual(protein.state.text, "Not found on photo. Check it.")
        XCTAssertEqual(protein.actions, [.matches, .correct, .leaveUnknown])
        XCTAssertEqual(protein.accessibilityLabel, "Protein, per 100 g, 5.8公克, Not found on photo. Check it.")
        let fat = try XCTUnwrap(model.rows.first { $0.id == "fat@h1" })
        XCTAssertEqual(fat.state, .found)
        XCTAssertEqual(fat.actions, [], "a found value in the other column needs nothing")
        // The preview counts the unchecked value as unknown, never as the read number.
        guard case .unknown? = model.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .protein })?.value else {
            return XCTFail("protein is unknown until checked")
        }
    }

    func testMatchesThePhotoEnablesLogAndRebuildsTheInput() throws {
        let model = try source()
        var blockers: [String?] = []
        var inputs = 0
        model.onBlockerChange = { blockers.append($0) }
        model.onInputChange = { _ in inputs += 1 }
        model.matches("protein@h2")
        XCTAssertTrue(model.canLog)
        XCTAssertEqual(blockers, [nil])
        XCTAssertEqual(inputs, 1)
        XCTAssertEqual(model.rows.first { $0.id == "protein@h2" }?.state, .checked)
        XCTAssertNil(model.attentionSummary, "no count once every item is resolved")
        guard case let .measured(protein)? = model.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .protein })?.value else {
            return XCTFail("checked protein is stored")
        }
        XCTAssertEqual(protein.amount, 5.8)
    }

    func testCorrectAndLeaveUnknown() throws {
        let model = try source()
        XCTAssertEqual(model.correct("protein@h2", text: "five"), LabelPhotoText.invalidValue)
        XCTAssertFalse(model.canLog)
        XCTAssertNil(model.correct("protein@h2", text: "5,2"))
        XCTAssertEqual(model.rows.first { $0.id == "protein@h2" }?.state, .corrected)
        XCTAssertEqual(model.rows.first { $0.id == "protein@h2" }?.value, "5.2 g")
        XCTAssertTrue(model.canLog)
        model.leaveUnknown("protein@h2")
        XCTAssertEqual(model.rows.first { $0.id == "protein@h2" }?.state, .leftUnknown)
        XCTAssertTrue(model.canLog)
        guard case .unknown? = model.input.candidates[0].candidate.nutrients.entries.first(where: { $0.key == .protein })?.value else {
            return XCTFail("left unknown stays unknown")
        }
        // Another column cannot be corrected here.
        XCTAssertEqual(model.correct("fat@h1", text: "2.1"), LabelPhotoText.notCorrectable)
    }

    func testShowOnPhotoCentresAFoundValueOrSaysItWasNotFound() throws {
        let model = try source()
        model.show("fat@h2")
        // Stored bottom-left (y 0.3, height 0.05) is drawn top-left at 1 - 0.3 - 0.05.
        XCTAssertEqual(model.focus?.region?.x, 0.4)
        XCTAssertEqual(try XCTUnwrap(model.focus?.region?.y), 0.65, accuracy: 1e-9)
        XCTAssertEqual(model.focus?.caption, "Fat, per 100 g")
        XCTAssertNil(model.focus?.message)
        XCTAssertEqual(model.focusAnnouncement, "Showing Fat, per 100 g, on the photo")
        let first = model.focus?.request
        model.show("protein@h2")
        XCTAssertNil(model.focus?.region)
        XCTAssertEqual(model.focus?.message, "This value was not found on the photo. Check the table yourself.")
        XCTAssertNotEqual(model.focus?.request, first)
    }

    func testFortificationAnswerRebuildsTheSource() throws {
        let model = try source(fortification: .unanswered)
        try model.answerFortification(.yes)
        XCTAssertEqual(model.fortificationAnswer, .yes)
        XCTAssertEqual(model.input.candidates[0].candidate.identity.fortification, .fortified)
    }

    // MARK: Label photo screen

    final class Script {
        var reads = 0
        var outcome: LabelPhotoReadFlow.Outcome = .failed(.timedOut)
        var consented = true
        var key: LabelPhotoScreenModel.KeyState = .valid
        var online = true
        var status = LabelPhotoReadSession.Status(day: .open(reads: 3), routeUnavailable: false)
        var hold = false
        var finishedReads = 0
        /// The shared first-use key step's answer (K1.2) and how often it ran.
        var readiness: OpenRouterKeyReadiness = .ready
        var keyChecks = 0
        /// While true the first-use key check stays pending, as a slow `v1/key` request does.
        var holdKeyCheck = false
        /// The format each read was made for (the Japanese label switch, J3).
        var formats: [LabelPhotoFormat] = []
        /// The Name and Brand each Confirm was built with.
        var confirmed: [PastedLabelDetails] = []
        /// While true a read waits before answering, so the screen can change during it.
        var gate = false
    }

    func screen(_ script: Script, prepare: LabelImagePreparationError? = nil) throws -> LabelPhotoScreenModel {
        let source = try self.source()
        return LabelPhotoScreenModel(environment: .init(
            prepare: { _, _ in prepare.map { .failure($0) } ?? .success(Self.image) },
            read: { _, format, progress in
                script.reads += 1
                script.formats.append(format)
                progress(1)
                if script.hold {
                    progress(2)
                    while !Task.isCancelled { await Task.yield() }
                    defer { script.finishedReads += 1 }
                    return .failed(.cancelled)
                }
                while script.gate { await Task.yield() }
                return script.outcome
            },
            status: { script.status },
            keyState: { script.key }, isOnline: { script.online },
            consentOn: { script.consented },
            ensureKey: {
                script.keyChecks += 1
                while script.holdKeyCheck { await Task.yield() }
                // The key state the live shared key model would then report (K1.5).
                switch script.readiness {
                case .ready: script.key = .valid
                case .rejected, .noKey: script.key = .missing
                case .notPermitted, .notValidated: break
                }
                return script.readiness
            },
            makeConfirm: { _, _, details in script.confirmed.append(details); return source }))
    }

    func ready(_ model: LabelPhotoScreenModel) async {
        model.choose(Data([1]))
        model.useCrop(.whole)
        model.name = "Synthetic crackers"
        await model.refresh()
    }

    func testReadIsDisabledInEveryBlockingState() async throws {
        let script = Script()
        let model = try screen(script)
        XCTAssertFalse(model.canRead, "no photo")
        model.choose(Data([1])); model.useCrop(.whole)
        XCTAssertFalse(model.canRead, "nothing is known about today's allowance yet")
        await model.refresh()
        XCTAssertTrue(model.canRead, "a name is not needed to read: it is never sent")
        model.name = "Synthetic crackers"
        XCTAssertTrue(model.canRead)
        script.key = .missing
        XCTAssertEqual(model.blocker, .openRouter(.noKey)); XCTAssertFalse(model.canRead)
        XCTAssertEqual(model.blocker?.text, "Add your OpenRouter key in Settings.")
        XCTAssertEqual(model.blocker?.action, "OpenRouter settings")
        script.key = .notValidated
        XCTAssertNil(model.blocker, "a saved key not yet validated is validated on first use, not blocked (K1.3)")
        XCTAssertTrue(model.canRead)
        XCTAssertEqual(script.keyChecks, 0, "reading the screen's state sends nothing")
        script.key = .valid; script.online = false
        XCTAssertEqual(model.blocker, .offline)
        XCTAssertEqual(model.blocker?.action, "Paste nutrition label")
        script.online = true
        let states: [(LabelPhotoReadSession.Status.Day, Bool, LabelPhotoScreenModel.Blocker?)] = [
            (.limitReached, false, .dailyLimit), (.unreadable, false, .dailyLimit), (.paused, false, .paused),
            (.open(reads: 29), true, .routeUnavailable), (.open(reads: 29), false, nil),
        ]
        for (day, routeUnavailable, expected) in states {
            script.status = .init(day: day, routeUnavailable: routeUnavailable)
            await model.refresh()
            XCTAssertEqual(model.blocker, expected, "\(day) \(routeUnavailable)")
            XCTAssertEqual(model.canRead, expected == nil)
        }
        script.status = .init(day: .limitReached, routeUnavailable: false)
        await model.refresh()
        XCTAssertEqual(model.blocker?.text, LabelPhotoText.dailyLimit)
        script.status = .init(day: .paused, routeUnavailable: false)
        await model.refresh()
        XCTAssertEqual(model.blocker?.text, LabelPhotoText.failedCostPaused)
    }

    /// O1.4 and O1.6 test 4: turning Settings › OpenRouter off while the screen is open blocks the
    /// next tap with the blocked row, before the key or any other state, and sends nothing; turning
    /// it on again clears the row. There is no first-use sheet.
    func testTurningOpenRouterOffBlocksTheNextTapAndSendsNothing() async throws {
        let script = Script()
        let model = try screen(script)
        await ready(model)
        XCTAssertTrue(model.canRead)
        script.consented = false
        script.key = .missing
        XCTAssertEqual(model.blocker, .openRouter(.switchOff), "the switch comes before every other blocker")
        XCTAssertFalse(model.canRead)
        XCTAssertEqual(model.blocker?.text, "Turn on OpenRouter in Settings to use this.")
        XCTAssertEqual(model.blocker?.action, "OpenRouter settings")
        var redraws = 0
        let watch = model.objectWillChange.sink { redraws += 1 }
        model.readTapped()
        XCTAssertEqual(redraws, 1, "a refused tap redraws the screen so the blocker shows")
        await Task.yield()
        XCTAssertEqual(script.reads, 0, "nothing is sent while OpenRouter is off")
        script.consented = true; script.key = .valid
        XCTAssertNil(model.blocker)
        let before = redraws
        model.settingsChanged()
        XCTAssertEqual(redraws, before + 1, "a settings change redraws the screen, so Read comes back without another tap")
        watch.cancel()
    }

    /// O1.6 test 10: the first-use sheet cannot be presented; a tap with OpenRouter on reads at once.
    func testThereIsNoFirstUseSheet() async throws {
        let script = Script()
        let model = try screen(script)
        await ready(model)
        model.readTapped()
        try await waitUntil { script.reads == 1 && !model.isBusy }
        model.readTapped()
        try await waitUntil { script.reads == 2 && !model.isBusy }
    }

    /// O1.2: a read refused at the request site with nothing sent shows the blocked row alone; one
    /// refused after a sent attempt keeps the sent line above the row.
    func testARefusedReadShowsTheBlockedRowAndASentOneSaysSo() async throws {
        let script = Script()
        let model = try screen(script)
        await ready(model)
        script.outcome = .failed(.notPermitted)
        model.readTapped()
        script.consented = false
        try await waitUntil { script.reads == 1 && !model.isBusy }
        XCTAssertEqual(model.phase, .editing, "no failure copy: the blocked row says why")
        XCTAssertEqual(model.blocker, .openRouter(.switchOff))
        script.consented = true
        script.outcome = .failed(.notPermittedAfterSending)
        model.readTapped()
        script.consented = false
        try await waitUntil { script.reads == 2 && !model.isBusy }
        XCTAssertEqual(model.phase, .failed("Stopped. The photo may already have reached OpenRouter; nothing was saved."))
        XCTAssertEqual(model.blocker, .openRouter(.switchOff))
        // Switch on with the key removed: the closure gives .keyMissing and the no-key row.
        script.consented = true
        script.outcome = .failed(.keyMissing)
        model.readTapped()
        script.key = .missing
        try await waitUntil { script.reads == 3 && !model.isBusy }
        XCTAssertEqual(model.phase, .editing)
        XCTAssertEqual(model.blocker, .openRouter(.noKey))
        XCTAssertFalse(LabelPhotoText.failure(.keyMissing).contains("unavailable"))
    }

    /// docs/openrouter-key-first-use-v1-amendment.md K1.7: a not-validated key is checked after the tap,
    /// once, and the read is sent only when the check passed.
    func testANotValidatedKeyIsCheckedOnTheTapThenRead() async throws {
        let script = Script(); script.key = .notValidated
        let model = try screen(script)
        await ready(model)
        XCTAssertEqual(script.keyChecks, 0, "opening the screen sends nothing")
        model.readTapped()
        try await waitUntil { script.reads == 1 && !model.isBusy }
        XCTAssertEqual(script.keyChecks, 1)
        model.readTapped()
        try await waitUntil { script.reads == 2 && !model.isBusy }
        XCTAssertEqual(script.keyChecks, 1, "a key validated this session is not checked again")
    }

    func testAKeyCheckThatDoesNotPassSendsNoRead() async throws {
        let cases: [(OpenRouterKeyReadiness, LabelPhotoScreenModel.Phase)] = [
            (.rejected, .failed(LabelPhotoText.failure(.keyRejected))),
            (.notValidated, .failed("Validate your OpenRouter key in Settings.")),
            (.notPermitted, .editing), (.noKey, .editing),
        ]
        for (readiness, phase) in cases {
            let script = Script(); script.key = .notValidated; script.readiness = readiness
            let model = try screen(script)
            await ready(model)
            model.readTapped()
            if readiness == .notPermitted { script.consented = false }
            try await waitUntil { script.keyChecks == 1 && !model.isBusy }
            XCTAssertEqual(script.reads, 0, "\(readiness): nothing else is sent")
            XCTAssertEqual(model.phase, phase, "\(readiness)")
            switch readiness {
            case .rejected, .noKey: XCTAssertEqual(model.blocker, .openRouter(.noKey), "\(readiness): the no-key row")
            case .notPermitted: XCTAssertEqual(model.blocker, .openRouter(.switchOff))
            default: XCTAssertNil(model.blocker)
            }
        }
    }

    func testCancelDuringThePendingKeyCheckReturnsAtOnceAndStartsNoRead() async throws {
        let script = Script(); script.key = .notValidated; script.holdKeyCheck = true
        let model = try screen(script)
        await ready(model)
        model.readTapped()
        try await waitUntil { script.keyChecks == 1 }
        XCTAssertTrue(model.isBusy)
        model.cancel()
        XCTAssertEqual(model.phase, .editing, "Cancel returns to editing at once, before the check answers")
        XCTAssertFalse(model.isBusy)
        script.holdKeyCheck = false
        try await waitUntil { script.key == .valid }
        // The check has answered; give its task ample turns to act on the answer, if it wrongly would.
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(script.reads, 0, "the check's later answer starts no read")
        XCTAssertEqual(model.phase, .editing)
        XCTAssertTrue(model.canRead, "the next tap reads with the key validated in the background")
        model.readTapped()
        try await waitUntil { script.reads == 1 && !model.isBusy }
        XCTAssertEqual(script.keyChecks, 1)
    }

    func testOutcomesShowTheirCopyAndTryAgainIsANewTap() async throws {
        let script = Script(); script.consented = true
        let model = try screen(script)
        await ready(model)
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 1 }
        XCTAssertEqual(model.phase, .failed("Reading the photo timed out. You can try again."))
        XCTAssertNotNil(model.prepared, "the photo is kept")
        script.outcome = .declined(["unsupported_language"])
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 2 }
        XCTAssertEqual(model.phase, .declined([PastedLabelText.declineMessage(.unsupportedLanguage)]))
        script.outcome = .review(try review())
        model.readTapped()
        try await waitUntil { model.confirmSource != nil }
        XCTAssertEqual(script.reads, 3)
    }

    /// Read first, name later: a usable reading with no name is held, and Confirm opens only from
    /// Continue once a name is entered, built with the Name and Brand entered then.
    func testAReadingWithNoNameWaitsForTheNameBeforeConfirm() async throws {
        let script = Script(); script.outcome = .review(try review())
        let model = try screen(script)
        model.choose(Data([1])); model.useCrop(.whole)
        await model.refresh()
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 1 }
        XCTAssertEqual(model.phase, .needsName)
        XCTAssertNil(model.confirmSource, "Confirm never opens without a name")
        XCTAssertFalse(model.canRead, "the held reading is not read again")
        model.continueToConfirm()
        XCTAssertNil(model.confirmSource, "Continue does nothing with no name")
        model.name = "   "
        XCTAssertFalse(model.hasName)
        model.continueToConfirm()
        XCTAssertNil(model.confirmSource)
        model.name = " Synthetic crackers "; model.brand = "Synthetic brand"
        XCTAssertTrue(model.hasName)
        model.continueToConfirm()
        XCTAssertNotNil(model.confirmSource)
        XCTAssertEqual(model.phase, .editing)
        XCTAssertEqual(script.confirmed, [PastedLabelDetails(name: "Synthetic crackers", brand: "Synthetic brand")])
        XCTAssertEqual(script.reads, 1, "nothing more is sent")
    }

    /// A reading held for its name is dropped with the photo or the format it was read for.
    func testAHeldReadingIsDroppedByRetakeAndTheLabelChoice() async throws {
        let script = Script(); script.outcome = .review(try review())
        let model = try screen(script)
        model.choose(Data([1])); model.useCrop(.whole)
        await model.refresh()
        model.readTapped()
        try await waitUntil { model.phase == .needsName }
        model.setLabelFormat(.uk)
        XCTAssertEqual(model.phase, .editing)
        model.name = "Synthetic crackers"
        model.continueToConfirm()
        XCTAssertNil(model.confirmSource, "the reading was for the other format")
        model.name = ""
        model.readTapped()
        try await waitUntil { model.phase == .needsName && script.reads == 2 }
        model.cropping = true; model.useCrop(.whole)
        XCTAssertEqual(model.phase, .editing, "Adjust crop drops the reading: it was for the earlier crop")
        model.name = "Synthetic crackers"
        model.continueToConfirm()
        XCTAssertNil(model.confirmSource)
        model.name = ""
        model.readTapped()
        try await waitUntil { model.phase == .needsName && script.reads == 3 }
        model.retake()
        XCTAssertEqual(model.phase, .editing)
        model.name = "Synthetic crackers"
        model.continueToConfirm()
        XCTAssertNil(model.confirmSource, "the reading left with its photo")
        XCTAssertTrue(script.confirmed.isEmpty)
    }

    /// With a name entered when the reading arrives, Confirm opens straight away with the Name as
    /// entered then (it may change while the read is under way).
    func testANameEnteredDuringTheReadIsTheOneConfirmUses() async throws {
        let script = Script(); script.outcome = .review(try review())
        let model = try screen(script)
        await ready(model)
        script.gate = true
        model.readTapped()
        try await waitUntil { model.isBusy && script.reads == 1 }
        model.name = "Synthetic oat crackers"; model.brand = "Synthetic brand"
        script.gate = false
        try await waitUntil { model.confirmSource != nil }
        XCTAssertEqual(script.confirmed, [PastedLabelDetails(name: "Synthetic oat crackers", brand: "Synthetic brand")])
    }

    func testRetryingShowsTheAttemptAndCancelStopsWithItsCopy() async throws {
        let script = Script(); script.consented = true; script.hold = true
        let model = try screen(script)
        await ready(model)
        model.readTapped()
        try await waitUntil { model.phase == .retrying(attempt: 2) }
        // Neutral about the cause: a retry follows a timeout as well as a busy provider.
        XCTAssertEqual(model.progressText, "Trying again (attempt 2 of 3)…")
        XCTAssertFalse(model.progressText?.contains("busy") ?? true)
        model.cancel()
        try await waitUntil { !model.isBusy }
        XCTAssertEqual(model.phase, .failed("Stopped. The photo may already have reached OpenRouter; nothing was saved."))
        // After a failure, Try again is the one primary action: Read label with AI is not shown beside it.
        XCTAssertFalse(model.showsReadButton)
        XCTAssertTrue(model.canRead, "Try again is enabled")
    }

    /// The Nutrition label visit shares one model across photo pushes: a read that ends after Back
    /// and a new photo must not touch the new photo's screen (Qodo review of #454).
    func testAReadThatEndsAfterANewPhotoLeavesTheNewPhotoAlone() async throws {
        let script = Script(); script.consented = true; script.hold = true
        let model = try screen(script)
        await ready(model)
        model.readTapped()
        try await waitUntil { model.phase == .retrying(attempt: 2) }
        model.leave()
        model.choose(Data([2]))
        try await waitUntil { script.finishedReads == 1 }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(model.phase, .editing)
        XCTAssertTrue(model.cropping)
        XCTAssertEqual(model.photo, Data([2]))
        XCTAssertNil(model.confirmSource)
        XCTAssertFalse(model.isBusy)
    }

    /// A retry report from an earlier photo's read never shows on the next photo's read.
    func testAnEarlierReadsRetryDoesNotShowOnTheNextRead() async throws {
        let script = Script(); script.consented = true
        var stale: (@Sendable (Int) -> Void)?
        let source = try self.source()
        let model = LabelPhotoScreenModel(environment: .init(
            prepare: { _, _ in .success(Self.image) },
            read: { _, _, progress in
                script.reads += 1
                if script.reads == 1 { stale = progress; return .failed(.timedOut) }
                while !Task.isCancelled { await Task.yield() }
                return .failed(.cancelled)
            },
            status: { script.status }, keyState: { script.key }, isOnline: { script.online },
            consentOn: { script.consented },
            makeConfirm: { _, _, _ in source }))
        await ready(model)
        model.readTapped()
        try await waitUntil { !model.isBusy && script.reads == 1 }
        model.leave()
        await ready(model)
        model.readTapped()
        try await waitUntil { model.phase == .reading && script.reads == 2 }
        stale?(2)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(model.phase, .reading)
        model.cancel()
    }

    /// A slow earlier refresh never replaces a newer count (Qodo review of #454).
    func testAnEarlierRefreshNeverReplacesANewerCount() async throws {
        let script = Script()
        var calls = 0
        var release = false
        let source = try self.source()
        let model = LabelPhotoScreenModel(environment: .init(
            prepare: { _, _ in .success(Self.image) },
            read: { _, _, _ in .failed(.timedOut) },
            status: {
                calls += 1
                if calls == 1 {
                    while !release { await Task.yield() }
                    return .init(day: .open(reads: 3), routeUnavailable: false)
                }
                return .init(day: .open(reads: 4), routeUnavailable: false)
            },
            keyState: { script.key }, isOnline: { script.online },
            consentOn: { script.consented },
            makeConfirm: { _, _, _ in source }))
        let slow = Task { await model.refresh() }
        try await waitUntil { calls == 1 }
        await model.refresh()
        XCTAssertEqual(model.status?.day, .open(reads: 4))
        release = true
        await slow.value
        XCTAssertEqual(model.status?.day, .open(reads: 4))
    }

    func testACropTooSmallIsRefusedWithItsCopy() throws {
        let model = try screen(Script(), prepare: .cropTooSmall)
        model.choose(Data([1]))
        model.useCrop(.whole)
        XCTAssertNil(model.prepared)
        XCTAssertEqual(model.preparationFailure, "This crop is too small to read. Move closer or crop less tightly.")
        model.name = "Synthetic crackers"
        XCTAssertFalse(model.canRead)
    }

    func testEveryFailureAndDeclineHasCopy() {
        let failures: [LabelImageReadingFailure] = [.offline, .keyMissing, .keyRejected, .routeUnavailable, .dailyLimit, .paused, .timedOut,
            .cancelled, .providerUnavailable, .wrongModel, .wrongProvider, .truncated, .refused, .oversize, .unreadableAnswer, .failed, .quotaLimited,
            .notPermitted, .notPermittedAfterSending]
        for failure in failures { XCTAssertFalse(LabelPhotoText.failure(failure).isEmpty, "\(failure)") }
        XCTAssertEqual(LabelPhotoText.failure(.quotaLimited), "OpenRouter reports a quota or rate limit. Check your quota and billing before trying again.")
        XCTAssertEqual(LabelPhotoText.failure(.paused), "This read cost more than the $0.10 limit, so label photo reading is paused for today.")
        for key in PastedLabelCodes.CopyKey.allCases {
            XCTAssertEqual(LabelPhotoText.declines([key.rawValue]).count, 1, key.rawValue)
        }
        XCTAssertEqual(LabelPhotoText.declines(["no_table"]), ["No nutrition table was found in this photo. Crop to the table and try again."])
        XCTAssertEqual(LabelPhotoText.declines([]), [LabelPhotoText.failedUnusable])
        XCTAssertEqual(LabelPhotoText.failure(.notPermitted), "Turn on OpenRouter in Settings to use this.")
        XCTAssertEqual(LabelPhotoText.failure(.notPermittedAfterSending), LabelPhotoText.cancelledAfterSending)
        XCTAssertEqual(LabelPhotoText.failure(.keyRejected), "OpenRouter rejected the API key. Replace or revalidate it in Settings.")
        let all = [LabelPhotoText.honestyNote, LabelPhotoText.dailyLimit]
        XCTAssertTrue(all.allSatisfy { !$0.contains("—") && !$0.lowercased().contains("verified") && !$0.lowercased().contains("confidence") })
    }

    func testSavedProvenanceComesFromTheStoredResponse() {
        XCTAssertEqual(LabelPhotoText.savedSource(model: "google/gemini-4-argon", provider: "Google Vertex", date: "26 Oct 2026"),
                       "Read by Gemini 4 Argon on Google Vertex through OpenRouter, 26 Oct 2026; checked by you")
        // The live route's endpoint tag reads as Google Vertex, although OpenRouter returns "Google" (17.21).
        XCTAssertEqual(LabelPhotoText.savedSource(model: "google/gemini-4-argon", provider: "google-vertex/us", date: "26 Oct 2026"),
                       "Read by Gemini 4 Argon on Google Vertex through OpenRouter, 26 Oct 2026; checked by you")
        // Anything not in the table is shown exactly as stored, never as the current route's name.
        XCTAssertEqual(LabelPhotoText.savedSource(model: "openai/gpt-6.1-sol", provider: "Azure", date: "1 Nov 2026"),
                       "Read by openai/gpt-6.1-sol on Azure through OpenRouter, 1 Nov 2026; checked by you")
    }

    /// The day's status refreshes after every read and on return from Confirm. The count itself is
    /// shown in Settings › OpenRouter (O1-D1), not under the button.
    func testTodaysCountRefreshesAfterEveryReadAndOnReturnFromConfirm() async throws {
        let script = Script()
        script.outcome = .review(try review())
        let model = try screen(script)
        await ready(model)
        XCTAssertEqual(model.status?.day, .open(reads: 3))
        script.status = .init(day: .open(reads: 4), routeUnavailable: false)
        model.readTapped()
        try await waitUntil { model.confirmSource != nil }
        XCTAssertEqual(model.status?.day, .open(reads: 4))
        script.status = .init(day: .open(reads: 5), routeUnavailable: false)
        await model.returnedFromConfirm()
        XCTAssertEqual(model.status?.day, .open(reads: 5))
        script.outcome = .failed(.timedOut)
        script.status = .init(day: .open(reads: 6), routeUnavailable: false)
        model.readTapped()
        try await waitUntil { model.phase == .failed("Reading the photo timed out. You can try again.") }
        XCTAssertEqual(model.status?.day, .open(reads: 6))
    }

    func testTheSavedPhotoEntrysSourceRowAndDecisionsMatchThePastedRoute() throws {
        XCTAssertEqual(FoodLogText.source(family: .otherSource, basis: .per100Grams, isPlainWater: false, isLabelPhoto: true),
                       "From a label photo · per 100 g · Traditional Chinese, Taiwan layout")
        XCTAssertEqual(FoodLogText.source(family: .otherSource, basis: .per100Grams, isPlainWater: false, isLabelPhoto: false),
                       "Other source · per 100 g", "other sources are unchanged")
        // Not stated is shown once, as the label's answer, never again as "Not sure" under Source.
        let notStated = try FoodLogFacetDecision(facet: .fortification, sourceState: FoodLogSourceState(facet: .fortification, token: "unknown"),
                                                 choice: .notSure)
        let preparation = try FoodLogFacetDecision(facet: .preparation, sourceState: FoodLogSourceState(facet: .preparation, token: "as_sold"),
                                                   choice: .notSure)
        XCTAssertEqual(PastedLabelSavedEntryText.sourceDecisions([notStated, preparation], isLabel: true), [preparation])
        XCTAssertEqual(PastedLabelSavedEntryText.sourceDecisions([notStated, preparation], isLabel: false), [notStated, preparation])
    }

    private func waitUntil(_ condition: @escaping () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<2_000 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTFail("condition never held", file: file, line: line)
    }

    // MARK: L5 (E16): the section 11 records take effect with the live transport, verbatim

    func testTheLabelPhotoPrivacyRecordsAreInForceVerbatim() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let docs = repo.appendingPathComponent("docs")
        let egress = try String(contentsOf: docs.appendingPathComponent("privacy-and-egress.md"), encoding: .utf8)
        let policy = try String(contentsOf: docs.appendingPathComponent("privacy-policy.txt"), encoding: .utf8)
        let plist = try String(contentsOf: repo.appendingPathComponent("WeeklyHealthReport/Info.plist"), encoding: .utf8)
        // Amended by label-photo-ai-prefill-v1.md 17.23 (route v3, Google Safety Retention and caps, owner 2 December 2026).
        XCTAssertTrue(egress.contains("| OpenRouter and its one allow-listed model endpoint (ZDR, or Google Safety Retention for the current Gemini 4 Argon endpoint as approved by the owner on 2 December 2026; data collection denied, no fallbacks) | One cropped, downscaled label photo re-encoded with all metadata removed"))
        XCTAssertTrue(egress.contains("$0.10 in total per tap; at most 30 reads and $1.00 per day"))
        // Amended by label-photo-ai-japan-v1.md section 8 (owner wording, 3 December 2026), then reworded by
        // label-photo-ai-uk-v1.md section 8 (owner wording, U10, 13 December 2026) when the Label choice replaced the switch.
        XCTAssertTrue(egress.contains("plus a fixed instruction and output schema (the Japanese nutrition label versions, label-photo-ai-japan-v1, only when the person chooses Japanese as the label, and the UK English versions, label-photo-ai-uk-v1, only when the person chooses UK English); no name"))
        XCTAssertFalse(egress.contains("Japanese label switch"), "the row never describes a switch the app does not have")
        XCTAssertTrue(egress.contains("[label-photo-ai-prefill-v1.md](label-photo-ai-prefill-v1.md), [label-photo-ai-japan-v1.md](label-photo-ai-japan-v1.md), [label-photo-ai-uk-v1.md](label-photo-ai-uk-v1.md) |"))
        XCTAssertTrue(policy.contains("Google may keep that request for up to 90 days to monitor for abuse."))
        XCTAssertTrue(policy.contains("30 photos and $1.00 of reported cost a day"))
        XCTAssertTrue(policy.contains("with no provider fallback; the one exception is label photo reading, whose Google endpoint is on Google Safety Retention as described above."))
        XCTAssertTrue(egress.contains("(label photo reading: 3 attempts in 90 s)."))
        XCTAssertTrue(egress.contains("- **Label photos** leave only as the single prepared image sent when the user taps Read label with AI."))
        XCTAssertFalse(egress.contains("## Approved, not yet in force"))
        XCTAssertTrue(policy.contains("Camera access is optional and used to scan food barcodes and, if you choose, to photograph a nutrition label."))
        XCTAssertFalse(policy.contains("the current app does not offer label-photo OCR upload"))
        // As amended by docs/openrouter-single-consent-v1-amendment.md (O1.3, section 3.5).
        XCTAssertTrue(policy.contains("\nLabel photo reading. Available only in internal test builds. When you tap Read label with AI."))
        XCTAssertTrue(policy.contains("Avoid photographing anything other than the nutrition table."))
        XCTAssertTrue(policy.contains("Never sent: Apple Health records, saved food or diary history, notes, receipts, photos or audio."))
        XCTAssertTrue(egress.contains("With OpenRouter turned on in Settings (O1), only when the user taps Read label with AI on the Label photo screen"))
        XCTAssertFalse(policy.contains("Effective 24 October 2026"))
        XCTAssertTrue(plist.contains("<string>Weekly Health Report uses the camera only when you choose to scan a food barcode or photograph a nutrition label.</string>"))
    }
}

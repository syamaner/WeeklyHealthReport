import XCTest
import SwiftUI
import UniformTypeIdentifiers
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation
@testable import WeeklyHealthReport

/// The label photo route at the composition root (docs/label-photo-ai-prefill-v1.md 17.8 L2 and
/// 17.18; contract test 24): off by default, one read session per ledger per process, and the
/// attachments root and spend ledger under the backup-excluded health-data directory.
@MainActor
final class LabelPhotoCompositionTests: XCTestCase {
    func makeRoot(route: String?, switchOn: Bool = false, savedKey: String? = nil,
                  keys: (any FoodWebKeyStoring)? = nil,
                  prepare: (UserDefaults) -> Void = { _ in }) throws -> (FoodLedgerCompositionRoot, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let suite = "label-photo-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let route { defaults.set(route, forKey: "LabelPhotoRoute") }
        if switchOn { defaults.set(true, forKey: OpenRouterConsentPreference.key) }
        prepare(defaults)
        return (try FoodLedgerCompositionRoot(fileManager: IntakeRenderFileManager(directory: directory), userDefaults: defaults,
                                              openRouterKeys: keys ?? SyntheticOpenRouterKeys(key: savedKey), openRouterConsentDomain: suite), directory)
    }

    // MARK: A key the Keychain could not return at launch (#493)

    func testAKeyUnreadableAtLaunchIsReadAgainAndTheRouteAndSettingsFollow() throws {
        let keys = LockedAtLaunchOpenRouterKeys(key: "sk-or-v1-synthetic", failingReads: 1)
        let (root, _) = try makeRoot(route: nil, switchOn: true, keys: keys)
        let settings = WeeklyHealthReportApp.makeSettings(foodLedger: root, defaults: root.userDefaults, medicationAccessAvailable: false)
        let availability = AddFoodLabelPhotoAvailability(root: root)
        var settingsChanges = 0
        let observer = settings.detailChanges.sink { settingsChanges += 1 }
        defer { observer.cancel() }

        XCTAssertTrue(root.webDiscovery.keyLoadFailed)
        assertHidden(root)
        XCTAssertFalse(availability.enabled)
        XCTAssertEqual(webLookupDetail(settings), "Key not read yet", "an unreadable key is not shown as missing")

        root.recheckSavedKeys()
        XCTAssertFalse(root.webDiscovery.keyLoadFailed)
        XCTAssertTrue(root.webDiscovery.hasSavedKey)
        XCTAssertFalse(root.webDiscovery.keyIsUsable, "reading the key again never validates it")
        XCTAssertEqual(root.labelPhotoMode, .live)
        XCTAssertTrue(availability.enabled, "Add food's Nutrition label row offers photos without reopening")
        XCTAssertTrue(NutritionLabelVisit(root: root).entry.photosEnabled)
        XCTAssertEqual(webLookupDetail(settings), "Revalidate key")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertGreaterThan(settingsChanges, 0, "an open Settings screen redraws the Web lookup row")
    }

    /// docs/openrouter-key-first-use-v1-amendment.md K1.5: a retained key that is not usable this
    /// session reads as missing in Settings › OpenRouter, as in the journeys.
    func testARetainedKeyReadsAsMissingInSettingsAndHidesTheReadsRows() throws {
        let (root, _) = try makeRoot(route: nil, switchOn: true, keys: UndeletableOpenRouterKeys(key: "sk-or-v1-synthetic"))
        let settings = WeeklyHealthReportApp.makeSettings(foodLedger: root, defaults: root.userDefaults, medicationAccessAvailable: false)
        XCTAssertEqual(webLookupDetail(settings), "Revalidate key")
        XCTAssertNotNil(valueDetail(settings, id: "value.labelPhotoReadsToday"))
        root.webDiscovery.removeKey()
        XCTAssertTrue(root.webDiscovery.removalFailed)
        XCTAssertTrue(root.webDiscovery.hasSavedKey, "the key is still stored")
        XCTAssertEqual(webLookupDetail(settings), "Key missing")
        XCTAssertNil(valueDetail(settings, id: "value.labelPhotoReadsToday"))
        XCTAssertNil(valueDetail(settings, id: "value.confirmSuggestionsToday"))
    }

    private func valueDetail(_ settings: AppSettings, id: String) -> String? {
        for section in settings.sections {
            for row in section.rows where row.id == id {
                if case let .value(detail) = row.kind { return detail() }
            }
        }
        return nil
    }

    func testAKeyThatStaysUnreadableKeepsTheRouteHidden() throws {
        let keys = LockedAtLaunchOpenRouterKeys(key: "sk-or-v1-synthetic", failingReads: .max)
        let (root, _) = try makeRoot(route: nil, switchOn: true, keys: keys)
        let availability = AddFoodLabelPhotoAvailability(root: root)
        for _ in 0..<3 {
            root.recheckSavedKeys()
            XCTAssertTrue(root.webDiscovery.keyLoadFailed)
            XCTAssertFalse(root.webDiscovery.keyIsUsable)
            assertHidden(root)
            XCTAssertFalse(availability.enabled)
        }
    }

    func testAddFoodPhotoAvailabilityFollowsTheSwitch() throws {
        let (root, _) = try makeRoot(route: nil, savedKey: "sk-or-v1-synthetic")
        let availability = AddFoodLabelPhotoAvailability(root: root)
        XCTAssertFalse(availability.enabled)
        root.openRouterConsent.isOn = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(availability.enabled)
        root.openRouterConsent.isOn = false
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertFalse(availability.enabled)
    }

    private func webLookupDetail(_ settings: AppSettings) -> String? {
        for section in settings.sections {
            for row in section.rows where row.route == .webLookupKey {
                if case let .link(detail, _) = row.kind { return detail() }
            }
        }
        return nil
    }

    // MARK: The consent switch (O1-D3, the O1.2 matrix)

    func testModeResolutionMatrix() {
        typealias Mode = LabelPhotoRouteMode
        for debug in [false, true] {
            for (on, key) in [(false, false), (false, true), (true, false), (true, true)] {
                XCTAssertEqual(Mode.resolve(launchArgument: nil, consentOn: on, keySaved: key, debugBuild: debug),
                               on && key ? .live : .off, "no argument, debug \(debug), switch \(on), key \(key)")
            }
        }
        for argument in ["live", "answer", "routeUnavailable", "Live", "unknown", ""] {
            for (on, key) in [(false, false), (false, true), (true, false), (true, true)] {
                XCTAssertEqual(Mode.resolve(launchArgument: argument, consentOn: on, keySaved: key, debugBuild: false),
                               on && key ? .live : .off, "Release ignores `\(argument)` and never reaches a scripted scenario")
            }
        }
        XCTAssertEqual(Mode.resolve(launchArgument: "answer", consentOn: false, keySaved: false, debugBuild: true), .fake(.answer),
                       "a Debug scenario is reached whatever the switch; the gate then refuses")
        XCTAssertEqual(Mode.resolve(launchArgument: "live", consentOn: false, keySaved: false, debugBuild: true), .live,
                       "Debug `live` is reached whatever the switch and key; the gate then refuses")
        XCTAssertEqual(Mode.resolve(launchArgument: "Live", consentOn: true, keySaved: true, debugBuild: true), .off,
                       "an unknown Debug argument keeps the route off, even with the switch on")
    }

    func testTheSwitchWithASavedKeyTurnsOnTheLiveRouteAndOffHidesIt() throws {
        let (root, _) = try makeRoot(route: nil, savedKey: "sk-or-v1-synthetic")
        XCTAssertEqual(root.labelPhotoMode, .off, "off by default, even with a saved key")
        root.openRouterConsent.isOn = true
        XCTAssertEqual(root.labelPhotoMode, .live)
        XCTAssertEqual(root.labelPhotoActiveSpendLedgerURL, root.labelPhotoLiveSpendLedgerURL)
        XCTAssertTrue(root.labelPhotoActiveSpendLedgerURL.standardizedFileURL.path.hasPrefix(root.healthDirectory.standardizedFileURL.path + "/"))
        XCTAssertNil(root.labelPhotoSample, "the live route reads only real photos")
        XCTAssertNotNil(root.labelPhotoScreenModel())
        XCTAssertTrue(NutritionLabelVisit(root: root).entry.photosEnabled)
        XCTAssertEqual(addFoodPhotos(root), true)

        root.openRouterConsent.isOn = false
        assertHidden(root)
    }

    func testTheSwitchWithNoSavedKeyStaysOff() throws {
        let (root, _) = try makeRoot(route: nil, switchOn: true)
        assertHidden(root)
    }

    func testADebugScenarioWithTheSwitchOnKeepsTheScriptedRecords() throws {
        let (root, _) = try makeRoot(route: "answer", switchOn: true, savedKey: "sk-or-v1-synthetic")
        XCTAssertEqual(root.labelPhotoMode, .fake(.answer))
        XCTAssertEqual(root.labelPhotoActiveSpendLedgerURL, root.labelPhotoSpendLedgerURL)
    }

    func testTurningTheSwitchOffWhileTheScreenIsOpenStopsTheNextSend() async throws {
        let (root, _) = try makeRoot(route: nil, switchOn: true, savedKey: "sk-or-v1-synthetic")
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        XCTAssertNotEqual(model.blocker, .openRouter(.switchOff))
        root.openRouterConsent.isOn = false
        XCTAssertEqual(model.blocker, .openRouter(.switchOff))
        XCTAssertFalse(model.canRead)
        root.openRouterConsent.isOn = true
        XCTAssertNotEqual(model.blocker, .openRouter(.switchOff), "back on with the same key and build, the same route is in force")
    }

    func testRemovingTheKeyWhileTheScreenIsOpenShowsNoKeyNotTurnedOff() throws {
        let (root, _) = try makeRoot(route: nil, switchOn: true, savedKey: "sk-or-v1-synthetic")
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        root.webDiscovery.removeKey()
        XCTAssertFalse(root.webDiscovery.hasSavedKey)
        XCTAssertEqual(model.blocker, .openRouter(.noKey), "the switch is still on; the cause is the missing key")
        XCTAssertFalse(model.canRead)
    }

    private func addFoodPhotos(_ root: FoodLedgerCompositionRoot) -> Bool? {
        let view = AddFoodView(recents: [], search: { _ in }, scanBarcode: {}, pasteOrDictate: {}, nutritionLabel: {},
                               nutritionLabelPhotos: root.labelPhotoEnabled, favourites: {}, relog: { _ in })
        return Mirror(reflecting: view).descendant("nutritionLabelPhotos") as? Bool
    }

    private func assertHidden(_ root: FoodLedgerCompositionRoot, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(root.labelPhotoMode, .off, file: file, line: line)
        XCTAssertFalse(root.labelPhotoEnabled, file: file, line: line)
        XCTAssertNil(root.labelPhotoFlow(), file: file, line: line)
        XCTAssertNil(root.labelPhotoScreenModel(), file: file, line: line)
        let visit = NutritionLabelVisit(root: root)
        XCTAssertNil(visit.photoModel, file: file, line: line)
        XCTAssertFalse(visit.entry.photosEnabled, file: file, line: line)
        XCTAssertFalse(visit.entry.acceptsImages, "a pasted image is not accepted", file: file, line: line)
        XCTAssertEqual(visit.entry.addFoodRowSubtitle, NutritionLabelEntryText.addFoodRowSubtitle(photosEnabled: false), file: file, line: line)
        XCTAssertEqual(addFoodPhotos(root), false, "Add food shows the text-only subtitle", file: file, line: line)
    }

    func testTheRouteIsOffByDefault() throws {
        let (root, _) = try makeRoot(route: nil)
        XCTAssertFalse(root.labelPhotoEnabled)
        XCTAssertNil(root.labelPhotoFlow())
        XCTAssertNil(root.labelPhotoScreenModel())
        let (unknown, _) = try makeRoot(route: "Live")
        XCTAssertFalse(unknown.labelPhotoEnabled, "only a scripted scenario or exactly `live` enables it")
    }

    func testTheLiveRouteIsALaunchArgumentWithItsOwnConsentLedgerAndNoSample() throws {
        let (root, _) = try makeRoot(route: "live")
        XCTAssertEqual(root.labelPhotoMode, .live)
        XCTAssertNotEqual(root.labelPhotoActiveSpendLedgerURL, root.labelPhotoSpendLedgerURL, "scripted reads never touch the real allowance")
        XCTAssertTrue(root.labelPhotoActiveSpendLedgerURL.standardizedFileURL.path.hasPrefix(root.healthDirectory.standardizedFileURL.path + "/"))
        XCTAssertNil(root.labelPhotoSample, "the live route reads only real photos")
        let (fake, _) = try makeRoot(route: "answer")
        XCTAssertEqual(fake.labelPhotoActiveSpendLedgerURL, fake.labelPhotoSpendLedgerURL)
        XCTAssertNotNil(fake.labelPhotoSample)
    }

    func testTheSpendLedgerAndAttachmentsSitUnderTheBackupExcludedDirectory() throws {
        let (root, _) = try makeRoot(route: "answer")
        let health = root.healthDirectory.standardizedFileURL.path
        XCTAssertTrue(root.labelPhotoSpendLedgerURL.standardizedFileURL.path.hasPrefix(health + "/"))
        XCTAssertTrue(root.attachmentsRoot.standardizedFileURL.path.hasPrefix(health + "/"))
        XCTAssertEqual(try root.healthDirectory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testOneReadSessionPerLedgerPerProcess() throws {
        let (root, _) = try makeRoot(route: "answer")
        let first = try XCTUnwrap(root.labelPhotoFlow())
        let second = try XCTUnwrap(root.labelPhotoFlow())
        XCTAssertTrue(first.session === second.session, "every screen and scene shares the session")
        XCTAssertNotNil(root.labelPhotoScreenModel())
        XCTAssertNotNil(root.labelPhotoScreenModel())
        XCTAssertTrue(try XCTUnwrap(root.labelPhotoFlow()).session === first.session)
    }

    // MARK: Nutrition label (#454, docs/nutrition-label-entry-v1.md 6.2 test 8)

    /// A pasted image or a chosen photo: what the Nutrition label screen hands the photo route.
    static let photo = Data("synthetic pasted label".utf8)

    func testTheControlFactoryExistsWhenOffAndAsksForTextOnly() throws {
        let (root, _) = try makeRoot(route: nil)
        XCTAssertNil(root.labelPhotoScreenModel(), "still nil when off")
        let controls = root.nutritionLabelControls
        XCTAssertNil(controls.sample, "the DEBUG seam is never honoured when off")
        XCTAssertEqual(AppNutritionLabelControls.contentTypes(acceptsImages: false), [.plainText], "off never requests images")
        XCTAssertEqual(AppNutritionLabelControls.contentTypes(acceptsImages: true), [.image, .plainText])
        let visit = NutritionLabelVisit(root: root)
        XCTAssertNil(visit.photoModel)
        XCTAssertNil(visit.photoViews, "no source buttons are asked for when off")
        XCTAssertFalse(visit.entry.showsPhotoSection)
        XCTAssertFalse(visit.entry.acceptsImages)
        visit.entry.handle(.loading)
        visit.entry.handle(.loaded(imageData: Self.photo, text: nil))
        XCTAssertFalse(visit.showsPhoto)
        XCTAssertFalse(visit.pending.isPending)
        // The screen renders with the factory in off mode, and asks it for text only.
        let recording = RecordingControls()
        render(NavigationStack {
            NutritionLabelEntryView(model: visit.entry, controls: recording, photoViews: nil, openSettings: {})
        })
        XCTAssertEqual(recording.requests.values, [false])
    }

    func testThePasteAndSourceButtonPathsShareTheInjectedModel() throws {
        let (root, _) = try makeRoot(route: "answer")
        let visit = NutritionLabelVisit(root: root)
        let model = try XCTUnwrap(visit.photoModel)
        XCTAssertTrue(visit.entry.showsPhotoSection)
        XCTAssertNotNil(visit.photoViews)
        visit.entry.handle(.loading)
        visit.entry.handle(.loaded(imageData: Self.photo, text: nil))
        XCTAssertTrue(visit.showsPhoto)
        XCTAssertTrue(visit.pending.isPending)
        XCTAssertFalse(model.cropping, "nothing is chosen until the photo screen appears")
        let flow = LabelPhotoFlowView(root: root, model: model, pending: visit.pending, finish: nil, close: {})
        let injected = try XCTUnwrap(Mirror(reflecting: flow).descendant("_model") as? ObservedObject<LabelPhotoScreenModel>)
        XCTAssertTrue(injected.wrappedValue === model, "the flow takes the injected model unchanged")
        // Consumed once, after the screen appears: the crop opens exactly once.
        visit.pending.consume(into: model)
        XCTAssertTrue(model.cropping)
        XCTAssertEqual(model.photo, Self.photo)
        XCTAssertFalse(visit.pending.isPending)
        model.cancelCrop()
        XCTAssertFalse(model.cropping, "Cancel crop returns to the photo screen")
        visit.pending.consume(into: model)
        XCTAssertFalse(model.cropping, "a reappearance finds nothing pending")
        // The source buttons take the same path into the same instance.
        visit.showsPhoto = false
        visit.entry.photoChosen(Self.photo)
        XCTAssertTrue(visit.showsPhoto)
        XCTAssertTrue(visit.photoModel === model)
        visit.pending.consume(into: model)
        XCTAssertTrue(model.cropping)
    }

    /// Closing the pasted-label screen drops the routed text from the visit.
    func testClosingTheTextScreenDropsTheText() throws {
        let (root, _) = try makeRoot(route: "answer")
        let visit = NutritionLabelVisit(root: root)
        visit.openText(" 營養標示\n")
        XCTAssertEqual(visit.text, " 營養標示\n")
        visit.showsText = false
        XCTAssertEqual(visit.text, "")
    }

    /// Going back from the photo screen by any means drops the photo from memory (E15), even though
    /// the visit keeps the one shared model for the next photo.
    func testPoppingThePhotoScreenDropsThePhoto() throws {
        let (root, _) = try makeRoot(route: "answer")
        let visit = NutritionLabelVisit(root: root)
        let model = try XCTUnwrap(visit.photoModel)
        visit.entry.photoChosen(Self.photo)
        visit.pending.consume(into: model)
        model.useCrop(.whole)
        model.name = "Earlier attempt"
        XCTAssertNotNil(model.photo)
        visit.showsPhoto = false
        XCTAssertNil(model.photo)
        XCTAssertNil(model.prepared)
        XCTAssertNil(model.confirmSource)
        XCTAssertEqual(model.name, "")
        XCTAssertTrue(visit.photoModel === model, "the next photo still uses the same instance")
    }

    func testThePastedTextOpensTheTextScreenWithItsBytes() throws {
        let (root, _) = try makeRoot(route: "answer")
        let visit = NutritionLabelVisit(root: root)
        let text = " 營養標示\n熱量  111 大卡 \n"
        visit.entry.handle(.loading)
        visit.entry.handle(.loaded(imageData: nil, text: text))
        XCTAssertTrue(visit.showsText)
        XCTAssertFalse(visit.showsPhoto)
        XCTAssertEqual(Array(visit.text.utf8), Array(text.utf8))
        XCTAssertEqual(root.pastedLabelTextModel(initialText: visit.text).text, text)
    }

    func testTheDebugPasteSampleIsHonouredOnlyWithTheFakeRoute() throws {
        for (route, honoured) in [("answer", true), ("live", false), (nil, false)] as [(String?, Bool)] {
            for sample in ["image", "text", "both", "brokenImage"] {
                let (root, _) = try makeRoot(route: route)
                root.userDefaults.set(sample, forKey: "LabelPasteSample")
                XCTAssertEqual(root.labelPasteSample != nil, honoured, "\(route ?? "off") \(sample)")
            }
        }
        let (root, _) = try makeRoot(route: "answer")
        root.userDefaults.set("both", forKey: "LabelPasteSample")
        let both = try XCTUnwrap(root.labelPasteSample)
        XCTAssertNotNil(both.imageData); XCTAssertNotNil(both.text)
        root.userDefaults.set("brokenImage", forKey: "LabelPasteSample")
        XCTAssertNil(UIImage(data: try XCTUnwrap(root.labelPasteSample?.imageData)), "the broken image never opens")
        root.userDefaults.set("unknown", forKey: "LabelPasteSample")
        XCTAssertNil(root.labelPasteSample)
    }

    func testAddFoodHasOneNutritionLabelRoute() {
        let view = AddFoodView(recents: [], search: { _ in }, scanBarcode: nil, pasteOrDictate: nil, nutritionLabel: {}, favourites: nil,
                               relog: { _ in })
        let labels = Mirror(reflecting: view).children.compactMap(\.label)
        XCTAssertTrue(labels.contains("nutritionLabel"))
        XCTAssertFalse(labels.contains("pasteLabel"))
        XCTAssertFalse(labels.contains("photoLabel"))
    }

    final class Requests { var values: [Bool] = [] }

    struct RecordingControls: NutritionLabelControlFactory {
        let requests = Requests()
        func pasteControl(acceptsImages: Bool, events: @escaping (NutritionLabelPasteEvent) -> Void) -> AnyView {
            requests.values.append(acceptsImages)
            return AnyView(Text("Paste"))
        }
    }

    private func render<V: View>(_ content: V) {
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.isHidden = false
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        window.isHidden = true
    }

    /// O1.6 test 2: the read closure's decision, from the mode's own key source.
    func testTheReadClosureRefusesOnlyForSwitchOffAndAMissingKey() {
        XCTAssertEqual(FoodLedgerCompositionRoot.labelPhotoReadRefusal(consentOn: false, keyState: .valid), .notPermitted)
        XCTAssertEqual(FoodLedgerCompositionRoot.labelPhotoReadRefusal(consentOn: false, keyState: .missing), .notPermitted)
        XCTAssertEqual(FoodLedgerCompositionRoot.labelPhotoReadRefusal(consentOn: true, keyState: .missing), .keyMissing)
        XCTAssertNil(FoodLedgerCompositionRoot.labelPhotoReadRefusal(consentOn: true, keyState: .notValidated),
                     "a not-validated key passes; the screen's row blocks the tap")
        XCTAssertNil(FoodLedgerCompositionRoot.labelPhotoReadRefusal(consentOn: true, keyState: .valid))
    }

    /// O1.6 test 2: with `-LabelPhotoRoute <scenario>`, the switch on and no real Keychain key, a
    /// scripted read succeeds; with the switch off it gives `.failed(.notPermitted)` and reads nothing.
    func testAScriptedReadFollowsTheSwitch() async throws {
        let (root, _) = try makeRoot(route: "answer", switchOn: true)
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        XCTAssertNil(model.blocker.flatMap { if case .openRouter = $0 { return $0 } else { return nil } })
        root.openRouterConsent.isOn = false
        XCTAssertEqual(model.blocker, .openRouter(.switchOff))
        let flow = try XCTUnwrap(root.labelPhotoFlow(mode: .fake(.answer)))
        let image = try flow.prepare(try XCTUnwrap(root.labelPhotoSample), crop: .whole).get()
        let refused = await flow.read(image, progress: nil)
        XCTAssertEqual(refused, .failed(.notPermitted))
        root.openRouterConsent.isOn = true
        if case .failed(.notPermitted) = await flow.read(image, progress: nil) { XCTFail("the switch back on lets the scripted read through") }
    }

    // MARK: The Label choice (docs/label-photo-ai-uk-v1.md U1 and test 10; it replaces the Japan J3 switch)

    func testTheLabelChoiceIsTaiwanByDefaultAndRememberedOnTheDevice() throws {
        let (root, _) = try makeRoot(route: "answer", switchOn: true)
        XCTAssertEqual(root.labelPhotoLabelPreference.format, .taiwan)
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        XCTAssertEqual(model.labelFormat, .taiwan, "Taiwan by default")
        for format in [LabelPhotoFormat.uk, .japan, .taiwan] {
            model.setLabelFormat(format)
            XCTAssertEqual(root.labelPhotoLabelPreference.format, format)
            XCTAssertEqual(root.userDefaults.string(forKey: LabelPhotoLabelPreference.key), format.rawValue, "stored as the format's raw value")
            XCTAssertEqual(try XCTUnwrap(root.labelPhotoScreenModel()).labelFormat, format, "remembered for the next screen")
        }
    }

    /// Test 10: an existing Japanese switch value migrates, on read, to the Label choice; any choice
    /// then writes the new key and removes the old one; a stored new value wins over the old one.
    func testTheJapaneseSwitchMigratesToTheLabelChoice() throws {
        let legacy = LabelPhotoLabelPreference.legacyJapaneseKey
        XCTAssertEqual(legacy, "labelPhoto.japaneseLabel.v1")
        let (on, _) = try makeRoot(route: "answer", switchOn: true) { $0.set(true, forKey: legacy) }
        XCTAssertEqual(on.labelPhotoLabelPreference.format, .japan, "switch on reads as Japanese")
        XCTAssertEqual(try XCTUnwrap(on.labelPhotoScreenModel()).labelFormat, .japan)
        XCTAssertNil(on.userDefaults.object(forKey: LabelPhotoLabelPreference.key), "migration on read writes nothing")
        let model = try XCTUnwrap(on.labelPhotoScreenModel())
        model.setLabelFormat(.uk)
        XCTAssertEqual(on.userDefaults.string(forKey: LabelPhotoLabelPreference.key), LabelPhotoFormat.uk.rawValue)
        XCTAssertNil(on.userDefaults.object(forKey: legacy), "the first choice removes the old key")
        XCTAssertEqual(on.labelPhotoLabelPreference.format, .uk)
        let (off, _) = try makeRoot(route: "answer") { $0.set(false, forKey: legacy) }
        XCTAssertEqual(off.labelPhotoLabelPreference.format, .taiwan, "switch off reads as Taiwan")
        let (newer, _) = try makeRoot(route: "answer") {
            $0.set(true, forKey: legacy); $0.set(LabelPhotoFormat.taiwan.rawValue, forKey: LabelPhotoLabelPreference.key)
        }
        XCTAssertEqual(newer.labelPhotoLabelPreference.format, .taiwan, "the new key wins")
        let (unknown, _) = try makeRoot(route: "answer") { $0.set("korean", forKey: LabelPhotoLabelPreference.key) }
        XCTAssertEqual(unknown.labelPhotoLabelPreference.format, .taiwan, "an unknown value reads as Taiwan")
    }

    func testTheLabelSeedsAreDebugOnly() {
        typealias Seed = LabelPhotoLabelSeed
        XCTAssertEqual(Seed.resolve(label: "taiwan", japanese: nil, debugBuild: true), .write(.taiwan))
        XCTAssertEqual(Seed.resolve(label: "japanese", japanese: nil, debugBuild: true), .write(.japan))
        XCTAssertEqual(Seed.resolve(label: "uk", japanese: nil, debugBuild: true), .write(.uk))
        XCTAssertEqual(Seed.resolve(label: "UK", japanese: nil, debugBuild: true), .none)
        XCTAssertEqual(Seed.resolve(label: nil, japanese: "on", debugBuild: true), .write(.japan), "the J3 seed still works")
        XCTAssertEqual(Seed.resolve(label: nil, japanese: "off", debugBuild: true), .remove)
        XCTAssertEqual(Seed.resolve(label: nil, japanese: "On", debugBuild: true), .none)
        XCTAssertEqual(Seed.resolve(label: "uk", japanese: "on", debugBuild: true), .write(.uk), "the Label seed wins")
        XCTAssertEqual(Seed.resolve(label: nil, japanese: nil, debugBuild: true), .none)
        for (label, japanese) in [("uk", nil), ("japanese", nil), ("taiwan", nil), (nil, "on"), (nil, "off")] as [(String?, String?)] {
            XCTAssertEqual(Seed.resolve(label: label, japanese: japanese, debugBuild: false), .none, "Release ignores the seeds")
        }
    }

    func testTheSamplePhotoFollowsTheLabelChoice() throws {
        let (root, _) = try makeRoot(route: "answer")
        let taiwan = try XCTUnwrap(root.labelPhotoSample)
        root.labelPhotoLabelPreference.format = .japan
        let japanese = try XCTUnwrap(root.labelPhotoSample)
        root.labelPhotoLabelPreference.format = .uk
        let uk = try XCTUnwrap(root.labelPhotoSample)
        XCTAssertEqual(Set([taiwan, japanese, uk]).count, 3)
        XCTAssertNotNil(UIImage(data: japanese))
        XCTAssertNotNil(UIImage(data: uk))
        let views = AppLabelPhotoViews(root: root)
        XCTAssertEqual(views.sample(), uk, "asked when the buttons are drawn")
        root.labelPhotoLabelPreference.format = .taiwan
        XCTAssertEqual(views.sample(), taiwan)
        let (live, _) = try makeRoot(route: "live")
        live.labelPhotoLabelPreference.format = .uk
        XCTAssertNil(live.labelPhotoSample, "the live route reads only real photos")
    }

    /// UK test 12 below the UI: UK English chosen, the UK sample photo, Read through the real scripted
    /// flow, Confirm with every value needing its own check, Log, reopen and verify.
    func testAUKLabelReadsConfirmsLogsAndReopensThroughTheScriptedRoute() async throws {
        let (root, _) = try makeRoot(route: "answer", switchOn: true)
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        model.setLabelFormat(.uk)
        model.choose(try XCTUnwrap(root.labelPhotoSample))
        model.useCrop(.whole)
        model.name = "Synthetic oat biscuits"
        await model.refresh()
        XCTAssertTrue(model.canRead, "\(String(describing: model.blocker))")
        model.readTapped()
        let deadline = Date().addingTimeInterval(20)
        while model.confirmSource == nil, Date() < deadline {
            if case .failed = model.phase { break }
            if case .declined = model.phase { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let source = try XCTUnwrap(model.confirmSource, "\(model.phase)")
        XCTAssertTrue(source.isUKLabel)
        XCTAssertFalse(source.isJapaneseLabel)
        let review = try XCTUnwrap(source.ukReview)
        XCTAssertEqual(review.locations.languages, ["en-US"])
        XCTAssertEqual(source.attentionSummary, LabelPhotoText.ukSummary)
        XCTAssertEqual(source.notes, [LabelPhotoText.ukZeroNote], "saturates printed 0")
        XCTAssertEqual(source.rows.filter { $0.state == .notDeclared }.map(\.id), ["fibre@h1", "fibre@h2"])
        let items = (source.rows + source.servingRows).filter(\.isAttentionItem)
        XCTAssertEqual(items.count, review.findings.items.count)
        XCTAssertTrue(items.allSatisfy { $0.state == .toCheck })
        XCTAssertTrue(source.checkItems.allSatisfy { !$0.offersGroupAction }, "one row at a time")
        let confirm = root.labelPhotoConfirmationModel(source, entryDay: nil)
        for (index, row) in items.enumerated() {
            XCTAssertFalse(source.canLog, "\(items.count - index) rows still to check")
            XCTAssertNotNil(confirm.sourceBlocker)
            source.matches(row.id)
            XCTAssertNil(source.actionFailure, row.id)
        }
        XCTAssertTrue(source.canLog)
        XCTAssertNil(confirm.sourceBlocker)
        confirm.answerLabelFortification(.no)
        confirm.send(.setQuantity(30, .grams))
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "\(confirm.state.phase)")
        let detail = try XCTUnwrap(try root.foodLogService.savedEntry(saved.logItem.logItemID))
        let manifest = try XCTUnwrap(detail.labelPhotoUK, "a UK record, never a Taiwan or Japan one")
        XCTAssertNil(detail.labelPhoto)
        XCTAssertNil(detail.labelPhotoJapan)
        XCTAssertEqual(manifest.attention.count, review.findings.items.count)
        XCTAssertTrue(manifest.attention.allSatisfy { $0.resolution == .checked })
        XCTAssertNotNil(detail.labelPhotoAttachment, "the photo is kept with the logged entry")
        XCTAssertTrue(LabelPhotoSavedEntryText.isLabelPhoto(detail))
        XCTAssertTrue(FoodLogText.source(detail).hasSuffix("UK English label"))
        XCTAssertTrue(LabelPhotoSavedEntryText.stateLines(detail).contains(LabelPhotoText.ukZeroNote))
        let reopened = try XCTUnwrap(root.model(reopening: saved.logItem.logItemID), "reopen verifies under the UK verifier")
        func values(_ set: NutrientSet) -> [String] {
            set.entries.map { entry in
                switch entry.value {
                case let .measured(value): "\(entry.key) measured \(value.amount) \(value.unit)"
                default: "\(entry.key) \(entry.value)"
                }
            }
        }
        XCTAssertEqual(values(reopened.state.selectedCandidate.candidate.nutrients), values(source.input.candidates[0].candidate.nutrients))
    }

    /// Blind review fold: a not-declared value the person entered goes with the old column. Confirm asks
    /// first, and once the switch is confirmed the entry is gone.
    func testAUKColumnSwitchAsksFirstAndDropsANotDeclaredEntry() async throws {
        let (root, _) = try makeRoot(route: "answer", switchOn: true)
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        model.setLabelFormat(.uk)
        model.choose(try XCTUnwrap(root.labelPhotoSample))
        model.useCrop(.whole)
        model.name = "Synthetic oat biscuits"
        await model.refresh()
        model.readTapped()
        let deadline = Date().addingTimeInterval(20)
        while model.confirmSource == nil, Date() < deadline {
            if case .failed = model.phase { break }
            if case .declined = model.phase { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let source = try XCTUnwrap(model.confirmSource, "\(model.phase)")
        XCTAssertTrue(source.canSwitchColumns)
        XCTAssertNil(source.correct("fibre@h1", text: "1.2"))
        XCTAssertEqual(source.rows.first { $0.id == "fibre@h1" }?.state, .entered)
        let confirm = root.labelPhotoConfirmationModel(source, entryDay: nil)
        confirm.selectLabelColumn("h2", source: source)
        XCTAssertNotNil(confirm.pendingColumnSwitch, "an entered value: Confirm asks first")
        XCTAssertEqual(source.ukReview?.storedHeaderID, "h1", "nothing changes before the answer")
        XCTAssertNotNil(source.ukReview?.correction(for: "fibre@h1"))
        confirm.confirmColumnSwitch(source: source)
        XCTAssertNil(confirm.pendingColumnSwitch)
        XCTAssertEqual(source.ukReview?.storedHeaderID, "h2")
        XCTAssertEqual(source.ukReview?.hasCorrections, false, "the entry went with the old column")
        XCTAssertNil(source.ukReview?.correction(for: "fibre@h1"))
        XCTAssertNotEqual(source.rows.first { $0.id == "fibre@h1" }?.state, .entered)
    }

    /// Contract test 11 below the UI: Japanese chosen, the Japanese sample photo, Read through the real
    /// scripted flow, Confirm with every row needing its own check, Log, reopen and verify.
    func testAJapaneseLabelReadsConfirmsLogsAndReopensThroughTheScriptedRoute() async throws {
        let (root, _) = try makeRoot(route: "answer", switchOn: true)
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        model.setLabelFormat(.japan)
        model.choose(try XCTUnwrap(root.labelPhotoSample))
        model.useCrop(.whole)
        model.name = "Synthetic onigiri"
        await model.refresh()
        XCTAssertTrue(model.canRead, "\(String(describing: model.blocker))")
        model.readTapped()
        let deadline = Date().addingTimeInterval(20)
        while model.confirmSource == nil, Date() < deadline {
            if case .failed = model.phase { break }
            if case .declined = model.phase { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let source = try XCTUnwrap(model.confirmSource, "\(model.phase)")
        XCTAssertTrue(source.isJapaneseLabel)
        let review = try XCTUnwrap(source.japanReview)
        XCTAssertEqual(review.locations.languages, ["ja-JP", "en-US"])
        XCTAssertEqual(source.attentionSummary, LabelPhotoText.japaneseSummary)
        XCTAssertFalse(source.notes.isEmpty, "the zero and estimate notes")
        XCTAssertEqual(source.readNotStoredRows.count, 1, "糖質 is read, not stored")
        let items = (source.rows + source.servingRows).filter(\.isAttentionItem)
        XCTAssertEqual(items.count, review.findings.items.count)
        XCTAssertTrue(items.allSatisfy { $0.state == .toCheck })
        XCTAssertTrue(source.checkItems.allSatisfy { !$0.offersGroupAction })
        let confirm = root.labelPhotoConfirmationModel(source, entryDay: nil)
        for (index, row) in items.enumerated() {
            XCTAssertFalse(source.canLog, "\(items.count - index) rows still to check")
            XCTAssertNotNil(confirm.sourceBlocker)
            source.matches(row.id)
            XCTAssertNil(source.actionFailure, row.id)
        }
        XCTAssertTrue(source.canLog)
        XCTAssertNil(confirm.sourceBlocker)
        confirm.answerLabelFortification(.no)
        confirm.send(.setQuantity(1, .count))
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "\(confirm.state.phase)")
        let detail = try XCTUnwrap(try root.foodLogService.savedEntry(saved.logItem.logItemID))
        let manifest = try XCTUnwrap(detail.labelPhotoJapan, "a Japan record, never a Taiwan one")
        XCTAssertNil(detail.labelPhoto)
        XCTAssertEqual(manifest.attention.count, review.findings.items.count)
        XCTAssertTrue(manifest.attention.allSatisfy { $0.resolution == .checked })
        XCTAssertNotNil(detail.labelPhotoAttachment, "the photo is kept with the logged entry")
        XCTAssertTrue(LabelPhotoSavedEntryText.isLabelPhoto(detail))
        XCTAssertTrue(FoodLogText.source(detail).hasSuffix("Japanese label"))
        XCTAssertNotNil(LabelPhotoSavedEntryText.sourceLine(detail))
        XCTAssertTrue(LabelPhotoSavedEntryText.stateLines(detail).contains(LabelPhotoText.japaneseZeroNote))
        // Reopen verifies the stored evidence under the Japan verifier.
        let reopened = try XCTUnwrap(root.model(reopening: saved.logItem.logItemID))
        // Values and units, not provenance: Confirm's preview and the saved record carry different
        // capture times, so whole-set equality depends on the clock.
        func values(_ set: NutrientSet) -> [String] {
            set.entries.map { entry in
                switch entry.value {
                case let .measured(value): "\(entry.key) measured \(value.amount) \(value.unit)"
                default: "\(entry.key) \(entry.value)"
                }
            }
        }
        XCTAssertEqual(values(reopened.state.selectedCandidate.candidate.nutrients), values(source.input.candidates[0].candidate.nutrients))
    }

    /// Replay verification at the composition root (docs/label-photo-ai-japan-ranges-v1.md 7.3): the scripted
    /// ranged Japanese label read through the real flow gives a `label-photo-ai-japan-v3` record, which the
    /// composed Japan builder verifies at Confirm and the composed service at Log, reopen and re-log, each by
    /// replaying the reader's Japan path. Without that wiring each of these fails closed.
    func testARangedJapaneseLabelVerifiesThroughTheComposedReplayAtLogReopenAndRelog() async throws {
        let (root, _) = try makeRoot(route: "answer-ranges", switchOn: true)
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        model.setLabelFormat(.japan)
        model.choose(try XCTUnwrap(root.labelPhotoSample))
        model.useCrop(.whole)
        model.name = "Synthetic ranged crackers"
        await model.refresh()
        XCTAssertTrue(model.canRead, "\(String(describing: model.blocker))")
        model.readTapped()
        let deadline = Date().addingTimeInterval(20)
        while model.confirmSource == nil, Date() < deadline {
            if case .failed = model.phase { break }
            if case .declined = model.phase { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let source = try XCTUnwrap(model.confirmSource, "\(model.phase)")
        let review = try XCTUnwrap(source.japanReview)
        XCTAssertEqual(review.rangeCells.map(\.item), ["fibre@h1", "salt@h1"])
        let confirm = root.labelPhotoConfirmationModel(source, entryDay: nil)
        for row in (source.rows + source.servingRows).filter(\.isAttentionItem) {
            source.matches(row.id)
            XCTAssertNil(source.actionFailure, "the composed builder verifies the v3 record: \(row.id)")
        }
        XCTAssertTrue(source.canLog)
        XCTAssertEqual(LabelPhotoJapanSource.evidenceManifest(source.input, candidate: source.input.candidates[0])?.version,
                       LabelPhotoJapanManifestV3.version)
        confirm.answerLabelFortification(.no)
        confirm.send(.setQuantity(50, .grams))
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "\(confirm.state.phase)")
        XCTAssertNotNil(try root.model(reopening: saved.logItem.logItemID), "the composed service replays the record on reopen")
        XCTAssertNotNil(try root.model(relogging: saved.logItem.logItemID), "and on re-log")
    }

    /// Confirm column choice P3 (docs/confirm-column-choice-v1.md 16.8, test 11 for a photo) below the
    /// UI: the scripted two-column label read through the real flow, switched to the per-serving
    /// column on Confirm through the composition root's builder, checked, logged as
    /// `label-photo-ai-v2`, reopened, and named the same way on the saved entry and in Developer tools.
    func testATaiwanLabelPhotoSwitchesColumnLogsAndReopensThroughTheScriptedRoute() async throws {
        let (root, _) = try makeRoot(route: "answer", switchOn: true)
        let model = try XCTUnwrap(root.labelPhotoScreenModel())
        model.choose(try XCTUnwrap(root.labelPhotoSample))
        model.useCrop(.whole)
        model.name = "Synthetic oat crackers"
        await model.refresh()
        XCTAssertTrue(model.canRead, "\(String(describing: model.blocker))")
        model.readTapped()
        let deadline = Date().addingTimeInterval(20)
        while model.confirmSource == nil, Date() < deadline {
            if case .failed = model.phase { break }
            if case .declined = model.phase { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let source = try XCTUnwrap(model.confirmSource, "\(model.phase)")
        XCTAssertFalse(source.isJapaneseLabel)
        XCTAssertTrue(source.canSwitchColumns, "the composition root wires the column converter")
        let confirm = root.labelPhotoConfirmationModel(source, entryDay: nil)
        XCTAssertEqual(confirm.state.labelColumnOptions?.selectedHeaderID, "h2", "the fixed rule's per 100 g column first")
        XCTAssertTrue(root.searchDiagnostics.labelPhotoLines.isEmpty)
        confirm.selectLabelColumn("h1", source: source)
        XCTAssertNil(confirm.pendingColumnSwitch, "nothing checked yet: no question")
        XCTAssertEqual(source.review?.storedHeaderID, "h1")
        XCTAssertEqual(root.searchDiagnostics.labelPhotoLines, ["Label photo column switched: h1. Read from: Per serving, 30 g"])
        for row in (source.rows + source.servingRows).filter(\.isAttentionItem) {
            source.matches(row.id)
            XCTAssertNil(source.actionFailure, row.id)
        }
        XCTAssertTrue(source.canLog)
        confirm.answerLabelFortification(.no)
        confirm.send(.setQuantity(1, .count))
        confirm.log()
        let saved = try XCTUnwrap(confirm.savedResult, confirm.blockedReason ?? "\(confirm.state.phase)")
        XCTAssertTrue(saved.evidence.contains { $0.captureMethodVersion.value == LabelPhotoManifestV2.version })
        XCTAssertEqual(saved.productVersion.identity.servingBasis, .perServing(try PositiveQuantity(value: 30, unit: .grams)))
        let detail = try XCTUnwrap(try root.foodLogService.savedEntry(saved.logItem.logItemID))
        XCTAssertEqual(detail.labelPhoto?.storedHeaderID, "h1")
        XCTAssertEqual(LabelPhotoSavedEntryText.readFromLine(detail), "Read from: Per serving, 30 g")
        XCTAssertNotNil(try root.model(reopening: saved.logItem.logItemID), "reopen verifies the v2 record")
    }
}

/// A key store for the switch tests: never the device Keychain, and nothing is ever sent.
private struct SyntheticOpenRouterKeys: FoodWebKeyStoring {
    let key: String?
    func load() throws -> String? { key }
    func save(_ key: String) throws {}
    func delete() throws {}
}

/// A synthetic key store whose delete always fails, as a locked Keychain's does.
private struct UndeletableOpenRouterKeys: FoodWebKeyStoring {
    let key: String?
    func load() throws -> String? { key }
    func save(_ key: String) throws {}
    func delete() throws { throw CocoaError(.fileWriteNoPermission) }
}

/// A synthetic key store whose first reads throw, as the Keychain does before first unlock (#493).
private final class LockedAtLaunchOpenRouterKeys: FoodWebKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private let key: String?
    private var failingReads: Int
    init(key: String?, failingReads: Int) { self.key = key; self.failingReads = failingReads }
    func load() throws -> String? {
        try lock.withLock {
            if failingReads > 0 { failingReads -= 1; throw CocoaError(.fileReadNoPermission) }
            return key
        }
    }
    func save(_ key: String) throws {}
    func delete() throws {}
}

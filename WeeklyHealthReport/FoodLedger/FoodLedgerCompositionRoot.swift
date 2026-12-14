import Combine
import FoodLedgerApplication
import FoodLedgerDomain
import FoodGenericSearch
import FoodLedgerGRDB
import FoodLedgerPersonalDatabase
import FoodLedgerPresentation
import FoodBarcodeCapture
import FoodConfirmEnrichment
import FoodInventoryImport
import FoodLabelPhotoCapture
import FoodLabelPhotoUI
import FoodLabelTextCapture
import Foundation
import OSLog
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class FoodLedgerCompositionRoot {
    private let store: FoodLedgerGRDBStore
    private let confirmations: FoodConfirmationService
    private let favourites: FavouritesService
    private let ledger: FoodLedgerService
    /// The label estimate pool and the food list import search this composite, which never holds
    /// Your food database rows (import v1 section 12, decision 4).
    private let genericFoodSearch: any GenericFoodSearching
    /// Add food search: the same sources plus Your food database (phase 1 plan section 5).
    private let foodSearchWithDatabase: any GenericFoodSearching
    private let personalFoodDatabaseIndex: PersonalFoodDatabaseIndex
    private let genericRecordResolvers: GenericRecordResolverSet
    /// The bundled records approved estimates are checked against (estimates on catalogue v2).
    private let genericRecordLookup: GenericRecordLookupSet
    /// Ciqual's French names and source literals, for search Developer tools lines only.
    private let referenceRecordDetails: any GenericSourceRecordDetailing
    private let milkVolumeConversion: CoFIDWholeMilkVolumeConversion
    /// Count portion guides (count-portion-estimate-v1, #307): bundled, hash-pinned, no network.
    private let countPortionGuides: USDACountPortionGuides
    private let offSearchTransport: OFFHTTPSearchTransport
    private let searchPreferences: FoodSearchUserDefaultsPreferences
    /// The store shared by food search preferences and Settings.
    let userDefaults: UserDefaults
    let foodMarket: FoodMarketPreference
    /// The last search, web lookup and Confirm enrichment diagnostics for Settings › Developer tools.
    /// In memory only.
    let searchDiagnostics: FoodSearchDiagnosticsLog
    let webDiscovery: FoodWebDiscoveryViewModel
    /// Settings › OpenRouter, the one gate every OpenRouter adapter, journey and the label photo
    /// session ask (docs/openrouter-single-consent-v1-amendment.md section 6).
    let openRouterConsent: OpenRouterConsentPreference
    /// The Confirm enrichment feature switch (docs/confirm-enrichment-openrouter-v1.md section 9).
    let confirmEnrichmentPreference: ConfirmEnrichmentPreference
    /// The label photo screen's Label choice (docs/label-photo-ai-uk-v1.md U1, replacing the Japan J3
    /// switch), per device.
    let labelPhotoLabelPreference: LabelPhotoLabelPreference
    /// Confirm enrichment's app session (phase gate section 6): the live branch in every build, with the
    /// composed gate, the live adapters and the file cache and day record; in a Debug build
    /// `-ConfirmEnrichmentRoute scripted` builds the scripted branch instead, with its own gate, adapters,
    /// in-memory cache and day record and no key.
    private(set) var confirmEnrichment: ConfirmEnrichmentRootBranch?
    /// The one OpenRouter key store, shared by web lookup and the live label photo route (17.22).
    /// Injectable so tests decide whether a key is saved without the device Keychain.
    let openRouterKeys: any FoodWebKeyStoring
    /// Your food database in Settings (#424 P1b). The store touches no file until it is used.
    let personalFoodDatabase: PersonalFoodDatabaseSettingsViewModel
    /// Removed in `deinit`, so a discarded root keeps no model alive and handles no notification.
    nonisolated(unsafe) private var personalFoodDatabaseObservers: [NSObjectProtocol] = []
    private let proposalReviewer: GenericFoodProposalReviewer
    private let proposalConfirmation: ReviewedFoodProposalConfirmation
    private let offLookup: OpenFoodFactsLookup
    private let ids: RandomLedgerIDGenerator
    private var activeFoodList: FoodListImportViewModel?
    private let inventoryURL: URL
    /// One clock and one calendar for Confirm: the view model's When bounds and the
    /// authoritative save service use the same values (food_confirmation_v5).
    private let confirmationClock: any LedgerClock
    private let confirmationCalendar: Calendar
    private let draftURL: URL
    /// Under the backup-excluded, file-protected health-data directory (17.8, test 24).
    let healthDirectory: URL
    let attachmentsRoot: URL
    let labelPhotoSpendLedgerURL: URL
    let labelPhotoLiveSpendLedgerURL: URL
    private var activeInventory: LocalInventoryViewModel?
    private var inventoryService: LocalInventoryService?
    private var activeReresolution: FoodReresolutionViewModel?
    /// Pasted nutrition label (#93): the reader and the confirmation builder behind their
    /// application ports. The parser is reached only through the `FoodLabelTextCapture` adapter
    /// wired here; the label text screen and Confirm reach them through `pastedLabelTextModel()`.
    let pastedLabelReader: PastedLabelReader
    let pastedLabelConfirmation: PastedLabelConfirmation

    deinit {
        personalFoodDatabaseObservers.forEach(NotificationCenter.default.removeObserver)
    }

    /// `confirmationClock` and `confirmationCalendar` are injectable so tests can fix the day
    /// rules (the backdating window) instead of racing the live clock.
    init(
        fileManager: FileManager = .default,
        userDefaults: UserDefaults = .standard,
        confirmationClock: any LedgerClock = SystemLedgerClock(),
        confirmationCalendar: Calendar = .autoupdatingCurrent,
        openRouterKeys: any FoodWebKeyStoring = OpenRouterKeychainStore(),
        openRouterConsentDomain: String? = nil
    ) throws {
        self.openRouterKeys = openRouterKeys
        let diagnosticsLog = FoodSearchDiagnosticsLog()
        searchDiagnostics = diagnosticsLog
        // One consent for every OpenRouter route (docs/openrouter-single-consent-v1-amendment.md O1.1):
        // the Debug-only seeding argument is applied before anything reads it.
        let consent = OpenRouterConsentPreference(defaults: userDefaults, domainName: openRouterConsentDomain)
        OpenRouterConsentSeed.apply(userDefaults, preference: consent)
        openRouterConsent = consent
        let enrichmentPreference = ConfirmEnrichmentPreference(defaults: userDefaults, domainName: openRouterConsentDomain)
        ConfirmEnrichmentSeed.apply(userDefaults, preference: enrichmentPreference)
        confirmEnrichmentPreference = enrichmentPreference
        let labelPreference = LabelPhotoLabelPreference(defaults: userDefaults, domainName: openRouterConsentDomain)
        LabelPhotoLabelSeed.apply(userDefaults, preference: labelPreference)
        labelPhotoLabelPreference = labelPreference
        self.confirmationClock = confirmationClock
        self.confirmationCalendar = confirmationCalendar
        let applicationSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let healthDirectory = applicationSupport.appendingPathComponent("WeeklyHealthReport", isDirectory: true)
        try LocalHealthStorageDirectory.prepare(healthDirectory, fileManager: fileManager)
        let root = healthDirectory
            .appendingPathComponent("FoodLedger", isDirectory: true)
            .appendingPathComponent("v1", isDirectory: true)
        inventoryURL = applicationSupport.appendingPathComponent("WeeklyHealthReport/Inventory/v1/inventory.sqlite")
        draftURL = root.appendingPathComponent("food-list-draft.sqlite")
        attachmentsRoot = root.appendingPathComponent("Attachments", isDirectory: true)
        labelPhotoSpendLedgerURL = root.appendingPathComponent("label-photo-spend-v1.json")
        labelPhotoLiveSpendLedgerURL = root.appendingPathComponent("label-photo-spend-live-v1.json")
        self.healthDirectory = healthDirectory
        let ledgerStore = try FoodLedgerGRDBStore(
            databaseURL: root.appendingPathComponent("food-ledger.sqlite"),
            attachmentsRoot: root.appendingPathComponent("Attachments", isDirectory: true)
        )
        store = ledgerStore
        ProtectedDataAvailability.start()
        let databaseStore = FilePersonalFoodDatabaseStore(root: root, digester: SHA256Digester(),
            isProtectedDataAvailable: ProtectedDataAvailability.isAvailable)
        ids = RandomLedgerIDGenerator()
        offLookup = OpenFoodFactsLookup(transport: OFFHTTPSProductTransport(userAgent: "WeeklyHealthReport/0.1.1 (proxy@sertan.com)"))
        offSearchTransport = OFFHTTPSearchTransport(userAgent: "WeeklyHealthReport/0.1.1 (proxy@sertan.com)")
        searchPreferences = FoodSearchUserDefaultsPreferences(defaults: userDefaults)
        self.userDefaults = userDefaults
        foodMarket = FoodMarketPreference(defaults: userDefaults)
        let clock = SystemLedgerClock()
        // Transient model-call failures are resent unchanged under the #500 retry amendment.
        let openRouter = OpenRouterFoodProvider(egress: consent, extractionRoute: .grok, selectionRoute: .applicability, retry: .live)
        let discovery = FoodWebDiscoveryViewModel(egress: consent, provider: openRouter, keys: openRouterKeys, verifier: openRouter,
            providerName: "OpenRouter", operatorName: "OpenRouter", keyManagementName: "OpenRouter settings")
        webDiscovery = discovery
        proposalReviewer = GenericFoodProposalReviewer(egress: consent, discovery: openRouter, capture: PublicFoodSourceCapture(),
            extraction: openRouter, sourceSelection: openRouter, selection: openRouter)
        proposalConfirmation = ReviewedFoodProposalConfirmation(ids: ids, clock: clock,
            encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester())
        ledger = FoodLedgerService(
            actorID: try Self.actorID(userDefaults: userDefaults),
            committer: store,
            clock: clock,
            encoder: FoundationCanonicalJSONEncoder(),
            digester: SHA256Digester()
        )
        // Save and reopen recompute pasted-label conversions through the adapter's checker.
        let pastedLabelConversions = NutritionLabelConversionChecker()
        let guides = try USDACountPortionGuides()
        countPortionGuides = guides
        pastedLabelReader = PastedLabelReader(reader: NutritionLabelTextReader(), digester: SHA256Digester())
        pastedLabelConfirmation = PastedLabelConfirmation(ids: ids, clock: confirmationClock,
            encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester(), conversions: pastedLabelConversions,
            columnConversions: pastedLabelConversions)
        // One instance of each corpus serves both composites, the reference resolvers and the record
        // lookup that approved estimates are checked against (estimates on catalogue v2).
        let cofid = try CoFIDGenericFoodSearch(library: PersonalLibraryGenericFoodSearch(reader: store), ids: ids)
        let usda = try USDAGenericFoodSearch(ids: ids)
        let tfda = try TFDAGenericFoodSearch(ids: ids)
        let mext = try MEXTGenericFoodSearch(ids: ids)
        let recordLookup = GenericRecordLookupSet([.cofid: cofid, .usda: usda, .tfda: tfda])
        genericRecordLookup = recordLookup
        confirmations = FoodConfirmationService(
            ledger: ledger,
            reader: store,
            clock: confirmationClock,
            ids: ids,
            digester: SHA256Digester(),
            calendar: confirmationCalendar,
            pastedLabelConversions: pastedLabelConversions,
            portionGuides: guides,
            estimateRecords: recordLookup,
            // The reader's Japan path, replayed to verify a Japanese label photo entry with a printed range.
            labelPhotoReplay: LabelPhotoComponents.japanReplay()
        )
        favourites = try FavouritesService(ledger: ledger, reader: store, confirmations: confirmations,
            clock: confirmationClock, ids: ids, digester: SHA256Digester(), calendar: confirmationCalendar)
        // Taiwan and Japan rows follow UK and US rows unless the Settings market is Taiwan or Japan,
        // or the query names either or contains Chinese characters or kana (regional-source-order-v2).
        // Japan (MEXT) rows are search-only in v1: no Your food database references or estimate
        // lookups (docs/japan-food-catalogue-v1.md section 5).
        // Ciqual (French reference) rows follow every other row and are never promoted
        // (composite-generic-ranking-v11); Your food database rows that contradict the request are
        // left out (v12); the label estimate pool searches this composite too.
        let market = foodMarket
        let ciqual = try CiqualGenericFoodSearch(ids: ids)
        referenceRecordDetails = ciqual
        let promotesRegional: (GenericFoodSearchRequest) -> Bool = { request in
            RegionalSourceOrderPolicy.promotesRegional(query: request.text.value,
                                                       marketIsRegional: market.market == .taiwan || market.market == .japan)
        }
        genericFoodSearch = CompositeGenericFoodSearch(sources: [cofid, usda], regionalSources: [tfda, mext],
            referenceSources: [ciqual], promotesRegional: promotesRegional, ids: ids)
        let resolvers = GenericRecordResolverSet([.cofid: cofid, .usda: usda, .tfda: tfda])
        genericRecordResolvers = resolvers
        let index = PersonalFoodDatabaseIndex(store: databaseStore, resolver: resolvers)
        personalFoodDatabaseIndex = index
        // The key state comes from the shared key model, as label photo's live mode reads it (O1.2); the
        // closure is main-actor isolated. The session and Settings share one clock and time zone.
        confirmEnrichment = ConfirmEnrichmentRootBranch.make(
            defaults: userDefaults, consent: consent, preference: enrichmentPreference, database: ActiveReleaseEntryReader(index: index),
            ids: ids, keys: openRouterKeys, directory: root,
            keyState: { discovery.keyState },
            keyReadiness: discovery,
            clock: confirmationClock, timeZone: confirmationCalendar.timeZone,
            diagnostics: ConfirmEnrichmentDiagnosticsForwarder(log: diagnosticsLog))
        foodSearchWithDatabase = CompositeGenericFoodSearch(sources: [cofid, usda], regionalSources: [tfda, mext],
            referenceSources: [ciqual],
            databaseSource: PersonalFoodDatabaseFoodSearch(index: index, resolver: resolvers, ids: ids,
                estimates: ApprovedEstimateManifestBuilder(ids: ids, digester: SHA256Digester())),
            promotesRegional: promotesRegional, ids: ids)
        // The index loads off the main thread: at launch, after every import or removal, and when
        // protected data returns (phase 1 plan section 5.1 item 7). Search never waits for it.
        personalFoodDatabase = PersonalFoodDatabaseSettingsViewModel(
            importer: PersonalFoodDatabaseImporter(store: databaseStore, digester: SHA256Digester(),
                clock: SystemLedgerClock(), releases: ledgerStore,
                // Estimates on catalogue v2: composition estimates are checked against the bundled records.
                lookup: recordLookup),
            changed: {
                index.invalidate()
                await Task.detached(priority: .utility) { index.warm() }.value
            },
            referenceCount: {
                await Task.detached(priority: .utility) {
                    index.warm()
                    return index.snapshot().map { ($0.release.sourceReleaseID.value, $0.unresolvedReferenceCount) }
                }.value
            })
        let databaseModel = personalFoodDatabase
        Task.detached(priority: .utility) { index.warm() }
        Task { await databaseModel.load() }
        // A launch before first unlock loads `locked`; reload when protected data returns so the
        // Settings row does not stay "Locked", and warm the search index that could not load.
        let center = NotificationCenter.default
        personalFoodDatabaseObservers = [
            center.addObserver(
                forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main
            ) { [weak databaseModel] _ in
                Task.detached(priority: .utility) { index.warm() }
                Task { @MainActor in await databaseModel?.load() }
            },
            // A suspended app misses "did become available", so becoming active rechecks too: a
            // locked row reloads, and so does one still loading (that load may have read the
            // pending lock and would finish as locked; a later load always wins). The index warms,
            // a no-op once it holds a release.
            center.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak databaseModel] _ in
                MainActor.assumeIsolated {
                    ProtectedDataAvailability.becameActive()
                    Task.detached(priority: .utility) { index.warm() }
                    guard let state = databaseModel?.state, state == .locked || state == .loading else { return }
                    Task { @MainActor in await databaseModel?.load() }
                }
            },
        ]
        milkVolumeConversion = try CoFIDWholeMilkVolumeConversion()
    }

    /// `saveEstimate` (pasted label, label photo and Open Food Facts routes; never re-log or quick
    /// add) offers Confirm's "Estimate
    /// unprinted nutrients" section and saves a chosen estimate with the entry
    /// (docs/label-estimate-merge-v1.md); without a chosen row Log uses `save` as before.
    func model(for input: PopulatedFoodConfirmation, queryQuantity: ParsedFoodQuery.Quantity? = nil, searchInterpretation: FoodQueryInterpretation? = nil, prefillSourceQuantity: Bool = true, savesFavourite: Bool = false, entryDay: String? = nil,
               saveEstimate: (@MainActor (FoodConfirmationState, LabelEstimateChoice) throws -> StoredFoodConfirmation)? = nil,
               save: (@MainActor (FoodConfirmationState) throws -> StoredFoodConfirmation)? = nil) -> FoodConfirmationViewModel {
        let (prepared, offering) = withMilkVolumeSource(input)
        var state = FoodConfirmationState(input: prepared, queryQuantity: queryQuantity, prefillSourceQuantity: prefillSourceQuantity)
        let when = entryWhen(day: entryDay)
        state.occurredAt = when.occurredAt
        let clock = confirmationClock
        return FoodConfirmationViewModel(state: state, volumeConversionOffering: offering, portionGuides: countPortionGuides, searchInterpretation: searchInterpretation,
                                         now: { clock.now() }, calendar: confirmationCalendar,
                                         savesFavourite: savesFavourite, favouriteAction: favouriteAction,
                                         whenNotice: FoodLogText.whenNotice(when),
                                         labelEstimate: saveEstimate == nil ? nil : labelEstimateModel(),
                                         estimateSaveAction: saveEstimate, estimateBinder: estimateBinder,
                                         enrichmentContext: confirmEnrichment?.context(origin: .fresh)) { [confirmations, ids] state in
            if let save { return try save(state) }
            return try confirmations.save(
                state,
                operationID: ids.makeID(OperationTag.self),
                idempotencyKey: nil
            )
        }
    }

    /// The label estimate section's model (rule 7): the bundled generic rows through the same
    /// generic search port the search route uses, searched only when the user confirms a cocoa
    /// percentage. No network; Open Food Facts is not part of this searcher.
    func labelEstimateModel(locale: Locale = .current) -> LabelEstimateModel {
        let pool = LabelEstimateCandidatePool(searcher: genericFoodSearch, ids: ids)
        let clock = confirmationClock
        let identifier = locale.identifier.isEmpty ? "und" : locale.identifier
        return LabelEstimateModel { percent in
            try pool.options(cocoaPercent: percent, capturedAt: clock.now(), locale: LedgerText(identifier))
        }
    }

    /// Confirm for a pasted label reading: Log saves the label, with a chosen estimate when there is one.
    func pastedLabelConfirmationModel(_ input: PopulatedFoodConfirmation, entryDay: String?) -> FoodConfirmationViewModel {
        model(for: input, prefillSourceQuantity: false, entryDay: entryDay, saveEstimate: saveEstimate)
    }

    /// Log with a chosen estimate, for the routes that may offer one: pasted label, and the Open
    /// Food Facts search route, barcode lookup and library rescan (docs/off-label-estimate-v1.md
    /// rule 6a). Whether the section shows is `LabelEstimateOffer.applies`, never this wiring.
    var saveEstimate: @MainActor (FoodConfirmationState, LabelEstimateChoice) throws -> StoredFoodConfirmation {
        { [confirmations, ids] state, estimate in
            try confirmations.save(state, operationID: ids.makeID(OperationTag.self), idempotencyKey: nil, estimate: estimate)
        }
    }

    private func withMilkVolumeSource(_ input: PopulatedFoodConfirmation)
        -> (PopulatedFoodConfirmation, (any FoodVolumeConversionOffering)?) {
        var prepared = withCountPortionGuideSource(input)
        var offering: (any FoodVolumeConversionOffering)?
        if prepared.candidates.contains(where: milkVolumeConversion.applies(to:)) {
            let release = milkVolumeConversion.sourceRelease
            let releases = prepared.sourceReleases.contains(where: { $0.sourceReleaseID == release.sourceReleaseID })
                ? prepared.sourceReleases : prepared.sourceReleases + [release]
            if let enriched = try? PopulatedFoodConfirmation(
                evidence: prepared.evidence, sourceReleases: releases, candidates: prepared.candidates,
                expectedIdentity: prepared.expectedIdentity, expectedEdibleQuantity: prepared.expectedEdibleQuantity
            ) {
                prepared = enriched
                offering = milkVolumeConversion
            }
        }
        return (prepared, offering)
    }

    /// Adds the guide `SourceRelease` to the input whenever any candidate has a count portion
    /// guide, so it is saved with the entry exactly as the PHE milk release is (gate F3, G4).
    func withCountPortionGuideSource(_ input: PopulatedFoodConfirmation) -> PopulatedFoodConfirmation {
        guard countPortionGuides.appliesToAny(input.candidates) else { return input }
        let release = countPortionGuides.sourceRelease
        guard !input.sourceReleases.contains(where: { $0.sourceReleaseID == release.sourceReleaseID }) else { return input }
        return (try? PopulatedFoodConfirmation(
            evidence: input.evidence, sourceReleases: input.sourceReleases + [release], candidates: input.candidates,
            expectedIdentity: input.expectedIdentity, expectedEdibleQuantity: input.expectedEdibleQuantity
        )) ?? input
    }

    /// When for a new entry from Add food at this moment (owner decision D): a past Food Log day
    /// at the current clock time, or Now. Read with the confirmation clock and calendar, so the
    /// prefill and the save service agree on the window.
    func entryWhen(day: String?) -> FoodEntryWhenPrefill {
        FoodEntryWhenPrefill.resolve(dayKey: day, now: confirmationClock.now(), calendar: confirmationCalendar)
    }

    /// Confirm for logging a recent food again as a new entry: source re-verified, last value
    /// and unit prefilled, nothing saved until Log.
    func model(relogging logItemID: LogItemID, entryDay: String? = nil) throws -> FoodConfirmationViewModel? {
        guard var state = try confirmations.relogState(logItemID: logItemID) else { return nil }
        let (prepared, offering) = withMilkVolumeSource(state.input)
        if prepared != state.input {
            let quantity = state.quantity
            state = FoodConfirmationState(input: prepared, prefillSourceQuantity: false)
            // Keep the carried food details (#470 rule 3) across the volume-source rebuild.
            if let saved = try? store.foodConfirmation(logItemID: logItemID) {
                FoodConfirmationService.applyCarriedFill(from: saved, to: &state)
            }
            state.quantity = quantity
        }
        let when = entryWhen(day: entryDay)
        state.occurredAt = when.occurredAt
        let clock = confirmationClock
        // A layered entry logs again as its label only (section 8); Confirm says so.
        let layered = (try? store.foodConfirmation(logItemID: logItemID)).map(FoodEntryEstimateStatus.isPartlyEstimated) ?? false
        return FoodConfirmationViewModel(state: state, volumeConversionOffering: offering, portionGuides: countPortionGuides,
                                         now: { clock.now() }, calendar: confirmationCalendar,
                                         favouriteAction: favouriteAction(unlessFavourite: state),
                                         whenNotice: FoodLogText.whenNotice(when), labelEstimateNotCarried: layered,
                                         estimateBinder: estimateBinder,
                                         enrichmentContext: confirmEnrichment?.context(origin: .relogOrQuickAdd)) { [confirmations, ids] state in
            try confirmations.save(state, operationID: ids.makeID(OperationTag.self), idempotencyKey: nil)
        }
    }

    // MARK: Favourites and quick add (#198)

    /// Writes `save_favourite_v1` for a logged entry version (Confirm's "Save as favourite").
    var favouriteAction: @MainActor @Sendable (LogItemVersionID) throws -> Void {
        { [favourites] versionID in _ = try favourites.saveFavourite(logItemVersionID: versionID) }
    }

    /// Re-logging a favourite (Recent or quick add) does not offer Save as favourite again
    /// (#308): the favourite follows its food, source, preparation and amount, not only the entry
    /// it was saved from. The amount is the one Confirm opens with; a different amount is a
    /// different favourite and keeps the offer. A read failure keeps the offer, as before.
    private func favouriteAction(unlessFavourite state: FoodConfirmationState) -> (@MainActor @Sendable (LogItemVersionID) throws -> Void)? {
        guard let key = Self.favouriteMatchKey(state) else { return favouriteAction }
        let isFavourite = (try? favourites.hasActiveFavourite(key)) ?? false
        return isFavourite ? nil : favouriteAction
    }

    /// The opening Confirm state's favourite key: its source, preparation (a correction's when
    /// present) and prefilled amount. Nil without an amount.
    static func favouriteMatchKey(_ state: FoodConfirmationState) -> FavouritesService.FavouriteMatchKey? {
        guard let value = state.quantity.value else { return nil }
        let source = state.selectedCandidate.candidate
        let preparation = state.correction?.identity.preparation.kind ?? source.identity.preparation.kind
        return FavouritesService.FavouriteMatchKey(sourceReleaseID: source.sourceReleaseID, recordID: source.recordID,
                                                   preparation: preparation, amountValue: value, amountUnit: state.quantity.unit)
    }

    func favouritesModel() -> FavouritesViewModel { FavouritesViewModel(store: favourites) }

    /// Save as favourite from a saved entry or a recent food (owner decision A): the existing
    /// `save_favourite_v1` path, pinning the entry's current version.
    /// Recent rows re-read the entry's current product version at tap time.
    func favouriteSaveModel() -> FavouriteSaveModel {
        FavouriteSaveModel(store: favourites) { [store] logItemID in
            guard let current = try store.foodConfirmation(logItemID: logItemID),
                  case .product = current.logItemVersion.composition else { return nil }
            return current.logItemVersion.logItemVersionID
        }
    }

    /// "From what you’ve logged": recent foods within 30 days, each source re-verified. Throws when
    /// the ledger cannot be read, so a failure is never shown as an empty list.
    func loggedFoods(limit: Int = 25) throws -> [FoodRecentRelogItem] {
        let records = try store.archiveState().records
        return FoodRecentItemsService(reader: store, confirmations: confirmations)
            .items(records: records, now: confirmationClock.now(), calendar: confirmationCalendar, limit: limit)
    }

    /// Quick-add items in order (built-in water first until a water favourite exists). Nil when the
    /// favourites cannot be read or have competing versions.
    func quickAddItems() -> [QuickAddItem]? { try? favourites.projection().quickAddItems }

    /// Whether a quick-add item's count amount means servings of a pasted label (#306).
    func favouriteAmountIsServings(_ item: QuickAddItem) -> Bool { Self.amountIsServings(item, favourites: favourites) }

    private nonisolated static func amountIsServings(_ item: QuickAddItem, favourites: FavouritesService) -> Bool {
        guard case let .favourite(version) = item else { return false }
        return favourites.amountIsServings(version)
    }

    /// Rebuilds a fresh confirmation for a quick-add item. Writes nothing.
    func quickAddPreparation(_ item: QuickAddItem) throws -> QuickAddPreparation { try favourites.prepare(item) }

    /// The sheet logs the same input Confirm would: the rebuilt input runs through the same
    /// volume-source enrichment as every other Confirm factory.
    func quickAddSheetModel(_ preparation: QuickAddPreparation, entryDay: String? = nil) -> QuickAddSheetModel {
        let clock = confirmationClock
        var state = withMilkVolumeSource(preparation.state).state
        let when = entryWhen(day: entryDay)
        state.occurredAt = when.occurredAt
        let prepared = preparation.replacingState(state)
        return QuickAddSheetModel(preparation: prepared, now: { clock.now() }, calendar: confirmationCalendar,
                                  whenNotice: FoodLogText.whenNotice(when)) { [confirmations, ids] state in
            // The one-step save: refused for an entry that holds an approved estimate or its manifest,
            // which always goes through Confirm (estimates on catalogue v2 section 5).
            try confirmations.saveQuickAdd(state, operationID: ids.makeID(OperationTag.self), idempotencyKey: nil)
        }
    }

    /// Checks a new log's approved estimates when it is bound to Confirm, and again after a
    /// correction of details or an undo (estimates on catalogue v2 section 3.2).
    private var estimateBinder: @MainActor @Sendable (inout FoodConfirmationState) -> Void {
        { [confirmations] state in confirmations.bindEstimates(&state) }
    }

    /// Confirm for a quick-add state: an ineligible favourite, or the sheet's Edit. Fresh explicit
    /// confirmation through the same save path, with the offered volume source carried into Confirm.
    /// `entryDay` applies only when Confirm opens straight from a quick-add item; the sheet's Edit
    /// passes nil and keeps the When already chosen on the sheet.
    func model(quickAdd state: FoodConfirmationState, entryDay: String? = nil, labelEstimateNotCarried: Bool = false) -> FoodConfirmationViewModel {
        let clock = confirmationClock
        let enriched = withMilkVolumeSource(state)
        var prepared = enriched.state
        let offering = enriched.offering
        var whenNotice: String?
        if let entryDay {
            let when = entryWhen(day: entryDay)
            prepared.occurredAt = when.occurredAt
            whenNotice = FoodLogText.whenNotice(when)
        }
        return FoodConfirmationViewModel(state: prepared, volumeConversionOffering: offering, portionGuides: countPortionGuides, now: { clock.now() },
                                         calendar: confirmationCalendar,
                                         favouriteAction: favouriteAction(unlessFavourite: prepared), whenNotice: whenNotice,
                                         labelEstimateNotCarried: labelEstimateNotCarried,
                                         estimateBinder: estimateBinder,
                                         enrichmentContext: confirmEnrichment?.context(origin: .relogOrQuickAdd)) { [confirmations, ids] state in
            try confirmations.save(state, operationID: ids.makeID(OperationTag.self), idempotencyKey: nil)
        }
    }

    /// An unsaved state with its input enriched by the milk volume source, keeping amount and time.
    private func withMilkVolumeSource(_ state: FoodConfirmationState) -> (state: FoodConfirmationState, offering: (any FoodVolumeConversionOffering)?) {
        let (input, offering) = withMilkVolumeSource(state.input)
        guard input != state.input else { return (state, offering) }
        var enriched = FoodConfirmationState(input: input, prefillSourceQuantity: false).carryingEstimateState(from: state)
        // Keep carried food details (#470 rule 3) across the volume-source rebuild, with their origin;
        // carrying is still not acceptance.
        if let correction = state.correction {
            FoodConfirmationReducer.reduce(state: &enriched, action: .applyCorrection(correction))
            enriched.decision = state.decision
            enriched.correctionOrigin = state.correctionOrigin
        }
        enriched.quantity = state.quantity
        enriched.occurredAt = state.occurredAt
        return (enriched, offering)
    }

    /// Plain water logged today as a total, so a known minimum keeps its style (Q8).
    func plainWaterTotal(for date: Date, calendar: Calendar = .current) throws -> FoodIntakeTotal? {
        try PlainWaterDayTotal.total(records: store.archiveState().records,
                                     reportingDate: FoodReportingDay.key(for: date, calendar: calendar))
    }

    /// Recent foods for Add food: 10 items within 30 days, each source re-verified (P1, P3).
    /// Empty when the ledger cannot be read.
    func recentFoods() -> [FoodRecentRelogItem] { recentFoodsRead()() ?? [] }

    /// `recentFoods()` read off the main actor (#399), so a database read queued behind a Health
    /// report refresh never freezes Add food. Same items in the same order; nil when the ledger
    /// cannot be read, so a failure is never shown as "No recent foods".
    func loadRecentFoods() async -> [FoodRecentRelogItem]? {
        let read = recentFoodsRead()
        return await Task.detached(priority: .userInitiated) {
            FoodLedgerSignposts.signposter.withIntervalSignpost("addFood.recentFoods") { read() }
        }.value
    }

    private func recentFoodsRead() -> @Sendable () -> [FoodRecentRelogItem]? {
        let service = FoodRecentItemsService(reader: store, confirmations: confirmations)
        let store = store, clock = confirmationClock, calendar = confirmationCalendar
        return {
            guard let records = try? store.archiveState().records else { return nil }
            return service.items(records: records, now: clock.now(), calendar: calendar)
        }
    }

    /// Add food's favourites read off the main actor (#399): `quickAddItems()` and each item's
    /// `favouriteAmountIsServings(_:)`, in the same order. Items are nil when favourites cannot be read.
    func loadQuickAddItems() async -> AddFoodFavourites {
        let favourites = favourites
        return await Task.detached(priority: .userInitiated) {
            FoodLedgerSignposts.signposter.withIntervalSignpost("addFood.quickAddItems") {
                let items = try? favourites.projection().quickAddItems
                return AddFoodFavourites(items: items, servings: (items ?? []).map { Self.amountIsServings($0, favourites: favourites) })
            }
        }.value
    }

    /// `FavouriteSaveModel.refresh(_:)`'s read, off the main actor (#399); nil when favourites cannot be read.
    func loadActiveFavourites(matching ids: [LogItemVersionID]) async -> [LogItemVersionID: FavouriteVersion]? {
        let favourites = favourites
        return await Task.detached(priority: .userInitiated) {
            FoodLedgerSignposts.signposter.withIntervalSignpost("addFood.favouriteStates") { try? favourites.activeFavourites(matching: ids) }
        }.value
    }

    /// Today's food card and quick add read off the main actor (#406), so returning to Today
    /// never decodes the archive on the main thread. One archive read gives the same projection
    /// and plain water total as `intakeProjection(for:calendar:)` and `plainWaterTotal(for:calendar:)`;
    /// the quick add items are `quickAddItems()`. `now` is the confirmation clock's time read by the caller.
    func loadHome(at now: Date) async -> FoodHomeRead {
        let store = store, favourites = favourites
        let calendar = confirmationCalendar
        return await Task.detached(priority: .userInitiated) {
            FoodLedgerSignposts.signposter.withIntervalSignpost("home.foodCard") {
                let day: FoodHomeRead.Day
                do {
                    let state = try store.archiveState()
                    let records = state.records
                    let reportingDate = FoodReportingDay.key(for: now, calendar: calendar)
                    day = .read(try FoodIntakeProjection(records: records, reportingDate: reportingDate, recipes: state.recipes),
                                water: try PlainWaterDayTotal.total(records: records, reportingDate: reportingDate))
                } catch {
                    day = .failed(FoodHomeCardContent.failureMessage(error))
                }
                return FoodHomeRead(day: day, quickAdd: try? favourites.projection().quickAddItems)
            }
        }.value
    }

    /// The confirmation clock and calendar, so Add food's "today" and "yesterday" match Confirm.
    var confirmationNow: Date { confirmationClock.now() }
    var confirmationDayCalendar: Calendar { confirmationCalendar }

    func model(reopening logItemID: LogItemID) throws -> FoodConfirmationViewModel? {
        guard var state = try confirmations.reopen(logItemID: logItemID) else { return nil }
        let (prepared, offering) = withMilkVolumeSource(state.input)
        if prepared != state.input {
            // The rebuilt state keeps its leave-out set, verified manifests and seed.
            state = FoodConfirmationState(input: prepared, reopened: state.reopened).carryingEstimateState(from: state)
            state.decision = .accepted
        }
        let clock = confirmationClock
        return FoodConfirmationViewModel(state: state, volumeConversionOffering: offering, portionGuides: countPortionGuides,
                                         now: { clock.now() }, calendar: confirmationCalendar,
                                         favouriteAction: favouriteAction, estimateBinder: estimateBinder) { [confirmations, ids] state in
            try confirmations.save(
                state,
                operationID: ids.makeID(OperationTag.self),
                idempotencyKey: nil
            )
        }
    }

    var searchPreferencesForSettings: any FoodSearchPreferences { searchPreferences }

    /// Which searches hold Your food database rows: Add food search does; the label estimate pool
    /// and the food list import never do (import v1 section 12, decision 4).
    var personalFoodDatabaseRouting: (addFood: Bool, sharedPoolAndListImport: Bool) {
        ((foodSearchWithDatabase as? CompositeGenericFoodSearch)?.searchesPersonalFoodDatabase == true,
         (genericFoodSearch as? CompositeGenericFoodSearch)?.searchesPersonalFoodDatabase != false)
    }

    func genericFoodSearchModel(
        locale: Locale = .current, additionalEvidence: [CaptureEvidence] = []
    ) throws -> GenericFoodSearchViewModel {
        GenericFoodSearchViewModel(
            searcher: foodSearchWithDatabase,
            locale: try LedgerText(locale.identifier),
            additionalEvidence: additionalEvidence,
            database: OpenFoodFactsSearch(transport: offSearchTransport, locale: try LedgerText(locale.identifier), ids: ids),
            preferences: searchPreferences,
            recordDetails: referenceRecordDetails
        )
    }

    func proposalReviewModel(initialQuery: String) throws -> GenericFoodProposalReviewViewModel {
        let credentials = webDiscovery
        let model = try GenericFoodProposalReviewViewModel(egress: openRouterConsent, reviewer: proposalReviewer, credentials: webDiscovery,
            keyState: { MainActor.assumeIsolated { credentials.keyState } },
            confirmation: proposalConfirmation, locale: LedgerText(Locale.current.identifier),
            initialMarket: foodMarket.market,
            saveMarket: { [foodMarket] market in foodMarket.market = market })
        model.foodTerms = initialQuery
        return model
    }

    func lookupOFF(_ route: BarcodeFallbackRoute) async throws -> PackagedFoodLookupOutcome {
        guard let identity = route.identity else { throw OFFLookupError.unsupportedCode }
        return try await offLookup.lookup(PackagedFoodLookupRequest(identity: identity, evidence: route.evidence))
    }

    func barcodeModel() -> BarcodeCaptureViewModel {
        BarcodeCaptureViewModel(coordinator: BarcodeCaptureCoordinator(
            search: PersonalLibraryBarcodeSearch(reader: store), ids: ids
        ))
    }

    func inventoryModel() throws -> LocalInventoryViewModel {
        if let activeInventory { return activeInventory }
        let service = LocalInventoryService(
            store: try LocalInventoryGRDBStore(databaseURL: inventoryURL),
            digester: SHA256Digester(), clock: SystemLedgerClock()
        )
        let model = try LocalInventoryViewModel(service: service, ids: ids, clock: SystemLedgerClock(),
            checkpointStore: InventoryReviewCheckpointGRDBStore(databaseURL: inventoryURL.deletingLastPathComponent().appendingPathComponent("review-draft.sqlite")))
        inventoryService = service
        activeInventory = model
        return model
    }

    func reresolutionModel() throws -> FoodReresolutionViewModel {
        if let activeReresolution { return activeReresolution }
        let service = FoodReresolutionService(
            ledger: ledger, reader: FoodReresolutionHistory(archive: store, confirmations: store),
            provider: FoodReresolutionProviderSet([try CoFIDReresolutionProvider(ids: ids),
                PersonalFoodDatabaseReresolutionProvider(index: personalFoodDatabaseIndex, resolver: genericRecordResolvers, ids: ids,
                    estimates: ApprovedEstimateManifestBuilder(ids: ids, digester: SHA256Digester()))]),
            clock: SystemLedgerClock(), ids: ids,
            // A fresh candidate's approved estimates are checked against the log's saved details.
            estimateRecords: genericRecordLookup, digester: SHA256Digester()
        )
        let model = FoodReresolutionViewModel(service: service)
        activeReresolution = model
        return model
    }

    func inventoryEvidence(_ product: InventoryProductVersion) throws -> CaptureEvidence {
        guard let inventoryService else { throw InventoryStoreError.invalidReference }
        return try inventoryService.selectionEvidence(for: product, evidenceID: ids.makeID(EvidenceTag.self), locale: LedgerText(Locale.current.identifier))
    }

    func inventoryBackup() throws -> Data {
        _ = try inventoryModel()
        guard let adapter = inventoryService?.store as? LocalInventoryGRDBStore else { throw InventoryStoreError.invalidReference }
        return try adapter.exportBackup()
    }

    func restoreInventoryBackup(_ data: Data) throws {
        let model = try inventoryModel()
        guard model.pendingCommand == nil, let adapter = inventoryService?.store as? LocalInventoryGRDBStore else { throw InventoryStoreError.invalidReference }
        try adapter.restoreBackup(data)
        model.reload(keepingDrafts: true)
    }

    func foodListModel(locale: Locale = .current) throws -> FoodListImportViewModel {
        if let activeFoodList { return activeFoodList }
        let model = FoodListImportViewModel(
            service: FoodListImportService(searcher: genericFoodSearch, ids: ids),
            locale: try LedgerText(locale.identifier), ids: ids,
            checkpointStore: try FoodListCheckpointGRDBStore(databaseURL: draftURL),
            recoveredLogItemID: { [ledger] operationID in
                try ledger.confirmedLogItemID(operationID: operationID, idempotencyKey: LedgerText("food-list:\(operationID.rawValue)"))
            },
            confirmationNow: { [confirmationClock] in confirmationClock.now() },
            confirmationCalendar: confirmationCalendar,
            amountLocale: locale,
            // The same whole-milk volume source and offering as the search route.
            prepareConfirmation: { [weak self] state in
                guard let self else { return (state: state, offering: nil) }
                // A list line's Confirm checks its approved estimates as every other Confirm does.
                var prepared = self.withMilkVolumeSource(state)
                self.confirmations.bindEstimates(&prepared.state)
                return prepared
            },
            portionGuides: countPortionGuides
        ) { [confirmations] state, operationID in
            try confirmations.save(
                state, operationID: operationID,
                idempotencyKey: LedgerText("food-list:\(operationID.rawValue)")
            )
        }
        activeFoodList = model
        return model
    }

    func foodSpeechVocabulary() throws -> [String] {
        let records = try store.archiveState().records
        let superseded = Set(records.productVersions.compactMap(\.supersedesProductVersionID))
        let current = records.productVersions.filter { !superseded.contains($0.productVersionID) }
        return FoodSpeechVocabulary.make(namesAndBrands: current.flatMap { [$0.name.value] + ($0.brand.map { [$0.value] } ?? []) })
    }

    func intakeProjection(for date: Date, calendar: Calendar = .current) throws -> FoodIntakeProjection {
        let state = try store.archiveState()
        return try FoodIntakeProjection(records: state.records,
            reportingDate: FoodReportingDay.key(for: date, calendar: calendar), recipes: state.recipes)
    }

    /// Rows whose current saved version is a labelled estimate. An unreadable entry is not labelled.
    /// Through the one composition switch (recipes v1 section 4.4): a recipe row is an estimate
    /// when any component is.
    func estimateLogItemIDs(in rows: [FoodIntakeLogRow]) -> Set<LogItemID> {
        let entries = FoodLogEntryReader(reader: store, confirmations: confirmations,
                                         recipes: ArchiveRecipeLogReader(archive: store, confirmations: store))
        return Set(rows.compactMap { row in
            guard let entry = try? entries.entry(row: row), (try? entries.isEstimate(entry)) == true else { return nil }
            return row.logItemID
        })
    }

    /// Food Log orchestration (#197). Built with the confirmation clock, so removal times and
    /// Confirm agree; the adapter below only forwards.
    var foodLogService: FoodLogReadingService {
        FoodLogReadingService(ledger: ledger, archive: store, confirmationReader: store,
            history: ArchiveFoodLogHistoryReader(archive: store), confirmations: confirmations,
            clock: confirmationClock, ids: ids)
    }

    var foodLogStore: any FoodLogStore { FoodLogStoreAdapter(service: foodLogService) }

    /// The Health report's Food and water reader (#214): the same Food Log read side, one
    /// reporting date at a time. No new store query and no range API.
    var foodLogPeriodReader: any FoodLogPeriodReading { FoodLogPeriodReader(service: foodLogService) }

    /// The one banner shown after Log closes Confirm (owner decision, 15 October 2026). Its Undo
    /// removes through the Food Log port, with the Food Log's fixed removal reason.
    private(set) lazy var loggedBanner = FoodLoggedBannerModel(store: foodLogStore)
    /// A person's Log action on any single-food route, for automatic export's `localDataChange`
    /// opportunity (docs/background-export-v1-p3.md D8). Set by the app graph; it only forwards.
    var onFoodLogged: (() -> Void)?

    /// The label text screen's model (#93): reads on device through the application reader and
    /// builds Confirm's pasted-label source through the application builder. Its Developer tools
    /// lines live only while the screen is open. `initialText` is the pasted text from the
    /// Nutrition label screen (#454), set unchanged: no trim, normalisation or truncation. The
    /// screen's own rules (the length limit, Read label, reader v3) apply to it as to typed text.
    func pastedLabelTextModel(locale: Locale = .current, initialText: String = "") -> PastedLabelTextViewModel {
        let reader = pastedLabelReader, builder = pastedLabelConfirmation, diagnostics = searchDiagnostics
        let identifier = locale.identifier.isEmpty ? "und" : locale.identifier
        let model = PastedLabelTextViewModel(read: { reader.read($0) }, makeConfirm: { review, details in
            try PastedLabelSourceModel(review: review, details: details, builder: builder, locale: LedgerText(identifier))
        }, choose: { arrangement, request in
            // Reader v3 8.4.8: the choice is stamped by the confirmation clock.
            try builder.choose(arrangement, in: request)
        }, recordDiagnostics: { diagnostics.recordPastedLabel($0) })
        model.text = initialText
        return model
    }

    /// Confirm for a pasted label: the same Confirm, Log and banner as every single-food route,
    /// with the editable source section. Each correction replaces Confirm's source input.
    func pastedLabelConfirmation(_ model: FoodConfirmationViewModel, source: PastedLabelSourceModel,
                                 editLabelText: @escaping () -> Void, leave: @escaping () -> Void) -> FoodConfirmationView {
        source.onInputChange = { [weak model] input in model?.replaceSourceInput(input) }
        // Developer tools: the current column switch line beside the reading's lines (#502 P2, test 9);
        // it replaces any earlier column line, and a return to the starting column removes it.
        source.recordDiagnostics = { [diagnostics = searchDiagnostics] lines in
            let reading = diagnostics.pastedLabelLines.filter { !$0.hasPrefix(PastedLabelSourceModel.columnSwitchDiagnosticPrefix) }
            diagnostics.recordPastedLabel(reading + lines)
        }
        return FoodConfirmationView(model: model, pastedLabel: source, editLabelText: editLabelText,
                                    logged: confirmationLogged(), leave: leave)
    }

    /// Confirm for a new single food: Log saves, leaves through `leave` (the exit Done uses) and
    /// shows the banner on the destination. List import and Edit build Confirm without it.
    func singleFoodConfirmation(_ model: FoodConfirmationViewModel, leave: @escaping () -> Void) -> FoodConfirmationView {
        FoodConfirmationView(model: model, logged: confirmationLogged(), leave: leave)
    }

    /// Confirm's Log on a single-food route: the banner, then automatic export's
    /// `localDataChange` (docs/background-export-v1-p3.md D8).
    func confirmationLogged() -> (FoodLoggedNotice) -> Void {
        { [banner = loggedBanner, weak self] notice in
            banner.show(notice)
            self?.onFoodLogged?()
        }
    }

    /// The quick add sheet's Log: its completion, then automatic export's `localDataChange`.
    func quickAddLogged(_ completion: @escaping (StoredFoodConfirmation) -> Void) -> (StoredFoodConfirmation) -> Void {
        { [weak self] saved in
            completion(saved)
            self?.onFoodLogged?()
        }
    }

    func foodLogModel() -> FoodLogViewModel {
        let clock = confirmationClock
        let model = FoodLogViewModel(store: foodLogStore, now: { clock.now() }, calendar: confirmationCalendar)
        // Changing day dismisses the banner after Log without undoing (#361), so Undo is never
        // offered while another day's log is shown; an Undo already under way keeps its outcome.
        model.userChangedDay = { [banner = loggedBanner] in banner.dismissUndoOffer() }
        return model
    }

    func savedEntryModel(_ logItemID: LogItemID) -> SavedFoodEntryViewModel {
        SavedFoodEntryViewModel(logItemID: logItemID, store: foodLogStore) { [weak self] in
            try self?.model(reopening: logItemID)
        }
    }

    /// A saved entry's approved estimates as it was logged: labels and tiers from its capture
    /// manifest, and how each saved unknown estimate reads. Reads no bundled record.
    /// Nil when the entry could not be read, which the saved entry shows as a failed state.
    func savedEstimateRows(_ logItemID: LogItemID) -> [ApprovedEstimateRow]? {
        guard let state = try? confirmations.reopen(logItemID: logItemID) else { return nil }
        return ApprovedEstimatePresentation.rows(state)
    }

    func recentIntakeDays(before date: Date, calendar: Calendar = .current) throws -> [FoodIntakeDayPreview] {
        // One archive read: the records and the recipe versions that name logged recipes (#572).
        let state = try store.archiveState()
        return FoodIntakeDayPreview.pastWeek(records: state.records, now: date, calendar: calendar, recipes: state.recipes)
    }

    private static func actorID(userDefaults: UserDefaults) throws -> ActorID {
        let key = "foodLedger.actorID.v1"
        if let stored = userDefaults.string(forKey: key) {
            return try ActorID(stored)
        }
        let created = try ActorID(UUID().uuidString.lowercased())
        userDefaults.set(created.rawValue, forKey: key)
        return created
    }
}

/// The food daily export's ledger snapshot (#287): the archive's records and the recipe versions
/// logged recipes name (recipes v1 phase 4), read together once per refresh.
extension FoodLedgerCompositionRoot: DailyFoodLedgerSnapshotReading {
    func dailyFoodExportSnapshot() throws -> FoodDailyExportSnapshot {
        let state = try store.archiveState()
        return FoodDailyExportSnapshot(records: state.records, recipes: state.recipes)
    }
}

/// Maps `FoodLogReadingService.day(reportingDate:)` to the Health report's plain day facts
/// (docs/health-food-and-water-v1.md, section 6). Plain water is `PlainWaterDayTotal` (plain water
/// entries only, never water in foods). Energy, and fibre (contract v1.2, #288), is the day's total under
/// `food-intake-summary-v8` over its food entries (v6, #307: a typical-weight or whole-milk volume
/// estimate marks the day as including estimates; v8, #344: only where it adds a known amount): plain water entries are identified by the saved
/// entry's food item rule (`FoodLogReadingService.countsAsFoodItem`, D14) and do not make a logged food day
/// (contract v1.1). Under v5 (contract v1.3, #304) the day totals already leave plain water out of
/// energy and fibre, scaled or not, so it neither adds a known 0 nor an incomplete contribution.
/// Competing current versions throw, so the section reports a read failure. The whole period
/// costs one archive read (#399): plain water is read per entry from its current version only,
/// never through its history.
/// Points of Interest intervals for the Add food open path and the Health report's food refresh
/// (#399), so a cold or warm open can be compared in Instruments without a code change.
enum FoodLedgerSignposts {
    static let signposter = OSSignposter(subsystem: Bundle.main.bundleIdentifier ?? "WeeklyHealthReport",
                                         category: .pointsOfInterest)
}

struct FoodLogPeriodReader: FoodLogPeriodReading {
    let service: FoodLogReadingService

    func dayFacts(for reportingDates: [String]) async throws -> [FoodLogDayFacts] {
        try FoodLedgerSignposts.signposter.withIntervalSignpost("healthReport.foodLogDayFacts") {
            try service.days(reportingDates: reportingDates).map { content in
                // D14 (recipes v1 phase 3): the food item predicate, so a recipe of plain water only
                // does not make a logged food day, exactly as plain water does not.
                try Self.facts(content) { id in try !service.countsAsFoodItem(id) }
            }
        }
    }

    static func facts(_ content: FoodLogDayContent, isPlainWater: (LogItemID) throws -> Bool) rethrows -> FoodLogDayFacts {
        // `isPlainWater` is true for an entry that is not a food item (plain water, or D14's recipe of
        // plain water only).
        let water = try content.entries.filter { try isPlainWater($0.logItemID) }
        let foodEntryCount = content.entries.count - water.count
        let energy = content.totals?.first { $0.key == .energyConsumed }
        let fibre = content.totals?.first { $0.key == .fiber }
        return FoodLogDayFacts(
            reportingDate: content.reportingDate,
            entryCount: content.entries.count,
            foodEntryCount: foodEntryCount,
            energy: foodEntryCount == 0 ? nil : FoodLogDayFacts.Total(
                knownAmount: energy?.knownAmount,
                incompleteContributions: energy?.incompleteContributions ?? foodEntryCount,
                includesEstimates: energy?.includesEstimates ?? false
            ),
            plainWater: content.plainWater.map {
                FoodLogDayFacts.Total(knownAmount: $0.knownAmount, incompleteContributions: $0.incompleteContributions,
                                      includesEstimates: $0.includesEstimates)
            },
            // v1.2 (#288): the same rule as energy. Plain water is exactly 0 g fibre and, under
            // v1.3 (#304), no fibre contribution.
            fibre: foodEntryCount == 0 ? nil : FoodLogDayFacts.Total(
                knownAmount: fibre?.knownAmount,
                incompleteContributions: fibre?.incompleteContributions ?? foodEntryCount,
                includesEstimates: fibre?.includesEstimates ?? false
            )
        )
    }
}

/// Forwards the Food Log port to the application service. Loading is synchronous and bounded
/// by one local archive read; the port is async so it can move off the main actor later.
struct FoodLogStoreAdapter: FoodLogStore {
    let service: FoodLogReadingService
    func day(_ reportingDate: String) async throws -> FoodLogDayContent { try service.day(reportingDate: reportingDate) }
    func savedEntry(_ id: LogItemID) async throws -> SavedFoodEntryDetail? { try service.savedEntry(id) }
    func remove(_ id: LogItemID, expected: LogItemVersionID) async -> FoodLogChangeOutcome { service.remove(id, expected: expected) }
    func restore(_ id: LogItemID, expected: LogItemVersionID) async -> FoodLogChangeOutcome { service.restore(id, expected: expected) }
}

struct FoodListImportFlowView: View {
    @StateObject private var model: FoodListImportViewModel
    private let root: FoodLedgerCompositionRoot
    @State private var showsDictation = false
    @State private var vocabulary: [String] = []
    @State private var vocabularyUnavailable = false

    init?(root: FoodLedgerCompositionRoot) {
        guard let model = try? root.foodListModel() else { return nil }
        self.root = root
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        FoodListImportView(model: model)
            .toolbar {
                if model.rows.isEmpty {
                    Button("Dictate") {
                        do { vocabulary = try root.foodSpeechVocabulary(); vocabularyUnavailable = false }
                        catch { vocabulary = FoodSpeechVocabulary.make(namesAndBrands: []); vocabularyUnavailable = true }
                        showsDictation = true
                    }
                }
            }
            .sheet(isPresented: $showsDictation) {
                FoodVoiceInputView(vocabulary: vocabulary, vocabularyUnavailable: vocabularyUnavailable) { text in
                    model.appendReviewedSpeech(text)
                }
            }
    }
}

struct GenericFoodSearchFlowView: View {
    private let finish: FoodEntryFinish?
    /// "Create a favourite from Food search": Confirm opens with Save as favourite on (#198).
    private let savesFavourite: Bool
    private let root: FoodLedgerCompositionRoot
    private let searchesOnAppear: Bool
    private let offersBarcode: Bool
    /// Add ingredient (recipes v1 phase 2): Confirm opens in ingredient mode; web lookup is not offered.
    private let ingredient: RecipeIngredientTarget?
    @StateObject private var searchModel: GenericFoodSearchViewModel
    @State private var confirmationModel: FoodConfirmationViewModel?
    @State private var showsConfirmation = false
    @State private var showsWebReview = false
    @State private var showsBarcode = false
    @State private var searchedOnAppear = false

    /// `initialQuery` is searched once on appear only when the user submitted it on Add food
    /// (`searchesOnAppear`); a restored route starts empty and never searches by itself.
    init?(root: FoodLedgerCompositionRoot, additionalEvidence: [CaptureEvidence] = [], initialQuery: String = "",
          searchesOnAppear: Bool = false, offersBarcode: Bool = true, finish: FoodEntryFinish? = nil, savesFavourite: Bool = false,
          ingredient: RecipeIngredientTarget? = nil) {
        guard let model = try? root.genericFoodSearchModel(additionalEvidence: additionalEvidence) else { return nil }
        self.root = root
        self.ingredient = ingredient
        self.finish = finish
        self.savesFavourite = savesFavourite
        self.searchesOnAppear = Self.searchesOnAppear(initialQuery: initialQuery, requested: searchesOnAppear)
        self.offersBarcode = offersBarcode && additionalEvidence.isEmpty
        model.query = initialQuery
        _searchModel = StateObject(wrappedValue: model)
    }

    /// Web lookup is an egress route of its own, so ingredient mode never offers it (recipes v1 phase 2).
    static func offersWebLookup(ingredient: RecipeIngredientTarget?) -> Bool { ingredient == nil }

    /// Only a query the user just submitted on Add food is searched on appear. A restored or
    /// otherwise opened Search results screen never starts a request by itself.
    static func searchesOnAppear(initialQuery: String, requested: Bool) -> Bool {
        requested && !initialQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        GenericFoodSearchView(model: searchModel, preferences: root.userDefaults,
                              reviewWebNutrition: Self.offersWebLookup(ingredient: ingredient) ? { showsWebReview = true } : nil,
                              scanBarcode: offersBarcode ? { showsBarcode = true } : nil,
                              recordDiagnostics: { [diagnostics = root.searchDiagnostics] in diagnostics.recordSearch($0) }) { input in
            if let ingredient {
                confirmationModel = root.ingredientModel(for: input, queryQuantity: searchModel.effectiveAmount,
                                                         searchInterpretation: searchModel.interpretation, add: ingredient.add)
                showsConfirmation = true
                return
            }
            // Snapshot selection and amount once; navigation renders reuse this model.
            confirmationModel = root.model(for: input, queryQuantity: searchModel.effectiveAmount, searchInterpretation: searchModel.interpretation,
                                           prefillSourceQuantity: false, savesFavourite: savesFavourite, entryDay: finish?.entryDay,
                                           saveEstimate: root.saveEstimate)
            showsConfirmation = true
        }
        .onAppear {
            guard searchesOnAppear, !searchedOnAppear else { return }
            searchedOnAppear = true
            searchModel.search()
        }
        .navigationDestination(isPresented: $showsWebReview) {
            if let flow = OpenRouterFoodReviewFlowView(root: root, initialQuery: searchModel.query, finish: finish, savesFavourite: savesFavourite) { flow }
        }
        .navigationDestination(isPresented: $showsBarcode) {
            BarcodeFoodFlowView(root: root, finish: finish, savesFavourite: savesFavourite, ingredient: ingredient)
        }
        .navigationDestination(isPresented: $showsConfirmation) {
            if let confirmationModel {
                if ingredient != nil {
                    FoodConfirmationView(model: confirmationModel) { showsConfirmation = false }
                } else {
                    root.singleFoodConfirmation(confirmationModel) {
                        if !FoodEntryFinish.complete(finish, saved: confirmationModel.savedResult) {
                            showsConfirmation = false
                        }
                    }
                }
            }
        }
        .foodLoggedBannerScreen(root.loggedBanner)
    }
}

/// Where an ingredient-mode Confirm hands its capture (recipes v1 phase 2): the recipe editor, which
/// closes the Add ingredient journey.
struct RecipeIngredientTarget {
    let add: @MainActor (RecipeIngredientCapture) -> Void
}

/// Today's food card read (#406): the day's projection and plain water, or the card's failure
/// message; quick add items are nil when favourites cannot be read.
struct FoodHomeRead: Sendable {
    enum Day: Sendable {
        case read(FoodIntakeProjection, water: FoodIntakeTotal?)
        case failed(String)
    }

    let day: Day
    let quickAdd: [QuickAddItem]?
}

/// Add food's favourites as read off the main actor (#399): the quick-add items (nil when they
/// cannot be read) and, position by position, whether each count amount means servings.
struct AddFoodFavourites: Sendable {
    let items: [QuickAddItem]?
    let servings: [Bool]

    func amountIsServings(_ item: QuickAddItem) -> Bool {
        guard let items, let index = items.firstIndex(of: item), servings.indices.contains(index) else { return false }
        return servings[index]
    }
}

/// Add food (#196): one field, the other entry routes and recent foods. Every route ends on Confirm.
/// Recent foods and favourites are read off the main actor (#399) and shown as loading until the
/// first read finishes; the field and the routes are usable at once. Later reloads keep the shown
/// rows until the fresh ones arrive, and only the newest of overlapping reads applies. Favourite
/// badges and Save actions on recent rows wait for their favourite states.
/// Whether Add food's Nutrition label row offers photos. It follows the shared key state and the
/// Settings switch while Add food is open, so a saved key that becomes readable after unlock, or a
/// switch change, reaches the row without reopening Add food (#493). It reads no Keychain itself.
@MainActor
final class AddFoodLabelPhotoAvailability: ObservableObject {
    @Published private(set) var enabled: Bool
    private var observers: Set<AnyCancellable> = []

    init(root: FoodLedgerCompositionRoot) {
        enabled = root.labelPhotoEnabled
        let defaults = root.userDefaults
        // `$hasSavedKey` emits before the property changes, so resolve from the emitted value.
        root.webDiscovery.$hasSavedKey.removeDuplicates()
            .sink { [weak self, consent = root.openRouterConsent] saved in
                self?.update(LabelPhotoRouteMode.from(defaults, consentOn: consent.isOn, keySaved: saved) != .off)
            }
            .store(in: &observers)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)
            .sink { [weak self, weak root] _ in
                MainActor.assumeIsolated { if let root { self?.update(root.labelPhotoEnabled) } }
            }
            .store(in: &observers)
    }

    private func update(_ value: Bool) { if enabled != value { enabled = value } }
}

struct AddFoodFlowView: View {
    private let finish: FoodEntryFinish?
    private let root: FoodLedgerCompositionRoot
    @StateObject private var labelPhotos: AddFoodLabelPhotoAvailability
    /// Loading, failed or loaded recent foods; never "No recent foods" for a failed read.
    @StateObject private var recentsModel: AddFoodRecentsModel
    @State private var submittedQuery: String?
    @State private var showsSearch = false
    @State private var showsBarcode = false
    @State private var showsList = false
    @State private var showsFavourites = false
    @State private var showsNutritionLabel = false
    @State private var confirmationModel: FoodConfirmationViewModel?
    @State private var showsConfirmation = false
    @State private var relogFailed = false
    @State private var now = Date()
    /// Nil items when favourites cannot be read (shown as a failure, never as empty).
    @State private var favouriteItems = AddFoodFavourites(items: [], servings: [])
    @State private var favouritesLoaded = false
    /// Only the newest favourites reload applies (#399).
    @State private var favouritesGate = LatestReloadGate()
    @State private var quickAddRequest: QuickAddItem?
    @StateObject private var favouriteSaving: FavouriteSaveModel
    /// The Recipes route row (recipes v1 phase 2); nil hides it, as in every Release build.
    private let openRecipes: (() -> Void)?

    init(root: FoodLedgerCompositionRoot, finish: FoodEntryFinish? = nil, openRecipes: (() -> Void)? = nil) {
        self.root = root; self.finish = finish; self.openRecipes = openRecipes
        _favouriteSaving = StateObject(wrappedValue: root.favouriteSaveModel())
        _labelPhotos = StateObject(wrappedValue: AddFoodLabelPhotoAvailability(root: root))
        _recentsModel = StateObject(wrappedValue: AddFoodRecentsModel { [root] in await root.loadRecentFoods() })
    }

    private var recents: [FoodRecentRelogItem] { recentsModel.recents }

    var body: some View {
        AddFoodView(recents: recents, recentsLoading: !recentsModel.loaded, recentsFailed: recentsModel.failed, now: now, calendar: root.confirmationDayCalendar,
                    search: { submittedQuery = $0; showsSearch = true },
                    scanBarcode: { showsBarcode = true },
                    pasteOrDictate: { showsList = true },
                    nutritionLabel: { showsNutritionLabel = true },
                    nutritionLabelPhotos: labelPhotos.enabled,
                    favourites: { showsFavourites = true },
                    favouriteItems: favouriteItems.items,
                    favouritesLoading: !favouritesLoaded,
                    favouriteAmountIsServings: { [favouriteItems] in favouriteItems.amountIsServings($0) },
                    quickAdd: { quickAddRequest = $0 },
                    favouriteSaving: favouriteSaving,
                    favouriteStatesLoaded: favouriteSaving.hasStates(for: recents.compactMap(\.logItemVersionID)),
                    listImportNote: FoodLogText.listImportNote(entryDay: finish?.entryDay),
                    recipes: openRecipes,
                    relog: { recent in
                        if let model = try? root.model(relogging: recent.item.logItemID, entryDay: finish?.entryDay) {
                            confirmationModel = model; showsConfirmation = true
                        } else { relogFailed = true }
                    })
        .task { await reloadRecents() }
        .task { await reloadFavourites() }
        .task(id: recents.compactMap(\.logItemVersionID)) { await refreshFavouriteStates(recents.compactMap(\.logItemVersionID)) }
        .quickAdd(root: root, request: $quickAddRequest, finish: finish) { Task { await reloadFavourites() } }
        .alert("This food could not be opened", isPresented: $relogFailed) {
            Button("OK", role: .cancel) {}
        } message: { Text("Its saved source could not be verified. Search for it instead. Nothing was saved.") }
        .navigationDestination(isPresented: $showsSearch) {
            if let flow = GenericFoodSearchFlowView(root: root, initialQuery: submittedQuery ?? "", searchesOnAppear: true, finish: finish) {
                flow.id(submittedQuery)
            } else { ContentUnavailableView("Food search unavailable", systemImage: "exclamationmark.triangle") }
        }
        .navigationDestination(isPresented: $showsBarcode) { BarcodeFoodFlowView(root: root, finish: finish) }
        .navigationDestination(isPresented: $showsList) {
            if let flow = FoodListImportFlowView(root: root) { flow }
            else { ContentUnavailableView("Food list unavailable", systemImage: "exclamationmark.triangle") }
        }
        .navigationDestination(isPresented: $showsFavourites) { favouritesFlow }
        .navigationDestination(isPresented: $showsNutritionLabel) {
            NutritionLabelFlowView(root: root, finish: finish) {
                showsNutritionLabel = false; Task { await reloadRecents() }
            }
        }
        .navigationDestination(isPresented: $showsConfirmation) {
            if let confirmationModel {
                root.singleFoodConfirmation(confirmationModel) {
                    if !FoodEntryFinish.complete(finish, saved: confirmationModel.savedResult) {
                        showsConfirmation = false; Task { await reloadRecents() }
                    }
                }
            }
        }
    }

    private func reloadRecents() async {
        if await recentsModel.reload() { now = root.confirmationNow }
    }

    private func reloadFavourites() async {
        let token = favouritesGate.begin()
        let loaded = await root.loadQuickAddItems()
        guard favouritesGate.isCurrent(token), !Task.isCancelled else { return }
        favouriteItems = loaded; favouritesLoaded = true
    }

    /// Reads the shown rows' favourite states once per set of rows (a reappearance with the same
    /// rows reads nothing). A save begun during the read keeps its state (`readGeneration`).
    private func refreshFavouriteStates(_ ids: [LogItemVersionID]) async {
        guard !favouriteSaving.hasStates(for: ids) else { return }
        let generation = favouriteSaving.saveGeneration
        let matches = await root.loadActiveFavourites(matching: ids)
        guard !Task.isCancelled else { return }
        favouriteSaving.apply(ids, matches: matches, readGeneration: generation)
    }

    /// Favourites opened from Add food carries Add food's finish, so a favourite created there
    /// starts When on the Food Log day and Done finishes the Add food journey.
    var favouritesFlow: FavouritesFlowView { FavouritesFlowView(root: root, finish: finish, openRecipes: openRecipes) }
}

/// Paste nutrition label (#93): Label text, then the shared Confirm with one Log action. A hard
/// decline stays on the label text screen with the text kept. Leaving, or logging, clears the
/// text and the Developer tools lines; nothing is kept outside a logged entry's manifest.
struct PastedLabelFlowView: View {
    private let finish: FoodEntryFinish?
    private let root: FoodLedgerCompositionRoot
    /// Pops the flow after Log or Leave without saving when Add food carries no finish.
    private let close: () -> Void
    @StateObject private var model: PastedLabelTextViewModel
    @State private var confirmationModel: FoodConfirmationViewModel?
    @State private var sourceModel: PastedLabelSourceModel?
    @State private var showsConfirmation = false
    @State private var showsSearch = false
    @State private var showsBarcode = false

    /// `initialText` is pasted text from the Nutrition label screen (#454), byte for byte; empty
    /// for Type or paste text and for the photo screen's Paste nutrition label buttons.
    init(root: FoodLedgerCompositionRoot, finish: FoodEntryFinish? = nil, initialText: String = "", close: @escaping () -> Void) {
        self.root = root; self.finish = finish; self.close = close
        _model = StateObject(wrappedValue: root.pastedLabelTextModel(initialText: initialText))
    }

    var body: some View {
        PastedLabelTextView(model: model, openConfirm: open,
                            search: { model.leaveForAnotherRoute(); showsSearch = true },
                            scanBarcode: { model.leaveForAnotherRoute(); showsBarcode = true },
                            leave: close)
            .navigationDestination(isPresented: $showsConfirmation) {
                if let confirmationModel, let sourceModel {
                    root.pastedLabelConfirmation(confirmationModel, source: sourceModel,
                                                 editLabelText: { showsConfirmation = false }) {
                        guard let saved = confirmationModel.savedResult else { showsConfirmation = false; return }
                        model.dismissed()
                        if !FoodEntryFinish.complete(finish, saved: saved) { close() }
                    }
                    // Torn down while still pushed (Add food swiped away, or a finish that
                    // replaced the path): the flow has ended, so nothing is kept.
                    .onDisappear { model.confirmDisappeared(stillPushed: showsConfirmation) }
                    // Reader v3 8.4.9: Change on Confirm's basis line. Dismissing keeps the
                    // choice on Confirm; "I'm not sure" drops Confirm and keeps the text. A failed
                    // change is said once the sheet has gone (onDismiss), never dropped by it.
                    .sheet(item: Binding(get: { model.basisSheet.flatMap { $0.fromChange ? $0 : nil } },
                                         set: { if $0 == nil { model.basisSheetDismissed() } }),
                           onDismiss: { model.basisSheetDidDisappear() }) { _ in
                        PastedLabelBasisSheetView(model: model, open: open, closeConfirm: { showsConfirmation = false })
                    }
                    .alert(PastedLabelText.basisChangeFailed, isPresented: $model.basisChangeFailed) {
                        Button("OK", role: .cancel) {}
                    }
                }
            }
            .navigationDestination(isPresented: $showsSearch) {
                if let flow = GenericFoodSearchFlowView(root: root, finish: finish) { flow }
                else { ContentUnavailableView("Food search unavailable", systemImage: "exclamationmark.triangle") }
            }
            .navigationDestination(isPresented: $showsBarcode) { BarcodeFoodFlowView(root: root, finish: finish) }
            .onDisappear {
                // Covered by Confirm, search or barcode: still open. Otherwise it closed.
                model.labelScreenDisappeared(covered: showsConfirmation || showsSearch || showsBarcode)
            }
    }

    /// Opens Confirm for a reading. "Back to Confirm" reuses the Confirm it left, so the amount
    /// and time stay; a new reading starts a new Confirm.
    private func open(_ source: PastedLabelSourceModel) {
        guard let input = source.input else { return }
        if source === sourceModel, let existing = confirmationModel, existing.savedResult == nil {
            existing.replaceSourceInput(input)
        } else {
            confirmationModel = root.pastedLabelConfirmationModel(input, entryDay: finish?.entryDay)
        }
        // Pasted label Confirm v1 (#306): an editable reading asks fortification on Confirm.
        confirmationModel?.answersLabelFortification(for: source)
        sourceModel = source
        showsConfirmation = true
    }
}

struct OpenRouterFoodReviewFlowView: View {
    private let finish: FoodEntryFinish?
    private let savesFavourite: Bool
    private let root: FoodLedgerCompositionRoot
    @StateObject private var credentials: FoodWebDiscoveryViewModel
    @StateObject private var reviewModel: GenericFoodProposalReviewViewModel
    @State private var confirmationModel: FoodConfirmationViewModel?
    @State private var showsConfirmation = false
    init?(root: FoodLedgerCompositionRoot, initialQuery: String, finish: FoodEntryFinish? = nil, savesFavourite: Bool = false) {
        guard let model = try? root.proposalReviewModel(initialQuery: initialQuery) else { return nil }
        self.root = root
        self.finish = finish
        self.savesFavourite = savesFavourite
        _credentials = StateObject(wrappedValue: root.webDiscovery)
        _reviewModel = StateObject(wrappedValue: model)
    }
    var body: some View {
        GenericFoodProposalReviewView(model: reviewModel, credentials: credentials,
                                      recordDiagnostics: { [diagnostics = root.searchDiagnostics] in diagnostics.recordWebLookup($0) },
                                      openRouterSettings: { [root] in AnyView(root.openRouterSettingsScreen()) }) { input in
            confirmationModel = root.model(for: input, prefillSourceQuantity: false, savesFavourite: savesFavourite, entryDay: finish?.entryDay)
            showsConfirmation = true
        }
        .navigationDestination(isPresented: $showsConfirmation) {
            if let confirmationModel {
                root.singleFoodConfirmation(confirmationModel) {
                    if !FoodEntryFinish.complete(finish, saved: confirmationModel.savedResult) {
                        showsConfirmation = false
                    }
                }
            }
        }
        // The market is set in Settings. Re-read it whenever Web lookup appears, so a change made
        // there invalidates any open result (the view model cancels on a changed market).
        .onAppear { reviewModel.market = root.foodMarket.market }
        .foodLoggedBannerScreen(root.loggedBanner)
    }
}

struct LocalInventoryFlowView: View {
    private let root: FoodLedgerCompositionRoot
    @StateObject private var model: LocalInventoryViewModel
    @State private var showsFilePicker = false
    @State private var showsSearch = false
    @State private var query = ""
    @State private var evidence: [CaptureEvidence] = []

    init?(root: FoodLedgerCompositionRoot) {
        guard let model = try? root.inventoryModel() else { return nil }
        self.root = root
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        LocalInventoryView(model: model, chooseFile: { showsFilePicker = true }) { product in
            do {
                evidence = [try root.inventoryEvidence(product)]
                query = product.name
                showsSearch = true
            } catch { model.report(error) }
        }
        .fileImporter(isPresented: $showsFilePicker, allowedContentTypes: [.plainText, .pdf]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
                guard let size = values.fileSize, size > 0, size <= 5_000_000 else { throw InventoryDocumentError.tooLarge }
                let bytes = try Data(contentsOf: url)
                let isPDF = values.contentType?.conforms(to: .pdf) == true || url.pathExtension.lowercased() == "pdf"
                let document = try LocalInventoryDocumentExtractor().extract(bytes, format: isPDF ? .pdf : .text)
                model.importDocument(document, name: url.lastPathComponent)
            } catch let error as CocoaError where error.code == .userCancelled {
                // Cancelling file selection makes no change.
            } catch { model.report(error) }
        }
        .navigationDestination(isPresented: $showsSearch) {
            if let flow = GenericFoodSearchFlowView(root: root, additionalEvidence: evidence, initialQuery: query) {
                flow.id(evidence.map(\.evidenceID))
            }
        }
    }
}

struct InventoryBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data = Data()
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw InventoryStoreError.corruptStore }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct CommonFoodsFlowView: View {
    private let root: FoodLedgerCompositionRoot
    @StateObject private var model: LocalInventoryViewModel
    @State private var showsList = false
    init?(root: FoodLedgerCompositionRoot) {
        guard let model = try? root.inventoryModel() else { return nil }
        self.root = root; _model = StateObject(wrappedValue: model)
    }
    var body: some View {
        CommonFoodsView(model: model) { product in
            do {
                try root.foodListModel().addCommonFood(name: product.name, portion: product.usualPortion)
                showsList = true
            } catch { model.report(error) }
        }
        .navigationDestination(isPresented: $showsList) { if let view = FoodListImportFlowView(root: root) { view } }
    }
}

struct FoodReresolutionFlowView: View {
    @StateObject private var model: FoodReresolutionViewModel
    init?(root: FoodLedgerCompositionRoot) {
        guard let model = try? root.reresolutionModel() else { return nil }
        _model = StateObject(wrappedValue: model)
    }
    var body: some View { FoodReresolutionView(model: model) }
}

/// When the barcode route opens its scanner (#196 follow-up). The view drives every appearance
/// and scanner opening through this value, so tests replay the same sequence.
struct BarcodeFlowStart: Equatable {
    static let scanTitle = "Scan barcode"
    static let rescanTitle = "Scan again"
    private(set) var hasAppeared = false
    private(set) var hasOpenedScanner = false

    /// True only on the first appearance; returning from search or Confirm never reopens it.
    mutating func appear() -> Bool {
        defer { hasAppeared = true }
        return !hasAppeared
    }

    mutating func scannerOpened() { hasOpenedScanner = true }

    /// "Scan barcode" until a scanner has opened (an unsupported device never opens one).
    var buttonTitle: String { hasOpenedScanner ? Self.rescanTitle : Self.scanTitle }
}

struct BarcodeFoodFlowView: View {
    private let finish: FoodEntryFinish?
    private let savesFavourite: Bool
    private let root: FoodLedgerCompositionRoot
    @StateObject private var model: BarcodeCaptureViewModel
    @State private var offTask: Task<Void, Never>?
    @State private var offMessage: String?
    @State private var offIsLoading = false
    @State private var offGeneration = 0
    @State private var pendingOFFRoute: BarcodeFallbackRoute?
    @State private var showsOFFDisclosure = false
    @AppStorage("foodLedger.offBarcodeDisclosure.v1") private var hasSeenOFFDisclosure = false
    @State private var scanner: VisionKitBarcodeScanner?
    @State private var showsScanner = false
    @State private var start = BarcodeFlowStart()
    @State private var showsSearch = false
    @State private var showsConfirmation = false
    @State private var evidence: [CaptureEvidence] = []
    @State private var confirmationModel: FoodConfirmationViewModel?
    /// Add ingredient (recipes v1 phase 2): Confirm opens in ingredient mode.
    private let ingredient: RecipeIngredientTarget?

    init(root: FoodLedgerCompositionRoot, finish: FoodEntryFinish? = nil, savesFavourite: Bool = false, ingredient: RecipeIngredientTarget? = nil) {
        self.root = root
        self.ingredient = ingredient
        self.finish = finish
        self.savesFavourite = savesFavourite
        _model = StateObject(wrappedValue: root.barcodeModel())
    }

    var body: some View {
        Form {
            Section("Food barcode") {
                Text("Checks your saved foods first. On a miss, you can optionally look up the barcode on Open Food Facts or search generic foods.")
                Button(start.buttonTitle, action: startScan)
                    .disabled(showsScanner)
            }
            resultSection
        }
        .navigationTitle("Scan food barcode")
        // Opening the route starts the scanner (#196 follow-up): no extra tap. Camera permission
        // is still explained by the system prompt, and the text above stays for a rescan.
        .task {
            if start.appear() { startScan() }
        }
        .sheet(isPresented: $showsScanner, onDismiss: stopScanner) {
            if let scanner {
                NavigationStack {
                    VisionKitBarcodeScannerView(scanner: scanner)
                        .ignoresSafeArea(edges: .bottom)
                        .navigationTitle("Scan barcode")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { showsScanner = false; stopScanner() }
                            }
                        }
                        .task { await model.capture(using: scanner) }
                        .onDisappear { scanner.cancel(); model.cancel() }
                }
            }
        }
        .onChange(of: model.phase) { _, phase in
            if phase != .capturing { showsScanner = false }
        }
        .onDisappear { stopScanner(); cancelOFF() }
        .alert("Look up this barcode?", isPresented: $showsOFFDisclosure) {
            Button("Cancel", role: .cancel) { pendingOFFRoute = nil }
            Button("Send barcode and look up") {
                hasSeenOFFDisclosure = true
                if let route = pendingOFFRoute { startOFF(route) }
                pendingOFFRoute = nil
            }
        } message: {
            Text("The barcode will be sent to Open Food Facts. Your food history, quantities, photos and health data stay on this device. Returned community data needs your review. Selected source records retain attribution and licence notices in local records and exports.")
        }
        .navigationDestination(isPresented: $showsSearch) {
            if let view = GenericFoodSearchFlowView(root: root, additionalEvidence: evidence, finish: finish, savesFavourite: savesFavourite,
                                                    ingredient: ingredient) {
                view.id(evidence.map(\.evidenceID))
            }
        }
        .navigationDestination(isPresented: $showsConfirmation) {
            if let confirmationModel {
                if ingredient != nil {
                    FoodConfirmationView(model: confirmationModel) { showsConfirmation = false }
                } else {
                    root.singleFoodConfirmation(confirmationModel) {
                        if !FoodEntryFinish.complete(finish, saved: confirmationModel.savedResult) {
                            showsConfirmation = false
                        }
                    }
                }
            }
        }
        .foodLoggedBannerScreen(root.loggedBanner)
    }

    /// Confirm for a barcode result: ingredient mode when adding to a recipe, otherwise Log.
    private func confirmation(for input: PopulatedFoodConfirmation) -> FoodConfirmationViewModel {
        if let ingredient { return root.ingredientModel(for: input, add: ingredient.add) }
        return root.model(for: input, savesFavourite: savesFavourite, entryDay: finish?.entryDay, saveEstimate: root.saveEstimate)
    }

    @ViewBuilder
    private var resultSection: some View {
        switch model.phase {
        case .idle, .capturing:
            EmptyView()
        case .failed:
            Section("Scan could not finish") {
                Text("Try scanning again or use food search. Nothing was saved.")
                Button("Use generic search") { openSearch(evidence: []) }
            }
        case let .result(.permissionGuidance(guidance)):
            Section {
                BarcodePermissionGuidanceView(guidance: guidance) { openSearch(evidence: []) }
            }
        case let .result(.fallback(route)):
            Section {
                BarcodeFallbackGuidanceView(route: route) { openSearch(evidence: [$0]) }
                if case .gtin = route.identity {
                    Text("Optional online lookup sends this barcode to Open Food Facts.").font(.caption)
                    if offIsLoading {
                        ProgressView("Looking up product")
                        Button("Cancel lookup") { cancelOFF() }
                    } else {
                        Button("Look up on Open Food Facts") {
                            if hasSeenOFFDisclosure { startOFF(route) }
                            else { pendingOFFRoute = route; showsOFFDisclosure = true }
                        }
                    }
                    if let offMessage { Text(offMessage).font(.caption) }
                    Link("Open Food Facts · data licence", destination: URL(string: "https://openfoodfacts.github.io/openfoodfacts-server/api/tutorials/license-be-on-the-legal-side/")!)
                        .font(.caption)
                }
            }
        case let .result(.confirmation(route)):
            Section("Saved food found") {
                Text(route.confirmation.candidates[0].name.value)
                Button("Review and confirm") {
                    confirmationModel = confirmation(for: route.confirmation)
                    showsConfirmation = true
                }
            }
        }
    }

    private func startScan() {
        cancelOFF()
        offMessage = nil
        guard let next = VisionKitBarcodeScanner.makeIfSupported() else {
            model.showUnavailable()
            return
        }
        scanner = next
        start.scannerOpened()
        showsScanner = true
    }

    private func cancelOFF() {
        offGeneration += 1
        offTask?.cancel(); offTask = nil; offIsLoading = false
    }

    private func startOFF(_ route: BarcodeFallbackRoute) {
        cancelOFF()
        let generation = offGeneration
        offMessage = nil; offIsLoading = true
        offTask = Task { @MainActor in
            defer { if generation == offGeneration { offIsLoading = false; offTask = nil } }
            do {
                let outcome = try await root.lookupOFF(route)
                guard !Task.isCancelled, generation == offGeneration else { return }
                switch outcome {
                case let .candidate(confirmation):
                    confirmationModel = self.confirmation(for: confirmation)
                    showsConfirmation = true
                case .notFound: offMessage = "No product found. Your barcode is retained; you can use generic search."
                case .insufficientData: offMessage = "The product has insufficient nutrition or an ambiguous basis. Use generic search; nothing was selected or saved."
                }
            } catch is CancellationError { }
            catch OFFLookupError.rateLimited {
                if generation == offGeneration { offMessage = "Lookup is rate-limited. Wait before trying again, or use generic search." }
            } catch {
                if !Task.isCancelled, generation == offGeneration { offMessage = "Open Food Facts is unavailable. Your barcode is retained; use generic search or try again later." }
            }
        }
    }

    private func openSearch(evidence: [CaptureEvidence]) {
        self.evidence = evidence
        showsSearch = true
    }

    private func stopScanner() {
        scanner?.cancel()
        scanner = nil
        model.cancel()
    }
}

/// Favourites (#198). Creating a favourite opens Food search, Barcode or Web lookup with "Save as
/// favourite" preset; after Log the journey returns here, or, when Favourites was opened from Add
/// food, finishes the Add food journey with Add food's day like its other routes.
struct FavouritesFlowView: View {
    private let root: FoodLedgerCompositionRoot
    /// Add food's finish (with its Food Log day), or nil when opened from Home or Settings.
    private let finish: FoodEntryFinish?
    @StateObject private var model: FavouritesViewModel
    @State private var showsSearch = false
    @State private var showsBarcode = false
    @State private var showsWebLookup = false
    @State private var showsLogged = false
    /// The Recipes link (recipes v1 phase 2); nil hides it, as in every Release build.
    private let openRecipes: (() -> Void)?

    init(root: FoodLedgerCompositionRoot, finish: FoodEntryFinish? = nil, openRecipes: (() -> Void)? = nil) {
        self.root = root
        self.finish = finish
        self.openRecipes = openRecipes
        _model = StateObject(wrappedValue: root.favouritesModel())
    }

    var body: some View {
        FavouritesView(model: model, createFromLogged: { showsLogged = true }, createFromSearch: { showsSearch = true },
                       createFromBarcode: { showsBarcode = true }, createFromWebLookup: { showsWebLookup = true }, recipes: openRecipes)
        .navigationDestination(isPresented: $showsLogged) { FavouriteFromLoggedFlowView(root: root) }
        .onChange(of: showsLogged) { _, shown in if !shown { model.reload() } }
        .navigationDestination(isPresented: $showsSearch) {
            if let flow = GenericFoodSearchFlowView(root: root, finish: createFinish, savesFavourite: true) { flow }
            else { ContentUnavailableView("Food search unavailable", systemImage: "exclamationmark.triangle") }
        }
        .navigationDestination(isPresented: $showsBarcode) { BarcodeFoodFlowView(root: root, finish: createFinish, savesFavourite: true) }
        .navigationDestination(isPresented: $showsWebLookup) {
            if let flow = OpenRouterFoodReviewFlowView(root: root, initialQuery: "", finish: createFinish, savesFavourite: true) { flow }
            else { ContentUnavailableView("Web lookup unavailable", systemImage: "exclamationmark.triangle") }
        }
        .foodLoggedBannerScreen(root.loggedBanner)
    }

    /// The finish the create routes carry: Add food's when opened from there, otherwise one that
    /// returns here and logs for now.
    var createFinish: FoodEntryFinish { finish ?? returnHere }

    /// After Log (and the favourite) the create journey returns to Favourites.
    private var returnHere: FoodEntryFinish {
        FoodEntryFinish { _ in
            showsSearch = false; showsBarcode = false; showsWebLookup = false
            model.reload()
        }
    }
}

/// "From what you’ve logged" (owner decision A): recent foods with Save as favourite. Reading the
/// list writes nothing; each save pins that food's current logged version.
struct FavouriteFromLoggedFlowView: View {
    private let root: FoodLedgerCompositionRoot
    @StateObject private var saving: FavouriteSaveModel
    @State private var content: FavouriteFromLoggedView.Content = .loading

    init(root: FoodLedgerCompositionRoot) {
        self.root = root
        _saving = StateObject(wrappedValue: root.favouriteSaveModel())
    }

    var body: some View {
        FavouriteFromLoggedView(content: content, now: root.confirmationNow, calendar: root.confirmationDayCalendar,
                                model: saving, retry: load)
            .onAppear(perform: load)
    }

    private func load() {
        do {
            let items = try root.loggedFoods()
            saving.refresh(items.compactMap(\.logItemVersionID))
            content = .items(items)
        } catch {
            content = .failed
        }
    }
}

/// Presents quick add for a requested item (#198): the one-step sheet when `QuickAddPolicy` allows
/// it, otherwise the full Confirm. Requesting writes nothing; only Log saves.
struct QuickAddPresenter: ViewModifier {
    let root: FoodLedgerCompositionRoot
    @Binding var request: QuickAddItem?
    let finish: FoodEntryFinish?
    let logged: () -> Void
    @State private var sheetModel: QuickAddSheetModel?
    @State private var confirmModel: FoodConfirmationViewModel?
    @State private var showsConfirm = false
    @State private var pendingEdit: FoodConfirmationState?
    @State private var unverifiable = false

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, item in
                guard let item else { return }
                request = nil
                open(item)
            }
            .sheet(item: $sheetModel, onDismiss: {
                if let state = pendingEdit { pendingEdit = nil; openConfirm(state) }
            }) { model in
                NavigationStack {
                    QuickAddSheet(model: model, edit: {
                        guard let state = model.editState else { return }
                        pendingEdit = state; sheetModel = nil
                    }, close: { sheetModel = nil })
                }
                .presentationDetents([.medium, .large])
            }
            .navigationDestination(isPresented: $showsConfirm) {
                if let confirmModel {
                    root.singleFoodConfirmation(confirmModel) {
                        if !FoodEntryFinish.complete(finish, saved: confirmModel.savedResult) {
                            showsConfirm = false
                            if confirmModel.savedResult != nil { logged() }
                        }
                    }
                }
            }
            .alert(QuickAddText.unverifiable, isPresented: $unverifiable) {
                Button("OK", role: .cancel) {}
            } message: { Text("Its saved source could not be verified. Remove it from Favourites and create it again from a search. Nothing was saved.") }
    }

    private func open(_ item: QuickAddItem) {
        guard let preparation = try? root.quickAddPreparation(item) else { unverifiable = true; return }
        switch preparation.eligibility {
        case .sheet:
            let model = root.quickAddSheetModel(preparation, entryDay: finish?.entryDay)
            model.onLogged = root.quickAddLogged(QuickAddPresenter.completion(
                dismiss: { sheetModel = nil }, finish: finish, logged: logged,
                notice: { [weak model] in model?.loggedNotice },
                show: { [banner = root.loggedBanner] in banner.show($0) }
            ))
            sheetModel = model
        case .confirm: openConfirm(preparation.state, entryDay: finish?.entryDay, labelEstimateNotCarried: preparation.labelEstimateNotCarried)
        }
    }

    /// After the one successful Log: dismiss the sheet, then end the Add food journey through its
    /// single post-save exit or, elsewhere, reload the host; then show the banner there.
    static func completion(dismiss: @escaping () -> Void, finish: FoodEntryFinish?,
                           logged: @escaping () -> Void,
                           notice: @escaping () -> FoodLoggedNotice? = { nil },
                           show: ((FoodLoggedNotice) -> Void)? = nil) -> (StoredFoodConfirmation) -> Void {
        { saved in
            dismiss()
            if !FoodEntryFinish.complete(finish, saved: saved) { logged() }
            if let show, let notice = notice() { show(notice) }
        }
    }

    private func openConfirm(_ state: FoodConfirmationState, entryDay: String? = nil, labelEstimateNotCarried: Bool = false) {
        confirmModel = root.model(quickAdd: state, entryDay: entryDay, labelEstimateNotCarried: labelEstimateNotCarried)
        showsConfirm = true
    }
}

extension View {
    func quickAdd(root: FoodLedgerCompositionRoot, request: Binding<QuickAddItem?>, finish: FoodEntryFinish? = nil,
                  logged: @escaping () -> Void) -> some View {
        modifier(QuickAddPresenter(root: root, request: request, finish: finish, logged: logged))
    }
}

// MARK: Label photo (#316, docs/label-photo-ai-prefill-v1.md L4)

/// The label photo route's mode (17.22, as amended by docs/openrouter-single-consent-v1-amendment.md
/// O1-D3). Off by default. In a Release build only Settings › OpenRouter and a saved OpenRouter key
/// turn on the live route. In a Debug build the launch argument `-LabelPhotoRoute <scenario>` selects
/// the scripted fake transport (no network) and `-LabelPhotoRoute live` the live transport (17.21),
/// whatever the switch; with the switch off either shows the blocked row and the gate refuses.
enum LabelPhotoRouteMode: Equatable {
    case off
    case fake(ScriptedLabelPhotoTransport.Scenario)
    case live

    static let launchArgumentKey = "LabelPhotoRoute"
    static let liveArgument = "live"

    /// The whole decision, pure (17.22 matrix). A Release build ignores every launch argument, so it
    /// is either off or live and never reaches a scripted scenario.
    static func resolve(launchArgument: String?, consentOn: Bool, keySaved: Bool, debugBuild: Bool) -> LabelPhotoRouteMode {
        if debugBuild, let raw = launchArgument {
            if raw == liveArgument { return .live }
            guard let scenario = ScriptedLabelPhotoTransport.Scenario(rawValue: raw) else { return .off }
            return .fake(scenario)
        }
        return consentOn && keySaved ? .live : .off
    }

    static func from(_ defaults: UserDefaults, consentOn: Bool, keySaved: Bool) -> LabelPhotoRouteMode {
        #if DEBUG
        let debugBuild = true
        #else
        let debugBuild = false
        #endif
        return resolve(launchArgument: defaults.string(forKey: launchArgumentKey), consentOn: consentOn,
                       keySaved: keySaved, debugBuild: debugBuild)
    }
}

/// A key store for the fake route: a syntactically valid placeholder that never leaves the device
/// (the scripted transport sends nothing). `-LabelPhotoKey missing` removes it.
struct LabelPhotoFakeKeys: FoodWebKeyStoring {
    let present: Bool
    func load() throws -> String? { present ? "sk-or-v1-scripted-placeholder-0000000000" : nil }
    func save(_ key: String) throws {}
    func delete() throws {}
}

/// One read session per spend ledger per process (#326 re-check): every scene and every Label
/// photo screen shares it, so taps are serialised by the session's in-flight guard as well as by
/// the ledger's atomic update.
@MainActor
enum LabelPhotoSessions {
    private static var flows: [String: LabelPhotoReadFlow] = [:]

    static func flow(ledgerURL: URL, make: () throws -> LabelPhotoReadFlow) rethrows -> LabelPhotoReadFlow {
        if let existing = flows[ledgerURL.path] { return existing }
        let flow = try make()
        flows[ledgerURL.path] = flow
        return flow
    }

    static var count: Int { flows.count }
}

extension FoodLedgerCompositionRoot {
    /// Resolved from Settings › OpenRouter, the saved key (the shared web lookup model, never a fresh
    /// Keychain read) and the build. Callers that build a flow resolve it once and pass it on (O1-D3).
    @MainActor var labelPhotoMode: LabelPhotoRouteMode {
        LabelPhotoRouteMode.from(userDefaults, consentOn: openRouterConsent.isOn, keySaved: webDiscovery.hasSavedKey)
    }
    @MainActor var labelPhotoEnabled: Bool { labelPhotoMode != .off }

    /// Called by the app when protected data becomes available or the app returns to the
    /// foreground: a saved key that could not be read at launch (for example before first unlock)
    /// is read again, so Web lookup and the label photo route follow it (#493). Reads only; it
    /// never validates or sends the key.
    @MainActor func recheckSavedKeys() { webDiscovery.recheckSavedKey() }

    /// The spend ledger for the enabled route: the live route keeps its own, so scripted reads
    /// never count against, or reset, the real allowance.
    @MainActor var labelPhotoActiveSpendLedgerURL: URL { labelPhotoSpendLedgerURL(for: labelPhotoMode) }

    func labelPhotoSpendLedgerURL(for mode: LabelPhotoRouteMode) -> URL {
        mode == .live ? labelPhotoLiveSpendLedgerURL : labelPhotoSpendLedgerURL
    }

    /// Connectivity for the live route, one monitor per process. It only observes the path.
    @MainActor static let labelPhotoConnectivity = NWPathConnectivityStatus()

    /// The read flow for the enabled route, shared per process, or nil when the route is off.
    @MainActor
    func labelPhotoFlow() -> LabelPhotoReadFlow? { labelPhotoFlow(mode: labelPhotoMode) }

    @MainActor
    func labelPhotoFlow(mode: LabelPhotoRouteMode) -> LabelPhotoReadFlow? {
        let transport: any LabelPhotoHTTPTransporting
        let keys: any FoodWebKeyStoring
        switch mode {
        case .off: return nil
        case let .fake(scenario):
            transport = ScriptedLabelPhotoTransport(scenario: scenario)
            keys = LabelPhotoFakeKeys(present: userDefaults.string(forKey: "LabelPhotoKey") != "missing")
        case .live:
            transport = OpenRouterTransport()
            keys = openRouterKeys
        }
        // The live endpoint prices internal reasoning at the completion rate (catalogue, 26 October
        // 2026), so W includes the reasoning limit (17.21).
        let reasoningBilledSeparately = mode == .live
        let clock = confirmationClock, calendar = confirmationCalendar, ledgerURL = labelPhotoSpendLedgerURL(for: mode)
        let consent = openRouterConsent
        return try? LabelPhotoSessions.flow(ledgerURL: ledgerURL) {
            // The scripted flow's gate is the same preference: with the switch off it reads nothing (O1.2).
            let attempt = OpenRouterLabelPhotoAttempt(egress: consent, transport: transport, keys: keys, request: try OpenRouterLabelPhotoRequest())
            // The Japanese label read (J3): the same current route, transport, key and gate, with the
            // Japan instruction and schema (E2 as amended), in the same session and allowance.
            let japanAttempt = OpenRouterLabelPhotoAttempt(egress: consent, transport: transport, keys: keys,
                                                           request: try OpenRouterLabelPhotoRequest(format: .japan))
            // The UK English read (docs/label-photo-ai-uk-v1.md U3): the same route, transport, key and gate,
            // with the UK instruction and schema (E2 as amended), in the same session, allowance and day record.
            let ukAttempt = OpenRouterLabelPhotoAttempt(egress: consent, transport: transport, keys: keys,
                                                        request: try OpenRouterLabelPhotoRequest(format: .uk))
            let session = LabelPhotoReadSession(egress: consent,
                checker: OpenRouterLabelRouteChecker(egress: consent, transport: transport, clock: clock, reasoningBilledSeparately: reasoningBilledSeparately),
                attempter: attempt,
                ledger: FileLabelPhotoSpendLedger(url: ledgerURL), keys: keys, clock: clock, calendar: calendar,
                sleeper: TaskLabelPhotoSleeper(), jitter: { Double.random(in: 0...1) }, tapIDs: { UUID().uuidString },
                reasoningBilledSeparately: reasoningBilledSeparately, japanAttempter: japanAttempt, ukAttempter: ukAttempt)
            return LabelPhotoReadFlow(preparer: ImageIOLabelImagePreparer(), session: session,
                interpreter: LabelPhotoComponents.interpreter(), locator: VisionLabelValueLocator(), builder: labelPhotoBuilder,
                japanLocator: VisionLabelValueLocator.japan, japanBuilder: labelPhotoJapanBuilder,
                ukLocator: VisionLabelValueLocator.uk, ukBuilder: labelPhotoUKBuilder)
        }
    }

    var labelPhotoBuilder: LabelPhotoConfirmation {
        // The same adapter computes a switched column's conversions (#502 P3, column choice 16.1).
        LabelPhotoConfirmation(clock: confirmationClock, encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester(),
                               conversions: NutritionLabelConversionChecker(), columnConversions: NutritionLabelConversionChecker())
    }

    /// The Japanese label photo Confirm builder (J3): the conversion checker and the frozen
    /// `salt_to_sodium_v1` behind the salt port (J1, J7).
    var labelPhotoJapanBuilder: LabelPhotoJapanConfirmation {
        LabelPhotoJapanConfirmation(clock: confirmationClock, encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester(),
                                    conversions: NutritionLabelConversionChecker(), saltConverter: LabelPhotoComponents.japanSaltConverter(),
                                    columnConversions: NutritionLabelConversionChecker(), replay: LabelPhotoComponents.japanReplay())
    }

    /// The UK English label photo Confirm builder (docs/label-photo-ai-uk-v1.md U3): the conversion checker,
    /// the frozen `salt_to_sodium_v1` behind the salt port (exactly the UK legal factor, section 4) and the
    /// column converter for a switch between as-sold columns (U4).
    var labelPhotoUKBuilder: LabelPhotoUKConfirmation {
        LabelPhotoUKConfirmation(clock: confirmationClock, encoder: FoundationCanonicalJSONEncoder(), digester: SHA256Digester(),
                                 conversions: NutritionLabelConversionChecker(), saltConverter: LabelPhotoComponents.ukSaltConverter(),
                                 columnConversions: NutritionLabelConversionChecker())
    }

    /// The Label photo screen's model, or nil when the route is off.
    @MainActor
    func labelPhotoScreenModel(locale: Locale = .current) -> LabelPhotoScreenModel? {
        let mode = labelPhotoMode
        guard let flow = labelPhotoFlow(mode: mode) else { return nil }
        let defaults = userDefaults, builder = labelPhotoBuilder, japanBuilder = labelPhotoJapanBuilder, ukBuilder = labelPhotoUKBuilder, ids = ids
        let label = labelPhotoLabelPreference
        let identifier = locale.identifier.isEmpty ? "und" : locale.identifier
        let keyArgument = defaults.string(forKey: "LabelPhotoKey")
        let live = mode == .live, credentials = webDiscovery, consent = openRouterConsent
        let connectivity = Self.labelPhotoConnectivity
        // The key state comes from the mode's own source: the `-LabelPhotoKey` argument in a scripted
        // mode, the shared key model live; never a fresh Keychain read (O1.2). A scripted `unvalidated`
        // key validates on first use with the scripted check, which always passes and sends nothing
        // (docs/openrouter-key-first-use-v1-amendment.md K1.6).
        let scriptedCheck = ScriptedLabelPhotoKeyCheck()
        let keyState: () -> LabelPhotoScreenModel.KeyState = {
            if live {
                // The shared key model's journey state: a key whose removal failed reads as missing (K1.5).
                switch credentials.keyState {
                case .valid: return .valid
                case .notValidated: return .notValidated
                case .missing: return .missing
                }
            }
            if keyArgument == "missing" { return .missing }
            return keyArgument == "unvalidated" && !scriptedCheck.passed ? .notValidated : .valid
        }
        return LabelPhotoScreenModel(environment: .init(
            prepare: { flow.prepare($0, crop: $1) },
            read: { image, format, progress in
                // Switch off gives the switch-off row; a removed key with the switch on the no-key row.
                // A not-validated key passes: the screen validates it first (K1.2) before this runs.
                if let refusal = Self.labelPhotoReadRefusal(consentOn: consent.permits(.labelPhotoRead), keyState: keyState().openRouter) {
                    return .failed(refusal)
                }
                return await flow.read(image, format: format, progress: progress)
            },
            status: { await flow.status() },
            keyState: keyState,
            isOnline: { live ? connectivity.isOnline : !defaults.bool(forKey: "LabelPhotoOffline") },
            consentOn: { consent.permits(.labelPhotoRead) },
            ensureKey: {
                if live { return await credentials.ensureValidatedKey() }
                guard consent.permits(.keyValidation) else { return .notPermitted }
                scriptedCheck.passed = true
                return .ready
            },
            makeConfirm: { review, image, details in
                try LabelPhotoSourceModel(review: review, imageBytes: image.bytes, details: details, builder: builder,
                    imageEvidenceID: ids.makeID(EvidenceTag.self), manifestEvidenceID: ids.makeID(EvidenceTag.self),
                    locale: LedgerText(identifier))
            },
            makeJapanConfirm: { review, image, details in
                try LabelPhotoSourceModel(japanReview: review, imageBytes: image.bytes, details: details, builder: japanBuilder,
                    imageEvidenceID: ids.makeID(EvidenceTag.self), manifestEvidenceID: ids.makeID(EvidenceTag.self),
                    locale: LedgerText(identifier))
            },
            makeUKConfirm: { review, image, details in
                try LabelPhotoSourceModel(ukReview: review, imageBytes: image.bytes, details: details, builder: ukBuilder,
                    imageEvidenceID: ids.makeID(EvidenceTag.self), manifestEvidenceID: ids.makeID(EvidenceTag.self),
                    locale: LedgerText(identifier))
            },
            labelFormat: { label.format },
            setLabelFormat: { label.format = $0 }))
    }

    /// The read closure's decision (O1.2), pure: switch off refuses as `.notPermitted`, a missing key
    /// as `.keyMissing`; a not-validated key passes (the screen's first-use check runs before the read).
    nonisolated static func labelPhotoReadRefusal(consentOn: Bool, keyState: OpenRouterKeyState) -> LabelImageReadingFailure? {
        switch OpenRouterAccess.blockedReason(consentOn: consentOn, keyState: keyState) {
        case .switchOff: .notPermitted
        case .noKey: .keyMissing
        case .keyNotValidated, nil: nil
        }
    }

    /// The scripted label photo key's first-use check for this screen (K1.6): nothing is sent.
    @MainActor final class ScriptedLabelPhotoKeyCheck {
        var passed = false
    }

    /// Settings › OpenRouter (O1.1, CE1 section 8). The label reads and Confirm suggestions rows show
    /// only while the switch is on and a key is saved, and read their day records directly: no session,
    /// no flow, nothing sent (O1-D1). The suggestions row and Clear suggestions cache act on the active
    /// mode's day record and cache only (phase gate section 6).
    @MainActor
    func openRouterSettingsSection() -> SettingsSection {
        let consent = openRouterConsent, credentials = webDiscovery, ledgerURL = labelPhotoLiveSpendLedgerURL
        let clock = confirmationClock, calendar = confirmationCalendar, enrichment = confirmEnrichment
        return OpenRouterSettingsContribution.section(consent: consent, enrichment: confirmEnrichmentPreference, webLookup: webDiscovery,
            readsVisible: { consent.isOn && credentials.keyState != .missing },
            labelReads: {
                OpenRouterSettingsContribution.readsDetail(FileLabelPhotoSpendLedger(url: ledgerURL).load(),
                                                           today: LabelPhotoSpendPolicy.dayKey(clock.now(), calendar: calendar))
            },
            suggestionsToday: {
                guard let enrichment else { return OpenRouterSettingsContribution.notAvailable }
                return OpenRouterSettingsContribution.suggestionsDetail(
                    enrichment.ledger.read(), today: ConfirmEnrichmentSpendPolicy.dayKey(clock.now(), timeZone: calendar.timeZone))
            },
            clearSuggestions: { enrichment?.cache.clear() })
    }

    /// Settings › OpenRouter as its own screen, opened by a journey's blocked row (O1.4).
    @MainActor
    func openRouterSettingsScreen() -> some View {
        let credentials = webDiscovery
        return OpenRouterSettingsScreen(section: openRouterSettingsSection()) { route in
            switch route {
            case .webLookupKey:
                AnyView(OpenRouterFoodKeyView(model: credentials, showsDone: false,
                    openRouterPolicy: { AnyView(PrivacyPolicyView(anchor: PrivacyPolicySections.openRouterHeading)) }))
            default:
                AnyView(PrivacyPolicyView(anchor: PrivacyPolicySections.openRouterHeading))
            }
        }
    }

    /// Confirm for a label photo: the same Confirm and Log as every route. Log goes through the
    /// atomic photo save (17.3), and only once every attention item is resolved.
    @MainActor
    func labelPhotoConfirmationModel(_ source: LabelPhotoSourceModel, entryDay: String?) -> FoodConfirmationViewModel {
        let confirmations = confirmations, store = store, ids = ids
        let model = model(for: source.input, prefillSourceQuantity: false, entryDay: entryDay, saveEstimate: { [weak source] state, estimate in
            guard let source, source.canLog, state.input == source.input else { throw FoodConfirmationSaveError.invalidPastedLabelSource }
            return try confirmations.saveLabelPhoto(state, imageBytes: source.imageBytes, attachmentStore: store,
                                                     operationID: ids.makeID(OperationTag.self), estimate: estimate)
        }) { [weak source] state in
            // Only the source's own verified input is logged: never a preview, and never an input
            // that no longer matches the source (invariant review of #327).
            guard let source, source.canLog, state.input == source.input else { throw FoodConfirmationSaveError.invalidPastedLabelSource }
            return try confirmations.saveLabelPhoto(state, imageBytes: source.imageBytes, attachmentStore: store,
                                                     operationID: ids.makeID(OperationTag.self))
        }
        model.answersLabelFortification(for: source)
        model.sourceBlocker = source.blocker
        source.onInputChange = { [weak model] input in model?.replaceSourceInput(input) }
        source.onBlockerChange = { [weak model] blocker in model?.sourceBlocker = blocker }
        // Developer tools: the current column switch line (#502 P3, test 9); a new photo Confirm starts clear.
        searchDiagnostics.recordLabelPhoto([])
        source.recordDiagnostics = { [diagnostics = searchDiagnostics] lines in diagnostics.recordLabelPhoto(lines) }
        return model
    }

    /// A logged label photo's bytes from the attachments directory, or nil when it is not on this
    /// device (for example after restoring an archive, which omits raw attachments).
    func labelPhotoBytes(_ descriptor: AttachmentDescriptor) -> Data? {
        let url = attachmentsRoot.appendingPathComponent(descriptor.relativePath.value).standardizedFileURL
        guard url.path.hasPrefix(attachmentsRoot.standardizedFileURL.path + "/") else { return nil }
        return FileManager.default.contents(atPath: url.path)
    }

    /// The fake route's photo source yields the rendered synthetic label (17.19) for the Label chosen
    /// now: the Japanese one (J3), the UK English one (UK U3, test 12; drawn by the app, never an Open
    /// Food Facts image) or the Taiwan one. The live route uses only the real camera and photo library.
    @MainActor var labelPhotoSample: Data? {
        guard case .fake = labelPhotoMode else { return nil }
        switch labelPhotoLabelPreference.format {
        case .japan:
            // `-LabelPhotoRoute answer-ranges` shows the Japanese label printing ranges (ranges contract section 11).
            let lines = labelPhotoMode == .fake(.answerRanges) ? LabelPhotoSyntheticJapaneseRangedLabel.lines : LabelPhotoSyntheticJapaneseLabel.lines
            return LabelPhotoSyntheticRenderer.jpeg(lines: lines, fontName: LabelPhotoSyntheticRenderer.japaneseFont)
        case .uk:
            return LabelPhotoSyntheticRenderer.jpeg(lines: LabelPhotoSyntheticUKLabel.lines, fontName: LabelPhotoSyntheticRenderer.ukFont,
                                                    layout: LabelPhotoSyntheticRenderer.ukLayout)
        case .taiwan:
            return LabelPhotoSyntheticRenderer.jpeg(lines: LabelPhotoSyntheticLabel.lines)
        }
    }
}

/// `FoodLabelPhotoUI`'s views behind presentation's factory port (17.2).
struct AppLabelPhotoViews: LabelPhotoViewFactory {
    /// The fake route's sample photo, asked each time the buttons are drawn so it follows the
    /// Label choice (UK U1); nil on the live route.
    let sample: @MainActor () -> Data?

    @MainActor init(root: FoodLedgerCompositionRoot) {
        sample = { [weak root] in root?.labelPhotoSample }
    }

    func sourceButtons(photo: @escaping (Data) -> Void, cameraDenied: @escaping () -> Void) -> AnyView {
        AnyView(LabelPhotoSourceButtons(photo: photo, cameraDenied: cameraDenied, sample: MainActor.assumeIsolated { sample() }))
    }

    func crop(photo: Data, initial: LabelCropRect, use: @escaping (LabelCropRect) -> Void, cancel: @escaping () -> Void) -> AnyView {
        AnyView(LabelPhotoCropView(photo: photo, initial: initial, use: use, cancel: cancel))
    }

    func preparedPhoto(_ bytes: Data) -> AnyView {
        AnyView(LabelPhotoPreview(photo: bytes))
    }

    func pane(_ bytes: Data, focus: LabelPhotoFocus?, fullScreen: @escaping () -> Void) -> AnyView {
        AnyView(LabelPhotoPane(photo: bytes, highlight: Self.highlight(focus), fullScreen: fullScreen))
    }

    func fullScreenPane(_ bytes: Data, focus: LabelPhotoFocus?, done: @escaping () -> Void) -> AnyView {
        AnyView(LabelPhotoFullScreenPane(photo: bytes, highlight: Self.highlight(focus), done: done))
    }

    static func highlight(_ focus: LabelPhotoFocus?) -> LabelPhotoPane.Highlight? {
        guard let focus else { return nil }
        let rect = focus.region.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        return LabelPhotoPane.Highlight(rect: rect, caption: focus.caption, request: focus.request)
    }
}

/// The label photo route (#316), reached from the Nutrition label screen (#454): Label photo, then
/// the shared Confirm with one Log action. Leaving, or logging, drops the photo from memory; it is
/// kept only with a logged entry (E15).
struct LabelPhotoFlowView: View {
    private let root: FoodLedgerCompositionRoot
    private let finish: FoodEntryFinish?
    private let close: () -> Void
    private let views: AppLabelPhotoViews
    /// The entry visit's one-shot photo (pasted or chosen on the Nutrition label screen).
    private let pending: LabelPhotoPendingInput
    @ObservedObject private var model: LabelPhotoScreenModel
    @State private var confirmationModel: FoodConfirmationViewModel?
    @State private var showsConfirmation = false
    @State private var showsPaste = false
    @State private var showsSearch = false
    @State private var showsKeySettings = false
    @Environment(\.openURL) private var openURL

    /// `model` is the entry visit's one `LabelPhotoScreenModel` (docs/nutrition-label-entry-v1.md
    /// 3.5), injected so a pasted image and a chosen photo share it; this view never builds its own.
    @MainActor
    init(root: FoodLedgerCompositionRoot, model: LabelPhotoScreenModel, pending: LabelPhotoPendingInput, finish: FoodEntryFinish?,
         close: @escaping () -> Void) {
        self.root = root; self.finish = finish; self.close = close; self.pending = pending
        views = AppLabelPhotoViews(root: root)
        _model = ObservedObject(wrappedValue: model)
    }

    var body: some View {
        LabelPhotoScreenView(model: model, views: views,
                             openSettings: { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } },
                             openRouterSettings: { showsKeySettings = true },
                             pasteLabel: { showsPaste = true }, searchFoods: { showsSearch = true }, leave: close)
            // The pending photo is consumed once, after the screen has appeared, so the crop cover
            // is presented once, from the screen it is attached to (3.5). A return from Confirm
            // finds nothing pending.
            .onAppear { pending.consume(into: model) }
            .onChange(of: showsConfirmation) { _, shown in
                if !shown { Task { await model.returnedFromConfirm() } }
            }
            .onChange(of: model.confirmSource.map(ObjectIdentifier.init)) { _, _ in
                guard let source = model.confirmSource else { return }
                confirmationModel = root.labelPhotoConfirmationModel(source, entryDay: finish?.entryDay)
                showsConfirmation = true
            }
            .navigationDestination(isPresented: $showsConfirmation) {
                if let confirmationModel, let source = model.confirmSource {
                    FoodConfirmationView(model: confirmationModel, labelPhoto: source, labelPhotoViews: views,
                                         retakePhoto: { showsConfirmation = false; model.retake() },
                                         logged: { [banner = root.loggedBanner] in banner.show($0) }) {
                        guard let saved = confirmationModel.savedResult else { showsConfirmation = false; return }
                        model.leave()
                        if !FoodEntryFinish.complete(finish, saved: saved) { close() }
                    }
                }
            }
            .navigationDestination(isPresented: $showsPaste) { PastedLabelFlowView(root: root, finish: finish) { showsPaste = false } }
            .navigationDestination(isPresented: $showsKeySettings) { root.openRouterSettingsScreen() }
            .navigationDestination(isPresented: $showsSearch) {
                if let flow = GenericFoodSearchFlowView(root: root, finish: finish) { flow }
                else { ContentUnavailableView("Food search unavailable", systemImage: "exclamationmark.triangle") }
            }
    }
}

// MARK: Nutrition label (#454, docs/nutrition-label-entry-v1.md)

/// The entry visit's one-shot photo for the label photo screen (3.5): put by the Nutrition label
/// screen, then handed to `choose(_:)` exactly once, after the photo screen has appeared.
@MainActor
final class LabelPhotoPendingInput {
    private var data: Data?

    var isPending: Bool { data != nil }

    func put(_ data: Data) { self.data = data }

    /// The one path into the photo route for a pasted or chosen image: `choose(_:)` once; later
    /// calls do nothing.
    func consume(into model: LabelPhotoScreenModel) {
        guard let data else { return }
        self.data = nil
        model.choose(data)
    }
}

/// `FoodLabelPhotoUI`'s Paste control behind presentation's port (section 6). Built in every photo
/// route mode, off included, because the Paste section always shows; off asks for text only.
struct AppNutritionLabelControls: NutritionLabelControlFactory {
    /// The DEBUG-only synthetic payload, or nil to read the clipboard.
    let sample: LabelPastePicker.Sample?

    func pasteControl(acceptsImages: Bool, events: @escaping (NutritionLabelPasteEvent) -> Void) -> AnyView {
        AnyView(LabelPastePicker(acceptsImages: acceptsImages, sample: sample) { events(Self.event($0)) })
    }

    /// The types the control requests: images and text when not off, plain text only when off.
    static func contentTypes(acceptsImages: Bool) -> [UTType] { LabelPastePicker.contentTypes(acceptsImages: acceptsImages) }

    static func event(_ event: LabelPastePicker.Event) -> NutritionLabelPasteEvent {
        switch event {
        case .loading: .loading
        case let .loaded(imageData, text): .loaded(imageData: imageData, text: text)
        case let .failed(text): .failed(text: text)
        case .cancelled: .cancelled
        }
    }
}

extension FoodLedgerCompositionRoot {
    var nutritionLabelControls: AppNutritionLabelControls { AppNutritionLabelControls(sample: labelPasteSample) }

    /// `-LabelPasteSample image|text|both|brokenImage` (6.2 test 10): a synthetic payload in place of
    /// the clipboard, so journey QA reaches the loading, Both and failed-image states. Honoured
    /// only with the fake route, and compiled out of Release, so a live or Release build never
    /// emits a synthetic payload.
    @MainActor var labelPasteSample: LabelPastePicker.Sample? {
        #if DEBUG
        guard case .fake = labelPhotoMode, let raw = userDefaults.string(forKey: "LabelPasteSample") else { return nil }
        let text = LabelPasteSampleText.taiwan
        switch raw {
        case "image": return .init(imageData: labelPhotoSample, text: nil)
        case "text": return .init(imageData: nil, text: text)
        case "both": return .init(imageData: labelPhotoSample, text: text)
        case "brokenImage": return .init(imageData: Data("not an image".utf8), text: text)
        default: return nil
        }
        #else
        return nil
        #endif
    }
}

#if DEBUG
/// The DEBUG seam's synthetic label text: the fake route's synthetic Taiwan label as text. Never a
/// real label.
enum LabelPasteSampleText {
    static let taiwan = ["營養標示", "每一份量 30 公克", "本包裝含 10 份", "　　　　每份  每100公克", "熱量  111 大卡  370 大卡",
                         "蛋白質  1.6 公克  5.2 公克", "脂肪  2.0 公克  6.7 公克", "碳水化合物  18.0 公克  60.1 公克",
                         "鈉  80 毫克  267 毫克"].joined(separator: "\n") + "\n"
}
#endif

/// One visit to the Nutrition label screen: its entry model, the one `LabelPhotoScreenModel` the
/// pasted-image and source-button paths share (3.5), and what is routed next.
@MainActor
final class NutritionLabelVisit: ObservableObject {
    /// Nil when the photo route is off: images are then never requested.
    let photoModel: LabelPhotoScreenModel?
    let photoViews: AppLabelPhotoViews?
    let pending = LabelPhotoPendingInput()
    /// Popping the photo screen (system Back or swipe as well as Leave without saving) drops its
    /// photo, prepared bytes, details and any read under way, as the per-push model did before the
    /// visit shared it (E15, invariant review of #454).
    @Published var showsPhoto = false {
        didSet { if oldValue, !showsPhoto { photoModel?.leave() } }
    }
    /// Closing the text screen drops the routed text, so the visit keeps no label text after Back
    /// (pasted-label invariant 12; Qodo review of #454).
    @Published var showsText = false {
        didSet { if oldValue, !showsText { text = "" } }
    }
    /// The text for the next pasted-label screen, byte for byte; "" for Type or paste text.
    private(set) var text = ""
    /// A new text screen per routing, so each starts from its own initial text.
    private(set) var textVisit = 0
    private let photosEnabled: Bool

    private(set) lazy var entry = NutritionLabelEntryModel(photosEnabled: photosEnabled,
                                                           openImage: { [weak self] in self?.openPhoto($0) },
                                                           openText: { [weak self] in self?.openText($0) })

    init(root: FoodLedgerCompositionRoot) {
        let model = root.labelPhotoScreenModel()
        photoModel = model
        photoViews = model == nil ? nil : AppLabelPhotoViews(root: root)
        photosEnabled = root.labelPhotoEnabled && model != nil
    }

    func openPhoto(_ data: Data) {
        guard photoModel != nil else { return }
        pending.put(data)
        showsPhoto = true
    }

    func openText(_ text: String) {
        self.text = text
        textVisit += 1
        showsText = true
    }
}

/// Nutrition label (#454): one Add food entry for a photo, a screenshot, or pasted or typed label
/// text. A pasted image goes to the label photo route through `choose(_:)`, pasted text to the
/// pasted-label screen; every path ends on the shared Confirm with one Log action.
struct NutritionLabelFlowView: View {
    private let root: FoodLedgerCompositionRoot
    private let finish: FoodEntryFinish?
    /// Pops the entry after Log or Leave without saving when Add food carries no finish.
    private let close: () -> Void
    @StateObject private var visit: NutritionLabelVisit
    @Environment(\.openURL) private var openURL

    init(root: FoodLedgerCompositionRoot, finish: FoodEntryFinish? = nil, close: @escaping () -> Void) {
        self.root = root; self.finish = finish; self.close = close
        _visit = StateObject(wrappedValue: NutritionLabelVisit(root: root))
    }

    var body: some View {
        NutritionLabelEntryView(model: visit.entry, controls: root.nutritionLabelControls, photoViews: visit.photoViews,
                                openSettings: { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } })
            .navigationDestination(isPresented: $visit.showsPhoto) {
                if let model = visit.photoModel {
                    LabelPhotoFlowView(root: root, model: model, pending: visit.pending, finish: finish, close: close)
                }
            }
            .navigationDestination(isPresented: $visit.showsText) {
                PastedLabelFlowView(root: root, finish: finish, initialText: visit.text, close: close).id(visit.textVisit)
            }
    }
}

/// Confirm enrichment at the root (docs/confirm-enrichment-openrouter-v1-phase.md section 6). The live
/// branch is built in every build, Debug included, unless a Debug build is launched with
/// `-ConfirmEnrichmentRoute scripted`: then the scripted branch is built instead, with only scripted
/// adapters, its own gate and its own in-memory cache and day record. The live branch gives every
/// request site and the route checker the composed gate and starts each part only while its uses are
/// in force (`ConfirmEnrichmentAvailability.inForce`).
struct ConfirmEnrichmentRootBranch: Sendable {
    static let routeArgumentKey = "ConfirmEnrichmentRoute"

    enum Mode: Equatable, Sendable { case live, scripted }

    let mode: Mode
    let session: ConfirmEnrichmentSession
    let preconditions: @MainActor @Sendable () -> ConfirmEnrichmentSession.Preconditions
    let database: any PersonalFoodDatabaseEntryReading
    /// The active mode's cache and day record, for Settings › OpenRouter.
    let cache: any ConfirmEnrichmentCaching
    let ledger: any ConfirmEnrichmentSpendLedger

    func context(origin: ConfirmEnrichmentPolicy.Origin) -> ConfirmEnrichmentContext {
        ConfirmEnrichmentContext(session: session, preconditions: preconditions, database: database, origin: origin,
                                 digester: SHA256Digester())
    }

    /// `directory` is the backup-excluded, file-protected FoodLedger root; `keyState` reads the shared
    /// key model and is called on the main actor; `keyReadiness` is the shared key model's first-use
    /// step (docs/openrouter-key-first-use-v1-amendment.md K1.2), used by the live session only.
    static func make(defaults: UserDefaults, consent: OpenRouterConsentPreference, preference: ConfirmEnrichmentPreference,
                     database: any PersonalFoodDatabaseEntryReading, ids: any LedgerIDGenerating, keys: any FoodWebKeyStoring,
                     directory: URL, keyState: @escaping @MainActor @Sendable () -> OpenRouterKeyState,
                     keyReadiness: (any OpenRouterKeyReadying)? = nil,
                     clock: any LedgerClock, timeZone: TimeZone,
                     diagnostics: (any ConfirmEnrichmentDiagnosticsRecording)?) -> ConfirmEnrichmentRootBranch {
        #if DEBUG
        if defaults.string(forKey: routeArgumentKey) == "scripted" {
            let gate = ScriptedConfirmEnrichmentGate(openRouterOn: { consent.isOn }, enrichmentOn: { preference.isOn })
            let cache = InMemoryConfirmEnrichmentCache(), ledger = InMemoryConfirmEnrichmentDayLedger()
            let session = ConfirmEnrichmentSession(
                availability: ConfirmEnrichmentAvailability(details: true, nutrients: true), routes: ConfirmEnrichmentRoutes.all,
                details: ScriptedFoodDetailsSuggester(egress: gate), nutrients: ScriptedNutrientEstimateSuggester(egress: gate),
                checker: ScriptedConfirmEnrichmentRouteChecker(egress: gate), cache: cache,
                ledger: ledger, egress: gate, delaying: TaskConfirmEnrichmentDelaying(),
                timing: ContinuousConfirmEnrichmentTiming(), jitter: SystemConfirmEnrichmentJitter(), clock: clock,
                timeZone: timeZone, ids: ids, digester: SHA256Digester(), diagnostics: diagnostics)
            return ConfirmEnrichmentRootBranch(mode: .scripted, session: session, preconditions: {
                ConfirmEnrichmentSession.Preconditions(openRouterOn: consent.isOn, enrichmentOn: preference.isOn,
                                                       keyState: ScriptedConfirmEnrichmentKeySource.state)
            }, database: database, cache: cache, ledger: ledger)
        }
        #endif
        let egress = ConfirmEnrichmentEgress(consent: consent, preference: preference)
        let transport = ConfirmEnrichmentTransport()
        let cache = FileConfirmEnrichmentCache(url: directory.appendingPathComponent(FileConfirmEnrichmentCache.fileName))
        let ledger = FileConfirmEnrichmentDayLedger(url: directory.appendingPathComponent(FileConfirmEnrichmentDayLedger.fileName))
        let availability = ConfirmEnrichmentAvailability.inForce
        let session = ConfirmEnrichmentSession(
            availability: availability, routes: ConfirmEnrichmentRoutes.all,
            details: OpenRouterJevFoodDetailsAdapter(egress: egress, transport: transport, keys: keys),
            nutrients: OpenRouterNutrientEstimateAdapter(egress: egress, transport: transport, keys: keys),
            checker: ConfirmEnrichmentRouteChecker(egress: egress, transport: transport), cache: cache,
            ledger: ledger, egress: egress, delaying: TaskConfirmEnrichmentDelaying(),
            timing: ContinuousConfirmEnrichmentTiming(), jitter: SystemConfirmEnrichmentJitter(), clock: clock,
            timeZone: timeZone, ids: ids, digester: SHA256Digester(), diagnostics: diagnostics, keyReadiness: keyReadiness)
        return ConfirmEnrichmentRootBranch(mode: .live, session: session, preconditions: {
            ConfirmEnrichmentSession.Preconditions(openRouterOn: consent.isOn, enrichmentOn: preference.isOn, keyState: keyState())
        }, database: database, cache: cache, ledger: ledger)
    }
}

/// Forwards each Confirm enrichment request's diagnostics to Developer tools, on the main actor.
struct ConfirmEnrichmentDiagnosticsForwarder: ConfirmEnrichmentDiagnosticsRecording {
    let log: FoodSearchDiagnosticsLog

    func record(_ diagnostics: ConfirmEnrichmentDiagnostics) {
        Task { @MainActor in log.recordConfirmEnrichment(diagnostics) }
    }
}

// MARK: Recipes v1 phase 2 (docs/recipes-v1-phase-2.md), in every build since phase 4

extension FoodLedgerCompositionRoot {
    /// The recipe editor's two commits over the app's one ledger and store.
    var recipeEditing: RecipeEditingService {
        RecipeEditingService(ledger: ledger, recipes: RecipeService(ledger: ledger, reader: store, clock: confirmationClock, ids: ids),
                             confirmations: confirmations, ids: ids)
    }

    func recipesListModel() -> RecipesListViewModel {
        let editing = recipeEditing
        return RecipesListViewModel { try editing.projection().active }
    }

    func recipeEditorModel(editing version: RecipeVersion?) -> RecipeEditorViewModel {
        RecipeEditorViewModel(service: recipeEditing, editing: version)
    }

    /// Ingredient-mode Confirm: the same state preparation as the search route (the whole-milk volume
    /// source, approved estimates, count guides and the Open Food Facts estimate section), Add to recipe
    /// or Update ingredient in place of Log, no When, favourite or Confirm enrichment. Nothing is saved.
    func ingredientModel(state: FoodConfirmationState, purpose: FoodConfirmationIngredientMode.Purpose = .add,
                         searchInterpretation: FoodQueryInterpretation? = nil,
                         add: @escaping @MainActor (RecipeIngredientCapture) -> Void) -> FoodConfirmationViewModel {
        let enriched = withMilkVolumeSource(state)
        let clock = confirmationClock
        return FoodConfirmationViewModel(state: enriched.state, volumeConversionOffering: enriched.offering, portionGuides: countPortionGuides,
                                         searchInterpretation: searchInterpretation, now: { clock.now() }, calendar: confirmationCalendar,
                                         labelEstimate: labelEstimateModel(), estimateBinder: estimateBinder,
                                         ingredientMode: FoodConfirmationIngredientMode(purpose: purpose) { [confirmations] state, estimate in
                                             let capture = try confirmations.prepareIngredient(state, estimate: estimate)
                                             add(capture)
                                             return capture
                                         }) { _ in throw RecipeIngredientError.reopenedLog }
    }

    func ingredientModel(for input: PopulatedFoodConfirmation, queryQuantity: ParsedFoodQuery.Quantity? = nil,
                         searchInterpretation: FoodQueryInterpretation? = nil,
                         add: @escaping @MainActor (RecipeIngredientCapture) -> Void) -> FoodConfirmationViewModel {
        ingredientModel(state: FoodConfirmationState(input: input, queryQuantity: queryQuantity, prefillSourceQuantity: false),
                        searchInterpretation: searchInterpretation, add: add)
    }

    /// A recent food as an ingredient: its source re-verified and its last amount, as a re-log opens.
    func ingredientModel(relogging logItemID: LogItemID, add: @escaping @MainActor (RecipeIngredientCapture) -> Void) throws -> FoodConfirmationViewModel? {
        guard let state = try confirmations.relogState(logItemID: logItemID) else { return nil }
        return ingredientModel(state: state, add: add)
    }

    /// A favourite as an ingredient: always through Confirm, never the one-step quick add sheet.
    func ingredientModel(favourite item: QuickAddItem, add: @escaping @MainActor (RecipeIngredientCapture) -> Void) throws -> FoodConfirmationViewModel {
        ingredientModel(state: try favourites.prepare(item).state, add: add)
    }

    // MARK: Recipes v1 phase 3 (docs/recipes-v1-phase-3.md): logging, correcting and reading a recipe

    /// The recipe log reader over the store (contract 4.4).
    var recipeLogReader: any RecipeLogReading { ArchiveRecipeLogReader(archive: store, confirmations: store) }

    /// `RecipeLogService` with the store's `RecipeLogReading`, under the recipe log session (point 10).
    var recipeLogging: RecipeLoggingService {
        let logs = RecipeLogService(ledger: ledger, reader: recipeLogReader, clock: confirmationClock, ids: ids)
        return RecipeLoggingService(ledger: ledger, logs: logs, logReader: recipeLogReader, editing: recipeEditing,
                                    confirmations: confirmations, clock: confirmationClock, ids: ids, calendar: confirmationCalendar)
    }

    /// Confirm in recipe mode for logging a recipe version. `entryDay` is the Food Log day Add food was
    /// opened from: When starts on it as a single-food Confirm's does (owner decision D).
    func recipeLogModel(logging version: RecipeVersion, entryDay: String? = nil) -> RecipeLogViewModel {
        let service = recipeLogging
        return RecipeLogViewModel(service: service, session: service.session(logging: version, occurredAt: entryWhen(day: entryDay).occurredAt))
    }

    /// Edit of a logged recipe: Save changes writes `correct_recipe_v1`. Nil when it is not a recipe.
    func recipeCorrectionModel(_ logItemID: LogItemID) throws -> RecipeLogViewModel? {
        let service = recipeLogging
        guard let session = try service.session(correcting: logItemID) else { return nil }
        return RecipeLogViewModel(service: service, session: session)
    }

    /// A logged recipe's entry, with remove through the Food Log's removal.
    func savedRecipeEntryModel(_ logItemID: LogItemID) -> SavedRecipeEntryViewModel {
        let service = foodLogService
        return SavedRecipeEntryViewModel(read: { try service.savedRecipeEntry(logItemID) },
                                         remove: { id, expected in service.remove(id, expected: expected) })
    }

    /// Ingredient-mode Confirm for a recipe log line: the same preparation as the editor's, with the
    /// confirmed state handed back with the capture for the line's requirements (point 2).
    func recipeLineModel(state: FoodConfirmationState, purpose: FoodConfirmationIngredientMode.Purpose,
                         confirmed: @escaping @MainActor (RecipeIngredientCapture, FoodConfirmationState) -> Void) -> FoodConfirmationViewModel {
        let enriched = withMilkVolumeSource(state)
        let clock = confirmationClock
        return FoodConfirmationViewModel(state: enriched.state, volumeConversionOffering: enriched.offering, portionGuides: countPortionGuides,
                                         now: { clock.now() }, calendar: confirmationCalendar,
                                         labelEstimate: labelEstimateModel(), estimateBinder: estimateBinder,
                                         ingredientMode: FoodConfirmationIngredientMode(purpose: purpose) { [confirmations] state, estimate in
                                             let capture = try confirmations.prepareIngredient(state, estimate: estimate)
                                             confirmed(capture, state)
                                             return capture
                                         }) { _ in throw RecipeIngredientError.reopenedLog }
    }

    /// The editor's pasted list: the food list import's parser and search, no checkpoint (G11).
    func ingredientListModel(added: @escaping @MainActor @Sendable (RecipeIngredientCapture) -> Void, locale: Locale = .current) throws -> FoodListImportViewModel {
        FoodListImportViewModel(
            ingredientsFor: FoodListImportService(searcher: genericFoodSearch, ids: ids), locale: try LedgerText(locale.identifier), ids: ids,
            confirmationNow: { [confirmationClock] in confirmationClock.now() }, confirmationCalendar: confirmationCalendar, amountLocale: locale,
            prepareConfirmation: { [weak self] state in
                guard let self else { return (state: state, offering: nil) }
                var prepared = self.withMilkVolumeSource(state)
                self.confirmations.bindEstimates(&prepared.state)
                return prepared
            },
            portionGuides: countPortionGuides,
            target: FoodListIngredientTarget(capture: { [confirmations] state, estimate in
                try confirmations.prepareIngredient(state, estimate: estimate)
            }, added: added))
    }
}

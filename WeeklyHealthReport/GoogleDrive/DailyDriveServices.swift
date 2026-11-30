import DriveExportKit
import DriveExportOAuth
import Foundation

/// The Drive services built once at the composition root (docs/background-export-v1.md section 2,
/// P2 gate D21): one API, one Keychain store, the destination coordinator, one OAuth session, one
/// coordinator per kind and one lane. Manual export reaches the registries only through the lane.
@MainActor
final class DailyDriveServices {
    static let authKey = "google.oauth.daily-export.appauth-state.v1"
    static let destinationsKey = "google.drive.daily-export-destinations.v1"

    let drive: any DailyDriveSessionTransporting
    let keychain: any DailyDriveSecurePersisting
    let destinationCoordinator: DailyDestinationCoordinator
    let oauthSession: any DriveOAuthSessionProviding
    let identityStore: any DailyDriveExportIdentityPersisting
    let foodIdentityStore: any DailyDriveExportIdentityPersisting
    let healthCoordinator: DailyDriveExportCoordinator
    let foodCoordinator: DailyDriveExportCoordinator
    let lane: DailyExportLane

    /// Set when a refreshed token state could not be saved (D4); the next restore refreshes again.
    private(set) var lastStateSaveFailed = false
    private var authorizationErrorSubscribers: [@MainActor (DailyDriveCredentialFailure) -> Void] = []
    private var restoreSubscribers: [@MainActor () -> Void] = []

    init(
        keychain: any DailyDriveSecurePersisting,
        drive: any DailyDriveSessionTransporting,
        identityStore: any DailyDriveExportIdentityPersisting,
        foodIdentityStore: any DailyDriveExportIdentityPersisting,
        oauthSession: any DriveOAuthSessionProviding
    ) {
        self.keychain = keychain
        self.drive = drive
        destinationCoordinator = DailyDestinationCoordinator(
            drive: drive, secureStore: keychain, destinationsKey: Self.destinationsKey
        )
        self.oauthSession = oauthSession
        self.identityStore = identityStore
        self.foodIdentityStore = foodIdentityStore
        healthCoordinator = DailyDriveExportCoordinator(transport: drive, store: identityStore)
        foodCoordinator = DailyDriveExportCoordinator(
            transport: drive, store: foodIdentityStore, policy: DailyFoodExportIdentityPolicy()
        )
        lane = DailyExportLane(health: healthCoordinator, food: foodCoordinator)
        // The root owns the session's error callback and fans it out (spec 6).
        self.oauthSession.onAuthorizationError = { [weak self] failure in
            self?.authorizationErrorSubscribers.forEach { $0(failure) }
        }
    }

    /// The production services: the concrete AppAuth session is created here, its save-failure
    /// report set, and only then stored behind the protocol.
    static func production() -> DailyDriveServices {
        let keychain = DailyDriveKeychainStore()
        let session = AppAuthDriveSession(secureStore: keychain, authKey: authKey)
        let services = DailyDriveServices(
            keychain: keychain,
            drive: DailyDriveAPI(),
            identityStore: KeychainDailyDriveExportIdentityStore(keychain: keychain),
            foodIdentityStore: KeychainDailyDriveExportIdentityStore.food(keychain: keychain),
            oauthSession: session
        )
        session.onStateSaveFailure = { [weak services] _ in services?.lastStateSaveFailed = true }
        return services
    }

    func subscribeToAuthorizationErrors(_ handler: @escaping @MainActor (DailyDriveCredentialFailure) -> Void) {
        authorizationErrorSubscribers.append(handler)
    }

    /// Called after a restore on unlock or foreground found a stored session or destinations that
    /// were not readable before, so the Export screen refreshes without a relaunch (spec test 23).
    func subscribeToRestores(_ handler: @escaping @MainActor () -> Void) {
        restoreSubscribers.append(handler)
    }

    /// After unlock: the OAuth session is restored only when it holds no state, since a restore
    /// first clears it and would drop refreshed state whose save failed (D18); the destinations
    /// are restored again while a locked restore is pending (D26).
    func protectedDataDidBecomeAvailable() {
        restoreAfterLock()
    }

    func willEnterForeground() {
        restoreAfterLock()
    }

    private func restoreAfterLock() {
        var restored = false
        if !oauthSession.hasStoredSession {
            try? oauthSession.restoreWithoutNetwork()
            restored = oauthSession.hasStoredSession
        }
        if destinationCoordinator.restorePendingAfterLock {
            try? destinationCoordinator.restoreWithoutNetwork()
            restored = restored || destinationCoordinator.destinationPartitionsAvailable
        }
        if restored { restoreSubscribers.forEach { $0() } }
    }
}

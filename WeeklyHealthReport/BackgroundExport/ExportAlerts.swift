import BackgroundExportApplication
import BackgroundExportDomain
import Foundation
import UserNotifications

// Alerts about a stopped automatic export (docs/export-reliability.md 5.2). The only file that
// names UserNotifications: alerts are local to this iPhone, are never sent anywhere, and carry no
// date, health value, account or folder.

enum ExportAlertPermission: Equatable, Sendable {
    case notAsked, allowed, denied
}

/// The notifications the alert centre needs, so its rules are tested without iOS.
@MainActor
protocol ExportAlertNotifying: AnyObject {
    func permission() async -> ExportAlertPermission
    func requestPermission() async -> Bool
    /// Replaces every pending alert. `now` marks which are due at once.
    func replacePending(with alerts: [ExportPlannedAlert], now: Date) async
    func removeDelivered()
    func removePending()
}

/// What is remembered between runs: the last alert and each file's last upload, which the queue
/// forgets once its day leaves the window. One versioned value; an unknown version starts afresh.
struct ExportAlertDocument: Codable, Equatable {
    static let version = 1
    var version = ExportAlertDocument.version
    var record: ExportAlertRecord?
    var lastSuccess: [String: Date] = [:]

    func lastSuccesses() -> [ExportFileKind: Date] {
        Dictionary(uniqueKeysWithValues: lastSuccess.compactMap { key, date in ExportFileKind(rawValue: key).map { ($0, date) } })
    }
}

struct ExportAlertStore {
    static let key = "background-export.alerts.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> ExportAlertDocument {
        guard let data = defaults.data(forKey: Self.key),
              let document = try? JSONDecoder().decode(ExportAlertDocument.self, from: data),
              document.version == ExportAlertDocument.version else { return ExportAlertDocument() }
        return document
    }

    func save(_ document: ExportAlertDocument) {
        guard let data = try? JSONEncoder().encode(document) else { return }
        defaults.set(data, forKey: Self.key)
    }

    func clear() { defaults.removeObject(forKey: Self.key) }
}

/// Holds the alert plan iOS has in step with the queue. Evaluated after every run and whenever the
/// automatic export screens refresh; it reads locally and makes no request.
@MainActor
final class ExportAlertCenter: ObservableObject {
    @Published private(set) var permission = ExportAlertPermission.notAsked

    private let notifier: any ExportAlertNotifying
    private let store: ExportAlertStore
    private let isOn: @MainActor () -> Bool
    private let read: @MainActor (_ now: Date, _ remembered: [ExportFileKind: Date]) async -> ExportAssessmentReading
    private let now: () -> Date
    private var evaluation: Task<Void, Never>?
    private var again = false

    /// - Parameter isOn: the offer and the mirror (or a mirror the queue problem cleared), cleared
    ///   before anything else when automatic export is turned off, so an evaluation already under way holds nothing afterwards.
    init(
        notifier: any ExportAlertNotifying,
        store: ExportAlertStore = ExportAlertStore(),
        isOn: @escaping @MainActor () -> Bool,
        read: @escaping @MainActor (_ now: Date, _ remembered: [ExportFileKind: Date]) async -> ExportAssessmentReading,
        now: @escaping () -> Date = Date.init
    ) {
        self.notifier = notifier
        self.store = store
        self.isOn = isOn
        self.read = read
        self.now = now
    }

    var rememberedSuccesses: [ExportFileKind: Date] { store.load().lastSuccesses() }

    /// One evaluation at a time; a request during one runs it again and waits, so the last state
    /// wins and is recorded when this returns.
    func evaluate() async {
        if let evaluation {
            again = true
            return await evaluation.value
        }
        let task = Task {
            repeat {
                again = false
                await evaluateOnce()
            } while again
            evaluation = nil
        }
        evaluation = task
        await task.value
    }

    private func evaluateOnce() async {
        guard isOn() else { return forgetEverything() }
        let at = now()
        var document = store.load()
        let reading = await read(at, document.lastSuccesses())
        guard isOn() else { return forgetEverything() }

        let plan: (record: ExportAlertRecord?, alerts: [ExportPlannedAlert])
        let healthy: Bool
        switch reading {
        case .unreadable:
            return
        case .off:
            return forgetEverything()
        case .queueNeedsAttention:
            plan = ExportAlertPolicy.plan(problem: .queue, overdueAt: at, record: document.record, now: at)
            healthy = false
        case let .on(assessment):
            plan = ExportAlertPolicy.plan(problem: assessment.problem, overdueAt: assessment.overdueAt, record: document.record, now: at)
            healthy = assessment.problem == nil
            for (kind, date) in assessment.lastSuccess { document.lastSuccess[kind.rawValue] = date }
        }
        let changed = plan.record?.problem != document.record?.problem
        document.record = plan.record
        store.save(document)
        if healthy || changed { notifier.removeDelivered() }
        await notifier.replacePending(with: plan.alerts, now: at)
        if !isOn() { forgetEverything() }
    }

    private func forgetEverything() {
        store.clear()
        notifier.removePending()
        notifier.removeDelivered()
    }

    // MARK: Permission, only from the automatic export screens

    /// Also when the app returns to the front, since iOS Settings can change it.
    func refreshPermission() async {
        let before = permission
        permission = await notifier.permission()
        if before == .denied, permission == .allowed { await reportAfresh() }
    }

    /// Asks iOS. A problem found before permission was given has not been seen, so it is new again.
    func requestPermission() async {
        let granted = await notifier.requestPermission()
        permission = await notifier.permission()
        if granted { await reportAfresh() }
    }

    private func reportAfresh() async {
        var document = store.load()
        document.record = nil
        store.save(document)
        await evaluate()
    }
}

/// iOS's local notifications.
@MainActor
final class SystemExportAlertNotifier: NSObject, ExportAlertNotifying, UNUserNotificationCenterDelegate {
    private static let prefix = "drive-export.alert."
    private static let identifiers = (0..<ExportAlertPolicy.plannedReminders).map { prefix + "\($0)" }
    private let center = UNUserNotificationCenter.current()
    /// Opens the Export screen, where the problem and Fix now are.
    private let opened: @MainActor () -> Void

    init(opened: @escaping @MainActor () -> Void) {
        self.opened = opened
        super.init()
        center.delegate = self
    }

    func permission() async -> ExportAlertPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
    }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func replacePending(with alerts: [ExportPlannedAlert], now: Date) async {
        removePending()
        for (identifier, alert) in zip(Self.identifiers, alerts) {
            let content = UNMutableNotificationContent()
            content.title = AutomaticExportText.Alert.title
            content.body = AutomaticExportText.Alert.body(alert.problem.rawValue)
            content.sound = .default
            let delay = alert.fireAt.timeIntervalSince(now)
            let trigger = delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: max(delay, 1), repeats: false) : nil
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }

    func removePending() { center.removePendingNotificationRequests(withIdentifiers: Self.identifiers) }
    func removeDelivered() { center.removeDeliveredNotifications(withIdentifiers: Self.identifiers) }

    // The completion-handler forms, not the async ones: UIKit expects the handler on the main
    // thread, and an async delegate method may call it from another.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let isOurs = response.notification.request.identifier.hasPrefix("drive-export.alert.")
            && response.actionIdentifier == UNNotificationDefaultActionIdentifier
        DispatchQueue.main.async {
            if isOurs { MainActor.assumeIsolated { self.opened() } }
            completionHandler()
        }
    }
}

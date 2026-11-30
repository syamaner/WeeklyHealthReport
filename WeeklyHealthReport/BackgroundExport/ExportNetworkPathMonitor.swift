import BackgroundExportApplication
import Foundation
import Network

/// The network path for the transfer pre-checks (spec 3.6, P2 gate D15): satisfied, constrained
/// (Low Data Mode) and expensive, as plain booleans. It only observes the path; the one file in
/// `BackgroundExport/` allowed to import Network, it names no transport or Drive type.
final class ExportNetworkPathMonitor: NetworkPathObserving, @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var status = NetworkPathStatus(satisfied: false, constrained: false, expensive: false)

    init(queue: DispatchQueue = DispatchQueue(label: "background-export.network-path")) {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.update(NetworkPathStatus(
                satisfied: path.status == .satisfied, constrained: path.isConstrained, expensive: path.isExpensive
            ))
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }

    var current: NetworkPathStatus { lock.withLock { status } }

    private func update(_ next: NetworkPathStatus) { lock.withLock { status = next } }
}

/// The application layer's protected-data port over the app's P1 status, which already combines
/// `UIApplication.isProtectedDataAvailable` with the complete-protection sentinel. That status is
/// main-actor isolated while the port is read from the transfer actor, so the adapter keeps the
/// last value its owner refreshed on the main actor (before each automatic action) and reads the
/// live value only on the main thread. It starts unavailable, so a missed refresh waits.
final class ExportProtectedDataAdapter: BackgroundExportApplication.ExportProtectedDataStatus, @unchecked Sendable {
    private let status: any ExportProtectedDataStatus
    private let lock = NSLock()
    private var lastReadable = false

    @MainActor
    init(status: any ExportProtectedDataStatus) {
        self.status = status
        lastReadable = status.isReadable
    }

    @MainActor
    func refresh() {
        let readable = status.isReadable
        lock.withLock { lastReadable = readable }
    }

    var isAvailable: Bool {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { status.isReadable }
        }
        return lock.withLock { lastReadable }
    }
}

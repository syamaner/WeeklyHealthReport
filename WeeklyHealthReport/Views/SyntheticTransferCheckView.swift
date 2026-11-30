#if DEBUG
import AppAuth
import DriveExportKit
import SwiftUI
import UIKit

/// The Debug-only synthetic transfer screen (P2 gate D14). Every action is an explicit tap;
/// timings show here only.
struct SyntheticTransferCheckView: View {
    @StateObject private var check: SyntheticTransferCheck

    init(session: DailyDriveSessionController) {
        let services = session.services
        _check = StateObject(wrappedValue: SyntheticTransferCheck(.init(
            session: services.oauthSession,
            drive: services.drive,
            keychain: services.keychain,
            // Read only: the manual destination of the connected account.
            manualBinding: { session.activeDestinationBinding },
            oauthConfiguration: { try DriveOAuthClientConfiguration.fromMainBundle() },
            userAgent: {
                UIApplication.shared.syntheticRoutePresenter.flatMap { OIDExternalUserAgentIOS(presenting: $0) }
            },
            protectedData: LiveExportProtectedDataStatus(),
            network: ExportNetworkPathMonitor(),
            queueDirectory: BackgroundExportDiagnosticPaths.healthDirectory
                .appending(path: SyntheticTransferCheck.directoryName, directoryHint: .isDirectory),
            protection: { url in
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            },
            now: { Date() }
        )))
    }

    var body: some View {
        Form {
            Section {
                Text("Sends generated synthetic JSON only (no health, food, note or account data) to a folder you pick for this check, in the bound Google account. Nothing runs without a tap.")
                    .font(.footnote)
                LabeledContent("Folder", value: check.folderLabel)
                Button("Choose synthetic folder") { Task { await check.chooseFolder() } }
                    .disabled(check.running)
            }
            Section("Upload") {
                ForEach([1, 8, 32], id: \.self) { size in
                    Button("Upload \(size) MiB") { Task { await check.upload(mebibytes: size) } }
                        .disabled(check.running)
                }
                // The one action that stays available while an upload runs.
                Button("Cancel the running upload") { Task { await check.cancelRunning() } }
                    .disabled(!check.running)
            }
            Section("Uncertain submissions") {
                Group {
                    Button("Simulate a lost response") { Task { await check.simulateLostResponse() } }
                    Button("Reconcile pending") { Task { await check.reconcilePending() } }
                    Button("Release pending") { Task { await check.releasePending() } }
                    Toggle("Simulated lock", isOn: Binding(get: { check.simulatedLock }, set: { _ in check.toggleSimulatedLock() }))
                }
                .disabled(check.running)
            }
            Section("Results") {
                if check.lines.isEmpty { Text("No action yet.").foregroundStyle(.secondary) }
                ForEach(Array(check.lines.enumerated()), id: \.offset) { Text($0.element).font(.caption).textSelection(.enabled) }
            }
        }
        .navigationTitle("Synthetic transfer")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension UIApplication {
    /// The key window's root view controller, to present the picker from.
    var syntheticRoutePresenter: UIViewController? {
        connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .windows.first { $0.isKeyWindow }?
            .rootViewController
    }
}

/// The Developer tools row for the route (Debug builds only).
struct DebugTransferRouteLink: View {
    let session: DailyDriveSessionController

    var body: some View {
        NavigationLink {
            SyntheticTransferCheckView(session: session)
        } label: {
            Label("Synthetic transfer check (Debug)", systemImage: "arrow.up.doc")
        }
    }
}
#endif

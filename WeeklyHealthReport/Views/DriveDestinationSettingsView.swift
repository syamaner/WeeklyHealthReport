import SwiftUI

/// Settings > Export: the Google Drive account and folder. Opening this screen
/// sends no HealthKit, OAuth or Drive request and never prepares an export;
/// only the buttons below start work, through the same controller methods the
/// Export screen used before #200.
struct DriveDestinationSettingsView: View {
    @ObservedObject var session: DailyDriveSessionController
    /// Set when this screen was opened from Export's "Set up Google Drive" (owner decision C):
    /// once Drive no longer blocks the export, the screen returns there.
    var returnToExport: (() -> Void)? = nil

    var body: some View {
        Form {
            if !session.isConfigured {
                Section {
                    Text(DriveExportAvailability.unavailableLine)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    LabeledContent("Account", value: DriveDestinationSettingsText.accountValue(
                        label: session.accountLabel,
                        hasStoredSession: session.hasStoredGoogleSession,
                        hasValidatedAccount: hasValidatedAccount
                    ))
                    Button("Connect with Google") { perform(.connect) }
                        .disabled(session.busy)
                    if session.hasStoredGoogleSession {
                        Button("Sign out locally") { perform(.signOut) }
                            .disabled(session.busy)
                        Button("Revoke Google access", role: .destructive) {
                            perform(.revoke)
                        }
                        .disabled(session.busy)
                    }
                } header: {
                    Text("Google account")
                } footer: {
                    Text("Connection requests drive.file only. Consent never runs merely because this screen opened. Sign-out clears this installation’s credential. Revocation also withdraws the grant. Neither deletes Drive files.")
                }

                Section {
                    LabeledContent("Folder", value: session.destinationLabel)
                    if hasValidatedAccount {
                        Button("Choose existing folder") {
                            perform(.chooseFolder)
                        }
                        .disabled(session.busy || !session.isConfigured)
                    }
                    if session.presentationState.actions.contains(.createDestination) {
                        Button("Create new export folder") {
                            perform(.createFolder)
                        }
                        .disabled(session.busy || !session.isConfigured)
                    }
                } header: {
                    Text("Folder")
                } footer: {
                    if !hasValidatedAccount {
                        Text("Connect with Google, or open Export to restore the saved account, before choosing a folder. No folder is created automatically.")
                    } else {
                        Text("No folder is created automatically.")
                    }
                }

                Section {
                    Text(session.status)
                        .font(.caption)
                    if session.busy { ProgressView() }
                }
            }
        }
        .navigationTitle("Google Drive")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: session.presentationState.phaseSetup) { _, setup in
            if let returnToExport, DriveExportAvailability.setupReturnsToExport(setup) { returnToExport() }
        }
    }

    private func perform(_ action: DriveDestinationAction) {
        Task { await action.perform(on: session) }
    }

    /// Folder choice needs the account the session validated this run; the
    /// screen never restores it by itself.
    private var hasValidatedAccount: Bool { session.hasValidatedAccount }
}

/// The Account row (#621). This screen never restores the account by itself, so before Export or
/// Connect has checked it this run, a saved session shows as saved on this device rather than
/// "Not connected", which read as a lost connection while automatic export kept using it. The
/// wording claims nothing about whether Google still accepts it (invariant review L1).
enum DriveDestinationSettingsText {
    static let savedOnDevice = "Saved on this device"

    static func accountValue(label: String, hasStoredSession: Bool, hasValidatedAccount: Bool) -> String {
        hasStoredSession && !hasValidatedAccount ? savedOnDevice : label
    }
}

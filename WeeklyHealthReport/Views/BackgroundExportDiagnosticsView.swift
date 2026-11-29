import BackgroundExportDomain
import Combine
import SwiftUI

/// Developer tools › Background export diagnostics (docs/background-export-v1-p1.md). Off by
/// default. It shows the summary on the device only: there is no share, copy or Full Page action.
struct BackgroundExportDiagnosticsView: View {
    @ObservedObject var diagnostic: BackgroundExportDiagnostic

    var body: some View {
        Form {
            Section {
                Toggle("Record background runs", isOn: Binding(
                    get: { diagnostic.isEnabled },
                    set: { $0 ? diagnostic.turnOn() : diagnostic.turnOff() }
                ))
                .accessibilityIdentifier("backgroundExportDiagnosticToggle")
                Picker("Interval", selection: Binding(
                    get: { diagnostic.interval },
                    set: { diagnostic.setInterval($0) }
                )) {
                    ForEach(DiagnosticInterval.allCases, id: \.self) { interval in
                        Text(Self.label(interval)).tag(interval)
                    }
                }
            } footer: {
                Text("While on, the app records each time iOS lets it run in the background, and reads and builds that day’s health and food files on this iPhone to time it. The files are discarded. Nothing is sent. Turning it off stops background runs and deletes the record.")
            }
            if diagnostic.isEnabled, !diagnostic.mechanismFailures.isEmpty {
                Section {
                    ForEach(diagnostic.mechanismFailures, id: \.self) { Text(Self.failureLabel($0)) }
                } header: {
                    Text("Background mechanisms")
                } footer: {
                    Text("iOS refused one of these. A missing entitlement or Background App Refresh turned off can cause it.")
                }
            }
            if diagnostic.isEnabled {
                BackgroundExportDiagnosticSummarySections(
                    summary: BackgroundExportDiagnosticSummary(
                        events: diagnostic.events.map(BackgroundExportDiagnosticSummary.Event.init),
                        calendar: BackgroundExportDiagnostic.reportingCalendar()
                    )
                )
            }
        }
        .navigationTitle("Background export diagnostics")
        .onAppear { diagnostic.reloadEvents() }
        // An event recorded while the screen is visible shows at once.
        .onReceive(diagnostic.$recordedEvents.dropFirst()) { _ in diagnostic.reloadEvents() }
        .refreshable { diagnostic.reloadEvents() }
    }

    static func failureLabel(_ failure: DiagnosticMechanismFailure) -> String {
        switch failure {
        case .enableFailed: "Health background delivery could not be turned on"
        case .submitFailedUnavailable: "Background tasks are unavailable"
        case .submitFailedTooMany: "Too many background task requests"
        case .submitFailedNotPermitted: "Background task not permitted"
        case .submitFailedOther: "A background task request failed"
        case .registrationRefused: "A background task could not be registered"
        }
    }

    static func label(_ interval: DiagnosticInterval) -> String {
        switch interval {
        case .oneHour: "1 hour"
        case .fourHours: "4 hours"
        case .daily: "Daily"
        }
    }
}

struct BackgroundExportDiagnosticSummarySections: View {
    let summary: BackgroundExportDiagnosticSummary
    typealias Summary = BackgroundExportDiagnosticSummary

    /// Plain labels for the recorded trigger values.
    static func triggerLabel(_ raw: String) -> String {
        switch raw {
        case DiagnosticTrigger.healthKitChange.rawValue: "Health change"
        case DiagnosticTrigger.scheduledRefresh.rawValue: "Scheduled refresh"
        case DiagnosticTrigger.scheduledProcessing.rawValue: "Processing probe"
        case DiagnosticTrigger.foreground.rawValue: "Foreground"
        case DiagnosticTrigger.protectedDataAvailable.rawValue: "Unlock"
        case "localDataChange": "Local data change"
        default: raw
        }
    }

    /// Plain labels for the recorded launch values.
    static func launchLabel(_ raw: String) -> String {
        switch raw {
        case DiagnosticLaunchKind.coldBackground.rawValue: "Cold background launch"
        case DiagnosticLaunchKind.warm.rawValue: "Warm"
        case DiagnosticLaunchKind.foreground.rawValue: "Foreground launch"
        default: raw
        }
    }

    var body: some View {
        Section("Opportunities") {
            LabeledContent("Recorded", value: "\(summary.totalEvents)")
            ForEach(summary.byTrigger, id: \.label) { LabeledContent(Self.triggerLabel($0.label), value: "\($0.count)") }
            ForEach(summary.byLaunch, id: \.label) { LabeledContent(Self.launchLabel($0.label), value: "\($0.count)") }
        }
        Section {
            LabeledContent("Unattended", value: "\(summary.unattendedCount)")
            LabeledContent("Readable", value: "\(summary.readableUnattendedCount)")
            LabeledContent("Including first observer callbacks",
                           value: "\(summary.unattendedIncludingInitialCount), readable \(summary.readableUnattendedIncludingInitialCount)")
            LabeledContent("Readable share", value: Summary.shareText(summary.readableShare))
            LabeledContent("Gaps", value: Summary.distributionText(summary.gaps, format: Summary.durationText))
            LabeledContent("Expirations", value: "\(summary.expirations)")
            LabeledContent("Recoveries", value: "\(summary.recoveries)")
        } header: {
            Text("Unattended runs")
        } footer: {
            Text("Background runs nobody started by opening the app or unlocking the iPhone. The main counts leave out the first callback of each Health observer after it starts. The readable share is an upper bound: an opportunity iOS ends before the next unlock is not recorded.")
        }
        Section("Readable unattended runs per day") {
            if summary.readableRunsPerDay.isEmpty { Text("None yet").foregroundStyle(.secondary) }
            ForEach(summary.readableRunsPerDay, id: \.label) { LabeledContent($0.label, value: "\($0.count)") }
        }
        Section("Readable unattended runs per hour") {
            let hours = summary.readableRunsPerHour.enumerated().filter { $0.element > 0 }
            if hours.isEmpty { Text("None yet").foregroundStyle(.secondary) }
            ForEach(hours, id: \.offset) { hour in
                LabeledContent(String(format: "%02d:00", hour.offset), value: "\(hour.element)")
            }
        }
        Section("From 10:00 to the first readable unattended run") {
            if summary.dayStarts.isEmpty { Text("None yet").foregroundStyle(.secondary) }
            ForEach(summary.dayStarts, id: \.day) { start in
                LabeledContent(start.day, value: start.secondsFromTen.map(Summary.durationText) ?? "None")
            }
        }
        Section("Durations") {
            LabeledContent("Read", value: Summary.distributionText(summary.readDurations, format: Summary.millisecondsText))
            LabeledContent("Build", value: Summary.distributionText(summary.buildDurations, format: Summary.millisecondsText))
            LabeledContent("App start", value: Summary.distributionText(summary.graphBuildDurations, format: Summary.millisecondsText))
        }
        Section {
            if summary.attendedByTrigger.isEmpty { Text("None yet").foregroundStyle(.secondary) }
            ForEach(summary.attendedByTrigger, id: \.label) { LabeledContent(Self.triggerLabel($0.label), value: "\($0.count)") }
        } header: {
            Text("Foreground and unlock")
        } footer: {
            Text("Opportunities while the app was open or active, or when the iPhone was unlocked. They are never counted as unattended runs.")
        }
    }
}

extension BackgroundExportDiagnosticSummary.Event {
    init(_ event: DiagnosticEvent) {
        self.init(
            trigger: event.trigger.rawValue,
            launch: event.launch.rawValue,
            receivedAt: event.receivedAt,
            // Unattended only while the app was in the background: a callback while active or
            // inactive is the person using the app.
            unattended: event.trigger.isUnattended && event.applicationState == .background,
            readable: event.protectedDataAvailable,
            readMilliseconds: event.durationsMS.read,
            buildMilliseconds: event.durationsMS.build,
            graphBuildMilliseconds: event.durationsMS.graphBuild,
            expired: event.expired,
            recovered: event.recovered,
            // The honest first-callbacks-only fact, whatever the launch.
            initial: event.initialOnly ?? event.initial
        )
    }
}

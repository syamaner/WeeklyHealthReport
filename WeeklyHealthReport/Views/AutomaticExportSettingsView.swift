import BackgroundExportApplication
import BackgroundExportDomain
import SwiftUI

/// Settings › Export › Automatic export (docs/background-export-v1-p3.md D11 to D15). Reached only
/// in a build that offers it; nothing is written until the person confirms "Turn on".
struct AutomaticExportSettingsView: View {
    @ObservedObject var model: AutomaticExportSettingsModel
    @State private var consentShown = false
    @State private var editing = false
    @State private var checking = false
    @State private var checkResult: String?

    var body: some View {
        Form {
            Section {
                Toggle(AutomaticExportText.switchTitle, isOn: Binding(
                    get: { model.isOn },
                    set: { on in
                        if on { consentShown = true } else { Task { await model.turnOff() } }
                    }
                ))
                .disabled(!model.isOn && model.currentBinding == nil)
                if !model.isOn, model.currentBinding == nil {
                    NavigationLink(AutomaticExportText.connectFirst, value: AppRoute.exportDestination)
                }
            } footer: {
                if let message = model.message { Text(message) }
            }

            if model.needsReconfirmation {
                Section {
                    Button(model.stoppedByQueue ? AutomaticExportText.Alert.confirmAgain : AutomaticExportText.folderChanged) { consentShown = true }
                        .disabled(model.currentBinding == nil)
                }
            }

            if model.canConfirmOlderDays {
                Section {
                    Button(AutomaticExportText.confirmOlderDays) { consentShown = true }
                        .disabled(model.currentBinding == nil)
                }
            }

            if model.isOn, let record = model.record {
                Section("Files") {
                    LabeledContent(AutomaticExportText.healthFileTitle, value: record.chosenKinds.contains(.health) ? "On" : "Off")
                    LabeledContent(AutomaticExportText.foodFileTitle, value: record.chosenKinds.contains(.food) ? "On" : "Off")
                    Picker(AutomaticExportText.intervalTitle, selection: Binding(
                        get: { AutomaticExportSettingsModel.text(record.interval) },
                        set: { interval in Task { await model.setInterval(interval) } }
                    )) {
                        ForEach(AutomaticExportText.Interval.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                if record.fillsOlderDays {
                    Section {
                        ForEach(model.startDates, id: \.kind) { kind in
                            LabeledContent(kind.kind == .health ? AutomaticExportText.healthStartTitle : AutomaticExportText.foodStartTitle,
                                           value: AutomaticExportConsentView.day(kind.enabledOn))
                        }
                        Button(AutomaticExportText.changeStart) {
                            editing = true
                            consentShown = true
                        }
                            .disabled(model.currentBinding == nil)
                    }
                }
                Section("Status") { AutomaticExportHealthRows(model: model, linksToSettings: false) }
                Section("Confirmed inclusions") {
                    LabeledContent("Glucose readings", value: record.healthInclusions.glucoseReadings ? "Included" : "Not included")
                    LabeledContent("Nutrition source", value: model.nutritionSourceRowValue(record.healthInclusions.nutritionSourceBundleID))
                }
                if model.choicesDiffer {
                    Section {
                        Text(AutomaticExportText.choicesDiffer)
                        Button(AutomaticExportText.review) { consentShown = true }
                        Button(AutomaticExportText.keepEarlierChoices) { model.keepEarlierChoices() }
                    }
                }
            }

            if model.pending?.anythingToCheck == true {
                Section {
                    Button(AutomaticExportText.checkPendingUploads) {
                        checking = true
                        Task {
                            checkResult = AutomaticExportCheckText.text(await model.composition.coordinator.checkPendingUploads())
                            await model.refresh()
                            checking = false
                        }
                    }
                    .disabled(checking)
                } footer: {
                    if let checkResult { Text(checkResult) }
                }
            }
        }
        .navigationTitle(AutomaticExportText.screenTitle)
        .task { await model.refresh() }
        .fullScreenCover(isPresented: $consentShown, onDismiss: { editing = false }) {
            AutomaticExportConsentView(model: model, editing: $editing) { consentShown = false }
        }
    }
}

/// The consent confirmation (D12): the bound account and folder, two file choices off by default,
/// the interval and the disclosure. "Turn on" ("Save" when changing what is already on) is disabled
/// until a file is chosen.
struct AutomaticExportConsentView: View {
    @ObservedObject var model: AutomaticExportSettingsModel
    /// Opened to change what is already confirmed, so the chosen files start on. A binding,
    /// because the cover's content can hold a plain value from before the button set it.
    @Binding var editing: Bool
    let close: () -> Void
    @State private var health = false
    @State private var food = false
    @State private var interval = AutomaticExportText.Interval.oneHour
    @State private var saving = false
    @State private var healthStart = Date()
    @State private var foodStart = Date()
    @State private var startsLoaded = false

    /// Read each time: the time zone can change while the app is open.
    private static var calendar: Calendar { BackgroundExportDiagnostic.reportingCalendar() }
    static func day(_ text: String) -> String { date(text).formatted(date: .long, time: .omitted) }

    /// The days a start date may be: 60 days ago to today.
    private var startRange: ClosedRange<Date> {
        let today = Self.calendar.startOfDay(for: Date())
        let first = Self.calendar.date(byAdding: .day, value: -ExportDuePolicy.maximumPreviousDays, to: today) ?? today
        return first...Date()
    }

    private func label(_ date: Date) -> String { date.formatted(date: .long, time: .omitted) }

    /// The date in the disclosure; both when the two files start on different days.
    private var startText: String {
        let healthDay = label(healthStart), foodDay = label(foodStart)
        if health, food, healthDay != foodDay { return "\(healthDay) (health file) and \(foodDay) (food file)" }
        return food && !health ? foodDay : healthDay
    }

    private static func date(_ text: String?) -> Date {
        let parts = (text ?? "").split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date() }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)).map { min($0, Date()) } ?? Date()
    }

    var body: some View {
        NavigationStack {
            Form {
                if let binding = model.currentBinding {
                    Section("Destination") {
                        LabeledContent("Account", value: binding.accountEmail)
                        LabeledContent("Folder", value: binding.folderName)
                    }
                }
                Section("Files") {
                    Toggle(AutomaticExportText.healthFileTitle, isOn: $health)
                    if health {
                        DatePicker(AutomaticExportText.healthStartTitle, selection: $healthStart, in: startRange, displayedComponents: .date)
                    }
                    Toggle(AutomaticExportText.foodFileTitle, isOn: $food)
                    if food {
                        DatePicker(AutomaticExportText.foodStartTitle, selection: $foodStart, in: startRange, displayedComponents: .date)
                    }
                    Picker(AutomaticExportText.intervalTitle, selection: $interval) {
                        ForEach(AutomaticExportText.Interval.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    ForEach(Array(model.disclosure(interval: interval, from: startText).enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                    }
                }
                if let message = model.message {
                    Section { Text(message) }
                }
            }
            .navigationTitle(AutomaticExportText.screenTitle)
            .navigationBarTitleDisplayMode(.inline)
            // A review keeps the confirmed interval; the file choices start off (P0-Q1).
            .onAppear {
                guard let record = model.record else { return }
                interval = AutomaticExportSettingsModel.text(record.interval)
                if editing {
                    health = record.chosenKinds.contains(.health)
                    food = record.chosenKinds.contains(.food)
                }
            }
            .task {
                let starts = await model.offeredStartDates()
                healthStart = Self.date(starts[.health])
                foodStart = Self.date(starts[.food])
                startsLoaded = true
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AutomaticExportText.cancel, action: close)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AutomaticExportText.confirm(editing: editing)) {
                        saving = true
                        Task {
                            var kinds: Set<ExportFileKind> = []
                            if health { kinds.insert(.health) }
                            if food { kinds.insert(.food) }
                            let done = await model.turnOn(kinds: kinds, interval: interval, startDates: [
                                .health: ExportDuePolicy.dateString(healthStart, calendar: Self.calendar),
                                .food: ExportDuePolicy.dateString(foodStart, calendar: Self.calendar)
                            ])
                            saving = false
                            if done { close() }
                        }
                    }
                    .disabled(!(health || food) || saving || !startsLoaded || model.currentBinding == nil)
                }
            }
        }
    }
}

/// The Export screen's automatic export block (D16), shown only when a consent record exists.
struct AutomaticExportStatusSection: View {
    @ObservedObject var model: AutomaticExportSettingsModel

    var body: some View {
        Group {
            // The record cannot be read from a corrupt queue, so the problem is shown without it.
            if !model.hasRecord, model.status == .queueNeedsAttention {
                Section("Automatic export") {
                    Label(AutomaticExportText.Alert.problem("queue"), systemImage: "exclamationmark.triangle")
                }
            }
            if model.hasRecord {
                Section("Automatic export") {
                    LabeledContent("Status", value: model.isOn ? "On" : "Off")
                    if model.isOn {
                        AutomaticExportHealthRows(model: model)
                    } else {
                        AutomaticExportFileRows(model: model)
                    }
                }
            }
        }
    }
}

/// One row per file on the Export screen: its last upload, its status and what wrote the Drive file.
private struct AutomaticExportFileRows: View {
    @ObservedObject var model: AutomaticExportSettingsModel

    var body: some View {
        ForEach(model.fileRows) { row in
            VStack(alignment: .leading, spacing: 4) {
                Text(row.kind == .health ? AutomaticExportText.healthFileTitle : AutomaticExportText.foodFileTitle)
                if row.showsLastUpload {
                    Text(AutomaticExportText.Alert.lastUpload(row.lastUpload?.formatted(date: .abbreviated, time: .shortened)))
                        .foregroundStyle(.secondary)
                }
                if let line = row.line {
                    Text(line.text(time: { AutomaticExportText.statusTime($0, now: Date()) }))
                        .foregroundStyle(.secondary)
                }
                if let writer = row.writer {
                    Text(writer.text).font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            // The Retry button stays its own accessibility element, outside the
            // combined row, so VoiceOver can activate it (journey-qa D6).
            if let track = row.retryTrack, row.line == .retry {
                Button(AutomaticExportText.KindLine.retry.text(time: { _ in "" })) {
                    Task { await model.retry(track) }
                }
                .accessibilityLabel(row.kind == .health ? "Retry health file" : "Retry food file")
            }
        }
    }
}

/// What is wrong, each file's last upload, the days still to send and Fix now
/// (docs/export-reliability.md 5.3).
struct AutomaticExportHealthRows: View {
    @ObservedObject var model: AutomaticExportSettingsModel
    /// False on the Automatic export screen, which has these actions itself.
    var linksToSettings = true

    var body: some View {
        if let problem = model.assessment?.problem {
            Label(AutomaticExportText.Alert.problem(problem.rawValue), systemImage: "exclamationmark.triangle")
        }
        if linksToSettings {
            AutomaticExportFileRows(model: model)
        } else if let assessment = model.assessment {
            ForEach((model.record?.kinds.map(\.kind) ?? []).sorted(), id: \.self) { kind in
                LabeledContent(
                    kind == .health ? AutomaticExportText.healthFileTitle : AutomaticExportText.foodFileTitle,
                    value: AutomaticExportText.Alert.lastUpload(
                        assessment.lastSuccess[kind]?.formatted(date: .abbreviated, time: .shortened))
                )
            }
        }
        if let assessment = model.assessment {
            if !assessment.unsentDays.isEmpty {
                Text(AutomaticExportText.Alert.stillToSend(assessment.unsentDays.map {
                    DailyExportDayLabel.previousDay(reportDate: $0.day.date, locale: .autoupdatingCurrent)
                }))
            }
            if assessment.problem == .destination {
                if linksToSettings { NavigationLink(AutomaticExportText.Alert.confirmFolder, value: AppRoute.automaticExport) }
            } else {
                if [.stopped, .unconfirmedUpload, .nutritionSourceMissing].contains(assessment.problem), linksToSettings {
                    NavigationLink(AutomaticExportText.Alert.openAutomaticExport, value: AppRoute.automaticExport)
                }
                if let next = assessment.nextAttemptAt {
                    Text(AutomaticExportText.Alert.nextTry(next.formatted(date: .abbreviated, time: .shortened)))
                }
                if assessment.fixNowHelps {
                    Button(model.isFixing ? AutomaticExportText.Alert.fixing : AutomaticExportText.Alert.fixNow) {
                        Task { await model.fixNow() }
                    }
                    .disabled(model.isFixing)
                }
            }
        }
        if let alerts = model.alerts { ExportAlertPermissionRow(alerts: alerts) }
    }
}

/// Asks for notifications in context: only here, never at launch.
struct ExportAlertPermissionRow: View {
    @ObservedObject var alerts: ExportAlertCenter
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch alerts.permission {
            case .notAsked:
                Button(AutomaticExportText.Alert.allow) { Task { await alerts.requestPermission() } }
            case .allowed:
                LabeledContent(AutomaticExportText.Alert.allowed, value: "On")
            case .denied:
                Text(AutomaticExportText.Alert.denied).foregroundStyle(.secondary)
                Button(AutomaticExportText.Alert.openSettings) {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
        }
        .task { await alerts.refreshPermission() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await alerts.refreshPermission() } }
        }
    }
}

/// Previous days that may be incomplete in Drive, while they can still be exported by hand.
/// Selecting one only changes the Day choice; the person still chooses Export.
struct AutomaticExportMissedDaysSection: View {
    @ObservedObject var model: AutomaticExportSettingsModel
    let selectedDay: DailyNoteDayID?
    let availableDays: [DailyNoteDayID]
    let foodLogOff: Bool
    let selectionDisabled: Bool
    let select: (DailyNoteDayID) -> Void

    var body: some View {
        if !model.missedDays.isEmpty {
            Section {
                ForEach(model.missedDays, id: \.day) { missed in
                    let day = DailyNoteDayID(reportDate: missed.day.date, timeZoneIdentifier: missed.day.timeZoneID)
                    Label(AutomaticExportText.MissedDay.text(
                        reportDate: missed.day.date, health: missed.kinds.contains(.health), food: missed.kinds.contains(.food),
                        foodLogOff: foodLogOff, lastExportDate: missed.lastExportDate, locale: .autoupdatingCurrent
                    ), systemImage: "exclamationmark.triangle")
                    if selectedDay != day, availableDays.contains(day) {
                        Button(AutomaticExportText.MissedDay.select(reportDate: missed.day.date, locale: .autoupdatingCurrent)) { select(day) }
                            .disabled(selectionDisabled)
                    }
                }
            } header: {
                Text(AutomaticExportText.MissedDay.sectionTitle)
            } footer: {
                Text(AutomaticExportText.MissedDay.footer)
            }
        }
    }
}

/// "Check pending uploads" outcomes in plain language.
enum AutomaticExportCheckText {
    static func text(_ outcome: PendingCheckOutcome) -> String {
        switch outcome {
        case .busy: "An automatic export is running. Try again shortly."
        case .unavailable: AutomaticExportText.unlockAndRetry
        case .nothingPending: "Nothing pending"
        case let .checked(resolved, unresolved, notSent):
            [unresolved == 0 ? "Checked: \(resolved) resolved." : "Checked: \(resolved) resolved, \(unresolved) still unresolved.",
             notSent == 0 ? nil : "\(notSent) not confirmed: No pending or verified upload of it was found; whether Drive received it cannot be confirmed. It stays until you remove it."]
                .compactMap { $0 }.joined(separator: " ")
        }
    }
}

/// Developer tools rows for automatic export (docs/background-export-v1-p3.md D1, D17, D18). They
/// are reachable in every build, so a person who installed an offer-off build over an offered one
/// can still resolve what is pending. Outside a person's tap nothing makes a request.
struct AutomaticExportDeveloperSection: View {
    @ObservedObject var model: AutomaticExportSettingsModel
    @State private var confirmingReset = false
    @State private var removing: RetainedPayloadSummary?

    var body: some View {
        if model.showsDeveloperSection { section }
    }

    private var section: some View {
        Section {
            LabeledContent("Automatic export", value: model.isOffered ? "Offered in this build" : "Not offered in this build")
            if model.pending == nil {
                LabeledContent(AutomaticExportText.checkPendingUploads, value: "Cannot be read now")
            } else if model.pending?.anythingToCheck == true {
                Button(AutomaticExportText.checkPendingUploads) { Task { await model.checkPendingUploads() } }
            } else {
                LabeledContent(AutomaticExportText.checkPendingUploads, value: "Nothing pending")
            }
            if model.hasResettableContent == true {
                Button("Reset automatic export queue", role: .destructive) { confirmingReset = true }
            } else {
                LabeledContent("Reset automatic export queue", value: "Nothing to reset")
            }
            ForEach(model.retained, id: \.id) { payload in
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(payload.reportDate ?? "Unknown date"), \(Self.kindName(payload.kind))")
                        Text(AutomaticExportDeveloperSection.state(of: payload, notSent: model.retainedNotSent))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove", role: .destructive) { removing = payload }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Automatic export")
        } footer: {
            if let message = model.developerMessage { Text(message) }
        }
        .confirmationDialog("Reset automatic export queue?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { Task { await model.resetQueue() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Automatic export turns off. Files whose delivery cannot be confirmed are kept on this iPhone as not resolved, for Check pending uploads; nothing is sent.")
        }
        .confirmationDialog("Remove this file?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { payload in
            Button("Remove", role: .destructive) { Task { await model.removeRetained(id: payload.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This cannot be undone. Whether Drive received it stays unknown.")
        }
    }

    static func state(of payload: RetainedPayloadSummary, notSent: Set<String>) -> String {
        if payload.origin == .forgottenDestination { return "Destination forgotten; not resolved" }
        return notSent.contains(payload.id) ? "No pending or verified upload of it was found; whether Drive received it cannot be confirmed" : "Not resolved"
    }

    static func kindName(_ kind: ExportFileKind?) -> String {
        switch kind {
        case .health?: "health file"
        case .food?: "food file"
        case nil: "unrecognised file"
        }
    }
}

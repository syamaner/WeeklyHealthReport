import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DailyExportView: View {
    @ObservedObject var session: DailyDriveSessionController
    @ObservedObject private var notes: DailyNotesController
    /// Opens Settings > Export from the "Set up Google Drive" action (owner decision C). Without
    /// it (previews and render tests) the action is a plain navigation link to the same route.
    private let openDriveSetup: (() -> Void)?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isVisible = false
    @State private var exactJSON: ExactJSONInspection?
    @State private var copiedExactJSON = false
    @State private var showingTrashedDestinationConfirmation = false
    @State private var showingTrashedFileConfirmation = false
    @State private var showingTrashedFoodFileConfirmation = false
    /// Automatic export's status block (#560 P3 D16), when composed.
    private let automaticExport: AutomaticExportSettingsModel?

    init(session: DailyDriveSessionController, automaticExport: AutomaticExportSettingsModel? = nil, openDriveSetup: (() -> Void)? = nil) {
        self.session = session
        self.automaticExport = automaticExport
        self.openDriveSetup = openDriveSetup
        _notes = ObservedObject(wrappedValue: session.notes)
    }

    private var driveAvailability: DriveExportAvailability {
        DriveExportAvailability.resolve(isConfigured: session.isConfigured, setup: session.presentationState.phaseSetup)
    }

    var body: some View {
        Form {
            daySection
            // A build without Drive export cannot act on the notice; the Debug fixture still shows it.
            if let automaticExport, driveAvailability != .unavailableInBuild || automaticExport.showsWithoutDriveConfiguration {
                AutomaticExportMissedDaysSection(
                    model: automaticExport, selectedDay: session.selectedReportDay, availableDays: session.availableReportDays,
                    foodLogOff: session.foodLogAvailable && !session.foodLogEnabled, selectionDisabled: session.busy
                ) { session.selectReportDay($0) }
            }
            resultSection

            switch session.presentationState {
            case .preparing:
                includedSection
            case .needsGoogleConnection:
                includedSection
            case .needsNutritionSource:
                nutritionSourceSection
                includedSection
            case .readyToExport:
                includedSection
                exportSection
            case .needsAttention:
                if hasVisibleAttentionAction && driveAvailability != .unavailableInBuild {
                    attentionSection
                }
                if session.presentationState.actions.contains(.authorizeNutrition) {
                    nutritionSourceSection
                }
                includedSection
            }

            driveSection

            if let automaticExport {
                AutomaticExportStatusSection(model: automaticExport)
            }

            Section {
                Text("Workouts include heart-rate summaries and zones, active energy estimated by Apple Health, distance (including treadmill distance you accepted) and PacePrompt intervals when they are available. An interval’s distance may cover only part of it. Each heart-rate reading keeps its time and source. Anything missing is marked as unavailable; gaps are never filled in.")
                    .font(.caption)
                if session.foodLogAvailable && driveAvailability != .unavailableInBuild {
                    Text("With Food log on, a separate food file is sent to the same folder: the foods you logged that day, their amounts and times, nutrient values with their sources and the day’s totals. Unknown values stay unknown, never zero. It never includes pasted label text, receipts, photos, captured web page text or search queries.")
                        .font(.caption)
                }
            } header: {
                Text("About the file")
            }
        }
        // The automatic export block refreshes with the screen, not from inside its own
        // conditional content, which may never appear (review Q3-3).
        // It repeats while the screen stays open, because an automatic run can finish, or 10:00 or
        // midnight pass, with nothing else on this screen changing. Each refresh is a local read.
        .task {
            guard let automaticExport else { return }
            while !Task.isCancelled {
                await automaticExport.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        // An export that has just finished may have completed a missed day.
        .onChange(of: session.exporting) { _, exporting in
            if !exporting { Task { await automaticExport?.refresh() } }
        }
        .sheet(item: $exactJSON, onDismiss: { copiedExactJSON = false }) { inspection in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if inspection.isPreviewLimited {
                            Text("Showing the first part of this file. Copy JSON copies the complete file.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Text(inspection.previewText)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .navigationTitle("Exact file")
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom) {
                    Button {
                        UIPasteboard.general.setItems(
                            [[UTType.utf8PlainText.identifier: inspection.text]],
                            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)]
                        )
                        copiedExactJSON = true
                    } label: {
                        Label(copiedExactJSON ? "Copied" : "Copy JSON", systemImage: copiedExactJSON ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding()
                    .background(.bar)
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { exactJSON = nil }
                    }
                }
            }
        }
        .alert(
            "Forget trashed destination?",
            isPresented: $showingTrashedDestinationConfirmation
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Forget local identity", role: .destructive) {
                Task { await session.forgetTrashedDestination() }
            }
        } message: {
            Text("This forgets the selected folder and every daily file identity tracked inside it on this installation. It does not change or delete anything in Google Drive. You can then explicitly choose an existing folder or create a fresh dedicated folder.")
        }
        .alert(
            session.fileReplacementReason?.confirmationTitle ?? "Replace daily file?",
            isPresented: $showingTrashedFileConfirmation
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Forget and allow replacement", role: .destructive) {
                Task { await session.confirmFileReplacementOverride() }
            }
        } message: {
            Text(session.fileReplacementReason?.confirmationMessage ?? "")
        }
        .alert(
            session.foodFileReplacementReason?.foodConfirmationTitle ?? "Replace food file?",
            isPresented: $showingTrashedFoodFileConfirmation
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Forget and allow replacement", role: .destructive) {
                Task { await session.confirmFileReplacementOverride(documentType: .food) }
            }
        } message: {
            Text(session.foodFileReplacementReason?.foodConfirmationMessage ?? "")
        }
        .navigationTitle("Export")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isVisible = true
            session.exportScreenDidAppear()
            session.reassertReportDay()
            Task { await session.prepareForPresentation() }
        }
        .onDisappear {
            isVisible = false
            session.exportScreenDidDisappear()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                notes.activate()
                // A screen pushed over Export (notes, destination) keeps Export in the stack but
                // not on screen; only a visible Export marks itself presented and prepares.
                guard isVisible else { break }
                session.exportScreenDidAppear()
                Task { await session.prepareForPresentation() }
                Task { await automaticExport?.refresh() }
            case .background:
                // In the background Export is not on screen; a restore then stays local.
                session.exportScreenDidDisappear()
                notes.flushDraft()
            default:
                break
            }
        }
    }

    private var phase: DailyExportPhase {
        DailyExportPhase.resolve(
            setup: session.presentationState.phaseSetup,
            exporting: session.exporting,
            hasPreview: session.preview != nil,
            lastExportOutcome: session.lastExportOutcome
        )
    }

    private var todayID: DailyNoteDayID? { session.availableReportDays.first }

    private var daySection: some View {
        Section {
            if Self.listsDaysInline(at: dynamicTypeSize) {
                // A menu picker keeps its value on one line and truncates it
                // ("Monda…October") at accessibility sizes; inline rows wrap (#250).
                dayPicker
                    .pickerStyle(.inline)
                    .labelsHidden()
            } else {
                dayPicker
                    .pickerStyle(.menu)
            }
        } header: {
            Text("Day")
        } footer: {
            Text("Today covers midnight up to the moment the file was prepared. Earlier days cover the whole day as Apple Health shows it now. Changing the day discards the prepared file; saved notes are kept.")
        }
    }

    static func listsDaysInline(at size: DynamicTypeSize) -> Bool {
        size.isAccessibilitySize
    }

    private var dayPicker: some View {
        Picker("Day", selection: Binding(
            get: { session.selectedReportDay },
            set: { session.selectReportDay($0) }
        )) {
            Text(todayLabel).tag(Optional<DailyNoteDayID>.none)
            ForEach(Array(session.availableReportDays.dropFirst()), id: \.self) { day in
                Text(DailyExportDayLabel.previousDay(
                    reportDate: day.reportDate,
                    locale: .autoupdatingCurrent
                ))
                .tag(Optional(day))
            }
        }
        .disabled(session.busy)
    }

    /// The cutoff appears only once a snapshot of today is prepared; the
    /// clock is never read for this label.
    private var todayLabel: String {
        guard let todayID else { return "Today" }
        let summary = session.selectedReportDay == nil ? session.previewSummary : nil
        return DailyExportDayLabel.today(
            todayReportDate: todayID.reportDate,
            previewDataAsOf: summary?.reportDate == todayID.reportDate ? summary?.dataAsOf : nil
        )
    }

    @ViewBuilder
    private var resultSection: some View {
        if driveAvailability == .unavailableInBuild {
            // One line; the technical detail is in Developer tools.
            Section {
                Label(DriveExportAvailability.unavailableLine, systemImage: "icloud.slash")
            } header: {
                Text("Status")
            }
        } else {
            statusSection
        }
    }

    private var statusSection: some View {
        Section {
            switch phase {
            case .notSetUp:
                Label("Not set up", systemImage: "exclamationmark.circle")
                if driveAvailability == .needsSetup {
                    setUpDriveButton
                }
            case .preparing:
                HStack {
                    ProgressView()
                    Text("Preparing")
                }
            case .prepared:
                Label("Ready to export", systemImage: "doc.badge.clock")
            case .attempting:
                HStack {
                    ProgressView()
                    Text("Exporting")
                }
            case .verified:
                Label("Exported and verified", systemImage: "checkmark.seal")
                if let outcome = session.lastExportOutcome {
                    LabeledContent("Day", value: DailyExportDayLabel.previousDay(
                        reportDate: outcome.reportDate,
                        locale: .autoupdatingCurrent
                    ))
                    LabeledContent("Data up to", value: DailyExportDayLabel.cutoff(
                        outcome.dataAsOf,
                        locale: .autoupdatingCurrent
                    ))
                }
            case .cancelledBeforeSending:
                Label("Cancelled before sending", systemImage: "xmark.circle")
            case .attemptedNotVerified:
                Label("Export attempted, not verified", systemImage: "exclamationmark.triangle")
            case .needsAttention:
                Label("Needs attention", systemImage: "exclamationmark.triangle")
            }
            if session.showsPerFileResults {
                // One result per file (D3): a failure in one never marks the other as failed.
                LabeledContent("Health file", value: DailyExportFileResult.line(session.lastExportOutcome))
                    .accessibilityIdentifier("export.result.health")
                LabeledContent("Food file", value: DailyExportFileResult.line(session.lastFoodExportOutcome))
                    .accessibilityIdentifier("export.result.food")
            }
            Text(session.status)
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("Status")
        } footer: {
            Text(AutomaticExportText.exportScreenFooter(offered: automaticExport?.isOffered == true))
        }
    }

    /// The primary action while Drive is configured but not connected.
    @ViewBuilder
    private var setUpDriveButton: some View {
        if let openDriveSetup {
            Button(action: openDriveSetup) {
                Text(DriveExportAvailability.setUpTitle).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("export.setUpDrive")
        } else {
            NavigationLink(DriveExportAvailability.setUpTitle, value: AppRoute.exportDestination)
        }
    }

    private var includedSection: some View {
        Section {
            if let summary = session.previewSummary {
                LabeledContent("Health data", value: DailyExportDayLabel.dataAsOf(
                    summary.dataAsOf,
                    reportDate: summary.reportDate,
                    todayReportDate: todayID?.reportDate,
                    locale: .autoupdatingCurrent
                ))
                Text(summary.included.line)
                    .accessibilityIdentifier("export.includedCounts")
                LabeledContent("Nutrition", value: summary.nutritionSource)
            } else {
                LabeledContent("Health data", value: "Not prepared")
                    .foregroundStyle(.secondary)
                LabeledContent("Nutrition", value: session.nutritionSourceLabel)
            }
            NavigationLink(value: AppRoute.notes) {
                LabeledContent(
                    "Notes for \(DailyExportDayLabel.previousDay(reportDate: notes.currentDayID.reportDate, locale: .autoupdatingCurrent))",
                    value: notes.storageAvailable ? notes.noteCountLabel : "Unavailable"
                )
            }
            .disabled(!notes.storageAvailable)
            if let status = notes.storageStatusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.red)
                if notes.storageState == .protectedDataUnavailable {
                    Button("Retry notes access") { notes.retryStorageAccess() }
                }
            }
            LabeledContent("Exact file") {
                if let summary = session.previewSummary {
                    Text("\(summary.encodedByteCount.formatted()) bytes")
                } else {
                    Text("Not prepared")
                }
            }
            Button("View exact file") {
                if let text = session.makeExactPreviewText() {
                    exactJSON = ExactJSONInspection(text: text)
                }
            }
            .disabled(session.busy || session.preview == nil)
            if let lastExport = session.lastExportOfSelectedDay {
                Text(DailyExportLastExportFormatter.line(lastExport.state))
                    .font(.caption)
                    .accessibilityIdentifier("export.lastExportOfDay")
            }
            glucoseReadingsRows
            foodLogRows
        } header: {
            Text("Included")
        } footer: {
            Text("Drafts stay on this device. After you save a note change, the file is prepared again before you can export. The exact file is built only when you view it.")
        }
    }

    /// Glucose readings (#469): an opt-in block of individual readings in the health file.
    @ViewBuilder
    private var glucoseReadingsRows: some View {
        if driveAvailability == .unavailableInBuild {
            // Nothing can be sent in this build, so no choice is offered, as for Food log.
            EmptyView()
        } else {
            Toggle(DailyExportGlucoseReadingsText.title, isOn: Binding(
                get: { session.glucoseReadingsEnabled },
                set: { session.setGlucoseReadingsEnabled($0) }
            ))
            .disabled(session.busy)
            .accessibilityHint(DailyExportGlucoseReadingsText.disclosure)
            .accessibilityIdentifier("export.glucoseReadings")
            // VoiceOver reads this as the toggle's hint, so it is not read twice.
            Text(DailyExportGlucoseReadingsText.disclosure)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if let block = session.preview?.envelope.today.glucoseReadings {
                LabeledContent(
                    DailyExportGlucoseReadingsText.includedLabel,
                    value: DailyExportGlucoseReadingsText.includedValue(block)
                )
                .accessibilityIdentifier("export.glucoseReadingsIncluded")
            }
        }
    }

    /// The Food log row (#287): a separate food file for the same day, with its own preview.
    @ViewBuilder
    private var foodLogRows: some View {
        if driveAvailability == .unavailableInBuild {
            // Nothing can be sent in this build, so no Food log choice is offered (D2 of journey QA).
            EmptyView()
        } else if session.foodLogAvailable {
            Toggle("Food log", isOn: Binding(
                get: { session.foodLogEnabled },
                set: { session.setFoodLogEnabled($0) }
            ))
            .disabled(session.busy)
            .accessibilityIdentifier("export.foodLog")
            switch session.foodPreparation {
            case .prepared(let food):
                LabeledContent("Food file") {
                    Text(DailyExportFoodSummary.line(food))
                }
                .accessibilityIdentifier("export.foodFile")
                Button("View exact food file") {
                    if let text = session.makeExactFoodPreviewText() {
                        exactJSON = ExactJSONInspection(text: text)
                    }
                }
                .disabled(session.busy)
            case .blocked(let block):
                Label(block.line, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .accessibilityIdentifier("export.foodBlocked")
            case .off:
                Text("Off. Export sends the health file only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .notPrepared, .unavailable:
                LabeledContent("Food file", value: "Not prepared")
                    .foregroundStyle(.secondary)
            }
            if session.foodLogEnabled, let lastExport = session.lastFoodExportOfSelectedDay {
                Text("Food file: " + DailyExportLastExportFormatter.line(lastExport.state))
                    .font(.caption)
                    .accessibilityIdentifier("export.lastFoodExportOfDay")
            }
        } else {
            Text("Food log isn’t available in this build.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var driveSection: some View {
        if driveAvailability == .unavailableInBuild {
            Section {
                LabeledContent("Google Drive", value: DriveExportAvailability.unavailableRowValue)
            }
        } else {
            Section {
                NavigationLink(value: AppRoute.exportDestination) {
                    LabeledContent("Google Drive", value: session.destinationLabel)
                }
            } footer: {
                Text("Account and folder are managed in Settings.")
            }
        }
    }

    private var nutritionSourceSection: some View {
        Section("Apple Health nutrition source") {
            LabeledContent("Selected", value: session.nutritionSourceLabel)
            Button("Authorise and refresh visible sources") {
                Task { await session.refreshNutritionSources() }
            }
            .disabled(session.busy)
            if !session.nutritionSources.isEmpty {
                Picker(
                    "Source",
                    selection: Binding(
                        get: { session.selectedNutritionSourceBundleIdentifier ?? "" },
                        set: { session.selectNutritionSource(bundleIdentifier: $0) }
                    )
                ) {
                    Text("Choose a source").tag("")
                    ForEach(session.nutritionSources) { source in
                        Text("\(source.name) · \(source.bundleIdentifier)")
                            .tag(source.bundleIdentifier)
                    }
                }
            }
            if session.canRefreshPreview {
                Button("Refresh preview") {
                    Task { await session.refreshPreview() }
                }
            }
            Text("First-time access and source choice are explicit. Restoration uses only the exact saved bundle identifier and never falls back to combined nutrition.")
                .font(.caption)
        }
    }

    private var exportSection: some View {
        Section {
            Button {
                Task { await session.exportPreview() }
            } label: {
                Text("Export")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!session.canExport)
            .accessibilityIdentifier("export.export")
            Button("Refresh") {
                Task { await session.refreshPreview() }
            }
            .disabled(!session.canRefreshPreview)
            Button("Cancel export", role: .cancel) {
                session.cancelExport()
            }
            .disabled(!session.exporting)
            if session.presentationState.actions.contains(.recoverCanonicalFile) {
                Button("Recover the file already in Drive") {
                    Task { await session.recoverSelectedFile() }
                }
                .disabled(session.busy || !session.isConfigured || !session.canRecoverSelectedFile)
            }
        } footer: {
            Text("Export sends this exact file and checks that Drive saved it unchanged. If it fails, nothing is retried automatically; you choose when to try again.")
        }
    }

    /// Mirrors the conditions inside `attentionSection`, so the section is
    /// hidden rather than shown as an empty header.
    private var hasVisibleAttentionAction: Bool {
        let actions = session.presentationState.actions
        return !actions.isDisjoint(with: [
            .connect, .chooseDestination, .createDestination, .recoverCanonicalFile, .retry
        ]) || session.canForgetTrashedDestination || session.fileReplacementReason != nil
            || session.foodFileReplacementReason != nil
    }

    private var attentionSection: some View {
        Section("Needs attention") {
            if session.presentationState.actions.contains(.connect) {
                Button("Connect with Google") { Task { await session.connect() } }
                    .disabled(session.busy || !session.isConfigured)
            }
            if session.presentationState.actions.contains(.chooseDestination) {
                Button("Choose existing folder") {
                    Task { await session.chooseDestination() }
                }
                .disabled(session.busy || !session.isConfigured)
            }
            if session.presentationState.actions.contains(.createDestination) {
                Button("Create new export folder") {
                    Task { await session.createDestination() }
                }
                .disabled(session.busy || !session.isConfigured)
            }
            if session.canForgetTrashedDestination {
                Button("Forget trashed destination", role: .destructive) {
                    showingTrashedDestinationConfirmation = true
                }
                .disabled(session.busy)
            }
            if session.presentationState.actions.contains(.recoverCanonicalFile) {
                Button("Recover the file you selected") {
                    Task { await session.recoverSelectedFile() }
                }
                .disabled(session.busy || !session.canRecoverSelectedFile || !session.isConfigured)
            }
            if let reason = session.fileReplacementReason {
                Button(reason.buttonTitle, role: .destructive) {
                    showingTrashedFileConfirmation = true
                }
                .disabled(session.busy)
            }
            if session.presentationState.actions.contains(.recoverCanonicalFile),
               session.foodPreparation.preview != nil {
                Button("Recover the food file you selected") {
                    Task { await session.recoverSelectedFile(documentType: .food) }
                }
                .disabled(session.busy || !session.isConfigured)
            }
            if let reason = session.foodFileReplacementReason {
                Button(reason.foodButtonTitle, role: .destructive) {
                    showingTrashedFoodFileConfirmation = true
                }
                .disabled(session.busy)
            }
            if session.presentationState.actions.contains(.retry) {
                Button("Retry preparation") {
                    Task { await session.prepareForPresentation() }
                }
                .disabled(session.busy)
            }
        }
    }
}

private struct ExactJSONInspection: Identifiable {
    let id = UUID()
    let text: String

    // Keep the rendered text bounded; copying still uses the exact payload.
    private static let previewCharacterLimit = 8_192

    var previewText: String { String(text.prefix(Self.previewCharacterLimit)) }

    var isPreviewLimited: Bool {
        text.index(text.startIndex, offsetBy: Self.previewCharacterLimit, limitedBy: text.endIndex)
            .map { $0 != text.endIndex } ?? false
    }

}

private extension DailyDriveSessionController.FileReplacementReason {
    var foodButtonTitle: String {
        switch self {
        case .trashed: "Replace trashed food file"
        case .missingOrInaccessible: "Override missing food file"
        }
    }

    var foodConfirmationTitle: String {
        switch self {
        case .trashed: "Replace trashed food file?"
        case .missingOrInaccessible: "Override missing or inaccessible food file?"
        }
    }

    var foodConfirmationMessage: String {
        switch self {
        case .trashed:
            "This forgets only the trashed food file identity on this installation. The health file for that day is not affected, and nothing in Google Drive is changed or deleted. Export that day again to create a fresh food file."
        case .missingOrInaccessible:
            "Drive cannot distinguish permanent deletion from lost access here. Continuing forgets only this installation’s food file identity and may create a duplicate if the original still exists. The health file is not affected, and no Drive item is changed until you export again."
        }
    }

    var buttonTitle: String {
        switch self {
        case .trashed: "Replace trashed daily file"
        case .missingOrInaccessible: "Override missing daily file"
        }
    }

    var confirmationTitle: String {
        switch self {
        case .trashed: "Replace trashed daily file?"
        case .missingOrInaccessible: "Override missing or inaccessible file?"
        }
    }

    var confirmationMessage: String {
        switch self {
        case .trashed:
            "This forgets only the confirmed trashed file identity on this installation. It does not change or delete anything in Google Drive. Export that report date again to create a fresh canonical file."
        case .missingOrInaccessible:
            "Drive cannot distinguish permanent deletion from lost access here. Continuing forgets only this installation’s identity and may create a duplicate if the original still exists but is inaccessible. No Drive item is changed until you export again."
        }
    }
}

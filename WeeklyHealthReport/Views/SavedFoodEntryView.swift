import SwiftUI
import FoodLedgerApplication
import FoodLedgerDomain
import FoodLedgerPresentation

/// Read-only saved entry (#197), pushed from the Food Log or Home. Content loads separately
/// from the edit model, so it never opens blank; Edit opens Confirm in edit mode.
struct SavedFoodEntryView: View {
    @StateObject private var model: SavedFoodEntryViewModel
    /// Save as favourite from the saved entry (owner decision A); nil hides it.
    @StateObject private var favourites: FavouriteSaveModelBox
    /// The display locale the saved values' numbers are formatted in, as on Confirm.
    @Environment(\.locale) private var locale
    private let calendar: Calendar
    private let now: () -> Date
    /// The logged label photo's bytes, read from the protected attachments directory.
    private let photoBytes: (AttachmentDescriptor) -> Data?
    /// Settings › Developer tools is on: a label estimate also lists both releases and decisions.
    private let developerTools: Bool
    /// The entry's approved estimates with their labels and notices (estimates on catalogue v2); read only here.
    private let estimateRows: () -> [ApprovedEstimateRow]?
    /// Read once when the entry appears (a store read and a hash), never in `body`.
    @State private var estimates: [ApprovedEstimateRow]? = []
    @State private var showsEdit = false
    @State private var misreadReport: PastedLabelMisreadPreviewModel?
    @Environment(\.dismiss) private var dismiss

    init(model: @autoclosure @escaping () -> SavedFoodEntryViewModel,
         favourites: @autoclosure @escaping () -> FavouriteSaveModel? = nil,
         calendar: Calendar, now: @escaping () -> Date, photoBytes: @escaping (AttachmentDescriptor) -> Data? = { _ in nil },
         developerTools: Bool = false, estimateRows: @escaping () -> [ApprovedEstimateRow]? = { [] }) {
        self.estimateRows = estimateRows
        self.photoBytes = photoBytes
        self.developerTools = developerTools
        _model = StateObject(wrappedValue: model())
        _favourites = StateObject(wrappedValue: FavouriteSaveModelBox(favourites()))
        self.calendar = calendar
        self.now = now
    }

    var body: some View {
        content
            .navigationTitle(title)
            .task { estimates = estimateRows() }
            .toolbar {
                if model.phase == .loaded {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit") { if model.beginEdit() != nil { showsEdit = true } }
                            .accessibilityHint("Opens this entry for editing. The original is kept as history.")
                    }
                }
            }
            .task { await model.load() }
            .navigationDestination(isPresented: $showsEdit) {
                if let edit = model.editModel {
                    SavedEntryEditHost(model: edit) {
                        showsEdit = false
                        Task { await model.finishEdit() }
                    }
                }
            }
            .alert(FoodLogText.removeAlertTitle, isPresented: $model.confirmsRemoval) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) { Task { await model.confirmRemoval() } }
            } message: { Text(FoodLogText.removeAlertMessage) }
            .alert("Entry unchanged", isPresented: Binding(get: { model.changeAlert != nil }, set: { if !$0 { model.changeAlert = nil } })) {
                Button("OK") { model.changeAlert = nil }
            } message: { Text(model.changeAlert.map(FoodLogText.changeAlert) ?? "") }
            .onChange(of: model.didRemove) { _, removed in if removed { dismiss() } }
            // The favourite pins the current version, so an edit re-reads its state.
            .onChange(of: model.detail?.logItemVersionID, initial: true) { _, id in
                if let id { favourites.model?.refresh([id]) }
            }
    }

    /// Each state has its own title, so missing and failed are distinct even to VoiceOver.
    private var title: String {
        switch model.phase {
        case .loading, .loaded: "Saved entry"
        case .missing: "Saved entry unavailable"
        case .failed: "Could not open saved food"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Loading saved food").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .missing:
            recovery("Saved entry unavailable", message: "This entry is no longer available. Go back and refresh the food log, or retry.")
        case .failed:
            recovery("Could not open saved food", message: "Your saved food is unchanged. Retry, or go back to the food log.")
        case .loaded:
            if let detail = model.detail { loaded(detail) }
        }
    }

    private func loaded(_ detail: SavedFoodEntryDetail) -> some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(detail.name).font(.title3.weight(.semibold))
                    Text("\(FoodLogText.keepingUnitsAttached(FoodLogText.savedAmount(detail))) · \(FoodLogText.when(detail.occurredAt, now: now(), calendar: calendar))")
                        .foregroundStyle(.secondary)
                    if let serving = PastedLabelSavedEntryText.servingSizeLine(detail) {
                        Text(serving).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let estimate = FoodLogText.headerEstimate(detail) {
                        Text(estimate).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            if model.editUnavailable {
                Section {
                    Label("This entry can’t be edited right now", systemImage: "exclamationmark.triangle")
                    Text("Its saved source could not be verified. The entry is unchanged.").font(.footnote).foregroundStyle(.secondary)
                    Button("Retry") { if model.beginEdit() != nil { showsEdit = true } }.frame(minHeight: 44)
                }
            }
            nutrition(detail)
            // Estimates on catalogue v2: each estimated nutrient with its label and tier in words, and
            // "Left out by you" or "Estimate left out when this was logged" for a saved unknown.
            if let estimates {
                ApprovedEstimateSection(rows: estimates)
            } else {
                Section(ApprovedEstimateText.sectionTitle) {
                    Text(ApprovedEstimateText.savedRowsUnavailable).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if detail.pastedLabel != nil { pastedLabel(detail) }
            if LabelPhotoSavedEntryText.isLabelPhoto(detail) { labelPhoto(detail) }
            if let estimate = detail.labelEstimate { labelEstimate(estimate) }
            if let saving = favourites.model, !detail.isPlainWater {
                FavouriteSaveSection(model: saving, logItemVersionID: detail.logItemVersionID)
            }
            Section("Source") {
                Text(FoodLogText.source(detail))
                if let variant = detail.variant { Text(variant).font(.subheadline).foregroundStyle(.secondary) }
                // #306: a pasted label's fortification is shown once, as "Fortification on the label".
                ForEach(Array(PastedLabelSavedEntryText.sourceDecisions(detail).enumerated()), id: \.offset) { _, decision in
                    LabeledContent(FoodLogText.facet(decision.facet), value: FoodLogText.decision(decision))
                }
            }
            Section("History") {
                ForEach(Array(detail.history.enumerated()), id: \.offset) { _, event in
                    LabeledContent(FoodLogText.history(event.kind, now: now(), calendar: calendar),
                                   value: FoodLogText.when(event.at, now: now(), calendar: calendar))
                }
            }
            Section {
                Button("Remove from log", role: .destructive) { model.confirmsRemoval = true }
                    .frame(minHeight: 44)
            } footer: { Text(FoodLogText.savedEntryFootnote) }
        }
    }

    /// A logged label photo (#316): the photo when it is on this device, who read it, and how
    /// each checked value was resolved.
    @ViewBuilder
    private func labelPhoto(_ detail: SavedFoodEntryDetail) -> some View {
        Section(LabelPhotoSavedEntryText.sectionTitle) {
            if let descriptor = detail.labelPhotoAttachment, let bytes = photoBytes(descriptor), let image = UIImage(data: bytes) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                    .accessibilityLabel("Label photo")
            } else {
                Text(LabelPhotoText.photoNotOnDevice).font(.subheadline).foregroundStyle(.secondary)
            }
            if let line = LabelPhotoSavedEntryText.sourceLine(detail) { Text(line).font(.subheadline) }
            // Confirm column choice (#502 P3, test 9): a switched column is named as on Confirm.
            if let line = LabelPhotoSavedEntryText.readFromLine(detail) { Text(line).font(.subheadline) }
            if let fortification = detail.labelPhotoFortification {
                LabeledContent(PastedLabelFortificationText.title, value: fortification)
            }
            ForEach(LabelPhotoSavedEntryText.stateLines(detail), id: \.self) { Text($0).font(.caption) }
        }
    }

    /// A label estimate layer (docs/label-estimate-merge-v1.md section 8): the row, the confirmed
    /// cocoa percentage and the keys it estimated; Developer tools adds releases and decisions.
    @ViewBuilder
    private func labelEstimate(_ estimate: SavedFoodEntryDetail.LabelEstimateDetail) -> some View {
        Section(LabelEstimateSavedEntryText.sectionTitle) {
            Text(LabelEstimateSavedEntryText.sourceLine(estimate)).font(.subheadline)
            Text(LabelEstimateSavedEntryText.cocoaLine(estimate)).font(.caption)
            if let keys = LabelEstimateSavedEntryText.keysLine(estimate) { Text(keys).font(.caption) }
            // An Open Food Facts entry names each filled value's state (docs/off-label-estimate-v1.md rule 6).
            ForEach(LabelEstimateSavedEntryText.stateLines(estimate), id: \.self) { Text($0).font(.caption) }
            if developerTools {
                ForEach(LabelEstimateSavedEntryText.developerLines(estimate), id: \.self) {
                    Text($0).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }
    }

    /// A logged pasted label (#93): where its values came from, and Report a misread.
    @ViewBuilder
    private func pastedLabel(_ detail: SavedFoodEntryDetail) -> some View {
        Section(PastedLabelSavedEntryText.sectionTitle) {
            if let line = PastedLabelSavedEntryText.sourceLine(detail) { Text(line).font(.subheadline) }
            // Confirm column choice (#502 P2, test 9): a switched column is named as on Confirm.
            if let line = PastedLabelSavedEntryText.readFromLine(detail) { Text(line).font(.subheadline) }
            if let note = PastedLabelSavedEntryText.basisHintNote(detail) { Text(note).font(.caption) }
            if let fortification = detail.pastedLabelFortification {
                LabeledContent(PastedLabelFortificationText.title, value: fortification)
            }
            ForEach(PastedLabelSavedEntryText.originLines(detail), id: \.self) { Text($0).font(.caption) }
            if let report = PastedLabelSavedEntryText.reportText(detail) {
                Button(PastedLabelText.reportMisread) { misreadReport = PastedLabelMisreadPreviewModel(report: report) }
                    .frame(minHeight: 44)
                    .accessibilityHint("Opens a preview you can edit, share or cancel. Nothing is sent automatically.")
            }
        }
        .sheet(item: $misreadReport) { PastedLabelMisreadPreviewSheet(model: $0) { misreadReport = nil } }
    }

    @ViewBuilder
    private func nutrition(_ detail: SavedFoodEntryDetail) -> some View {
        switch detail.nutrition {
        case let .calculated(totals):
            Section("Nutrition") {
                ForEach(FoodLogDayContent.entryFlagKeys, id: \.rawValue) { key in
                    if let total = totals.first(where: { $0.key == key }) {
                        LabeledContent(FoodLogText.label(key), value: PastedLabelSavedEntryText.value(total, detail: detail, locale: locale))
                    }
                }
                DisclosureGroup("All nutrients") {
                    ForEach(totals.filter { !FoodLogDayContent.entryFlagKeys.contains($0.key) }, id: \.key.rawValue) { total in
                        LabeledContent(FoodLogText.label(total.key), value: PastedLabelSavedEntryText.value(total, detail: detail, locale: locale))
                    }
                }
            }
        case let .notCalculable(reason):
            Section("Nutrition") {
                Text(FoodLogText.notCalculableTitle())
                Text(FoodLogText.notCalculableReason(reason)).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func recovery(_ title: String, message: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.circle")
        } description: {
            Text(message)
        } actions: {
            Button("Retry") { Task { await model.load() } }
            Button("Back") { dismiss() }
        }
    }
}

/// Holds an optional favourite saving model for `@StateObject` ownership.
final class FavouriteSaveModelBox: ObservableObject {
    let model: FavouriteSaveModel?
    init(_ model: FavouriteSaveModel?) { self.model = model }
}

/// Confirm in edit mode, hosted by the saved entry (#197). Its own type so tests render the
/// real host.
struct SavedEntryEditHost: View {
    @ObservedObject var model: FoodConfirmationViewModel
    let finish: () -> Void

    var body: some View {
        FoodConfirmationView(model: model, leave: finish)
    }
}

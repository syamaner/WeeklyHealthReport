import FoodLedgerApplication
import SwiftUI

/// The Label photo screen (docs/label-photo-ai-prefill-v1.md 4.1 and 7.1 to 7.2). Native grouped
/// style, Dynamic Type, VoiceOver labels and 44 pt targets; states are said in words.
public struct LabelPhotoScreenView: View {
    @ObservedObject private var model: LabelPhotoScreenModel
    private let views: any LabelPhotoViewFactory
    private let openSettings: () -> Void
    private let openRouterSettings: () -> Void
    private let pasteLabel: () -> Void
    private let searchFoods: () -> Void
    private let leave: () -> Void

    public init(model: LabelPhotoScreenModel, views: any LabelPhotoViewFactory, openSettings: @escaping () -> Void,
                openRouterSettings: @escaping () -> Void, pasteLabel: @escaping () -> Void, searchFoods: @escaping () -> Void,
                leave: @escaping () -> Void) {
        self.model = model; self.views = views; self.openSettings = openSettings; self.openRouterSettings = openRouterSettings
        self.pasteLabel = pasteLabel; self.searchFoods = searchFoods; self.leave = leave
    }

    public var body: some View {
        Form {
            photoSection
            Section {
                TextField("Name", text: $model.name).accessibilityLabel("Name, required").frame(minHeight: 44)
                    .accessibilityIdentifier("labelPhoto.name")
                TextField("Brand (optional)", text: $model.brand).frame(minHeight: 44)
            } footer: { Text("Name and brand are saved with the entry and never sent.") }
            labelChoiceSection
            readSection
            outcomeSection
            Section {
                Button(LabelPhotoText.leave, role: .destructive) { model.leave(); leave() }.frame(minHeight: 44)
            }
        }
        .navigationTitle(LabelPhotoText.screenTitle)
        .task { await model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            model.settingsChanged()
        }
        .labelPhotoCover(isPresented: $model.cropping) {
            if let photo = model.photo {
                NavigationStack {
                    views.crop(photo: photo, initial: model.crop, use: { model.useCrop($0) }, cancel: { model.cancelCrop() })
                        .navigationTitle(LabelPhotoText.cropTitle)
                }
            }
        }
    }

    @ViewBuilder private var photoSection: some View {
        Section {
            if let prepared = model.prepared {
                views.preparedPhoto(prepared.bytes)
                    .accessibilityLabel(LabelPhotoText.photoAccessibilityLabel)
                HStack {
                    Button(LabelPhotoText.retake) { model.retake() }.frame(minHeight: 44)
                    Spacer()
                    Button(LabelPhotoText.adjustCrop) { model.cropping = true }.frame(minHeight: 44)
                        .accessibilityIdentifier("labelPhoto.adjustCrop")
                }
                .buttonStyle(.borderless)
                .disabled(model.isBusy)
            } else {
                if let failure = model.preparationFailure {
                    Label(failure, systemImage: "exclamationmark.triangle").accessibilityIdentifier("labelPhoto.preparationFailure")
                }
                if model.cameraDenied {
                    Text(LabelPhotoText.cameraDenied)
                    Button(LabelPhotoText.openSettings, action: openSettings).frame(minHeight: 44)
                }
                views.sourceButtons(photo: { model.choose($0) }, cameraDenied: { model.cameraWasDenied() })
            }
        }
    }

    /// The Label choice (docs/label-photo-ai-uk-v1.md U1; it replaces the Japan J3 switch): Taiwan,
    /// Japanese or UK English, Taiwan when nothing is remembered, remembered on this device, and fixed
    /// while a read is under way. It is not a consent: nothing is sent until Read is tapped.
    @ViewBuilder private var labelChoiceSection: some View {
        Section {
            Picker(LabelPhotoText.labelChoiceTitle, selection: Binding(get: { model.labelFormat }, set: { model.setLabelFormat($0) })) {
                ForEach(LabelPhotoFormat.allCases, id: \.self) { format in
                    Text(LabelPhotoText.labelChoiceName(format)).tag(format)
                }
            }
            .frame(minHeight: 44)
            .disabled(model.isBusy)
            .accessibilityHint(LabelPhotoText.labelChoiceHint)
            .accessibilityIdentifier("labelPhoto.labelChoice")
        } footer: {
            Text(LabelPhotoText.labelChoiceFooter(model.labelFormat))
        }
    }

    @ViewBuilder private var readSection: some View {
        Section {
            if let blocker = model.blocker {
                Label(blocker.text, systemImage: "exclamationmark.circle").accessibilityIdentifier("labelPhoto.blocker")
                if let action = blocker.action {
                    Button(action) { blocker == .offline ? pasteLabel() : openRouterSettings() }.frame(minHeight: 44)
                }
            }
            if let progress = model.progressText {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(progress).accessibilityIdentifier("labelPhoto.progress")
                }
                Button(LabelPhotoText.cancel) { model.cancel() }.frame(minHeight: 44).accessibilityIdentifier("labelPhoto.cancel")
            } else if model.showsReadButton {
                Button { model.readTapped() } label: {
                    Text(LabelPhotoText.readButton).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canRead)
                .accessibilityIdentifier("labelPhoto.read")
            }
        }
    }

    @ViewBuilder private var outcomeSection: some View {
        switch model.phase {
        case .needsName:
            Section {
                Text(LabelPhotoText.nameNeeded).accessibilityIdentifier("labelPhoto.nameNeeded")
                Button { model.continueToConfirm() } label: {
                    Text(LabelPhotoText.continueToConfirm).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.hasName)
                .accessibilityIdentifier("labelPhoto.continue")
            }
        case let .declined(messages):
            Section {
                ForEach(messages, id: \.self) { Text($0) }
                otherRoutes
            }
            .accessibilityIdentifier("labelPhoto.declined")
        case let .failed(message):
            Section {
                Text(message).accessibilityIdentifier("labelPhoto.failure")
                // The one primary action after a failure: Read label with AI is hidden (`showsReadButton`).
                Button { model.readTapped() } label: {
                    Text(LabelPhotoText.tryAgain).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canRead)
                .accessibilityIdentifier("labelPhoto.tryAgain")
                otherRoutes
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var otherRoutes: some View {
        Button(LabelPhotoText.pasteLabel, action: pasteLabel).frame(minHeight: 44)
        Button(LabelPhotoText.searchFoods, action: searchFoods).frame(minHeight: 44)
    }

}

/// Confirm's "Label photo" and "Nutrition from the photo" sections (4.2 items 4 and 5, 5, 7.3).
public struct LabelPhotoSourceSections: View {
    @ObservedObject private var model: LabelPhotoSourceModel
    private let views: any LabelPhotoViewFactory
    private let retake: (() -> Void)?
    @State private var showsFullScreen = false
    @State private var correcting: LabelPhotoSourceModel.Row?
    @State private var correctionText = ""
    @State private var correctionComparator = "="
    @State private var showsPhotoAtLargeSizes = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    public init(model: LabelPhotoSourceModel, views: any LabelPhotoViewFactory, retake: (() -> Void)?) {
        self.model = model; self.views = views; self.retake = retake
    }

    public var body: some View {
        Section(LabelPhotoText.photoSectionTitle) {
            // A compact strip with Show photo at accessibility sizes (section 5).
            if !dynamicTypeSize.isAccessibilitySize || showsPhotoAtLargeSizes {
                views.pane(model.imageBytes, focus: model.focus, fullScreen: { showsFullScreen = true })
                    .frame(height: 300)
                    .accessibilityElement(children: .contain)
            } else {
                Button(LabelPhotoText.showPhoto) { showsPhotoAtLargeSizes = true }.frame(minHeight: 44)
            }
            if let message = model.focus?.message { Text(message).accessibilityIdentifier("labelPhoto.focusMessage") }
            if let retake {
                Button(LabelPhotoText.retakeOrAdjust, action: retake).frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $showsFullScreen) {
            views.fullScreenPane(model.imageBytes, focus: model.focus, done: { showsFullScreen = false })
        }
        // A printed range's numbers follow the view's locale.
        .onAppear { if model.displayLocale != locale { model.displayLocale = locale } }
        .onChange(of: locale) { _, new in model.displayLocale = new }
        Section {
            Text(LabelPhotoText.honestyNote).font(.subheadline).accessibilityIdentifier("labelPhoto.honesty")
            if let summary = model.attentionSummary {
                Text(summary).font(.subheadline.weight(.semibold)).accessibilityIdentifier("labelPhoto.attentionSummary")
            }
            Text(model.sourceLine).font(.footnote).foregroundStyle(.secondary)
            // Confirm column choice (16.6): after a switch, what the previous column printed and this one does not.
            if let note = model.columnNote {
                Label(note, systemImage: "info.circle").font(.subheadline).accessibilityIdentifier("labelPhoto.columnNote")
            }
            ForEach(model.notes, id: \.self) { note in
                Text(note).font(.footnote).accessibilityIdentifier("labelPhoto.note")
            }
            ForEach(model.checkItems) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Label(item.text, systemImage: "exclamationmark.triangle")
                    Text(item.values).font(.footnote).foregroundStyle(.secondary)
                    if !item.resolved && item.offersGroupAction {
                        Button(LabelPhotoText.checkedThem) { model.checkGroup(item.id) }.frame(minHeight: 44)
                    }
                }
            }
            ForEach(model.rows + model.servingRows) { row in rowView(row) }
            if let failure = model.actionFailure { Text(failure).foregroundStyle(.red) }
        } header: {
            Text(LabelPhotoText.valuesSectionTitle)
        } footer: {
            Text(LabelPhotoText.sourceFooter)
        }
        .alert(correcting?.correctionDialogTitle ?? LabelPhotoText.correctTitle, isPresented: Binding(get: { correcting != nil }, set: { if !$0 { correcting = nil } })) {
            TextField(correcting?.unit ?? "", text: $correctionText).labelPhotoDecimalPad()
            Button(LabelPhotoText.correctSave) {
                // A refused value is said in the section (model.actionFailure), beside the rows.
                if let row = correcting { model.correct(row.id, text: correctionText, comparator: correctionComparator) }
                correcting = nil
            }
            Button(LabelPhotoText.cancel, role: .cancel) { correcting = nil }
        } message: {
            if let row = correcting { Text("\(row.correctionTitle), \(row.column.isEmpty ? row.unit : row.column), in \(row.unit)") }
        }
        .onChange(of: model.focus) { _, focus in
            if let announcement = model.focusAnnouncement, focus != nil {
                AccessibilityNotification.Announcement(announcement).post()
            }
        }
    }

    private func rowView(_ row: LabelPhotoSourceModel.Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { model.show(row.id) } label: {
                rowLabel(row)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.accessibilityLabel)
            .accessibilityHint(row.showOnPhotoLabel)
            .accessibilityIdentifier("labelPhoto.row.\(row.id)")
            if row.state.needsCheck || (!row.actions.isEmpty && row.isAttentionItem) || row.actions.count > 1 {
                if dynamicTypeSize.isAccessibilitySize {
                    // At accessibility sizes the actions stack, each the full width, so no label is cut short.
                    VStack(alignment: .leading, spacing: 8) { actionButtons(row) }
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    // All the actions on one line when they fit; otherwise the first on its own line and
                    // the others side by side under it, so they never stack in a ragged column at the
                    // default text size.
                    ViewThatFits(in: .horizontal) {
                        HStack { actionButtons(row) }
                        VStack(alignment: .leading, spacing: 8) {
                            firstActionButton(row)
                            HStack { otherActionButtons(row) }
                        }
                        VStack(alignment: .leading) { actionButtons(row) }
                    }
                }
            } else if row.actions.contains(.correct) {
                Button { startCorrection(row) } label: { actionLabel(row.correctTitle) }
                    .frame(minHeight: 44).buttonStyle(.borderless)
                    .accessibilityLabel(row.spokenWithRow(row.correctTitle))
                    .accessibilityIdentifier("labelPhoto.correct.\(row.id)")
            }
        }
    }

    /// The row's title, state and value: side by side, or stacked at accessibility sizes so the state
    /// and title wrap between words instead of being squeezed beside the value.
    @ViewBuilder private func rowLabel(_ row: LabelPhotoSourceModel.Row) -> some View {
        let title = Text(row.column.isEmpty ? row.title : "\(row.title), \(row.column)").fixedSize(horizontal: false, vertical: true)
        let state = Label(row.state.text, systemImage: row.state.needsCheck ? "exclamationmark.circle.fill"
                            : [.notStored, .notDeclared, .preparedNotStored].contains(row.state) ? "minus.circle" : "checkmark.circle")
            .font(.footnote)
            .foregroundStyle(row.state.needsCheck ? Color.orange : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
        // A secondary line: what the label printed on a row left unknown or a not-declared row with the
        // person's value, and what a UK salt or kJ row is stored as.
        let secondary = ForEach(row.secondaryLines, id: \.self) { line in
            Text(line).font(.footnote).foregroundStyle(.secondary).monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                title
                if !row.trailingValue.isEmpty {
                    Text(row.trailingValue).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                }
                state
                secondary
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    title
                    state
                    secondary
                }
                Spacer(minLength: 8)
                Text(row.trailingValue).monospacedDigit()
            }
        }
    }

    /// An action's label, wrapping in full at accessibility sizes.
    @ViewBuilder private func actionLabel(_ text: String) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            Text(text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(text)
        }
    }

    /// The row's actions in their fixed order: Matches (or Seen), Correct, Leave unknown.
    private func orderedActions(_ row: LabelPhotoSourceModel.Row) -> [LabelPhotoSourceModel.Action] {
        [.matches, .correct, .leaveUnknown].filter { row.actions.contains($0) }
    }

    @ViewBuilder private func actionButtons(_ row: LabelPhotoSourceModel.Row) -> some View {
        ForEach(orderedActions(row), id: \.self) { actionButton($0, row) }
    }

    @ViewBuilder private func firstActionButton(_ row: LabelPhotoSourceModel.Row) -> some View {
        if let first = orderedActions(row).first { actionButton(first, row) }
    }

    @ViewBuilder private func otherActionButtons(_ row: LabelPhotoSourceModel.Row) -> some View {
        ForEach(Array(orderedActions(row).dropFirst()), id: \.self) { actionButton($0, row) }
    }

    @ViewBuilder private func actionButton(_ action: LabelPhotoSourceModel.Action, _ row: LabelPhotoSourceModel.Row) -> some View {
        switch action {
        case .matches:
            Button { model.matches(row.id) } label: { actionLabel(row.matchesTitle) }.frame(minHeight: 44).fixedSize(horizontal: false, vertical: true).buttonStyle(.bordered)
                .accessibilityLabel(row.matchesAccessibilityLabel)
                .accessibilityIdentifier("labelPhoto.matches.\(row.id)")
        case .correct:
            Button { startCorrection(row) } label: { actionLabel(row.correctTitle) }.frame(minHeight: 44).fixedSize(horizontal: false, vertical: true).buttonStyle(.bordered)
                .accessibilityLabel(row.correctAccessibilityLabel)
                .accessibilityIdentifier("labelPhoto.correct.\(row.id)")
        case .leaveUnknown:
            Button { model.leaveUnknown(row.id) } label: { actionLabel(row.leaveUnknownTitle) }.frame(minHeight: 44).fixedSize(horizontal: false, vertical: true).buttonStyle(.bordered)
                .accessibilityLabel(row.leaveUnknownAccessibilityLabel)
                .accessibilityIdentifier("labelPhoto.leaveUnknown.\(row.id)")
        }
    }

    private func startCorrection(_ row: LabelPhotoSourceModel.Row) {
        correctionText = row.correctionPrefill; correctionComparator = "="; correcting = row
    }
}

extension View {
    /// Full screen on iOS; a sheet elsewhere (the package also builds for macOS).
    @ViewBuilder func labelPhotoCover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }

    @ViewBuilder func labelPhotoDecimalPad() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }
}

import HubAPI
import HubCore
import HubDesign
import PhotosUI
import SwiftUI

/// "Nouveau repas", "Repas · <jour>" or "Modifier le repas" (DESIGN §7.10): the time, a photo or
/// a dashed well, the five moments, a few words. Saving closes the sheet at once; the card shows
/// the upload, the outbox or the failure on the day.
struct MealSheet: View {
    enum Mode {
        case new(day: LocalDay, capture: MealsRoute.Capture?)
        case edit(Meal)
    }

    let mode: Mode
    @Environment(MealsStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MealDraft?
    @State private var showsCamera = false
    @State private var showsLibrary = false
    @State private var libraryItem: PhotosPickerItem?
    @State private var confirmsDiscard = false
    @State private var didOfferCapture = false
    @State private var validationTrigger = 0
    @FocusState private var textFocused: Bool

    var body: some View {
        Group {
            if let draft {
                form(draft)
            } else {
                Color.clear
            }
        }
        .onAppear(perform: prepare)
    }

    private func prepare() {
        guard draft == nil else { return }
        switch mode {
        case .new(let day, _):
            draft = MealDraft(day: day, now: MealsClock.now(mode: model.mode))
        case .edit(let meal):
            draft = MealDraft(editing: meal)
        }
    }

    private var today: LocalDay { MealsClock.today(mode: model.mode) }

    @ViewBuilder private func form(_ draft: MealDraft) -> some View {
        Form {
            // "Noter un repas" (`capture: .text`) opens on the words, focused; every other way in
            // opens on the photo well (DESIGN §7.10).
            if writesFirst {
                textSection(draft)
                photoSection(draft)
            } else {
                photoSection(draft)
                textSection(draft)
            }
        }
        .formStyle(.grouped)
        .tint(Color.hub.tint)
        .animation(HubMotion.spring, value: draft.showsValidation && !draft.isValid)
        .navigationTitle(MealsCopy.sheetTitle(day: draft.day, today: today, editing: draft.editing != nil))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: cancel) {
                    Label(CommonCopy.cancel, systemImage: "xmark")
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) {
                    Label(CommonCopy.save, systemImage: "checkmark")
                }
                .disabled(draft.isPreparingPhoto)
            }
        }
        .interactiveDismissDisabled(draft.isDirty)
        .confirmationDialog(CommonCopy.discardTitle, isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button(CommonCopy.discardConfirm, role: .destructive) { dismiss() }
            Button(CommonCopy.discardKeep, role: .cancel) {}
        }
        .photosPicker(isPresented: $showsLibrary, selection: $libraryItem, matching: .images, preferredItemEncoding: .compatible)
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            libraryItem = nil
            Task { await load(item, into: draft) }
        }
        #if os(iOS)
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { data in
                    showsCamera = false
                    Task { await use(data, in: draft) }
                } onCancel: {
                    showsCamera = false
                }
                .ignoresSafeArea()
            }
        #endif
        .onAppear(perform: offerCapture)
        .task {
            // Once the sheet has settled: a field focused during the presentation is dropped.
            guard writesFirst else { return }
            try? await Task.sleep(for: .milliseconds(450))
            textFocused = true
        }
        .sensoryFeedback(.error, trigger: validationTrigger)
        .tint(Color.hub.tint)
        .presentationDetents([.large])
        #if os(macOS)
            .frame(minWidth: 460, idealWidth: 520, minHeight: 560, idealHeight: 680)
        #endif
    }

    private var writesFirst: Bool {
        if case .new(_, .text?) = mode { true } else { false }
    }

    /// The photo well, then the time and the moment.
    @ViewBuilder private func photoSection(_ draft: MealDraft) -> some View {
        @Bindable var draft = draft
        Section {
            PhotoWell(draft: draft, camera: openCamera, library: { showsLibrary = true })
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }

        Section {
            DatePicker(selection: $draft.time, displayedComponents: .hourAndMinute) {
                Label(MealsCopy.string("meals.sheet.time"), systemImage: "clock")
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label(MealsCopy.string("meals.sheet.moment"), systemImage: "fork.knife")
                MomentPicker(selection: draft.moment) { draft.choose($0) }
            }
            .padding(.vertical, Spacing.xs)
        }
    }

    /// The few words, with their count and the footnote.
    @ViewBuilder private func textSection(_ draft: MealDraft) -> some View {
        @Bindable var draft = draft
        Section {
            TextField(
                MealsCopy.string("meals.sheet.text.label"), text: $draft.text,
                prompt: Text(MealsCopy.string("meals.sheet.text.placeholder")), axis: .vertical
            )
                .labelsHidden()
                .lineLimit(3...10)
                .focused($textFocused)
                .accessibilityLabel(MealsCopy.string("meals.sheet.text.label"))
            if draft.text.count > MealDraft.textLimit - 100 {
                Text(MealsCopy.string("meals.sheet.count \(draft.text.count)"))
                    .font(.hub.meta)
                    .foregroundStyle(draft.text.count >= MealDraft.textLimit ? Color.hub.statusPendingText : .secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        } footer: {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if draft.showsValidation, !draft.isValid {
                    Label(MealsCopy.string("meals.sheet.validation"), systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(Color.hub.statusAttentionText)
                        .font(.hub.footnote.weight(.medium))
                        .transition(.opacity)
                }
                Text(MealsCopy.string("meals.sheet.footnote"))
            }
        }
    }

    /// The camera quick action and "Photo du repas" open the camera straight away; without a
    /// camera (the Mac, a simulator) the library comes up instead.
    private func offerCapture() {
        guard !didOfferCapture, case .new(_, .photo?) = mode else { return }
        didOfferCapture = true
        openCamera()
    }

    private func openCamera() {
        #if os(iOS)
        if CameraPicker.isAvailable {
            showsCamera = true
            return
        }
        #endif
        showsLibrary = true
    }

    private func load(_ item: PhotosPickerItem, into draft: MealDraft) async {
        draft.isPreparingPhoto = true
        defer { draft.isPreparingPhoto = false }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        await use(data, in: draft)
    }

    private func use(_ data: Data, in draft: MealDraft) async {
        draft.isPreparingPhoto = true
        defer { draft.isPreparingPhoto = false }
        if let jpeg = await PhotoProcessing.mealJPEG(from: data) {
            withAnimation(HubMotion.spring) { draft.photo = .picked(jpeg) }
        }
    }

    private func cancel() {
        if draft?.isDirty == true {
            confirmsDiscard = true
        } else {
            dismiss()
        }
    }

    private func save() {
        guard let draft else { return }
        guard draft.isValid else {
            draft.showsValidation = true
            validationTrigger += 1
            return
        }
        let input = draft.input()
        let photo = draft.pickedPhoto
        if let meal = draft.editing {
            let store = store
            let toasts = toasts
            Task {
                do {
                    try await store.update(meal, with: input, photo: photo)
                } catch {
                    toasts.show(MealsToasts.failure(error) {
                        Task { try? await store.update(meal, with: input, photo: photo) }
                    })
                }
            }
        } else {
            store.create(input, photo: photo)
        }
        dismiss()
    }
}

/// The photo preview with its menu, or the dashed well "Ajouter une photo".
private struct PhotoWell: View {
    let draft: MealDraft
    let camera: () -> Void
    let library: () -> Void

    var body: some View {
        Group {
            switch draft.photo {
            case .none:
                well
            case .existing(let name):
                preview(name: name, local: nil)
            case .picked(let data):
                preview(name: nil, local: data)
            }
        }
        .overlay {
            if draft.isPreparingPhoto {
                ZStack {
                    RoundedRectangle.hub(Radius.card).fill(.regularMaterial)
                    VStack(spacing: Spacing.s) {
                        ProgressView()
                        Text(MealsCopy.string("meals.sheet.photo.preparing"))
                            .font(.hub.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var well: some View {
        VStack(spacing: Spacing.m) {
            Image(systemName: "camera.fill")
                .font(.title2)
                .foregroundStyle(Color.hub.tint)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            Text(MealsCopy.string("meals.sheet.photo.add"))
                .font(.hub.cardTitle)
            // Stacked, full width, each its own one-line height: side by side they could squeeze
            // into tall pills on the cover display.
            VStack(spacing: Spacing.s) { buttons() }
                .frame(maxWidth: 320)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xxl)
        .padding(.horizontal, Spacing.l)
        .background {
            RoundedRectangle.hub(Radius.card)
                .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        }
        .background(Color.hubSecondaryGroupedBackground.opacity(0.5), in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    @ViewBuilder private func buttons() -> some View {
        #if os(iOS)
        Button(action: camera) {
            buttonLabel(MealsCopy.string("meals.sheet.photo.camera"), symbol: "camera")
                .foregroundStyle(Color.hub.onTint)
        }
        .buttonStyle(.borderedProminent)
        #endif
        Button(action: library) {
            buttonLabel(MealsCopy.string("meals.sheet.photo.library"), symbol: "photo.on.rectangle")
        }
        .buttonStyle(.bordered)
        .modifier(LibraryButtonStyle())
    }

    private func buttonLabel(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: HubSize.touchTarget - 12)
    }

    private func preview(name: String?, local: Data?) -> some View {
        MealPhoto(name: name, local: local)
            .aspectRatio(16 / 10, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Menu {
                    #if os(iOS)
                    Button(MealsCopy.string("meals.sheet.photo.camera"), systemImage: "camera", action: camera)
                    #endif
                    Button(MealsCopy.string("meals.sheet.photo.library"), systemImage: "photo.on.rectangle", action: library)
                    Divider()
                    Button(MealsCopy.string("meals.sheet.photo.remove"), systemImage: "trash", role: .destructive) {
                        withAnimation(HubMotion.spring) { draft.photo = .none }
                    }
                } label: {
                    Label(MealsCopy.string("meals.sheet.photo.replace"), systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: HubSize.touchTarget, height: HubSize.touchTarget)
                        .background(.regularMaterial, in: .circle)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .padding(Spacing.s)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(MealsCopy.string("meals.card.photo"))
    }
}

/// On the Mac the library is the only source, so it takes the prominent style.
private struct LibraryButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        content.buttonStyle(.borderedProminent)
        #else
        content
        #endif
    }
}

/// The five moment chips; the one picked takes the tint.
struct MomentPicker: View {
    let selection: MealMoment
    let choose: (MealMoment) -> Void

    var body: some View {
        FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.s) {
            ForEach(MealMoment.offered, id: \.self) { moment in
                FilterChip(
                    MealsCopy.moment(moment),
                    symbol: MealsCopy.momentSymbol(moment),
                    isOn: Binding(get: { selection == moment }, set: { if $0 { choose(moment) } })
                )
            }
        }
    }
}

/// The failure toast of a write: the error's copy and "Réessayer".
enum MealsToasts {
    @MainActor
    static func failure(_ error: any Error, retry: (@MainActor () -> Void)?) -> ToastItem {
        let error = error as? APIError ?? .transport(description: String(describing: error))
        return ToastItem(
            ErrorCopy.message(for: error.errorCase),
            symbol: "exclamationmark.triangle.fill",
            symbolColor: Color.hub.statusAttention,
            actionTitle: CommonCopy.retry,
            duration: 6,
            action: retry)
    }
}

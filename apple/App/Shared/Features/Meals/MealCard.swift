import HubCore
import HubDesign
import SwiftUI

/// What a card can do; each one is also a context menu item and a VoiceOver action.
struct MealCardActions {
    var openPhoto: (() -> Void)?
    var edit: (() -> Void)?
    var correct: (() -> Void)?
    var delete: (() -> Void)?
    var retryEstimate: (() -> Void)?
    var retrySend: (() -> Void)?
    var discard: (() -> Void)?
}

/// One meal (DESIGN §7.10): the photo at 16:10, the moment and time, the text, then the assistant's
/// estimate in its state. A meal still on its way shows its delivery instead.
struct MealCard: View {
    enum Delivery: Equatable {
        case synced
        case sending
        case queued
        case failed(String)
    }

    let moment: MealMoment
    let time: String
    let text: String
    let photoName: String?
    let localPhoto: Data?
    let estimate: EstimateState?
    let delivery: Delivery
    let actions: MealCardActions
    var photoNamespace: Namespace.ID?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasPhoto { photo }
            VStack(alignment: .leading, spacing: Spacing.m) {
                header
                if !text.isEmpty {
                    Text(text)
                        .font(.hub.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if let estimate, delivery != .sending {
                    EstimateBlock(state: estimate, retry: actions.retryEstimate)
                }
                deliveryLine
            }
            .padding(Spacing.cardPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hubSecondaryGroupedBackground, in: .rect(cornerRadius: Radius.card, style: .continuous))
        #if os(iOS)
            .contentShape(.contextMenuPreview, .rect(cornerRadius: Radius.card, style: .continuous))
        #endif
        .contextMenu { menuItems }
        .accessibilityElement(children: .combine)
        .accessibilityActions { accessibilityItems }
    }

    private var hasPhoto: Bool { localPhoto != nil || !(photoName ?? "").isEmpty }

    @ViewBuilder private var photo: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: Radius.card, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: Radius.card,
            style: .continuous)
        Button {
            actions.openPhoto?()
        } label: {
            MealPhoto(name: photoName, local: localPhoto)
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(shape)
                .overlay(alignment: .bottomTrailing) {
                    if delivery == .sending {
                        UploadRing()
                            .padding(Spacing.m)
                    }
                }
                .modifier(ZoomSource(id: photoName ?? "", namespace: photoNamespace))
        }
        .buttonStyle(.plain)
        .disabled(actions.openPhoto == nil)
        .accessibilityLabel(MealsCopy.string("meals.card.photo"))
        .accessibilityHint(MealsCopy.string("meals.card.photo.hint"))
    }

    @ViewBuilder private var header: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(spacing: Spacing.s) {
                    Text(time).font(.hub.meta).foregroundStyle(.secondary)
                    Spacer(minLength: Spacing.s)
                    menuButton
                }
                momentChip
            }
        } else {
            HStack(alignment: .center, spacing: Spacing.s) {
                momentChip
                Text(time)
                    .font(.hub.meta)
                    .foregroundStyle(.secondary)
                Spacer(minLength: Spacing.s)
                menuButton
            }
        }
    }

    private var momentChip: some View {
        Chip(MealsCopy.moment(moment), symbol: MealsCopy.momentSymbol(moment), tone: .domain(Color.hub.domainMeals))
    }

    @ViewBuilder private var menuButton: some View {
        if delivery == .synced || delivery == .queued {
            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .hubTouchTarget()
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(MealsCopy.string("meals.card.actions"))
        }
    }

    @ViewBuilder private var deliveryLine: some View {
        switch delivery {
        case .synced:
            EmptyView()
        case .sending:
            Label {
                Text(MealsCopy.string("meals.card.sending"))
            } icon: {
                ProgressView().controlSize(.mini)
            }
            .font(.hub.footnote)
            .foregroundStyle(.secondary)
        case .queued:
            Label(CommonCopy.pendingSend, systemImage: "arrow.triangle.2.circlepath")
                .font(.hub.footnote)
                .foregroundStyle(.secondary)
        case .failed(let message):
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.hub.footnote)
                    .foregroundStyle(Color.hub.statusAttentionText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Spacing.s) {
                    if let retry = actions.retrySend {
                        Button(CommonCopy.retry, systemImage: "arrow.clockwise", action: retry)
                            .buttonStyle(.bordered)
                    }
                    if let discard = actions.discard {
                        Button(MealsCopy.string("meals.card.discard"), systemImage: "trash", role: .destructive, action: discard)
                            .buttonStyle(.bordered)
                    }
                }
                .controlSize(.small)
                .buttonBorderShape(.capsule)
                .tint(Color.hub.tint)
            }
        }
    }

    @ViewBuilder private var menuItems: some View {
        if let edit = actions.edit {
            Button(CommonCopy.edit, systemImage: "pencil", action: edit)
        }
        if let correct = actions.correct {
            Button(MealsCopy.string("meals.action.correct"), systemImage: "slider.horizontal.3", action: correct)
        }
        if let open = actions.openPhoto, hasPhoto {
            Button(MealsCopy.string("meals.card.photo"), systemImage: "photo", action: open)
        }
        if let delete = actions.delete {
            Divider()
            Button(CommonCopy.delete, systemImage: "trash", role: .destructive, action: delete)
        }
    }

    @ViewBuilder private var accessibilityItems: some View {
        if let edit = actions.edit { Button(CommonCopy.edit, action: edit) }
        if let correct = actions.correct { Button(MealsCopy.string("meals.action.correct"), action: correct) }
        if let retry = actions.retryEstimate { Button(MealsCopy.string("meals.estimate.retry"), action: retry) }
        if let retry = actions.retrySend { Button(CommonCopy.retry, action: retry) }
        if let delete = actions.delete { Button(CommonCopy.delete, action: delete) }
        if let discard = actions.discard { Button(MealsCopy.string("meals.card.discard"), action: discard) }
    }
}

/// The assistant's estimate, in one of its three states (API §9.2): under way, shown, unavailable.
struct EstimateBlock: View {
    let state: EstimateState
    let retry: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            switch state {
            case .estimating:
                HStack(spacing: Spacing.s) {
                    ProgressView().controlSize(.small).tint(Color.hub.assistantText)
                    Text(MealsCopy.string("meals.estimate.running"))
                        .font(.hub.footnote.weight(.semibold))
                        .foregroundStyle(Color.hub.assistantText)
                }
                figures(MealEstimate(proteinG: 32, kcal: 640, fatG: 20, carbsG: 70, comment: "Portion moyenne"))
                    .redacted(reason: .placeholder)
                    .shimmering()
                    .accessibilityHidden(true)
            case .shown(let estimate):
                title(estimate)
                figures(estimate)
                if !estimate.comment.isEmpty {
                    Text(estimate.comment)
                        .font(.hub.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if estimate.lastAttemptFailed {
                    retryLine(MealsCopy.string("meals.estimate.failed_kept"))
                }
            case .unavailable:
                HStack(spacing: Spacing.s) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.secondary)
                    Text(MealsCopy.string("meals.estimate.unavailable"))
                        .font(.hub.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: Spacing.s)
                    if let retry {
                        Button(CommonCopy.retry, action: retry)
                            .font(.hub.footnote.weight(.semibold))
                            .buttonStyle(.borderless)
                            .tint(Color.hub.tint)
                            .hubTouchTarget(width: false)
                    }
                }
            }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hub.assistantFill, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .modifier(AssistantOutline())
        .animation(HubMotion.crossFade, value: state)
    }

    private func title(_ estimate: MealEstimate) -> some View {
        Label {
            Text(estimate.by == .user ? MealsCopy.string("meals.estimate.by_user") : MealsCopy.string("meals.estimate.title"))
        } icon: {
            Image(systemName: estimate.by == .user ? "person.crop.circle" : "sparkles")
        }
        .font(.hub.footnote.weight(.semibold))
        .foregroundStyle(Color.hub.assistantText)
    }

    private func figures(_ estimate: MealEstimate) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.l) {
                metric(estimate.proteinG, unit: MealsCopy.string("meals.estimate.protein_unit"))
                metric(estimate.kcal, unit: MealsCopy.string("meals.unit.kcal.short"))
            }
            let macros = [
                estimate.fatG.map { MealsCopy.string("meals.chip.fat \(MealsCopy.number($0))") },
                estimate.carbsG.map { MealsCopy.string("meals.chip.carbs \(MealsCopy.number($0))") },
            ].compactMap { $0 }
            if !macros.isEmpty {
                Text(macros.joined(separator: " · "))
                    .font(.hub.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func metric(_ value: Double, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
            Text(MealsCopy.number(value))
                .font(.hub.number(.title3))
                .contentTransition(.numericText(value: value))
            Text(unit)
                .font(.hub.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func retryLine(_ message: String) -> some View {
        HStack(spacing: Spacing.s) {
            Text(message)
                .font(.hub.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let retry {
                Button(CommonCopy.retry, action: retry)
                    .font(.hub.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
                    .tint(Color.hub.tint)
            }
        }
    }
}

/// Under Increase Contrast the the assistant block keeps a 1 pt tint outline (DESIGN §12.1).
private struct AssistantOutline: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if contrast == .increased {
                RoundedRectangle.hub(Radius.control).strokeBorder(Color.hub.tint, lineWidth: 1)
            }
        }
    }
}

/// A server photo by name, or the picked JPEG from memory while it is on its way.
struct MealPhoto: View {
    let name: String?
    let local: Data?
    var contentMode: ContentMode = .fill
    var maxPixelSize: CGFloat = 1200

    var body: some View {
        if let local {
            LocalPhoto(data: local, contentMode: contentMode, maxPixelSize: maxPixelSize)
        } else {
            HubImage(name, contentMode: contentMode, cornerRadius: 0, maxPixelSize: maxPixelSize)
        }
    }
}

/// A JPEG from memory, decoded once off the main actor.
private struct LocalPhoto: View {
    let data: Data
    let contentMode: ContentMode
    let maxPixelSize: CGFloat
    @State private var image: CGImage?

    var body: some View {
        Rectangle()
            .fill(.fill.quaternary)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: data) {
                let size = maxPixelSize
                let bytes = data
                image = await Task.detached(priority: .userInitiated) { PhotoProcessing.thumbnail(bytes, maxPixelSize: size) }.value
            }
    }
}

/// An indeterminate ring on a photo that is still uploading.
private struct UploadRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        ZStack {
            Circle().fill(.regularMaterial)
            Circle()
                .trim(from: 0, to: 0.7)
                .stroke(Color.hub.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .padding(Spacing.s)
                .rotationEffect(.degrees(spinning ? 360 : 0))
            Image(systemName: "arrow.up")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.hub.tint)
        }
        .frame(width: HubSize.touchTarget, height: HubSize.touchTarget)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spinning = true }
        }
        .accessibilityLabel(MealsCopy.string("meals.card.sending"))
    }
}

/// The thumbnail the photo viewer zooms out of (DESIGN §13.1), on iOS.
struct ZoomSource: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        #if os(iOS)
        if let namespace {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

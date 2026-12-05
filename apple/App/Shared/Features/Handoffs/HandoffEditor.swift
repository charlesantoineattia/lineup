import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// "Modifier" on a plain note (DESIGN §6.6): the title and the body as markdown source,
/// 20 000 characters at most, a counter from 90%, and a monospaced toggle. A `412` keeps the
/// draft and shows the version saved elsewhere beside it.
struct HandoffEditor: View {
    static let bodyLimit = 20_000
    static let titleLimit = 200

    @Binding var draft: HandoffEdit
    let current: Handoff
    let error: APIError?
    var margin: CGFloat = Spacing.screenMargin
    /// Mock screenshots only: the body field takes the focus, so the keyboard shows.
    var focusesBody = false
    @AppStorage("handoffs.editor.monospaced") private var monospaced = true
    @State private var showsCurrent = true
    @FocusState private var focus: Field?
    @ScaledMetric(relativeTo: .body) private var editorMinHeight: CGFloat = 120
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The height the scroll view shows, keyboard and bars taken out.
    @State private var viewport: CGFloat = 0
    /// Everything but the body field, padding included.
    @State private var chrome: CGFloat = 0

    enum Field: Hashable {
        case title, body
    }

    /// The body field takes the height left under the title while the page fits, so a long
    /// note scrolls in one place only. When it does not fit (large text, the keyboard up on the
    /// folded phone, a three-line title), the field keeps its minimum height and the page
    /// scrolls. One view tree in both cases, so the field never loses the focus.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                fields
            }
            .padding(.horizontal, margin)
            .padding(.vertical, Spacing.l)
            .hubReadingWidth()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                chrome = (height - editorHeight).rounded(.up)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            // The container is laid out inside the bars and above the keyboard already; the
            // content insets only say how far the content may scroll under them.
            geometry.containerSize.height
        } action: { _, height in
            viewport = height.rounded(.down)
        }
        .onAppear {
            if focusesBody { focus = .body }
        }
    }

    private var editorHeight: CGFloat {
        guard viewport > 0, chrome > 0 else { return editorMinHeight }
        return max(editorMinHeight, viewport - chrome)
    }

    @ViewBuilder
    private var fields: some View {
        if let banner { banner }
        if isChangedElsewhere {
            DisclosureGroup(isExpanded: $showsCurrent) {
                ScrollView {
                    MarkdownText(current.body, links: .disabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
                .padding(.top, Spacing.s)
            } label: {
                Text(HandoffsCopy.string("handoffs.edit.current_version"))
                    .font(.hub.cardTitle)
            }
            .hubCard()
        }
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(HandoffsCopy.string("handoffs.form.title")).hubSectionHeaderStyle()
            TextField(HandoffsCopy.string("handoffs.form.title"), text: limited($draft.title, Self.titleLimit), axis: .vertical)
                .lineLimit(1...3)
                .font(.hub.sectionTitle)
                .textFieldStyle(.plain)
                .focused($focus, equals: .title)
                .submitLabel(.next)
                .onSubmit { focus = .body }
                .padding(Spacing.m)
                .background(.fill.tertiary, in: .rect(cornerRadius: Radius.control, style: .continuous))
            if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                FieldError(HandoffsCopy.string("handoffs.form.error.title"))
            } else if let detail = fieldError("title") {
                FieldError(detail)
            }
        }
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                Text(HandoffsCopy.string("handoffs.form.body")).hubSectionHeaderStyle()
                Spacer()
                // At accessibility sizes the words would wrap into a block: the icon says it.
                Toggle(isOn: $monospaced) {
                    Label(HandoffsCopy.string("handoffs.form.monospaced.short"), systemImage: "textformat.characters")
                        .font(.footnote.weight(.semibold))
                        .labelStyle(IconOnlyWhen(typeSize.isAccessibilitySize))
                        .lineLimit(1)
                }
                .toggleStyle(.button)
                .buttonBorderShape(.capsule)
                .tint(Color.hub.tint)
                .hubTouchTarget(width: false)
                .accessibilityLabel(HandoffsCopy.string("handoffs.form.monospaced"))
            }
            TextEditor(text: limited($draft.body, Self.bodyLimit))
                .font(monospaced ? .hub.ref(.callout) : .hub.body)
                .focused($focus, equals: .body)
                .scrollContentBackground(.hidden)
                .padding(Spacing.s)
                .frame(height: editorHeight)
                .background(.fill.tertiary, in: .rect(cornerRadius: Radius.control, style: .continuous))
                .accessibilityLabel(HandoffsCopy.string("handoffs.form.body"))
            HStack {
                if let detail = fieldError("body") { FieldError(detail) }
                Spacer()
                CharacterCounter(count: draft.body.count, limit: Self.bodyLimit)
            }
        }
    }

    private var isChangedElsewhere: Bool {
        if case .changedElsewhere = error { return true }
        return false
    }

    private var banner: SourceBanner? {
        guard let error else { return nil }
        switch error {
        case .changedElsewhere:
            return SourceBanner(ErrorCopy.message(for: .changedElsewhere), symbol: "arrow.triangle.branch", tone: .caution)
        case .invalid(let field, let detail) where field == nil:
            return SourceBanner(detail, symbol: "exclamationmark.triangle", tone: .critical)
        default:
            return nil
        }
    }

    private func fieldError(_ name: String) -> String? {
        if case .invalid(let field, let detail) = error, field == name { return detail }
        return nil
    }
}

/// A label drawn with its icon only, or as it is.
struct IconOnlyWhen: LabelStyle {
    let iconOnly: Bool

    init(_ iconOnly: Bool) {
        self.iconOnly = iconOnly
    }

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            configuration.icon
        } else {
            HStack(spacing: Spacing.xs) {
                configuration.icon
                configuration.title
            }
        }
    }
}

/// Clips what is typed or pasted at `limit` characters.
func limited(_ text: Binding<String>, _ limit: Int) -> Binding<String> {
    Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.prefix(limit)) })
}

/// "18 240 / 20 000", shown from 90% of the limit (DESIGN §6.6).
struct CharacterCounter: View {
    let count: Int
    let limit: Int

    var body: some View {
        if Double(count) >= Double(limit) * 0.9 {
            Text(HandoffsCopy.string("handoffs.form.counter \(count.formatted(.number.locale(.hub))) \(limit.formatted(.number.locale(.hub)))"))
                .font(.hub.meta)
                .foregroundStyle(count >= limit ? Color.hub.statusAttentionText : Color.hub.statusPendingText)
                .contentTransition(.numericText())
                .transition(.opacity)
        }
    }
}

/// The line under a field that names what is wrong, in the attention text colour.
struct FieldError: View {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        Label {
            Text(verbatim: message)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
        }
        .font(.hub.footnote)
        .foregroundStyle(Color.hub.statusAttentionText)
        .fixedSize(horizontal: false, vertical: true)
    }
}

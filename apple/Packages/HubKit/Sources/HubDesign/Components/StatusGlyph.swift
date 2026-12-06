import SwiftUI

/// The status vocabulary of DESIGN §4.2. Every state has a symbol and a word, never colour alone.
public enum ItemStatus: String, CaseIterable, Hashable, Sendable {
    /// Needs you: conflict, CI to fix, failed run, due reminder, handoff waiting.
    case attention
    /// Pending, waiting: review requested from you, updated issue.
    case waiting
    /// Pending, running: a pipeline or a handoff in progress.
    case running
    /// Mergeable, CI green, done.
    case ready
    /// Acknowledged until it changes.
    case acknowledged
    /// Waiting for others, upcoming, final.
    case quiet
    /// Set aside.
    case parked

    public var symbol: String {
        switch self {
        case .attention: "exclamationmark.circle.fill"
        case .waiting: "clock.fill"
        case .running: "arrow.triangle.2.circlepath"
        case .ready: "checkmark.circle.fill"
        case .acknowledged: "bell.slash.fill"
        case .quiet: "circle"
        case .parked: "moon.fill"
        }
    }

    /// The outline variant drawn for data "as last seen" (stale Azure DevOps rows, stale builds).
    public var outlineSymbol: String {
        switch self {
        case .attention: "exclamationmark.circle"
        case .waiting: "clock"
        case .running: "arrow.triangle.2.circlepath"
        case .ready: "checkmark.circle"
        case .acknowledged: "bell.slash"
        case .quiet: "circle.dotted"
        case .parked: "moon"
        }
    }

    public var color: Color {
        switch self {
        case .attention: .hub.statusAttention
        case .waiting, .running: .hub.statusPending
        case .ready: .hub.statusOk
        case .acknowledged, .quiet, .parked: .hub.statusQuiet
        }
    }

    /// The colour for text in this state: attention, pending and ok use their text tokens.
    public var textColor: Color {
        switch self {
        case .attention: .hub.statusAttentionText
        case .waiting, .running: .hub.statusPendingText
        case .ready: .hub.statusOkText
        case .acknowledged, .quiet, .parked: .secondary
        }
    }

    public var word: String {
        switch self {
        case .attention: CommonCopy.string("status.attention")
        case .waiting: CommonCopy.string("status.waiting")
        case .running: CommonCopy.string("status.running")
        case .ready: CommonCopy.string("status.ready")
        case .acknowledged: CommonCopy.string("status.acknowledged")
        case .quiet: CommonCopy.string("status.quiet")
        case .parked: CommonCopy.string("status.parked")
        }
    }
}

/// A 20 pt status symbol in its colour, scaled with Dynamic Type, labelled for VoiceOver.
public struct StatusGlyph: View {
    let status: ItemStatus
    let asLastSeen: Bool
    @ScaledMetric(relativeTo: .body) private var size = HubSize.statusGlyph
    @Environment(\.colorSchemeContrast) private var contrast

    public init(_ status: ItemStatus, asLastSeen: Bool = false) {
        self.status = status
        self.asLastSeen = asLastSeen
    }

    public var body: some View {
        // Monochrome: a solid disc with the mark knocked out. Hierarchical rendering paled the
        // discs of attention and ready, so "needs you" was the weakest mark on screen.
        Image(systemName: asLastSeen ? status.outlineSymbol : status.symbol)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: size * 0.86, weight: .semibold))
            .foregroundStyle(glyphColor)
            .opacity(asLastSeen ? 0.6 : 1)
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel(label)
    }

    private var glyphColor: Color {
        // Yellow glyphs lose their shape on white with Increase Contrast; the text tone keeps it.
        if contrast == .increased, status == .waiting || status == .running { return .hub.statusPendingText }
        return status.color
    }

    private var label: String {
        asLastSeen ? "\(status.word), \(CommonCopy.string("status.as_last_seen"))" : status.word
    }
}

/// The 6 pt tint dot before an unread title.
public struct UnreadDot: View {
    let gender: GrammaticalGender
    @ScaledMetric(relativeTo: .body) private var size = HubSize.dot

    public init(gender: GrammaticalGender = .masculine) {
        self.gender = gender
    }

    public var body: some View {
        Circle()
            .fill(Color.hub.tint)
            .frame(width: size, height: size)
            .accessibilityLabel(CommonCopy.unread(gender))
    }
}

extension ItemStatus {
    /// The symbol of a status inside a chip, banner or Markdown check: the same monochrome
    /// rendering as `StatusGlyph`, so one symbol never has two looks.
    public func symbolImage(asLastSeen: Bool = false) -> some View {
        Image(systemName: asLastSeen ? outlineSymbol : symbol)
            .symbolRenderingMode(.monochrome)
    }
}

/// What a pull request waits for, as the server codes pr-watch's English `waiting` text
/// (docs/hub-api.md §7.1, `hub_prs.waiting_code`). The French phrases of DESIGN §6.2 are
/// looked up by `copyKey` in the shared string table.
public enum WaitingCode: String, LenientEnum, CaseIterable {
    case conflictFix = "conflict_fix"
    case ciRequeue = "ci_requeue"
    case ciFix = "ci_fix"
    case changesFromUs = "changes_from_us"
    case mergeFirst = "merge_first"
    case ci
    case review
    case reviewThenCIRequeue = "review_then_ci_requeue"
    case merge
    case merged
    case completed
    case closed
    case abandoned
    /// A code added by a newer server: the row falls back to the server's `waiting` text.
    case unknown

    public static let unknownValue = WaitingCode.unknown

    /// The four codes where the next move is the user's (`ATTENTION_CODES`).
    public var isOurs: Bool {
        switch self {
        case .conflictFix, .ciRequeue, .ciFix, .changesFromUs: true
        default: false
        }
    }

    /// Merged, completed (Azure DevOps' merged), closed or abandoned: nothing more happens.
    public var isFinal: Bool {
        switch self {
        case .merged, .completed, .closed, .abandoned: true
        default: false
        }
    }

    public var isMerged: Bool {
        self == .merged || self == .completed
    }

    /// The tone of DESIGN §6.2's table, before parking, acks and reviews quiet it down
    /// (`hub_prs.TONES`; the server's `tone` on a PR already applies those).
    public var tone: Tone {
        switch self {
        case .conflictFix, .ciRequeue, .ciFix, .changesFromUs: .attention
        case .ci: .pending
        case .merge: .ok
        default: .quiet
        }
    }

    /// Key of the French phrase, `waiting.<code>` (DESIGN §6.2); `merge_first` takes the
    /// number of the PR to merge first as its argument.
    public var copyKey: String {
        switch self {
        case .completed: "waiting.merged"
        default: "waiting.\(rawValue)"
        }
    }
}

import Foundation

/// What "Confier à Claude" asks Claude to do (DESIGN §6.3): one choice where the sheet used to
/// ask for a mode and a scope apart. Each task stands for the scope the hub and the signed
/// notes already know (`read`, `review`, `edit`, `push`, `ops`); the draft's mode comes from
/// what the work is about (`DelegateSubject`).
public enum DelegateTask: String, CaseIterable, Hashable, Sendable {
    /// Look, run what is needed and report; nothing changes.
    case report
    /// Post one review on the pull request, blockers and majors only, or approve it.
    case postReview
    /// Change and commit on the computer, push nothing.
    case commit
    /// Commit and push: on the PR's branch for a PR, else a branch and a new PR.
    case push
    /// The code, and production too: a secret, a deploy, a restart.
    case production

    public var scope: HandoffScope {
        switch self {
        case .report: .read
        case .postReview: .review
        case .commit: .edit
        case .push: .push
        case .production: .ops
        }
    }

    /// The task a scope stands for, `nil` for one the app does not know.
    public init?(scope: HandoffScope) {
        guard let task = Self.allCases.first(where: { $0.scope == scope }) else { return nil }
        self = task
    }

    /// The assistant's jobs never act in production: such a note runs on a computer only.
    public var canGoToAssistant: Bool { self != .production }
}

/// What a "Confier à Claude" sheet is about: the item's kind and the mode its entry point
/// gave ("Diagnostiquer avec Claude" on a red CI, "Confier à Claude" on a PR to fix...).
public struct DelegateSubject: Hashable, Sendable {
    public var kind: HandoffDraftRequest.AboutKind
    public var focus: HandoffDraftRequest.Mode

    public init(kind: HandoffDraftRequest.AboutKind, focus: HandoffDraftRequest.Mode) {
        self.kind = kind
        self.focus = focus
    }

    /// A PR of the user's own: pushing goes to its branch.
    public var pushesToPullRequest: Bool { kind == .pr }

    /// The tasks offered, from the most careful to the boldest. A posted review needs a pull
    /// request; production stays off someone else's PR.
    public var tasks: [DelegateTask] {
        switch kind {
        case .pr: [.report, .postReview, .commit, .push, .production]
        case .review: [.report, .postReview, .commit, .push]
        case .build, .reminder, .session: [.report, .commit, .push, .production]
        }
    }

    /// The task first picked. A PR to fix or whose CI is red: fix it and push on its branch.
    /// Someone else's PR or a code read: a report. A failed run, whose branch is often the
    /// main one: a report first. Work to resume: carry on and commit, push nothing.
    public var defaultTask: DelegateTask {
        switch (kind, focus) {
        case (.pr, .fix), (.pr, .diagnose): .push
        case (_, .continue): .commit
        default: .report
        }
    }

    /// The mode the draft is asked with: a posted review is a review whatever led to it.
    public func mode(for task: DelegateTask) -> HandoffDraftRequest.Mode {
        task == .postReview ? .review : focus
    }

    public func draftRequest(_ about: HandoffDraftRequest.About, task: DelegateTask, for computer: String?) -> HandoffDraftRequest {
        HandoffDraftRequest(about: about, mode: mode(for: task), for: computer, scope: task.scope)
    }
}

public extension PullRequest {
    /// The CI is red: its summary failed, or a check failed or broke, an optional one too.
    var hasFailedCI: Bool {
        ciState == .failed || checks.contains { $0.state == .failed || $0.state == .broken }
    }

    /// The mode "Confier à Claude" opens with: the red CI first, then what needs fixing, else
    /// a read of the changes.
    var delegateFocus: HandoffDraftRequest.Mode {
        if hasFailedCI { return .diagnose }
        return attention ? .fix : .review
    }
}

public extension AttentionItem {
    /// A PR row whose CI is red: the CI to fix, or a review request that also says so.
    var hasFailingCI: Bool {
        kind == .pr && (reason == .ciFix || also.contains(.ciFix) || also.contains(.ciFailing))
    }
}

/// Where "Confier à Claude" sends the work: a computer, or the assistant's coding job on the hub.
public enum DelegateDestination: String, CaseIterable, Hashable, Sendable {
    case mac
    case windows
    case assistant

    /// The computer the note names (`for`); the assistant's job names none.
    public var computer: String? { self == .assistant ? nil : rawValue }
}

/// Why the assistant cannot take the work, as the hub would refuse it (`POST /handoffs/{id}/assistant`).
public enum AssistantBlocker: Hashable, Sendable {
    /// The assistant's jobs work on a GitHub repo (`owner/name`): a run, an Azure DevOps PR or a note
    /// without one gives it nothing to check out.
    case noGitHubRepo
    /// Production work runs on a computer that allows its commands, never in a job.
    case production
}

public extension DelegateSubject {
    /// `repo`: the draft's repo once it is loaded (`draftLoaded`); a run never names one.
    func assistantBlocker(task: DelegateTask, repo: String?, draftLoaded: Bool) -> AssistantBlocker? {
        if kind == .build { return .noGitHubRepo }
        if draftLoaded, !Self.isGitHubRepo(repo) { return .noGitHubRepo }
        return task.canGoToAssistant ? nil : .production
    }

    static func isGitHubRepo(_ repo: String?) -> Bool {
        guard let parts = repo?.split(separator: "/", omittingEmptySubsequences: false), parts.count == 2 else { return false }
        return parts.allSatisfy { !$0.isEmpty }
    }
}

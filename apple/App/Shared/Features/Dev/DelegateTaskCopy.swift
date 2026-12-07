import HubCore

/// The words of a `DelegateTask` (DESIGN §6.3): what Claude will do, and one line on how far
/// it goes.
enum DelegateTaskCopy {
    static func title(_ task: DelegateTask, in subject: DelegateSubject) -> String {
        let resumes = subject.focus == .continue
        switch task {
        case .report: return DevCopy.string("dev.delegate.task.report")
        case .postReview: return DevCopy.string("dev.delegate.task.post_review")
        case .commit: return DevCopy.named(resumes ? "dev.delegate.task.commit.continue" : "dev.delegate.task.commit")
        case .push:
            if subject.pushesToPullRequest { return DevCopy.string("dev.delegate.task.push.pr") }
            return DevCopy.named(resumes ? "dev.delegate.task.push.continue" : "dev.delegate.task.push.branch")
        case .production: return DevCopy.string("dev.delegate.task.production")
        }
    }

    static func detail(_ task: DelegateTask, pushesToPullRequest: Bool) -> String {
        switch task {
        case .report: DevCopy.string("dev.delegate.task.report.detail")
        case .postReview: DevCopy.string("dev.delegate.task.post_review.detail")
        case .commit: DevCopy.string("dev.delegate.task.commit.detail")
        case .push: DevCopy.named(pushesToPullRequest ? "dev.delegate.task.push.pr.detail" : "dev.delegate.task.push.branch.detail")
        case .production: DevCopy.string("dev.delegate.task.production.detail")
        }
    }
}

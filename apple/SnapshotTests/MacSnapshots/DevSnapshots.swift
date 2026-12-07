import HubAPI
import HubCore
import HubDesign
import HubDesignGallery
import SwiftUI
import XCTest

@testable import Lineup

/// The Dev screens on the Mac (ARCHITECTURE §9.4): each list beside its selected detail, as the
/// split view shows them, the details alone, the sheets at their form size and the states of
/// DESIGN §10. `dev-<screen>-mac-<light|dark>.png`.
@MainActor
final class DevSnapshots: XCTestCase {
    private let pr = "widgets-412-117f2240"
    private let work = "shop-api-79-4c67ba3c"
    private let run = "b_29e80fbb"
    private let issue = "acme-widgets-9"
    private let review = "acme-gadgets-78"

    func testListsWithDetail() async throws {
        let model = try await loaded()
        try shot(split(.pullRequests, .pullRequest(id: pr), model), "dev-prs", model)
        try shot(split(.pullRequests, .pullRequest(id: work), model), "dev-prs-work", model)
        try shot(split(.reviews, .review(id: review), model), "dev-reviews", model)
        try shot(split(.pipelines, .run(id: run), model), "dev-pipelines", model)
        try shot(split(.issues, .issue(id: issue), model), "dev-issues", model)
    }

    /// Space on a row: the latest change lines and the primary buttons, in the list.
    func testUnfoldedRows() async throws {
        let model = try await loaded()
        let activity = try XCTUnwrap(model.dev.activity)
        let actions = DevActions(store: model.dev, toasts: model.toasts, router: model.router, openURL: OpenURLAction { _ in .handled })
        let prs = activity.prs.filter(\.isUnread).prefix(2)
        let issues = activity.issues.prefix(2)
        let list = List {
            Section {
                ForEach(Array(prs)) { pr in
                    PullRequestRow(pr: pr, unfolded: .constant(true), buttons: PRActions.unfoldButtons(pr, actions))
                }
            }
            Section {
                ForEach(Array(issues)) { issue in
                    IssueRow(issue: issue, unfolded: .constant(true), buttons: IssueActions.unfoldButtons(issue, actions))
                }
            }
        }
        .frame(width: 380)
        try shot(list, "dev-rows-unfolded", model, size: CGSize(width: 380, height: 800))
    }

    func testDetailsAlone() async throws {
        let model = try await loaded()
        try shot(stack(.pullRequest(id: pr)), "dev-pr-detail", model)
        try shot(stack(.pullRequest(id: "widgets-420-ad4b837e")), "dev-pr-detail-acked", model)
        try shot(stack(.checkSteps(pullRequest: pr, check: "build")), "dev-check-steps", model)
        try shot(stack(.run(id: "b_4e54e345")), "dev-run-detail-github", model)
    }

    func testSheets() async throws {
        let model = try await loaded()
        let size = CGSize(width: 560, height: 700)
        try shot(stack(.ackPullRequest(id: pr)), "dev-sheet-ack", model, size: size)
        try shot(stack(.park(pullRequest: pr)), "dev-sheet-park", model, size: size)
        let delegate = DevRoute.delegate(.init(kind: .pr, id: pr), mode: .fix)
        try shot(stack(delegate), "dev-sheet-delegate-loading", model, size: CGSize(width: 600, height: 900))
        _ = try? await model.dev.draft(HandoffDraftRequest(about: .init(kind: .pr, id: pr), mode: .fix, for: "mac", scope: .push))
        try shot(stack(delegate), "dev-sheet-delegate", model, size: CGSize(width: 600, height: 1100))
        // A red CI: Mac / PC / assistant beside the launch.
        let diagnose = DevRoute.delegate(.init(kind: .pr, id: pr), mode: .diagnose)
        _ = try? await model.dev.draft(HandoffDraftRequest(about: .init(kind: .pr, id: pr), mode: .diagnose, for: "mac", scope: .push))
        try shot(stack(diagnose), "dev-sheet-delegate-diagnose", model, size: CGSize(width: 600, height: 1100))
        try shot(stack(.ackRun(id: "b_4e54e345")), "dev-sheet-ack-run", model, size: size)
    }

    func testStates() async throws {
        let empty = AppModel.devPreview(.empty)
        await empty.dev.refresh()
        try shot(stack(.pullRequests), "dev-prs-empty", empty)
        let offline = AppModel.devPreview(.offline)
        await offline.dev.refresh()
        try shot(stack(.pipelines), "dev-pipelines-offline", offline)
        let failing = AppModel.devPreview(.failing)
        await failing.dev.refresh()
        try shot(stack(.issues), "dev-issues-failing", failing)
        try shot(stack(.pullRequests), "dev-prs-loading", AppModel.devPreview(.slow))
    }

    /// The common offline case: the cached rows under "Hors ligne · données de …", a write
    /// waiting in the outbox ("En attente d'envoi"), Relancer unavailable.
    func testOfflineWithCache() async throws {
        let model = try await loaded()
        await (model.repository.client as! MockHubClient).setOffline(true)
        let ackPR = try await model.dev.acknowledge(pr: pr, until: nil, note: nil, remindOn: nil).commit()
        let ackRun = try await model.dev.acknowledge(run: run, note: nil).commit()
        XCTAssertEqual(ackPR, .queued)
        XCTAssertEqual(ackRun, .queued)
        await model.dev.refresh()
        XCTAssertEqual(model.dev.state.error?.isConnectivity, true)
        try shot(split(.pullRequests, .pullRequest(id: pr), model), "dev-prs-offline-cache", model)
        try shot(split(.pipelines, .run(id: "b_4e54e345"), model), "dev-pipelines-offline-cache", model)
    }

    // MARK: Helpers

    private func loaded() async throws -> AppModel {
        let model = AppModel.devPreview()
        await model.dev.refresh()
        await model.dev.loadRun(run)
        XCTAssertNotNil(model.dev.activity)
        return model
    }

    private func stack(_ route: DevRoute) -> some View {
        NavigationStack {
            RouteView(route: .dev(route))
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }

    /// The window of DESIGN §3.3: sidebar, the list in the content column, the detail; the
    /// selection set as a click would.
    private func split(_ list: DevRoute, _ detail: DevRoute, _ model: AppModel) -> some View {
        model.router.devSelection.wrappedValue = .dev(detail)
        let lists: [(DevRoute, String, String)] = [
            (.pullRequests, DevCopy.string("dev.title.prs"), "arrow.triangle.pull"),
            (.reviews, DevCopy.string("dev.title.reviews"), "eye"),
            (.pipelines, DevCopy.string("dev.title.pipelines"), "bolt.horizontal"),
            (.issues, DevCopy.string("dev.title.issues"), "smallcircle.filled.circle"),
        ]
        // A sidebar `List` draws nothing off screen (its material needs a window server), so
        // the stand-in sidebar is drawn by hand: the four Dev items, the shown one selected.
        return NavigationSplitView {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                ForEach(lists, id: \.0) { item in
                    Label(item.1, systemImage: item.2)
                        .padding(.horizontal, Spacing.s)
                        .padding(.vertical, Spacing.xs)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(item.0 == list ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: Radius.thumbnail))
                }
                Spacer()
            }
            .padding(Spacing.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.hubGroupedBackground)
            .navigationSplitViewColumnWidth(HubSize.sidebarWidth)
        } content: {
            RouteView(route: .dev(list))
                .navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 420)
        } detail: {
            NavigationStack { RouteView(route: .dev(detail)) }
        }
    }

    private func shot(
        _ view: some View, _ name: String, _ model: AppModel, size: CGSize = CGSize(width: 1280, height: 800)
    ) throws {
        let framed = view.lineupEnvironment(model).undoToast(model.toasts)
        for scheme in [ColorScheme.light, .dark] {
            let data = try XCTUnwrap(MacSnapshot.png(of: framed, size: size, colorScheme: scheme), name)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

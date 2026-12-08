import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// Rêves (`hub://dreams`, docs/hub-api.md §22): what the assistant thought about at night.
/// Last night first, then the nights before, each with what it left and only that: the dream
/// (its proposal apart), the facts it would keep, the idea for the morning after. A dream or an
/// idea is kept or dropped, or written into a reminder the user saves; a fact goes to the memory
/// only on "Retenir". Nothing here starts anything by itself.
struct DreamsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(HubCapabilities.self) private var capabilities
    @State private var page: DreamsPage?
    @State private var loaded = false
    @State private var error: APIError?
    @State private var notice: String?
    @State private var busy = false
    @State private var reminder: NightReminderDraft?

    private var off: String { NightCopy.string("night.error.off.dreams") }

    var body: some View {
        Form {
            if let error {
                Section {
                    NightErrorRow(error: error, off: off) {
                        self.error = nil
                        Task { await load() }
                    }
                }
            }
            if let notice {
                Section { NightNoticeRow(text: notice) }
            }
            if !loaded && error == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
            if let page {
                if page.nights.isEmpty {
                    Section {
                        Text(NightCopy.string("night.dreams.empty"))
                            .font(.hub.rowContext)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    if page.lastNight == nil {
                        Section {
                            Text(NightCopy.string("night.dreams.none_last"))
                                .font(.hub.rowContext)
                                .foregroundStyle(.secondary)
                        } header: {
                            Text(NightCopy.string("night.dreams.last"))
                        }
                    }
                    ForEach(page.nights) { night in
                        nightSection(night, isLast: night.night == page.lastNight?.night, isFinal: night.night == page.nights.last?.night)
                    }
                }
            }
        }
        .settingsForm()
        .navigationTitle(NightCopy.dreamsTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load() }
        .refreshable { await load() }
        .nightReminderSheet($reminder)
    }

    private func nightSection(_ night: Night, isLast: Bool, isFinal: Bool) -> some View {
        Section {
            if let text = night.text {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(text)
                        .font(.hub.body)
                        .textSelection(.enabled)
                    if let told = night.toldAt {
                        Text(NightCopy.string("night.dreams.told \(NightCopy.moment(told))"))
                            .font(.hub.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, Spacing.xxs)
            }
            if let proposal = night.proposal {
                proposalRow(proposal, dream: night.text ?? "")
            }
            if night.hasDream {
                answerRow(night.answer, feminine: false) { answer in
                    Task { await send(Routes.Dreams.answerDream(night.night, answer)) }
                }
            }
            if !night.facts.isEmpty {
                Text(NightCopy.string("night.dreams.facts"))
                    .hubKickerStyle()
                ForEach(night.facts) { fact in factRow(fact, night: night.night) }
            }
            if let idea = night.idea {
                ideaRows(idea, night: night.night)
            }
        } header: {
            Text(isLast ? NightCopy.string("night.dreams.last") : NightCopy.string("night.dreams.night \(NightCopy.day(night.night))"))
        } footer: {
            if isFinal { SettingsFooter(NightCopy.string("night.dreams.footer")) }
        }
    }

    private func proposalRow(_ proposal: String, dream: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(NightCopy.string("night.dreams.proposal"))
                        .hubKickerStyle()
                    Text(proposal)
                        .font(.hub.rowTitle)
                }
            } icon: {
                Image(systemName: "arrow.turn.down.right")
                    .foregroundStyle(Color.hub.assistantText)
            }
            if capabilities.offers(.reminders) {
                reminderButton(title: proposal, details: dream)
            }
        }
        .padding(.vertical, Spacing.xxs)
    }

    private func reminderButton(title: String, details: String) -> some View {
        Button {
            reminder = NightReminderDraft(title: title, details: details)
        } label: {
            Label(NightCopy.string("night.dreams.reminder"), systemImage: "bell.badge")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(busy)
    }

    private func answerRow(_ answer: NightAnswer?, feminine: Bool, choose: @escaping (NightAnswer) -> Void) -> some View {
        HStack(spacing: Spacing.s) {
            NightAnswerButtons(answer: answer, busy: busy, choose: choose)
            Spacer(minLength: 0)
            if let word = NightCopy.answered(answer, feminine: feminine) {
                Text(word)
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private func factRow(_ fact: NightFact, night: LocalDay) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(fact.text)
                .font(.hub.rowTitle)
            if let answer = fact.answer, answer != .unknown {
                Label(
                    NightCopy.string(answer == .kept ? "night.keep.kept" : "night.answer.dropped.m"),
                    systemImage: answer == .kept ? "checkmark.circle.fill" : "xmark.circle"
                )
                .font(.hub.footnote)
                .foregroundStyle(answer == .kept ? Color.hub.statusOkText : .secondary)
            } else {
                NightAnswerButtons(
                    answer: nil, keepTitle: NightCopy.string("night.keep.keep"), dropTitle: NightCopy.string("night.keep.drop"),
                    busy: busy
                ) { answer in
                    Task { await send(Routes.Dreams.answerFact(night, fact.id, answer)) }
                }
            }
        }
        .padding(.vertical, Spacing.xxs)
    }

    @ViewBuilder
    private func ideaRows(_ idea: NightIdea, night: LocalDay) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(NightCopy.string("night.dreams.idea"))
                        .hubKickerStyle()
                    Text(idea.text)
                        .font(.hub.rowTitle)
                        .textSelection(.enabled)
                    if let taken = idea.taken {
                        Text(NightCopy.string(taken ? "night.dreams.idea.taken" : "night.dreams.idea.not_taken"))
                            .font(.hub.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: "lightbulb")
                    .foregroundStyle(Color.hub.assistantText)
            }
            if capabilities.offers(.reminders) {
                reminderButton(title: idea.text, details: "")
            }
        }
        .padding(.vertical, Spacing.xxs)
        answerRow(idea.answer, feminine: true) { answer in
            Task { await send(Routes.Dreams.answerIdea(night, answer)) }
        }
    }

    // MARK: Hub

    private var client: any HubClientProtocol { model.repository.client }

    private func load() async {
        do throws(APIError) {
            page = try await client.send(Routes.Dreams.page())
            error = nil
        } catch {
            self.error = error
        }
        loaded = true
    }

    /// One answer; the night comes back as it is now and takes its place in the page.
    private func send(_ endpoint: Endpoint<NightResponse>) async {
        busy = true
        defer { busy = false }
        do throws(APIError) {
            let night = try await client.send(endpoint).night
            withAnimation {
                if let index = page?.nights.firstIndex(where: { $0.night == night.night }) { page?.nights[index] = night }
                if page?.lastNight?.night == night.night { page?.lastNight = night }
                notice = nil
            }
        } catch {
            withAnimation { notice = NightCopy.message(error, off: off) ?? ErrorCopy.message(for: error.settingsErrorCase()) }
            if case .notFound = error { await load() }
        }
    }
}

#Preview {
    NavigationStack { SettingsRootView(route: .dreams) }
        .previewEnvironment()
}

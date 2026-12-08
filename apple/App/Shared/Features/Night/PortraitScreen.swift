import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// Portrait (`hub://portrait`, docs/hub-api.md §21): what the assistant learned about the user,
/// read whole. The portrait the night proposes, line by line, to keep, reword or leave out
/// before adopting it; the one adopted, each line reworded or forgotten; the memory's facts;
/// the facts a night would keep, waiting for a yes; how well the night guesses the user's days;
/// and the writes the user lets it make without asking. Every change is a tap of the user's: the
/// assistant's words are shown as plain text and never change by themselves.
struct PortraitScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(HubCapabilities.self) private var capabilities
    @State private var page: PortraitPage?
    @State private var approvals: AutonomyOverview?
    @State private var loaded = false
    @State private var error: APIError?
    @State private var notice: String?
    @State private var busy = false
    /// The waiting portrait as the user is reading it: the lines left out and those reworded.
    @State private var dropped: Set<String> = []
    @State private var edits: [String: String] = [:]
    @State private var editing: Editing?
    @State private var forgettingLine: PortraitItem?
    @State private var forgettingFact: MemoryFact?
    @State private var forgettingAll = false
    @State private var refusing = false
    @State private var revoking: StandingGrant?

    enum Editing: Identifiable, Hashable {
        case waiting(PortraitItem)
        case adopted(PortraitItem)
        case fact(MemoryFact)

        var id: String {
            switch self {
            case .waiting(let item): "w" + item.id
            case .adopted(let item): "a" + item.id
            case .fact(let fact): "f" + fact.id
            }
        }
    }

    private var off: String { NightCopy.string("night.error.off.portrait") }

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
                if let portrait = page.portrait {
                    if let waiting = portrait.waiting { waitingSections(waiting) }
                    adoptedSections(portrait.adopted)
                }
                if !page.toKeep.isEmpty { toKeepSection(page.toKeep) }
                if let memory = page.memory { memorySection(memory) }
                if let guesses = page.guesses { guessesSections(guesses) }
                if let approvals, capabilities.offers(.autonomy) { approvalsSection(approvals.grants) }
            }
        }
        .settingsForm()
        .navigationTitle(NightCopy.portraitTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $editing) { target in
            NavigationStack { editor(target) }
            #if os(macOS)
            .frame(minWidth: 420, minHeight: 280)
            #endif
        }
        .confirmationDialog(
            NightCopy.string("night.line.forget.title"), isPresented: isPresent($forgettingLine), titleVisibility: .visible,
            presenting: forgettingLine
        ) { item in
            Button(NightCopy.string("night.line.forget"), role: .destructive) {
                Task { await write(Routes.Portrait.forgetLine(item.id)) }
            }
            Button(CommonCopy.cancel, role: .cancel) {}
        } message: { item in
            Text(NightCopy.string("night.line.forget.message \(item.text)"))
        }
        .confirmationDialog(
            NightCopy.string("night.fact.forget.title"), isPresented: isPresent($forgettingFact), titleVisibility: .visible,
            presenting: forgettingFact
        ) { fact in
            Button(NightCopy.string("night.line.forget"), role: .destructive) {
                Task { await write(Routes.Portrait.forgetFact(fact.id)) }
            }
            Button(CommonCopy.cancel, role: .cancel) {}
        } message: { fact in
            Text(NightCopy.string("night.fact.forget.message \(fact.text)"))
        }
        .confirmationDialog(NightCopy.string("night.adopted.forget.title"), isPresented: $forgettingAll, titleVisibility: .visible) {
            Button(NightCopy.string("night.adopted.forget"), role: .destructive) {
                Task { await write(Routes.Portrait.forgetAdopted()) }
            }
            Button(CommonCopy.cancel, role: .cancel) {}
        } message: {
            Text(NightCopy.string("night.adopted.forget.message"))
        }
        .confirmationDialog(NightCopy.string("night.waiting.drop.title"), isPresented: $refusing, titleVisibility: .visible) {
            Button(NightCopy.string("night.waiting.drop"), role: .destructive) {
                guard let rev = page?.portrait?.waiting?.rev else { return }
                Task { await write(Routes.Portrait.drop(rev: rev)) }
            }
            Button(CommonCopy.cancel, role: .cancel) {}
        } message: {
            Text(NightCopy.string("night.waiting.drop.message"))
        }
        .confirmationDialog(
            SettingsCopy.string("settings.approvals.revoke.title"), isPresented: isPresent($revoking), titleVisibility: .visible,
            presenting: revoking
        ) { grant in
            Button(SettingsCopy.string("settings.approvals.revoke"), role: .destructive) { Task { await revoke(grant) } }
            Button(CommonCopy.cancel, role: .cancel) {}
        } message: { grant in
            Text(SettingsCopy.string("settings.approvals.revoke.message \(grant.rule)"))
        }
    }

    // MARK: The portrait that waits

    @ViewBuilder
    private func waitingSections(_ waiting: WaitingPortrait) -> some View {
        Section {
            if let night = waiting.night {
                Label(NightCopy.string("night.waiting.night \(NightCopy.day(night))"), systemImage: "moon.stars")
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
            }
            if let moved = waiting.whatMoved {
                Text(NightCopy.string("night.waiting.moved \(moved)"))
                    .font(.hub.body)
            }
        } header: {
            Text(NightCopy.string("night.waiting.header"))
        }
        ForEach(Array(waiting.sections.enumerated()), id: \.offset) { _, section in
            Section {
                ForEach(section.items) { waitingRow($0) }
            } header: {
                if let title = section.title { Text(title) }
            }
        }
        Section {
            HStack(spacing: Spacing.m) {
                Button {
                    Task { await adopt(waiting) }
                } label: {
                    Label(NightCopy.string("night.waiting.adopt"), systemImage: "checkmark.seal")
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || waiting.sections.flatMap(\.items).allSatisfy { dropped.contains($0.id) })
                Button(role: .destructive) {
                    refusing = true
                } label: {
                    Text(NightCopy.string("night.waiting.drop"))
                }
                .buttonStyle(.bordered)
                .disabled(busy)
                Spacer(minLength: 0)
            }
            if !dropped.isEmpty || !edits.isEmpty {
                Text(NightCopy.string("night.waiting.changes \(dropped.count) \(edits.count)"))
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            SettingsFooter(NightCopy.string("night.waiting.footer"))
        }
    }

    private func waitingRow(_ item: PortraitItem) -> some View {
        let kept = !dropped.contains(item.id)
        let text = edits[item.id] ?? item.text
        return HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Button {
                if kept { dropped.insert(item.id) } else { dropped.remove(item.id) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    Image(systemName: kept ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(kept ? Color.hub.tint : .secondary)
                        .imageScale(.large)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(text)
                            .font(.hub.rowTitle)
                            .strikethrough(!kept)
                            .foregroundStyle(kept ? .primary : .secondary)
                        if edits[item.id] != nil {
                            Text(NightCopy.string("night.line.reworded"))
                                .font(.hub.footnote)
                                .foregroundStyle(Color.hub.assistantText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text)
            .accessibilityValue(NightCopy.string(kept ? "night.line.kept" : "night.line.dropped"))
            .accessibilityAction(named: NightCopy.string("night.line.reword")) { editing = .waiting(item) }
            Button {
                editing = .waiting(item)
            } label: {
                Image(systemName: "pencil")
                    .accessibilityLabel(NightCopy.string("night.line.reword"))
            }
            .buttonStyle(.borderless)
            .disabled(!kept)
        }
    }

    // MARK: The portrait adopted

    @ViewBuilder
    private func adoptedSections(_ adopted: AdoptedPortrait?) -> some View {
        if let adopted {
            ForEach(Array(adopted.sections.enumerated()), id: \.offset) { index, section in
                Section {
                    ForEach(section.items) { adoptedRow($0) }
                } header: {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        if index == 0 {
                            Text(NightCopy.string("night.adopted.header"))
                            if let since = adopted.since {
                                Text(NightCopy.string("night.adopted.since \(NightCopy.day(since))"))
                                    .textCase(nil)
                                    .font(.hub.footnote)
                            }
                        }
                        if let title = section.title { Text(title) }
                    }
                }
            }
            Section {
                Button(role: .destructive) {
                    forgettingAll = true
                } label: {
                    Label(NightCopy.string("night.adopted.forget"), systemImage: "trash")
                }
                .disabled(busy)
            } footer: {
                SettingsFooter(NightCopy.string("night.adopted.footer"))
            }
        } else {
            Section {
                Text(NightCopy.string("night.adopted.empty"))
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
            } header: {
                Text(NightCopy.string("night.adopted.header"))
            }
        }
    }

    private func adoptedRow(_ item: PortraitItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text(item.text)
                .font(.hub.rowTitle)
                .frame(maxWidth: .infinity, alignment: .leading)
            lineMenu(item.text) {
                editing = .adopted(item)
            } forget: {
                forgettingLine = item
            }
        }
        .contextMenu {
            Button(NightCopy.string("night.line.reword"), systemImage: "pencil") { editing = .adopted(item) }
            Button(NightCopy.string("night.line.forget"), systemImage: "trash", role: .destructive) { forgettingLine = item }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: NightCopy.string("night.line.reword")) { editing = .adopted(item) }
        .accessibilityAction(named: NightCopy.string("night.line.forget")) { forgettingLine = item }
    }

    private func lineMenu(_ text: String, reword: @escaping () -> Void, forget: @escaping () -> Void) -> some View {
        Menu {
            Button(NightCopy.string("night.line.reword"), systemImage: "pencil", action: reword)
            Button(NightCopy.string("night.line.forget"), systemImage: "trash", role: .destructive, action: forget)
        } label: {
            Image(systemName: "ellipsis.circle")
                .accessibilityLabel(NightCopy.string("night.line.actions \(text)"))
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(busy)
    }

    // MARK: Facts

    private func toKeepSection(_ facts: [KeepFact]) -> some View {
        Section {
            ForEach(facts) { fact in
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text(fact.text)
                        .font(.hub.rowTitle)
                    Label(NightCopy.string("night.dreams.night \(NightCopy.day(fact.night))"), systemImage: "moon.stars")
                        .font(.hub.footnote)
                        .foregroundStyle(.secondary)
                    NightAnswerButtons(
                        answer: nil, keepTitle: NightCopy.string("night.keep.keep"), dropTitle: NightCopy.string("night.keep.drop"),
                        busy: busy
                    ) { answer in
                        Task { await answerFact(fact, answer) }
                    }
                }
                .padding(.vertical, Spacing.xxs)
            }
        } header: {
            Text(NightCopy.string("night.keep.header"))
        } footer: {
            SettingsFooter(NightCopy.string("night.keep.footer"))
        }
    }

    private func memorySection(_ memory: MemoryFacts) -> some View {
        Section {
            if memory.unavailable {
                SettingsNotice(
                    symbol: "exclamationmark.triangle.fill", tone: .hub.statusPending, text: NightCopy.string("night.memory.unavailable"))
            } else if memory.facts.isEmpty {
                Text(NightCopy.string("night.memory.empty"))
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
            }
            ForEach(memory.facts) { fact in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(fact.text)
                            .font(.hub.rowTitle)
                        if let origin = Self.origin(fact) {
                            Text(origin)
                                .font(.hub.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    lineMenu(fact.text) {
                        editing = .fact(fact)
                    } forget: {
                        forgettingFact = fact
                    }
                }
                .contextMenu {
                    Button(NightCopy.string("night.line.reword"), systemImage: "pencil") { editing = .fact(fact) }
                    Button(NightCopy.string("night.line.forget"), systemImage: "trash", role: .destructive) { forgettingFact = fact }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: NightCopy.string("night.line.reword")) { editing = .fact(fact) }
                .accessibilityAction(named: NightCopy.string("night.line.forget")) { forgettingFact = fact }
            }
        } header: {
            Text(NightCopy.string("night.memory.header"))
        } footer: {
            SettingsFooter(NightCopy.string("night.memory.footer"))
        }
    }

    /// « Retenu le 2 oct. · jusqu’au 30 nov. »
    static func origin(_ fact: MemoryFact) -> String? {
        let parts = [
            fact.since.map { NightCopy.string("night.memory.since \(Formatters.dayAndMonth($0))") },
            fact.until.map { NightCopy.string("night.memory.until \(Formatters.dayAndMonth($0))") },
        ].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Guesses

    @ViewBuilder
    private func guessesSections(_ guesses: Guesses) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(
                    guesses.checked > 0
                        ? NightCopy.string("night.guesses.record \(guesses.cameTrue) \(guesses.checked) \(guesses.days)")
                        : NightCopy.string("night.guesses.record.none")
                )
                .font(.hub.rowTitle)
                if guesses.sureChecked > 0 {
                    Text(
                        NightCopy.string(
                            "night.guesses.sure \(guesses.sureCameTrue) \(guesses.sureChecked) \(NightCopy.percent(guesses.sureFrom))")
                    )
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
                }
                Label(
                    NightCopy.string(guesses.toldInTheBriefing ? "night.guesses.told" : "night.guesses.silent"),
                    systemImage: guesses.toldInTheBriefing ? "sun.horizon" : "lock"
                )
                .font(.hub.footnote)
                .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        } header: {
            Text(NightCopy.string("night.guesses.header"))
        } footer: {
            if guesses.today.isEmpty && guesses.recent.isEmpty {
                SettingsFooter(NightCopy.string("night.guesses.footer"))
            }
        }
        if !guesses.today.isEmpty {
            Section {
                ForEach(Array(guesses.today.enumerated()), id: \.offset) { _, guess in
                    guessRow(guess, status: nil)
                }
            } header: {
                Text(NightCopy.string("night.guesses.today"))
            } footer: {
                if guesses.recent.isEmpty { SettingsFooter(NightCopy.string("night.guesses.footer")) }
            }
        }
        if !guesses.recent.isEmpty {
            Section {
                ForEach(Array(guesses.recent.enumerated()), id: \.offset) { _, guess in
                    guessRow(guess, status: guess.cameTrue)
                }
            } header: {
                Text(NightCopy.string("night.guesses.recent"))
            } footer: {
                SettingsFooter(NightCopy.string("night.guesses.footer"))
            }
        }
    }

    private func guessRow(_ guess: Guess, status: Bool??) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            if let status {
                let (symbol, tone, word) = Self.check(status)
                Image(systemName: symbol)
                    .foregroundStyle(tone)
                    .accessibilityLabel(word)
            }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(guess.what)
                    .font(.hub.rowTitle)
                let details = [
                    guess.day.map(NightCopy.day), NightCopy.string("night.guesses.confidence \(NightCopy.percent(guess.confidence))"),
                ].compactMap(\.self)
                Text(details.joined(separator: " · "))
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private static func check(_ cameTrue: Bool?) -> (String, Color, String) {
        switch cameTrue {
        case true?: ("checkmark.circle.fill", .hub.statusOk, NightCopy.string("night.guesses.came_true"))
        case false?: ("xmark.circle", .secondary, NightCopy.string("night.guesses.missed"))
        case nil: ("clock", .secondary, NightCopy.string("night.guesses.unchecked"))
        }
    }

    // MARK: Standing approvals

    private func approvalsSection(_ grants: [StandingGrant]) -> some View {
        Section {
            if grants.isEmpty {
                Text(NightCopy.string("night.approvals.empty"))
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
            }
            ForEach(grants) { grant in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(grant.rule.sentenceCased)
                            .font(.hub.rowTitle)
                        Text(grant.label)
                            .font(.hub.rowContext)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(SettingsCopy.string("settings.approvals.revoke"), role: .destructive) { revoking = grant }
                        .buttonStyle(.borderless)
                        .font(.hub.rowContext.weight(.semibold))
                        .disabled(busy)
                }
            }
        } header: {
            Text(NightCopy.string("night.approvals.header"))
        } footer: {
            SettingsFooter(NightCopy.string("night.approvals.footer"))
        }
    }

    // MARK: Editing

    @ViewBuilder
    private func editor(_ target: Editing) -> some View {
        switch target {
        case .waiting(let item):
            NightLineEditor(
                title: NightCopy.string("night.line.reword"), text: edits[item.id] ?? item.text,
                footer: NightCopy.string("night.line.editor.footer")
            ) { text in
                // Kept on the device until "Adopter": the hub checks the line then.
                if text == item.text { edits[item.id] = nil } else { edits[item.id] = text }
                return nil
            }
        case .adopted(let item):
            NightLineEditor(
                title: NightCopy.string("night.line.reword"), text: item.text, footer: NightCopy.string("night.line.editor.footer")
            ) { text in
                await write(Routes.Portrait.rewordLine(item.id, text: text), inline: true)
            }
        case .fact(let fact):
            NightLineEditor(
                title: NightCopy.string("night.line.reword"), text: fact.text, footer: NightCopy.string("night.fact.editor.footer")
            ) { text in
                await write(Routes.Portrait.rewordFact(fact.id, text: text), inline: true)
            }
        }
    }

    private func isPresent<T>(_ binding: Binding<T?>) -> Binding<Bool> {
        Binding { binding.wrappedValue != nil } set: { if !$0 { binding.wrappedValue = nil } }
    }

    // MARK: Hub

    private var client: any HubClientProtocol { model.repository.client }

    private func load() async {
        do throws(APIError) {
            let fresh = try await client.send(Routes.Portrait.page())
            if fresh.portrait?.waiting?.rev != page?.portrait?.waiting?.rev {
                dropped = []
                edits = [:]
            }
            page = fresh
            error = nil
        } catch {
            self.error = error
        }
        if capabilities.offers(.autonomy) {
            approvals = try? await client.send(Routes.Autonomy.overview())
        }
        loaded = true
    }

    private func adopt(_ waiting: WaitingPortrait) async {
        let adoption = PortraitAdoption(rev: waiting.rev, drop: dropped.sorted(), edits: edits)
        if await write(Routes.Portrait.adopt(adoption)) == nil {
            dropped = []
            edits = [:]
        }
    }

    /// Sends a write, shows the page it answers. `inline`: the failure goes back to the editor
    /// that sent it rather than above the form.
    @discardableResult
    private func write(_ endpoint: Endpoint<PortraitPage>, inline: Bool = false) async -> String? {
        busy = true
        defer { busy = false }
        do throws(APIError) {
            let answer = try await client.send(endpoint)
            withAnimation { page = answer }
            notice = nil
            return nil
        } catch {
            let text: String
            switch error {
            case .notFound:
                text = NightCopy.string("night.error.gone")
                await load()
            case .changedElsewhere:
                text = NightCopy.string("night.error.changed")
                await load()
            default:
                text = NightCopy.message(error, off: off) ?? ErrorCopy.message(for: error.settingsErrorCase())
            }
            if !inline { withAnimation { notice = text } }
            return text
        }
    }

    private func answerFact(_ fact: KeepFact, _ answer: NightAnswer) async {
        busy = true
        defer { busy = false }
        do throws(APIError) {
            _ = try await client.send(Routes.Dreams.answerFact(fact.night, fact.id, answer))
            notice = nil
        } catch {
            withAnimation { notice = NightCopy.message(error, off: NightCopy.string("night.error.off.dreams")) }
        }
        await load()
    }

    private func revoke(_ grant: StandingGrant) async {
        do throws(APIError) {
            _ = try await client.send(Routes.Autonomy.revoke(grant.id))
        } catch {
            withAnimation { notice = NightCopy.message(error, off: SettingsCopy.string("settings.approvals.off")) }
        }
        approvals = try? await client.send(Routes.Autonomy.overview())
    }
}

#Preview {
    NavigationStack { SettingsRootView(route: .portrait) }
        .previewEnvironment()
}

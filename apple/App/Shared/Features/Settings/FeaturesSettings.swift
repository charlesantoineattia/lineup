import HubAPI
import HubCore
import HubDesign
import HubStore
import SwiftUI

/// Réglages › Fonctionnalités (hub-api.md §2.5): every optional feature of the hub, a switch
/// for those the app may turn off and on, and for the others what to set up on the server. A
/// change holds for every device; the app reads `/about` again right after, so what was turned
/// off leaves the tabs, the sidebar, Aujourd'hui, the widgets and the shortcuts at once.
struct FeaturesSettings: View {
    @Environment(AppModel.self) private var model
    @State private var features: [FeatureState]?
    @State private var error: APIError?

    var body: some View {
        Form {
            if let error, features == nil {
                Section {
                    if case .notFound = error {
                        SettingsNotice(symbol: "info.circle", tone: .secondary, text: SettingsCopy.string("settings.features.off"))
                    } else {
                        SettingsErrorRow(error: error) { Task { await load() } }
                    }
                }
            } else if features == nil {
                Section { SettingsLoadState(state: Loadable<FeatureList>.empty) {} }
            }
            if let features {
                let switchable = features.filter(\.switchable)
                if !switchable.isEmpty {
                    Section {
                        ForEach(switchable) { feature in
                            Toggle(isOn: binding(feature)) {
                                VStack(alignment: .leading, spacing: Spacing.xxs) {
                                    Text(feature.label)
                                    if let note = Self.note(feature, assistant: model.capabilities.assistantName) {
                                        Text(note).font(.hub.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text(SettingsCopy.string("settings.features.on_this_hub"))
                    } footer: {
                        SettingsFooter(SettingsCopy.string("settings.features.footer"))
                    }
                }
                let serverSide = features.filter { !$0.switchable }
                if !serverSide.isEmpty {
                    Section {
                        ForEach(serverSide) { feature in
                            VStack(alignment: .leading, spacing: Spacing.xxs) {
                                Text(feature.label)
                                Text(feature.missing ?? SettingsCopy.string("settings.features.per_device"))
                                    .font(.hub.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        Text(SettingsCopy.string("settings.features.server_side"))
                    }
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    /// What waits for the server's next start, if anything.
    static func note(_ feature: FeatureState, assistant: String) -> String? {
        switch feature.pendingRestart {
        case .showsAfterRestart: SettingsCopy.string("settings.features.restart.on")
        case .assistantAfterRestart: SettingsCopy.string("settings.features.restart.assistant \(assistant)")
        case .stillUsedUntilRestart: SettingsCopy.string("settings.features.restart.off \(assistant)")
        case nil: nil
        }
    }

    private func binding(_ feature: FeatureState) -> Binding<Bool> {
        Binding(
            get: { features?.first { $0.name == feature.name }?.on ?? feature.on },
            set: { on in Task { await turn(feature, on: on) } }
        )
    }

    private func load() async {
        do {
            features = try await model.repository.client.send(Routes.Features.list()).features
            error = nil
        } catch {
            self.error = error
        }
    }

    private func turn(_ feature: FeatureState, on: Bool) async {
        let before = features
        replace(with: { var copy = feature; copy.on = on; return copy }())
        do {
            let after = try await FeatureSwitching.turn(feature.name, on: on, model: model)
            replace(with: after)
            let key: String.LocalizationValue =
                on ? "settings.features.turned_on \(after.label)" : "settings.features.turned_off \(after.label)"
            model.toasts.show(ToastItem(SettingsCopy.string(key), symbol: on ? "checkmark.circle.fill" : "eye.slash"))
        } catch {
            features = before
            model.toasts.show(ToastItem(FeatureSwitching.message(for: error), symbol: "exclamationmark.triangle.fill"))
        }
    }

    private func replace(with feature: FeatureState) {
        features = features?.map { $0.name == feature.name ? feature : $0 }
    }
}

/// A switch of a feature, from Réglages or from the "turned off" screen: the hub first, then
/// `/about` again so the whole app follows.
@MainActor
enum FeatureSwitching {
    static func turn(_ name: String, on: Bool, model: AppModel) async throws(APIError) -> FeatureState {
        let answer = try await model.repository.client.send(Routes.Features.turn(name, on: on))
        await model.capabilities.refresh(using: model.repository.client)
        return answer.feature
    }

    static func message(for error: APIError) -> String {
        if case .server(_, "not_set_up", _) = error { return SettingsCopy.string("settings.features.not_set_up") }
        if case .notFound = error { return SettingsCopy.string("settings.features.off") }
        return ErrorCopy.message(for: error.settingsErrorCase())
    }
}

/// A screen of a feature turned off on the hub: a deep link, a notification, an intent or an
/// old bookmark lands here rather than on a screen failing on every call, with "Rallumer" when
/// the app may turn it on.
struct FeatureOffView: View {
    let feature: HubFeature
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var state: FeatureState?
    @State private var working = false

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(state.map { SettingsCopy.string("settings.feature_off.title \($0.label)") }
                    ?? SettingsCopy.string("settings.feature_off.title_unknown"))
            } icon: {
                Image(systemName: "eye.slash")
            }
        } description: {
            Text(
                state?.switchable == true
                    ? SettingsCopy.string("settings.feature_off.switchable")
                    : state?.missing ?? SettingsCopy.string("settings.features.server_fallback"))
        } actions: {
            if state?.switchable == true {
                Button(SettingsCopy.string("settings.feature_off.turn_on")) { Task { await turnOn() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(working)
            }
            Button(SettingsCopy.string("settings.feature_off.all")) {
                router.open(.settings(.section(.features)))
            }
        }
        .task(id: feature) {
            let list = try? await model.repository.client.send(Routes.Features.list())
            state = list?.features.first { $0.feature == feature }
        }
    }

    private func turnOn() async {
        guard let state else { return }
        working = true
        defer { working = false }
        do {
            let after = try await FeatureSwitching.turn(state.name, on: true, model: model)
            if after.pendingRestart == .showsAfterRestart {
                model.toasts.show(ToastItem(SettingsCopy.string("settings.features.restart.on"), symbol: "clock"))
            }
        } catch {
            model.toasts.show(ToastItem(FeatureSwitching.message(for: error), symbol: "exclamationmark.triangle.fill"))
        }
    }
}

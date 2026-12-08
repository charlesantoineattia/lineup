import Foundation
import HubAPI
import HubCore
import HubDesign
import HubStore
import Observation

#if os(iOS)
    import UIKit
#endif

enum OnboardingCopy {
    static func string(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), table: "Onboarding", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Onboarding", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }
}

/// What a pairing link will connect to, as the confirmation screen shows it before anything is
/// sent (`docs/hub-api.md` §2.2).
struct PairingTarget: Hashable {
    let link: PairingLink
    let configuration: HubClient.Configuration

    /// `nil` when the host is not one the client would call.
    init?(_ link: PairingLink) {
        guard let configuration = HubClient.Configuration(host: link.host, appVersion: AppInfo.version) else { return nil }
        self.link = link
        self.configuration = configuration
    }

    /// The host as it will be called, with its port: `hub.example.com`, `localhost:8000`.
    var displayHost: String { Self.displayHost(of: link.host) }

    /// `host` as it will be called, whether it was saved raw (`https://hub.example.com/`) or
    /// shown (`hub.example.com`); itself, lowercased, when the client would not call it.
    static func displayHost(of host: String) -> String {
        guard let url = HubClient.Configuration(host: host, appVersion: AppInfo.version)?.baseURL, let name = url.host() else {
            return host.lowercased()
        }
        return url.port.map { "\(name):\($0)" } ?? name
    }

    /// Two hosts that reach the same server, however each was written.
    static func sameServer(_ lhs: String, _ rhs: String) -> Bool {
        displayHost(of: lhs) == displayHost(of: rhs)
    }

    var endpoint: String { configuration.baseURL.absoluteString }
    var isEncrypted: Bool { configuration.baseURL.scheme == "https" }
}

/// Reads what was pasted or scanned, and runs `POST /devices/pair` once the person confirmed.
@Observable @MainActor
final class PairingModel {
    enum Phase: Equatable {
        case idle
        case working
        case failed(String)
        case paired(host: String)
    }

    /// The paste field: a `hub://pair` link, or a bare code.
    var input = ""
    /// The server, when a bare code was pasted.
    var host = ""
    private(set) var phase: Phase = .idle

    /// What the paste field holds: a link ready to confirm, a code that still needs its server,
    /// or nothing usable yet.
    enum Reading: Equatable {
        case empty
        case link(PairingLink)
        case codeNeedsHost(String)
        case invalid
    }

    var reading: Reading {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .empty }
        if case .pair(let link) = DeepLink(text) { return .link(link) }
        let code = PairingLink.normalized(text)
        if PairingLink.isPlausible(code: code) {
            if let link = PairingLink(host: host, code: code) { return .link(link) }
            return .codeNeedsHost(code)
        }
        return .invalid
    }

    /// A code without its link: the server field shows.
    var isBareCode: Bool {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return DeepLink(text) == nil && PairingLink.isPlausible(code: PairingLink.normalized(text))
    }

    func reset() {
        phase = .idle
    }

    // MARK: The hub's address

    enum HubCheck: Equatable {
        case idle
        case checking
        /// A hub answered: `name` is its assistant's, `host` the address as it will be called.
        case found(host: String, name: String)
        case failed(String)
    }

    /// The address typed on the first pairing screen.
    var hubAddress = ""
    private(set) var hubCheck: HubCheck = .idle

    /// Checks that `hubAddress` is a hub before any code is asked for: https only (a loopback
    /// address is a development server), then `GET /about`, or the hub's error envelope when it
    /// has no such route. A hub found becomes the server a bare code pairs with.
    func checkHub(model: AppModel) async {
        guard hubCheck != .checking else { return }
        let address = hubAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let configuration = Self.hubConfiguration(address) else {
            hubCheck = .failed(
                address.lowercased().hasPrefix("http://")
                    ? OnboardingCopy.string("onboarding.hub.error.https")
                    : OnboardingCopy.string("onboarding.error.invalid_host"))
            return
        }
        hubCheck = .checking
        let client: any HubClientProtocol =
            switch model.mode {
            case .mock: model.repository.client
            case .live: HubClient(configuration: configuration, token: { nil })
            }
        let display = PairingTarget.displayHost(of: address)
        switch await Self.probe(client) {
        case .success(let name):
            host = address
            hubCheck = .found(host: display, name: name)
        case .failure(let message):
            hubCheck = .failed(message)
        }
    }

    func editHubAddress() {
        if hubCheck != .checking { hubCheck = .idle }
    }

    /// The client configuration of a typed address, `nil` for one the app will not call: anything
    /// but https, except a loopback development server.
    static func hubConfiguration(_ address: String) -> HubClient.Configuration? {
        guard !address.isEmpty, let configuration = HubClient.Configuration(host: address, appVersion: AppInfo.version) else {
            return nil
        }
        let url = configuration.baseURL
        let loopback = ["localhost", "127.0.0.1", "::1"].contains(url.host()?.lowercased() ?? "")
        return url.scheme == "https" || loopback ? configuration : nil
    }

    enum ProbeResult: Equatable {
        case success(name: String)
        case failure(String)
    }

    /// `GET /about`; without it, an answer in the hub's error envelope still proves a hub.
    static func probe(_ client: any HubClientProtocol) async -> ProbeResult {
        do {
            let about = try await client.send(Routes.Hub.about())
            return .success(name: about.displayName)
        } catch {
            switch error {
            case .offline, .timedOut, .transport, .cancelled:
                return .failure(OnboardingCopy.string("onboarding.error.unreachable"))
            case .server(_, nil, _), .decoding:
                break
            default:
                return .success(name: HubAbout.defaultAssistantName)
            }
        }
        do {
            _ = try await client.send(Routes.Hub.pairingProbe())
            return .failure(OnboardingCopy.string("onboarding.hub.error.not_hub"))
        } catch {
            switch error {
            case .invalid, .badRequest, .rateLimited:
                return .success(name: HubAbout.defaultAssistantName)
            case .offline, .timedOut, .transport, .cancelled:
                return .failure(OnboardingCopy.string("onboarding.error.unreachable"))
            default:
                return .failure(OnboardingCopy.string("onboarding.hub.error.not_hub"))
            }
        }
    }

    /// Pairs this device with the target's server. In mock mode the mock server answers; in
    /// live mode a client of the new host is used once, and the token goes to the Keychain.
    func pair(_ target: PairingTarget, model: AppModel) async {
        switch model.mode {
        case .mock:
            guard phase != .working else { return }
            phase = .working
            do {
                _ = try await model.repository.client.send(Routes.Devices.pair(Self.request(for: target)))
            } catch {
                phase = .failed(Self.message(for: error))
                return
            }
            model.pairing = .paired(host: target.displayHost)
            phase = .paired(host: target.displayHost)
        case .live:
            let configuration = target.configuration
            await pair(target, stores: model.repository.stores, leavingServer: { await model.forgetPairedData() }) { token in
                HubClient(configuration: configuration, token: { token })
            }
        }
    }

    /// Live pairing, the client built by `client` for a token (`nil` before pairing). The
    /// Keychain is tried before the code is sent, so a build that cannot keep the token (an
    /// unsigned Mac build) never burns the one-time code. When the save still fails after the
    /// server answered, the device it just created is deleted with its own token. Pairing with
    /// another server than the saved one runs `leavingServer` before the old pairing goes.
    func pair(
        _ target: PairingTarget, stores: HubStores, leavingServer: () async -> Void = {},
        client: (String?) -> any HubClientProtocol
    ) async {
        guard phase != .working else { return }
        phase = .working
        let keychain = stores.keychain
        if let failure = Self.keychainFailure(keychain) {
            phase = .failed(failure)
            return
        }
        let response: PairResponse
        do {
            response = try await client(nil).send(Routes.Devices.pair(Self.request(for: target)))
        } catch {
            phase = .failed(Self.message(for: error))
            return
        }
        do {
            if let previous = try keychain.pairing(), !PairingTarget.sameServer(previous.host, target.link.host) {
                await leavingServer()
                try await stores.unpair()
            }
            try keychain.save(KeychainStore.Pairing(host: target.link.host, token: response.token, deviceID: response.device.id))
        } catch {
            _ = try? await client(response.token).send(Routes.Devices.delete(id: response.device.id))
            phase = .failed(Self.message(forKeychain: error))
            return
        }
        phase = .paired(host: target.displayHost)
    }

    private static func request(for target: PairingTarget) -> PairRequest {
        PairRequest(
            code: target.link.code, name: deviceName, platform: AppInfo.platform, machine: nil, appVersion: AppInfo.version)
    }

    /// Why the Keychain cannot keep a pairing, or `nil` when a write goes through. What is
    /// saved stays as it was, except a probe left behind by an earlier run, which goes. The
    /// launch path never reads an empty host or token as a pairing.
    static func keychainFailure(_ keychain: KeychainStore) -> String? {
        do {
            if let saved = try keychain.pairing(), !saved.host.isEmpty, !saved.token.isEmpty {
                try keychain.save(saved)
            } else {
                try keychain.save(KeychainStore.Pairing(host: "", token: ""))
                try keychain.clear()
            }
            return nil
        } catch {
            return message(forKeychain: error)
        }
    }

    static func message(forKeychain error: any Error) -> String {
        if let error = error as? KeychainError, error.isMissingEntitlement {
            return OnboardingCopy.string("onboarding.error.unsigned")
        }
        return OnboardingCopy.string("onboarding.error.keychain")
    }

    static func message(for error: APIError) -> String {
        switch error {
        case .notFound: OnboardingCopy.string("onboarding.error.expired")
        case .offline, .timedOut, .transport, .server, .upstream, .cancelled: OnboardingCopy.string("onboarding.error.unreachable")
        case .rateLimited: ErrorCopy.message(for: .rateLimited)
        case .invalid(_, let detail): detail
        default: ErrorCopy.message(for: .unknown)
        }
    }

    /// The name the server lists the device under, 1 to 60 characters.
    static var deviceName: String {
        #if os(iOS)
            let name = UIDevice.current.name
        #else
            let name = Host.current().localizedName ?? "Mac"
        #endif
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((trimmed.isEmpty ? "Lineup" : trimmed).prefix(60))
    }
}

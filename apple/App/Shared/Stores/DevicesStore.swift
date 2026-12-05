import Foundation
import HubAPI
import HubCore
import HubStore
import Observation
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Paired devices, for Réglages › Appareils and Sécurité (DESIGN §9.3). Not cached.
@Observable @MainActor
final class DevicesStore {
    private(set) var state: Loadable<DevicesResponse> = .empty
    /// Devices being revoked: hidden at once, back if the server refuses.
    private(set) var revoking: Set<String> = []
    private let repository: Repository

    init(repository: Repository) {
        self.repository = repository
    }

    func refresh() async {
        await repository.load(Routes.Devices.list(), current: state) { self.state = $0 }
    }

    private var live: [Device] {
        (state.value?.devices ?? []).filter { !$0.isRevoked && !revoking.contains($0.id) }
    }

    /// This device first, then the other apps by last seen.
    var apps: [Device] {
        live.filter { $0.kind != .uploader }
            .sorted { lhs, rhs in
                if lhs.isMe != rhs.isMe { return lhs.isMe }
                return (lhs.lastSeenAt ?? lhs.createdAt) > (rhs.lastSeenAt ?? rhs.createdAt)
            }
    }

    /// The computers' session upload tokens, listed apart ("Envoi des sessions · mac, windows").
    var uploaders: [Device] {
        live.filter { $0.kind == .uploader }.sorted { ($0.machine ?? $0.name) < ($1.machine ?? $1.name) }
    }

    var me: Device? { state.value?.devices.first(where: \.isMe) }

    /// `PATCH /devices/me` with the new name. Empty names are refused before sending.
    func rename(to name: String) async throws(APIError) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 60, trimmed != me?.name else { return }
        try await updateMe(DeviceUpdate(name: trimmed), label: SettingsCopy.string("settings.outbox.label.rename")) {
            $0.name = trimmed
        }
    }

    /// "Cet ordinateur est": the computer's sync name (`mac`, `windows`), or none.
    func setMachine(_ machine: String?) async throws(APIError) {
        guard machine != me?.machine else { return }
        let change: FieldChange<String> = machine.map { .set($0) } ?? .clear
        try await updateMe(DeviceUpdate(machine: change), label: SettingsCopy.string("settings.outbox.label.machine")) {
            $0.machine = machine
        }
    }

    private func updateMe(
        _ update: DeviceUpdate, label: String, optimistic: (inout Device) -> Void
    ) async throws(APIError) {
        guard let before = state.value, let index = before.devices.firstIndex(where: \.isMe) else { return }
        var after = before
        optimistic(&after.devices[index])
        state = .fresh(after, at: HubClock.now)
        do {
            if case .sent(let response) = try await repository.send(Routes.Devices.updateMe(update), label: label) {
                var saved = after
                saved.devices[index] = response.device
                state = .fresh(saved, at: HubClock.now)
            }
        } catch {
            state = .fresh(before, at: HubClock.now)
            throw error
        }
    }

    /// "Révoquer": the device's token stops working at once.
    /// `cascade` also revokes the devices it paired, and the ones those paired.
    func revoke(_ device: Device, cascade: Bool = false) async throws(APIError) {
        revoking.insert(device.id)
        do {
            _ = try await repository.client.send(Routes.Devices.delete(id: device.id, cascade: cascade))
            revoking.remove(device.id)
            await refresh()
        } catch {
            revoking.remove(device.id)
            throw error
        }
    }

    /// "Appairer un appareil": a code valid 10 minutes, for a QR code and a link.
    func newPairingCode() async throws(APIError) -> PairingCode {
        try await repository.client.send(Routes.Devices.pairingCode(kind: .app))
    }

    /// "Désappairer cet appareil": tells the server (best effort: an unreachable server must not
    /// keep the device paired), gives the APNs token back so nothing reaches an unpaired device
    /// even when the server never heard of the unpairing, then clears the Keychain token, the
    /// cache, the outbox and the local state.
    func unpairThisDevice() async throws {
        let id = me?.id ?? (try? repository.stores.keychain.pairing())?.deviceID
        if let id {
            _ = try? await repository.client.send(Routes.Devices.delete(id: id))
        }
        #if os(iOS)
        UIApplication.shared.unregisterForRemoteNotifications()
        #else
        NSApplication.shared.unregisterForRemoteNotifications()
        #endif
        try await repository.stores.unpair()
        state = .empty
    }
}

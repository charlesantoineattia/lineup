import Foundation
import HubAPI
import HubCore
import HubFixtures
import Testing
@testable import HubStore

@Suite("Keychain, preferences, local state, images")
struct StateTests {
    let location = StorageLocation.temporary()

    @Test("The pairing is saved, read back and cleared")
    func pairing() throws {
        let keychain = KeychainStore(storage: MemorySecretStorage())
        #expect(try keychain.pairing() == nil)
        try keychain.save(.init(host: "hub.example.com", token: "hub_abc", deviceID: "d_1"))
        #expect(try keychain.pairing()?.host == "hub.example.com")
        #expect(keychain.token() == "hub_abc")
        try keychain.clear()
        #expect(keychain.token() == nil)
    }

    @Test("Preferences default sensibly and keep what they do not know")
    func preferences() async throws {
        let store = PreferencesStore(location: location)
        let defaults = await store.value
        #expect(defaults == Preferences())
        #expect(defaults.isOn(.prAttention) && !defaults.isOn(.mealEstimated))
        try await store.update {
            $0.scope = .pro
            $0.notificationCategories[.mealEstimated] = true
            $0.appearance = .dark
        }
        let reread = PreferencesStore(location: location)
        #expect(await reread.value.scope == .pro)
        #expect(await reread.value.categories[.mealEstimated] == true)
        #expect(await reread.value.categories.count == PushCategory.allCases.count)

        let partial = try HubJSON.decoder().decode(Preferences.self, from: Data(#"{"scope": "perso", "appearance": "neon"}"#.utf8))
        #expect(partial.scope == .perso && partial.appearance == .system && partial.sound)
    }

    @Test("The Keychain query: this device only, never synchronised, in the shared group")
    func keychainQuery() throws {
        let fake = FakeKeychain()
        let backend = KeychainBackend(service: KeychainStore.service, accessGroup: "TEAM.org.example.lineup", calls: fake.calls)
        let store = KeychainStore(storage: backend)
        try store.save(.init(host: "hub.example.com", token: "hub_abc"))
        #expect(store.token() == "hub_abc")
        let added = try #require(fake.added.first)
        #expect(added[kSecAttrService as String] as? String == "org.example.lineup")
        #expect(added[kSecAttrAccessGroup as String] as? String == "TEAM.org.example.lineup")
        #expect(added[kSecUseDataProtectionKeychain as String] as? Bool == true)
        #expect(added[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(added[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        try store.save(.init(host: "hub.example.com", token: "hub_new"))
        #expect(fake.added.count == 1, "a second save updates the item")
        #expect(store.token() == "hub_new")
        try store.clear()
        #expect(store.token() == nil)
    }

    @Test("A build without the Keychain entitlement cannot pair: the error is thrown, nothing is stored elsewhere")
    func keychainMissingEntitlement() {
        let fake = FakeKeychain(sharedMissingEntitlement: true)
        let store = KeychainStore(storage: KeychainBackend(service: "test", accessGroup: "g", calls: fake.calls))
        #expect {
            try store.save(.init(host: "h", token: "t"))
        } throws: { ($0 as? KeychainError)?.isMissingEntitlement == true }
        #expect(fake.added.isEmpty)
        #expect(fake.queried.allSatisfy { $0[kSecUseDataProtectionKeychain as String] as? Bool == true })
        #expect(throws: KeychainError(status: errSecMissingEntitlement)) { try store.pairing() }
        #expect(throws: KeychainError(status: errSecMissingEntitlement)) { try store.clear() }
        #expect(store.token() == nil)
    }

    @Test("Any other Keychain failure is thrown")
    func keychainFailure() {
        let fake = FakeKeychain(failure: errSecInteractionNotAllowed)
        let store = KeychainStore(storage: KeychainBackend(service: "test", calls: fake.calls))
        #expect(throws: KeychainError(status: errSecInteractionNotAllowed)) { try store.pairing() }
        #expect(throws: KeychainError(status: errSecInteractionNotAllowed)) { try store.save(.init(host: "h", token: "t")) }
    }

    @Test("Device settings of Réglages: defaults from DESIGN §9.3, launch space, readable categories")
    func deviceSettings() async throws {
        let defaults = Preferences()
        #expect(defaults.launchScope == .last && defaults.hideWorkTitles && defaults.soundsWhenSilenced)
        #expect(defaults.keepScreenOn && defaults.liveActivities && !defaults.lockPro && !defaults.showAutomations)
        #expect(defaults.listDensity == .comfortable && defaults.voiceRate == 0.5)

        var prefs = Preferences(scope: .pro)
        #expect(prefs.launchSpace == .pro)
        prefs.launchScope = .perso
        #expect(prefs.launchSpace == .perso)

        let store = PreferencesStore(location: location)
        try await store.update { $0.notificationCategories[.prComment] = false }
        let file = try String(decoding: Data(contentsOf: location.preferences), as: UTF8.self)
        #expect(file.contains(#""notification_categories":{"pr_comment":false}"#))

        let later = #"{"notification_categories": {"pr_comment": false, "added_later": true}, "voice_rate": 4}"#
        let read = try HubJSON.decoder().decode(Preferences.self, from: Data(later.utf8))
        #expect(read.notificationCategories == [.prComment: false])
        #expect(read.voiceRate == 1)
    }

    @Test("Preference changes are published")
    func preferenceUpdates() async throws {
        let store = PreferencesStore(location: location)
        var updates = await store.updates().makeAsyncIterator()
        #expect(await updates.next()?.scope == .all)
        try await store.update { $0.scope = .perso }
        #expect(await updates.next()?.scope == .perso)
        await store.reset()
        #expect(await updates.next()?.scope == .all)
    }

    @Test("A run is given back for 6 hours after its last step")
    func runs() async throws {
        let state = LocalState(location: location)
        let run = RunState(session: 0, index: 3, done: [1, 3], startedAt: Fixtures.now)
        try await state.saveRun(run, for: "programme-haut-du-corps")
        let reread = LocalState(location: location)
        #expect(await reread.run(for: "programme-haut-du-corps", at: Fixtures.now.addingTimeInterval(3600)) == run)
        #expect(await reread.run(for: "programme-haut-du-corps", at: Fixtures.now.addingTimeInterval(7 * 3600)) == nil)
        try await reread.prune(at: Fixtures.now.addingTimeInterval(7 * 3600))
        #expect(await reread.value.runs.isEmpty)
    }

    @Test("Checks, cooking, timers and pending efforts are kept per guide")
    func localParts() async throws {
        let state = LocalState(location: location)
        try await state.saveChecks([0, 2], for: "poulet-riz-brocoli")
        try await state.saveCooking(.init(step: 3, updated: Fixtures.now), for: "poulet-riz-brocoli")
        var board = TimerBoard()
        _ = board.start(key: "riz", label: "Riz", guide: "poulet-riz-brocoli", seconds: 600, at: Fixtures.now)
        try await state.saveTimers(board)
        let ref = ExerciseRef(circuit: 0, exercise: 1)
        try await state.queueEffort(.init(logID: "a1b2c3d4e5f6", exercise: ref, round: 2, rpe: 7))
        try await state.queueEffort(.init(logID: "a1b2c3d4e5f6", exercise: ref, round: 2, rpe: 8))

        let reread = LocalState(location: location)
        #expect(await reread.checks(for: "poulet-riz-brocoli") == [0, 2])
        #expect(await reread.cooking(for: "poulet-riz-brocoli")?.step == 3)
        #expect(await reread.timers == board)
        #expect(await reread.pendingEfforts(for: "a1b2c3d4e5f6").map(\.rpe) == [8], "a round rated again replaces the first")
        try await reread.clearEfforts(for: "a1b2c3d4e5f6")
        #expect(await reread.pendingEfforts(for: "a1b2c3d4e5f6").isEmpty)
    }

    @Test("A part that no longer decodes is lost alone")
    func lenientLocal() throws {
        let json = #"{"runs": {"g": {"nonsense": true}}, "checks": {"r": [1]}}"#
        let snapshot = try HubJSON.decoder().decode(LocalSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.runs.isEmpty)
        #expect(snapshot.checks["r"] == [1])
    }

    @Test("Images are fetched once with the token, then served from the cache")
    func images() async throws {
        let client = MockHubClient(options: .fixed)
        let stores = HubStores(location: location, keychain: KeychainStore(storage: MemorySecretStorage()))
        let images = stores.images(client: client)
        let name = "images/847a90a36fa88b38bb3a8fcb607a1854252f02c1329d0a1cbc9913eadb226261.png"
        let first = try await images.data(for: name, kind: .guide)
        let second = try await images.data(for: name, kind: .guide)
        #expect(first == second && first.count > 100)
        let fetches = await client.recordedRequests().filter { $0.path.hasPrefix("/images/") }
        #expect(fetches.count == 1)
        #expect(fetches.first?.headers["Authorization"]?.hasPrefix("Bearer ") == true)
        await #expect(throws: CacheError.badImageName) { try await images.data(for: "../../State/outbox.json", kind: .guide) }
    }

    @Test("Unpairing removes the token, the cache, the outbox and the local state, not the preferences")
    func unpair() async throws {
        let keychain = KeychainStore(storage: MemorySecretStorage())
        try keychain.save(.init(host: "h", token: "t"))
        let stores = HubStores(location: location, keychain: keychain)
        try await stores.cache.write(.dev, body: Data("{}".utf8), etag: nil)
        try await stores.outbox.enqueue(Routes.Reminders.done("x").descriptor, label: "x")
        try await stores.local.saveChecks([1], for: "g")
        try await stores.preferences.update { $0.scope = .perso }
        try await stores.unpair()
        #expect(keychain.token() == nil)
        #expect(await stores.cache.contains(.dev) == false)
        #expect(await stores.outbox.all.isEmpty)
        #expect(await stores.local.value == LocalSnapshot())
        #expect(await PreferencesStore(location: location).value.scope == .perso)
    }
}

/// The Security calls on a dictionary. `sharedMissingEntitlement` answers like an unsigned
/// build does to a data protection query.
final class FakeKeychain: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    private(set) var added: [[String: Any]] = []
    private(set) var queried: [[String: Any]] = []
    let sharedMissingEntitlement: Bool
    let failure: OSStatus?

    init(sharedMissingEntitlement: Bool = false, failure: OSStatus? = nil) {
        self.sharedMissingEntitlement = sharedMissingEntitlement
        self.failure = failure
    }

    private func refused(_ query: [String: Any]) -> OSStatus? {
        queried.append(query)
        if let failure { return failure }
        if sharedMissingEntitlement, query[kSecUseDataProtectionKeychain as String] != nil { return errSecMissingEntitlement }
        return nil
    }

    private func key(_ query: [String: Any]) -> String {
        "\(query[kSecAttrService as String] ?? "")/\(query[kSecAttrAccount as String] ?? "")"
    }

    var calls: KeychainBackend.Calls {
        KeychainBackend.Calls(
            copyMatching: { query in
                self.lock.withLock {
                    if let status = self.refused(query) { return (status, nil) }
                    guard let data = self.items[self.key(query)] else { return (errSecItemNotFound, nil) }
                    return (errSecSuccess, data)
                }
            },
            add: { attributes in
                self.lock.withLock {
                    if let status = self.refused(attributes) { return status }
                    self.added.append(attributes)
                    self.items[self.key(attributes)] = attributes[kSecValueData as String] as? Data
                    return errSecSuccess
                }
            },
            update: { query, attributes in
                self.lock.withLock {
                    if let status = self.refused(query) { return status }
                    guard self.items[self.key(query)] != nil else { return errSecItemNotFound }
                    self.items[self.key(query)] = attributes[kSecValueData as String] as? Data
                    return errSecSuccess
                }
            },
            delete: { query in
                self.lock.withLock {
                    if let status = self.refused(query) { return status }
                    return self.items.removeValue(forKey: self.key(query)) == nil ? errSecItemNotFound : errSecSuccess
                }
            })
    }
}

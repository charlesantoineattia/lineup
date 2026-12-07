import Foundation
import HubCore

/// The device's own settings (ARCHITECTURE §5, `preferences.json`; DESIGN §9.3). Shared settings
/// such as `pro_groups` live on the server (`GET /settings`), not here, and so does the
/// device's `machine` ("Cet ordinateur est", `PUT /devices/me`).
public struct Preferences: Codable, Sendable, Hashable {
    public enum Appearance: String, Codable, Sendable, CaseIterable {
        case system, light, dark
    }

    /// "Au lancement" (DESIGN §2): a fixed space, or the one used last (the default).
    public enum LaunchScope: String, Codable, Sendable, CaseIterable {
        case last, all, pro, perso
    }

    /// Mac list rows: 28 pt or 36 pt (DESIGN §12).
    public enum ListDensity: String, Codable, Sendable, CaseIterable {
        case compact, comfortable
    }

    /// The space shown now, remembered per device.
    public var scope: Scope
    public var launchScope: LaunchScope
    /// Workout and timer sounds (the PWA's `sound` key). Gates tones and speech, not haptics.
    public var sound: Bool
    /// Spoken cues during a workout.
    public var voice: Bool
    /// An `AVSpeechSynthesisVoice` identifier; `nil` takes the system's French voice.
    public var voiceIdentifier: String?
    /// `AVSpeechUtterance.rate`, from 0 to 1; 0.5 is the system's normal pace.
    public var voiceRate: Double
    public var haptics: Bool
    /// "Sons même en mode silencieux" (DESIGN §7.3, on).
    public var soundsWhenSilenced: Bool
    /// "Garder l'écran allumé" during a workout and the cooking stepper.
    public var keepScreenOn: Bool
    /// The workout and timer Live Activities.
    public var liveActivities: Bool
    /// A category left out takes its default (`PushCategory.isOnByDefault`).
    public var notificationCategories: [PushCategory: Bool]
    public var hideWorkTitles: Bool
    /// "À traiter" in Pro by default, as `PushRegistration` sends it.
    public var badge: BadgeCount
    /// "Verrouiller l'espace Pro avec Face ID" (off).
    public var lockPro: Bool
    /// Sessions open on "Automatisations" instead of "Interactives".
    public var showAutomations: Bool
    public var appearance: Appearance
    public var listDensity: ListDensity

    public init(
        scope: Scope = .all, launchScope: LaunchScope = .last, sound: Bool = true, voice: Bool = true,
        voiceIdentifier: String? = nil, voiceRate: Double = 0.5, haptics: Bool = true, soundsWhenSilenced: Bool = true,
        keepScreenOn: Bool = true, liveActivities: Bool = true, notificationCategories: [PushCategory: Bool] = [:],
        hideWorkTitles: Bool = true, badge: BadgeCount = .pro, lockPro: Bool = false, showAutomations: Bool = false,
        appearance: Appearance = .system, listDensity: ListDensity = .comfortable
    ) {
        self.scope = scope
        self.launchScope = launchScope
        self.sound = sound
        self.voice = voice
        self.voiceIdentifier = voiceIdentifier
        self.voiceRate = voiceRate
        self.haptics = haptics
        self.soundsWhenSilenced = soundsWhenSilenced
        self.keepScreenOn = keepScreenOn
        self.liveActivities = liveActivities
        self.notificationCategories = notificationCategories
        self.hideWorkTitles = hideWorkTitles
        self.badge = badge
        self.lockPro = lockPro
        self.showAutomations = showAutomations
        self.appearance = appearance
        self.listDensity = listDensity
    }

    public func isOn(_ category: PushCategory) -> Bool {
        notificationCategories[category] ?? category.isOnByDefault
    }

    /// Every category with its effective value, as `PUT /devices/me/push` sends them.
    public var categories: [PushCategory: Bool] {
        Dictionary(uniqueKeysWithValues: PushCategory.allCases.map { ($0, isOn($0)) })
    }

    /// The space to open at launch: the fixed one of "Au lancement", or the last one used.
    public var launchSpace: Scope {
        switch launchScope {
        case .last: scope
        case .all: .all
        case .pro: .pro
        case .perso: .perso
        }
    }

    enum CodingKeys: String, CodingKey {
        case scope, sound, voice, haptics, badge, appearance
        case launchScope = "launch_scope"
        case voiceIdentifier = "voice_identifier"
        case voiceRate = "voice_rate"
        case soundsWhenSilenced = "sounds_when_silenced"
        case keepScreenOn = "keep_screen_on"
        case liveActivities = "live_activities"
        case notificationCategories = "notification_categories"
        case hideWorkTitles = "hide_work_titles"
        case lockPro = "lock_pro"
        case showAutomations = "show_automations"
        case listDensity = "list_density"
    }

    /// A key missing or unreadable (an older or newer build wrote the file) takes its default.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Preferences()
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        scope = read(.scope, d.scope)
        launchScope = read(.launchScope, d.launchScope)
        sound = read(.sound, d.sound)
        voice = read(.voice, d.voice)
        voiceIdentifier = (try? c.decodeIfPresent(String.self, forKey: .voiceIdentifier)) ?? nil
        voiceRate = min(max(read(.voiceRate, d.voiceRate), 0), 1)
        haptics = read(.haptics, d.haptics)
        soundsWhenSilenced = read(.soundsWhenSilenced, d.soundsWhenSilenced)
        keepScreenOn = read(.keepScreenOn, d.keepScreenOn)
        liveActivities = read(.liveActivities, d.liveActivities)
        notificationCategories = Self.readCategories(c)
        hideWorkTitles = (try? c.decodeIfPresent(Bool.self, forKey: .hideWorkTitles)) ?? Self.legacyHideTitles(decoder) ?? d.hideWorkTitles
        badge = read(.badge, d.badge)
        lockPro = read(.lockPro, d.lockPro)
        showAutomations = read(.showAutomations, d.showAutomations)
        appearance = read(.appearance, d.appearance)
        listDensity = read(.listDensity, d.listDensity)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(scope, forKey: .scope)
        try c.encode(launchScope, forKey: .launchScope)
        try c.encode(sound, forKey: .sound)
        try c.encode(voice, forKey: .voice)
        try c.encodeIfPresent(voiceIdentifier, forKey: .voiceIdentifier)
        try c.encode(voiceRate, forKey: .voiceRate)
        try c.encode(haptics, forKey: .haptics)
        try c.encode(soundsWhenSilenced, forKey: .soundsWhenSilenced)
        try c.encode(keepScreenOn, forKey: .keepScreenOn)
        try c.encode(liveActivities, forKey: .liveActivities)
        let categories = Dictionary(uniqueKeysWithValues: notificationCategories.map { ($0.key.rawValue, $0.value) })
        try c.encode(categories, forKey: .notificationCategories)
        try c.encode(hideWorkTitles, forKey: .hideWorkTitles)
        try c.encode(badge, forKey: .badge)
        try c.encode(lockPro, forKey: .lockPro)
        try c.encode(showAutomations, forKey: .showAutomations)
        try c.encode(appearance, forKey: .appearance)
        try c.encode(listDensity, forKey: .listDensity)
    }

    /// Stored as `{"pr_attention": true}`; a category a later build added is skipped, not the
    /// whole table.
    private static func readCategories(_ c: KeyedDecodingContainer<CodingKeys>) -> [PushCategory: Bool] {
        guard let raw = try? c.decodeIfPresent([String: Bool].self, forKey: .notificationCategories) else { return [:] }
        var categories: [PushCategory: Bool] = [:]
        for (key, value) in raw {
            if let category = PushCategory(rawValue: key) { categories[category] = value }
        }
        return categories
    }

    /// An earlier build named the "hide work titles" key after its work host
    /// (`hide_<name>_titles`): its choice is kept when this build first reads the file.
    private static func legacyHideTitles(_ decoder: any Decoder) -> Bool? {
        guard let c = try? decoder.container(keyedBy: AnyKey.self) else { return nil }
        let key = c.allKeys.first { key in
            let name = key.stringValue
            return name.hasPrefix("hide_") && name.hasSuffix("_titles") && name.count > "hide__titles".count
        }
        return key.flatMap { try? c.decode(Bool.self, forKey: $0) }
    }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

/// Reads and writes `preferences.json`. The notification extension and the widgets read it too
/// (Azure DevOps titles, scope), so a read notices a change another process made, and so does the
/// Darwin notification every write posts (`SharedFileObserver`) while this process runs. A
/// suspended app misses it: it reads `value` again when its scene becomes active.
///
/// A file that exists but cannot be read now (before the first unlock) is never taken for the
/// defaults: reads keep the value read last, and `update` throws `SharedStateError.unreadable`
/// instead of writing over it.
public actor PreferencesStore {
    private let file: SharedFile
    private let observer: SharedFileObserver
    private var stored: Preferences
    private var stamp: SharedFile.Stamp?
    private var watchers: [UUID: AsyncStream<Preferences>.Continuation] = [:]

    public init(location: StorageLocation) {
        file = SharedFile(url: location.preferences, in: location)
        observer = SharedFileObserver(name: file.notification)
        let now = file.stamp
        let read = file.read()
        if file.isUnreadable(read) {
            stored = Preferences()
        } else {
            stamp = now
            stored = Self.decode(read)
        }
        observer.start { [weak self] in
            Task { await self?.reloadIfChanged() }
        }
    }

    public var value: Preferences {
        reloadIfChanged()
        return stored
    }

    private func reloadIfChanged() {
        let now = file.stamp
        guard now != stamp else { return }
        let read = file.read()
        guard !file.isUnreadable(read) else { return }
        stamp = now
        let reread = Self.decode(read)
        guard reread != stored else { return }
        stored = reread
        notify()
    }

    public func update(_ change: (inout Preferences) -> Void) throws {
        var next = Preferences()
        let file = file
        stamp = try file.update { data in
            if file.isUnreadable(data) { throw SharedStateError.unreadable }
            let current = Self.decode(data)
            next = current
            change(&next)
            return next == current ? data : try HubJSON.encoder().encode(next)
        }
        guard next != stored else { return }
        stored = next
        notify()
    }

    public func reset() {
        stamp = (try? file.update { _ in nil }) ?? file.stamp
        stored = Preferences()
        notify()
    }

    /// The preferences now, then after every change, another process's included.
    public func updates() -> AsyncStream<Preferences> {
        let (stream, continuation) = AsyncStream.makeStream(of: Preferences.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        watchers[id] = continuation
        continuation.yield(value)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopWatching(id) }
        }
        return stream
    }

    private func stopWatching(_ id: UUID) {
        watchers[id] = nil
    }

    private func notify() {
        for watcher in watchers.values { watcher.yield(stored) }
    }

    private static func decode(_ data: Data?) -> Preferences {
        data.flatMap { try? HubJSON.decoder().decode(Preferences.self, from: $0) } ?? Preferences()
    }
}

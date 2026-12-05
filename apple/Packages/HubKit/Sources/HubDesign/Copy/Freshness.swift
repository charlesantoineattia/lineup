import Foundation
import HubCore

/// A source whose freshness is shown (DESIGN §4.4, `docs/hub-api.md` §4).
public enum FreshnessSource: Hashable, Sendable {
    case github
    case work
    case notes
    case sessions
    case kb

    public var name: String {
        switch self {
        case .github: CommonCopy.string("source.github")
        case .work: CommonCopy.string("source.work")
        case .notes: CommonCopy.string("source.notes")
        case .sessions: CommonCopy.string("source.sessions")
        case .kb: CommonCopy.string("source.kb")
        }
    }

    /// Under `plain` the chip is plain; under `banner` it is amber; past `banner` a banner shows.
    public var thresholds: (plain: TimeInterval, banner: TimeInterval)? {
        switch self {
        case .github: (30 * 60, 2 * 3600)
        case .work: (4 * 3600, 24 * 3600)
        case .notes: (15 * 60, 2 * 3600)
        case .kb: (2 * 3600, 24 * 3600)
        case .sessions: nil
        }
    }

    /// Azure DevOps names the computer that refreshed it; the others do not.
    var namesComputer: Bool { self == .work }
}

public enum FreshnessLevel: Int, Comparable, Sendable {
    case fresh, aging, stale

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What the app knows about one source's last refresh.
public struct Freshness: Hashable, Sendable {
    public var source: FreshnessSource
    public var refreshedAt: Date?
    public var refreshedBy: String?
    public var lowPower: Bool
    public var errors: [String]

    public init(source: FreshnessSource, refreshedAt: Date?, refreshedBy: String? = nil, lowPower: Bool = false, errors: [String] = []) {
        self.source = source
        self.refreshedAt = refreshedAt
        self.refreshedBy = refreshedBy
        self.lowPower = lowPower
        self.errors = errors
    }

    public func level(now: Date = HubClock.now) -> FreshnessLevel {
        guard let thresholds = source.thresholds else { return .fresh }
        guard let refreshedAt else { return .stale }
        let age = now.timeIntervalSince(refreshedAt)
        if age < thresholds.plain { return .fresh }
        if age < thresholds.banner { return .aging }
        return .stale
    }

    /// "GitHub · il y a 4 min", "Azure DevOps · PC, il y a 3 h".
    public func chipText(now: Date = HubClock.now, ages: RelativeAge = RelativeAge()) -> String {
        guard let refreshedAt else {
            return CommonCopy.string("freshness.chip \(source.name) \(CommonCopy.string("freshness.never"))")
        }
        let age = ages.ago(refreshedAt, now: now)
        var text: String
        if source.namesComputer, let computer = computerName {
            text = CommonCopy.string("freshness.chip.by \(source.name) \(computer) \(age)")
        } else {
            text = CommonCopy.string("freshness.chip \(source.name) \(age)")
        }
        if lowPower { text += CommonCopy.string("freshness.low_power") }
        return text
    }

    /// The popover: "Actualisé le 26 nov. à 14:32 par mac."
    public func detailText(now: Date = HubClock.now, ages: RelativeAge = RelativeAge()) -> String {
        guard let refreshedAt else { return CommonCopy.string("freshness.never") }
        let day = ages.shortDate(refreshedAt, now: now)
        let time = ages.clock(refreshedAt)
        if let refreshedBy {
            return CommonCopy.string("freshness.detail \(day) \(time) \(refreshedBy)")
        }
        return CommonCopy.string("freshness.detail.no_machine \(day) \(time)")
    }

    /// The banner sentence once the source is past its banner threshold, else nil.
    public func bannerText(now: Date = HubClock.now, ages: RelativeAge = RelativeAge()) -> String? {
        guard level(now: now) == .stale else { return nil }
        let span = refreshedAt.map { ages.duration(now.timeIntervalSince($0)) } ?? "?"
        switch source {
        case .work: return CommonCopy.string("freshness.banner.work \(span)")
        // "Rappels et handoffs" is plural: its own sentence agrees with it.
        case .notes: return CommonCopy.string("freshness.banner.stale.notes \(span)")
        default: return CommonCopy.string("freshness.banner.stale \(source.name) \(span)")
        }
    }

    /// What VoiceOver says for stale data: "Données Azure DevOps d'il y a 3 heures.", "… d'hier.",
    /// "… du 26 novembre."
    public func spokenText(now: Date = HubClock.now, ages: RelativeAge = RelativeAge()) -> String {
        guard let refreshedAt else { return chipText(now: now, ages: ages) }
        let name = source.name
        switch ages.bucket(refreshedAt, now: now) {
        case .now: return CommonCopy.string("freshness.spoken.now \(name)")
        case .yesterday: return CommonCopy.string("freshness.spoken.yesterday \(name)")
        case .date: return CommonCopy.string("freshness.spoken.date \(name) \(ages.spoken(refreshedAt, now: now))")
        case .minutes, .hours, .days: return CommonCopy.string("freshness.spoken.ago \(name) \(ages.spoken(refreshedAt, now: now))")
        }
    }

    /// The work PC is called "PC" in the app, whatever its sync name.
    var computerName: String? {
        source == .work ? "PC" : refreshedBy
    }
}

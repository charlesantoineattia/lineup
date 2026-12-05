import Foundation
import HubAPI
import HubCore

#if os(iOS)
    import CoreLocation
    import UIKit
#endif

/// Tells the hub where the iPhone is, sparingly: iOS's significant location changes (a few
/// hundred metres, cell towers, no GPS) and the boundaries of the zones the hub names
/// (`GET /location/zones`, at most 20). Both wake the app in the background, so nothing runs
/// between two reports. Off by default; `DeviceSettings.shareLocation` turns it on, after
/// the "Toujours" authorization, and turning it off deletes what the hub kept. macOS has
/// none of this: the service is inert there.
///
/// Every report goes through a `LocationOutbox` kept on the device: one that fails (the Wi-Fi
/// dropping as the user leaves home, the hub restarting) stays queued and is sent again at
/// the next event, when the app comes to the foreground, or after a short wait; Réglages
/// shows the failure and the count waiting.
@Observable @MainActor
final class LocationService: NSObject {
    enum Authorization: Sendable {
        case notAsked, whenInUse, always, denied
    }

    private(set) var authorization: Authorization = .notAsked
    private(set) var zoneCount = 0
    /// When the hub last took a report from this iPhone.
    private(set) var lastSentAt: Date?
    /// Why the last report did not reach the hub; nil once one goes through.
    private(set) var lastFailure: APIError?
    /// What Core Location reported as wrong (monitoring refused, no location).
    private(set) var lastSystemError: String?
    /// Reports waiting to be sent.
    private(set) var pendingCount = 0

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var outbox = LocationOutboxStorage.load()
    @ObservationIgnored private var flushing = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var retry: Task<Void, Never>?
    #if os(iOS)
        @ObservationIgnored private var manager: CLLocationManager?
        @ObservationIgnored private var activation: (any NSObjectProtocol)?
        /// When the app last asked for a fresh position in the foreground (`requestFresh`).
        @ObservationIgnored private var freshAskedAt: Date?
    #endif

    override init() {
        super.init()
        lastSentAt = LocationOutboxStorage.lastSentAt()
        pendingCount = outbox.pendingCount
    }

    func start(model: AppModel) {
        self.model = model
        #if os(iOS)
            guard model.settings.device.shareLocation, case .paired = model.pairing else { return }
            arm()
            watchActivation()
            Task { await flush() }
        #endif
    }

    /// Stops listening in this process; the regions iOS monitors stay registered, so a
    /// relaunch in the background still gets the crossings.
    func stop() {
        #if os(iOS)
            manager?.delegate = nil
            manager = nil
            if let activation { NotificationCenter.default.removeObserver(activation) }
            activation = nil
        #endif
        retry?.cancel()
        retry = nil
        model = nil
    }

    /// The toggle: on asks for "Toujours" (a system prompt, after When in use), then arms;
    /// off disarms, forgets what waits to be sent and deletes the position kept on the hub.
    func setSharing(_ on: Bool) {
        guard let model else { return }
        model.settings.updateDevice { $0.shareLocation = on }
        #if os(iOS)
            if on {
                arm()
                watchActivation()
                let manager = self.manager ?? CLLocationManager()
                if manager.authorizationStatus == .notDetermined {
                    manager.requestWhenInUseAuthorization()
                } else if manager.authorizationStatus == .authorizedWhenInUse {
                    manager.requestAlwaysAuthorization()
                }
            } else {
                if let manager {
                    manager.stopMonitoringSignificantLocationChanges()
                    for region in manager.monitoredRegions { manager.stopMonitoring(for: region) }
                }
                stop()
                self.model = model
                zoneCount = 0
                outbox = LocationOutbox()
                save()
                lastFailure = nil
                Task { _ = try? await model.repository.client.send(Routes.Location.forget()) }
            }
        #endif
    }

    /// "Réessayer" in Réglages, and every chance the app gets: sends what waits, in order.
    func flush() async {
        retry?.cancel()
        retry = nil
        guard !flushing, let model, case .paired = model.pairing, !outbox.isEmpty else { return }
        flushing = true
        defer { flushing = false }
        #if os(iOS)
            // A region crossing wakes the app for a few seconds only: ask for the time to finish.
            let background = UIApplication.shared.beginBackgroundTask(withName: "location-report")
            defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
        #endif
        while let report = outbox.next {
            do throws(APIError) {
                switch report {
                case .transition(let crossing):
                    _ = try await model.repository.client.send(Routes.Location.transition(crossing))
                case .fix(let fix):
                    _ = try await model.repository.client.send(Routes.Location.update(fix))
                }
                settle(report, .sent)
                lastSentAt = model.repository.now()
                LocationOutboxStorage.setLastSentAt(lastSentAt)
                lastFailure = nil
                failures = 0
            } catch {
                let outcome = LocationOutbox.Outcome(error)
                settle(report, outcome)
                if outcome != .sent { lastFailure = error }
                if outcome == .failed {
                    scheduleRetry()
                    return
                }
            }
        }
    }

    private func settle(_ report: LocationOutbox.Report, _ outcome: LocationOutbox.Outcome) {
        outbox.settle(report, outcome)
        save()
    }

    private func save() {
        LocationOutboxStorage.save(outbox)
        pendingCount = outbox.pendingCount
    }

    /// 30 s, 1 min, 2 min… up to 15 min, while the app runs; a suspended app tries again at
    /// its next wake-up instead.
    private func scheduleRetry() {
        failures += 1
        let delay = min(30 * Double(1 << min(failures - 1, 5)), 900)
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    #if os(iOS)
        private func arm() {
            let manager = self.manager ?? CLLocationManager()
            self.manager = manager
            manager.delegate = self
            manager.pausesLocationUpdatesAutomatically = true
            manager.allowsBackgroundLocationUpdates = false
            authorization = Self.authorization(of: manager.authorizationStatus)
            guard authorization == .always || authorization == .whenInUse else { return }
            manager.startMonitoringSignificantLocationChanges()
            requestFresh()
            Task { await self.refreshZones() }
        }

        private func watchActivation() {
            guard activation == nil else { return }
            let name = UIApplication.didBecomeActiveNotification
            activation = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.requestFresh()
                    Task {
                        await self.flush()
                        await self.refreshZones()
                    }
                }
            }
        }

        /// One current position while the app is in front, at most every 5 minutes. Significant
        /// changes alone leave the hub with the fix iOS had cached when monitoring started, and
        /// nothing newer until the iPhone moves several hundred metres: a day at home reads as a
        /// position many hours old. The answer comes through `didUpdateLocations` as `.manual`.
        private func requestFresh() {
            guard let manager, authorization == .always || authorization == .whenInUse,
                UIApplication.shared.applicationState == .active
            else { return }
            let now = Date.now
            if let freshAskedAt, now.timeIntervalSince(freshAskedAt) < 300 { return }
            freshAskedAt = now
            manager.requestLocation()
        }

        /// A fix that arrives after a foreground request is its answer; any other is a
        /// significant change.
        private func source(of fix: LocationFix) -> LocationSource {
            guard let freshAskedAt, fix.recordedAt >= freshAskedAt.addingTimeInterval(-1) else { return .significant }
            return .manual
        }

        /// Monitors the hub's zones (the device's limit is 20). A region already monitored with
        /// the same centre and radius is left alone: registering it again resets its state, and a
        /// crossing iOS was about to deliver (the app relaunched in the background by a
        /// significant change, say) would be lost. Then asks each region's state, which is how
        /// crossings are found (`didDetermineState`).
        func refreshZones() async {
            guard let model, let manager, case .paired = model.pairing else { return }
            do throws(APIError) {
                let zones = Array(try await model.repository.client.send(Routes.Location.zones()).zones.prefix(20))
                let wanted = Dictionary(zones.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                var kept = Set<String>()
                for region in manager.monitoredRegions {
                    if let circle = region as? CLCircularRegion, let zone = wanted[region.identifier],
                        Self.matches(circle, zone, in: manager)
                    {
                        kept.insert(zone.id)
                    } else {
                        manager.stopMonitoring(for: region)
                    }
                }
                for zone in zones where !kept.contains(zone.id) {
                    manager.startMonitoring(for: Self.region(for: zone, in: manager))
                }
                for zone in zones { manager.requestState(for: Self.region(for: zone, in: manager)) }
                outbox.keepZones(Set(wanted.keys))
                save()
                zoneCount = zones.count
            } catch {
                if LocationOutbox.Outcome(error) == .failed { lastFailure = error }
            }
        }

        private static func region(for zone: LocationZone, in manager: CLLocationManager) -> CLCircularRegion {
            let region = CLCircularRegion(
                center: CLLocationCoordinate2D(latitude: zone.latitude, longitude: zone.longitude),
                radius: min(zone.radiusM, manager.maximumRegionMonitoringDistance), identifier: zone.id)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            return region
        }

        private static func matches(_ circle: CLCircularRegion, _ zone: LocationZone, in manager: CLLocationManager) -> Bool {
            abs(circle.center.latitude - zone.latitude) < 0.000_01
                && abs(circle.center.longitude - zone.longitude) < 0.000_01
                && abs(circle.radius - min(zone.radiusM, manager.maximumRegionMonitoringDistance)) < 1
        }

        private func received(_ fix: LocationFix) async {
            guard outbox.add(fix) else { return }
            save()
            await flush()
        }

        private func zone(_ id: String, inside: Bool, position: LocationFix?) async {
            guard let model else { return }
            outbox.zone(id, inside: inside, at: model.repository.now(), position: position)
            save()
            await flush()
        }

        nonisolated private static func fix(_ location: CLLocation, source: LocationSource) -> LocationFix {
            LocationFix(
                latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                accuracyM: location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil,
                recordedAt: location.timestamp, source: source)
        }

        private static func authorization(of status: CLAuthorizationStatus) -> Authorization {
            switch status {
            case .notDetermined: .notAsked
            case .authorizedWhenInUse: .whenInUse
            case .authorizedAlways: .always
            default: .denied
            }
        }
    #endif
}

#if os(iOS)
    extension LocationService: CLLocationManagerDelegate {
        // The delegate is called off the main actor; only Sendable values cross into it.
        nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            let status = manager.authorizationStatus
            Task { @MainActor in
                self.authorization = Self.authorization(of: status)
                if status == .authorizedWhenInUse, self.model?.settings.device.shareLocation == true {
                    self.manager?.requestAlwaysAuthorization()
                }
                if status == .authorizedAlways || status == .authorizedWhenInUse { self.arm() }
            }
        }

        nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            guard let location = locations.last else { return }
            let fix = Self.fix(location, source: .significant)
            Task { @MainActor in
                var sourced = fix
                sourced.source = self.source(of: fix)
                await self.received(sourced)
            }
        }

        /// Called for `requestState(for:)` and at each crossing, alongside the enter and exit
        /// callbacks: the outbox turns a change of state into a crossing, once.
        nonisolated func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
            guard state != .unknown else { return }
            let zone = region.identifier
            let position = manager.location.map { Self.fix($0, source: .region) }
            Task { @MainActor in await self.zone(zone, inside: state == .inside, position: position) }
        }

        nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
            let zone = region.identifier
            let position = manager.location.map { Self.fix($0, source: .region) }
            Task { @MainActor in await self.zone(zone, inside: true, position: position) }
        }

        nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
            let zone = region.identifier
            let position = manager.location.map { Self.fix($0, source: .region) }
            Task { @MainActor in await self.zone(zone, inside: false, position: position) }
        }

        nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: any Error) {
            let message = error.localizedDescription
            Task { @MainActor in self.lastSystemError = message }
        }

        nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
            // kCLErrorLocationUnknown is transient: Core Location keeps trying by itself.
            if (error as? CLError)?.code == .locationUnknown { return }
            let message = error.localizedDescription
            Task { @MainActor in self.lastSystemError = message }
        }
    }
#endif

/// Where the outbox and the last success are kept: the app's own defaults, or the throwaway
/// domain of mock mode and tests (`DeviceSettingsStorage`).
enum LocationOutboxStorage {
    static let outboxKey = "lineup.location-outbox"
    static let sentKey = "lineup.location-sent-at"

    static func load() -> LocationOutbox {
        guard let data = DeviceSettingsStorage.defaults.data(forKey: outboxKey) else { return LocationOutbox() }
        return (try? JSONDecoder().decode(LocationOutbox.self, from: data)) ?? LocationOutbox()
    }

    static func save(_ outbox: LocationOutbox) {
        guard let data = try? JSONEncoder().encode(outbox) else { return }
        DeviceSettingsStorage.defaults.set(data, forKey: outboxKey)
    }

    static func lastSentAt() -> Date? {
        DeviceSettingsStorage.defaults.object(forKey: sentKey) as? Date
    }

    static func setLastSentAt(_ date: Date?) {
        DeviceSettingsStorage.defaults.set(date, forKey: sentKey)
    }
}

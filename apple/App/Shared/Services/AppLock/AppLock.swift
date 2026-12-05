import Foundation
import LocalAuthentication
import Observation
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The optional Face ID / Touch ID gate on the Pro space (ARCHITECTURE §7, DESIGN §9.3). Off by
/// default. Locked at launch when on, unlocked with the device owner's biometrics or passcode,
/// and locked again after 5 minutes in the background. It follows the app's background and
/// foreground notifications by itself; the shell only covers the Pro screens with
/// `.proLock(space:)` and redacts Pro rows of "Tout" with `.proLockRedacted(space:)`.
///
/// A device with no passcode left cannot authenticate: the lock then stands open and can be
/// turned off without asking, rather than keeping Pro shut until a passcode is set again.
@Observable @MainActor
final class AppLock {
    enum Biometry: Sendable, Hashable {
        case faceID, touchID, opticID
        /// No biometrics enrolled: the device passcode is asked instead.
        case passcode
        /// No passcode either: the lock cannot be turned on.
        case unavailable
    }

    typealias Authenticator = @Sendable (_ reason: String) async -> Bool

    static let rearmDelay: TimeInterval = 5 * 60

    private(set) var isEnabled: Bool
    private var isArmed: Bool
    private(set) var biometry: Biometry = .unavailable
    private(set) var isAuthenticating = false
    private var backgroundedAt: Date?
    private let now: @Sendable () -> Date
    private let authenticator: Authenticator
    private let readBiometry: @MainActor () -> Biometry
    private var pinnedBiometry: Biometry?
    private var isDemo = false
    private var demoRefuses = false

    /// Whether the lock screen asks by itself when it appears.
    var asksOnAppear: Bool { !isDemo || demoRefuses }
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    /// Locked, and the device can still authenticate.
    var isLocked: Bool { isEnabled && isArmed && biometry != .unavailable }

    init(
        now: @escaping @Sendable () -> Date = { Date() },
        authenticator: @escaping Authenticator = AppLock.evaluate,
        biometry: @escaping @MainActor () -> Biometry = AppLock.currentBiometry
    ) {
        self.now = now
        self.authenticator = authenticator
        readBiometry = biometry
        let enabled = DeviceSettingsStorage.defaults.bool(forKey: DeviceSettingsStorage.appLockKey)
        isEnabled = enabled
        isArmed = enabled
        self.biometry = biometry()
        observeLifecycle()
    }

    /// Asks for Face ID, Touch ID or the passcode. True when the Pro space is open.
    func unlock() async -> Bool {
        refreshBiometry()
        guard isLocked else { return true }
        if await authenticate(reason: SettingsCopy.string("settings.lock.reason.unlock")) {
            isArmed = false
            return true
        }
        return false
    }

    /// Turning the lock on or off asks for the owner first, so nobody holding an unlocked
    /// device can remove it. True when the change was made.
    func setEnabled(_ enabled: Bool) async -> Bool {
        guard enabled != isEnabled else { return true }
        refreshBiometry()
        if biometry == .unavailable {
            guard !enabled else { return false }
            store(enabled: false)
            return true
        }
        let reason =
            enabled ? SettingsCopy.string("settings.lock.reason.enable") : SettingsCopy.string("settings.lock.reason.disable")
        guard await authenticate(reason: reason) else { return false }
        store(enabled: enabled)
        return true
    }

    func lock() {
        if isEnabled { isArmed = true }
    }

    func didEnterBackground() {
        backgroundedAt = now()
    }

    func willEnterForeground() {
        refreshBiometry()
        defer { backgroundedAt = nil }
        guard isEnabled, let backgroundedAt else { return }
        if now().timeIntervalSince(backgroundedAt) >= Self.rearmDelay { isArmed = true }
    }

    /// `-SettingsDemo lock-on|locked` only: the lock as if turned on, without asking, on a
    /// device with Face ID or Touch ID (the simulator and the test host have neither).
    /// `refuses`: every authentication fails, as if the owner cancelled; otherwise nothing is
    /// asked by itself, since no system prompt can show in a screenshot.
    func demo(enabled: Bool, locked: Bool, refuses: Bool) {
        isDemo = true
        demoRefuses = refuses
        isEnabled = enabled
        isArmed = locked
        #if os(iOS)
        pinnedBiometry = .faceID
        #else
        pinnedBiometry = .touchID
        #endif
        refreshBiometry()
    }

    private func refreshBiometry() {
        biometry = pinnedBiometry ?? readBiometry()
    }

    private func store(enabled: Bool) {
        isEnabled = enabled
        isArmed = false
        DeviceSettingsStorage.defaults.set(enabled, forKey: DeviceSettingsStorage.appLockKey)
    }

    private func authenticate(reason: String) async -> Bool {
        guard !isAuthenticating else { return false }
        if isDemo { return !demoRefuses }
        isAuthenticating = true
        defer { isAuthenticating = false }
        return await authenticator(reason)
    }

    /// The scene phases reach a view, not a service: the app's own notifications say the same
    /// for every window. On Mac "background" is the app no longer being the active one.
    private func observeLifecycle() {
        let center = NotificationCenter.default
        #if os(iOS)
        let background = UIApplication.didEnterBackgroundNotification
        let foreground = UIApplication.willEnterForegroundNotification
        #else
        let background = NSApplication.didResignActiveNotification
        let foreground = NSApplication.willBecomeActiveNotification
        #endif
        observers = [
            center.addObserver(forName: background, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didEnterBackground() }
            },
            center.addObserver(forName: foreground, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.willEnterForeground() }
            },
        ]
    }

    nonisolated static func evaluate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = SettingsCopy.string("settings.lock.cancel")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    static func currentBiometry() -> Biometry {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            switch context.biometryType {
            case .faceID: return .faceID
            case .touchID: return .touchID
            case .opticID: return .opticID
            default: break
            }
        }
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) ? .passcode : .unavailable
    }
}

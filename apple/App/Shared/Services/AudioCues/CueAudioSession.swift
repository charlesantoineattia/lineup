import AVFoundation
import Foundation

/// The one owner of the shared `AVAudioSession` for the cues (ARCHITECTURE §8): tones
/// (`AudioCues`) and speech (`Speech`) each say when they start and when they are idle. The
/// session is `.playback` with `.duckOthers` and is active while any of them plays; once all
/// are idle for a short grace, each source stops its own audio engine and the session is
/// deactivated, so music comes back to full volume between cues.
///
/// With the phone locked the app is suspended between cues (nothing plays to keep it alive),
/// so the cues of a run only play while the app is in the foreground or still running; the
/// background phase changes are the time-sensitive notifications of DESIGN §7.3 (A18).
@MainActor
final class CueAudioSession {
    static let shared = CueAudioSession()

    enum Source: Hashable {
        case tones
        case speech
    }

    private var busy: Set<Source> = []
    private var isActive = false
    private var release: Task<Void, Never>?
    private var idleHandlers: [Source: () -> Void] = [:]

    /// What a source does right before the session goes inactive (stop its `AVAudioEngine`).
    func onIdle(_ source: Source, _ handler: @escaping () -> Void) {
        idleHandlers[source] = handler
    }

    func begin(_ source: Source) {
        release?.cancel()
        release = nil
        busy.insert(source)
        guard !isActive else { return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
        isActive = (try? session.setActive(true)) != nil
        #else
        isActive = true
        #endif
    }

    func end(_ source: Source) {
        busy.remove(source)
        guard busy.isEmpty, isActive, release == nil else { return }
        release = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.deactivate(attempt: 0)
        }
    }

    private func deactivate(attempt: Int) {
        guard busy.isEmpty else {
            release = nil
            return
        }
        for handler in idleHandlers.values { handler() }
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            isActive = false
            release = nil
        } catch {
            // Busy (some I/O still running): try again shortly rather than leave the music ducked.
            guard attempt < 3 else {
                release = nil
                return
            }
            release = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                self?.deactivate(attempt: attempt + 1)
            }
        }
        #else
        isActive = false
        release = nil
        #endif
    }
}

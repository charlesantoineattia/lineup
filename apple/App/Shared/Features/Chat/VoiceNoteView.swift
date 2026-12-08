import AVFoundation
import HubCore
import HubDesign
import SwiftUI

/// A voice note: play and pause, its real waveform (drawn from the audio), the time, and
/// scrubbing by dragging along the waveform or with VoiceOver's adjust gesture.
struct VoiceNoteView: View {
    let file: ChatFile
    let isUser: Bool
    @Environment(ChatStore.self) private var store
    @Environment(VoicePlayer.self) private var player
    @State private var loading = false
    private static let waveWidth: CGFloat = 180

    private var isCurrent: Bool { player.current == file.sha256 }
    private var levels: [Float] { store.notes[file.sha256]?.levels ?? [] }
    private var duration: TimeInterval { player.duration(of: file.sha256) ?? store.notes[file.sha256]?.duration ?? 0 }
    private var progress: Double {
        guard isCurrent, duration > 0 else { return 0 }
        return min(1, player.position / duration)
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            Button(action: toggle) {
                ZStack {
                    Circle().fill(Color.hub.tint)
                    if loading {
                        ProgressView().tint(Color.hub.onTint).controlSize(.small)
                    } else {
                        Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.hub.onTint)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 36, height: 36)
                .frame(width: HubSize.touchTarget, height: HubSize.touchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ChatCopy.string(isCurrent && player.isPlaying ? "chat.voice.pause" : "chat.voice.play"))
            .disabled(player.failed.contains(file.sha256))

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Waveform(levels: levels, progress: progress)
                    .frame(width: Self.waveWidth, height: 28)
                    .contentShape(Rectangle())
                    .gesture(scrub)
                    .accessibilityElement()
                    .accessibilityLabel(ChatCopy.string("chat.voice.position"))
                    .accessibilityValue(ChatCopy.duration(isCurrent ? player.position : 0))
                    .accessibilityAdjustableAction { direction in
                        let step: TimeInterval = direction == .increment ? 5 : -5
                        player.seek(file.sha256, to: player.position + step)
                    }
                if player.failed.contains(file.sha256) {
                    Text(ChatCopy.string("chat.voice.unplayable"))
                        .font(.hub.meta)
                        .foregroundStyle(Color.hub.statusAttentionText)
                } else {
                    Text(timeLabel)
                        .font(.hub.meta)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            ChatCopy.text(isUser ? "chat.voice.message.user \(ChatCopy.duration(duration))" : "chat.voice.message.assistant \(ChatCopy.duration(duration))"))
        .task(id: file.sha256) { await store.prepareNote(file) }
    }

    private var timeLabel: String {
        isCurrent ? "\(ChatCopy.duration(player.position)) / \(ChatCopy.duration(duration))" : ChatCopy.duration(duration)
    }

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard isCurrent, duration > 0 else { return }
                player.seek(file.sha256, to: duration * max(0, min(1, value.location.x / Self.waveWidth)))
            }
    }

    private func toggle() {
        loading = true
        Task {
            defer { loading = false }
            guard let data = try? await store.audioData(for: file) else { return }
            player.toggle(file.sha256, data: data)
        }
    }
}

/// Bars of the note's loudness; the part already played in the tint.
struct Waveform: View {
    let levels: [Float]
    var progress: Double = 0

    var body: some View {
        Canvas { context, size in
            let count = max(levels.count, 1)
            let gap: CGFloat = 2
            let bar = max(1.5, (size.width - gap * CGFloat(count - 1)) / CGFloat(count))
            for index in 0..<count {
                let level = levels.isEmpty ? 0.15 : CGFloat(levels[index])
                let height = max(3, size.height * (0.15 + 0.85 * level))
                let x = CGFloat(index) * (bar + gap)
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: bar, height: height)
                let played = Double(index) / Double(count) < progress
                context.fill(
                    Path(roundedRect: rect, cornerRadius: bar / 2),
                    with: .color(played ? Color.hub.tint : Color.secondary.opacity(0.45)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The loudness of a note in `count` buckets, 0…1, read off the main actor.
enum WaveformSampler {
    static func levels(of data: Data, count: Int) async -> [Float] {
        await Task.detached(priority: .utility) { compute(data, count: count) }.value
    }

    private static func compute(_ data: Data, count: Int) -> [Float] {
        let url = FileManager.default.temporaryDirectory.appending(path: "lineup-wave-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url),
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(min(file.length, 48_000 * 600))),
            (try? file.read(into: buffer)) != nil, let samples = buffer.floatChannelData?[0]
        else { return [] }
        let frames = Int(buffer.frameLength)
        guard frames > count else { return [] }
        let size = frames / count
        var levels: [Float] = []
        for bucket in 0..<count {
            var sum: Float = 0
            let start = bucket * size
            for index in start..<(start + size) { sum += samples[index] * samples[index] }
            levels.append(sqrt(sum / Float(size)))
        }
        let peak = max(levels.max() ?? 1, 0.0001)
        return levels.map { min(1, $0 / peak) }
    }
}

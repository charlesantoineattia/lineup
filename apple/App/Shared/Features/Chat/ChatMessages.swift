import HubCore
import HubDesign
import SwiftUI

/// One message of the thread, drawn by its kind (API §20.2).
struct ChatMessageRow: View {
    let message: ChatMessage

    var body: some View {
        content.guardsLinks(of: message)
    }

    @ViewBuilder private var content: some View {
        switch message.kind {
        case .proposals:
            ProposalCard(message: message)
        case .choice:
            ChoiceCard(message: message)
        case .progress:
            ProgressLine(text: message.text)
        case .notice:
            Text(message.text)
                .font(.hub.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        case .result:
            ResultLine(message: message)
        case .report:
            ReportBlock(message: message)
        case .voice:
            VoiceMessage(message: message)
        case .text, .unknown:
            if message.isFromUser { UserMessage(message: message) } else { AssistantMessage(message: message) }
        }
    }
}

/// The user's words: a compact bubble on the trailing side, plain text as typed.
private struct UserMessage: View {
    let message: ChatMessage

    var body: some View {
        UserBubble {
            VStack(alignment: .trailing, spacing: Spacing.s) {
                if !message.files.isEmpty { FileGrid(files: message.files) }
                if !message.text.isEmpty {
                    Text(message.text)
                        .textSelection(.enabled)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(ChatCopy.string("chat.message.you")), \(message.text)")
    }
}

struct UserBubble<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            Spacer(minLength: Spacing.jumbo)
            content
                .font(.hub.body)
                .padding(.horizontal, Spacing.m + 2)
                .padding(.vertical, Spacing.s + 2)
                .background(Color.hub.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
        }
    }
}

/// The assistant's reply: markdown across the reading column, no bubble.
private struct AssistantMessage: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            MarkdownText(message.text)
                .font(.hub.body)
            if !message.files.isEmpty { FileGrid(files: message.files) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Something the assistant says by itself (a task's report, the briefing): set apart.
private struct ReportBlock: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label {
                Text(ChatCopy.string("chat.report"))
            } icon: {
                Image(systemName: "sparkles")
            }
            .font(.hub.footnote.weight(.semibold))
            .foregroundStyle(Color.hub.assistantText)
            MarkdownText(message.text)
            if !message.files.isEmpty { FileGrid(files: message.files) }
        }
        .padding(Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hub.assistantFill, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

private struct ProgressLine: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "gearshape.2")
        }
        .font(.hub.footnote)
        .foregroundStyle(.secondary)
    }
}

/// What ran on the user's go, under its card.
private struct ResultLine: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            MarkdownText(message.text)
                .font(.hub.rowContext)
                .foregroundStyle(.secondary)
        }
    }

    /// Done in green, failed in red; a result with no mark (a decline) stays quiet.
    private var symbol: String {
        switch message.mark {
        case .done?: "checkmark.circle.fill"
        case .failed?: "exclamationmark.circle.fill"
        default: "minus.circle"
        }
    }

    private var color: Color {
        switch message.mark {
        case .done?: .hub.statusOk
        case .failed?: .hub.statusAttention
        default: .secondary
        }
    }
}

/// A voice message: the note to play, then what it says.
private struct VoiceMessage: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: message.isFromUser ? .trailing : .leading, spacing: Spacing.xs) {
            if let audio = message.audio {
                if message.isFromUser {
                    UserBubble { VoiceNoteView(file: audio, isUser: true) }
                } else {
                    VoiceNoteView(file: audio, isUser: false)
                        .padding(.horizontal, Spacing.m)
                        .padding(.vertical, Spacing.s)
                        .background(Color.hub.assistantFill, in: RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
                }
            }
            Group {
                if let transcript = message.transcript, !transcript.isEmpty {
                    Text(transcript)
                        .textSelection(.enabled)
                } else if message.isFromUser {
                    Label(ChatCopy.string("chat.voice.transcribing"), systemImage: "waveform")
                }
            }
            .font(.hub.rowContext)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(message.isFromUser ? .trailing : .leading)
            .padding(.horizontal, Spacing.s)
            if !message.text.isEmpty, !message.isFromUser {
                MarkdownText(message.text)
            }
        }
        .frame(maxWidth: .infinity, alignment: message.isFromUser ? .trailing : .leading)
    }
}

/// The files of a message: pictures as thumbnails, voice notes playable, anything else a chip.
struct FileGrid: View {
    let files: [ChatFile]

    var body: some View {
        VStack(alignment: .trailing, spacing: Spacing.s) {
            let pictures = files.filter { $0.imageCacheName != nil }
            if !pictures.isEmpty {
                HStack(spacing: Spacing.s) {
                    ForEach(pictures, id: \.sha256) { file in
                        ChatPicture(file: file)
                    }
                }
            }
            ForEach(files.filter { $0.imageCacheName == nil }, id: \.sha256) { file in
                if file.isAudio {
                    VoiceNoteView(file: file, isUser: false)
                } else {
                    Chip(file.name, symbol: Self.symbol(for: file.mimetype))
                        .accessibilityLabel("\(file.name), \(ChatCopy.fileSize(file.size))")
                }
            }
        }
    }

    static func symbol(for mimetype: String) -> String {
        switch mimetype.lowercased() {
        case "application/pdf": "doc.richtext"
        case let type where type.hasPrefix("text/"): "doc.text"
        case let type where type.contains("sheet") || type.contains("excel"): "tablecells"
        case let type where type.contains("presentation"): "rectangle.on.rectangle"
        default: "doc"
        }
    }
}

/// A picture of the chat, opened full size on tap.
private struct ChatPicture: View {
    let file: ChatFile
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            HubImage(file.imageCacheName, cornerRadius: Radius.card, maxPixelSize: 800, accessibilityLabel: file.name)
                .frame(width: 168, height: 168)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isOpen) {
            NavigationStack {
                HubImage(file.imageCacheName, contentMode: .fit, cornerRadius: 0, maxPixelSize: 2800, accessibilityLabel: file.name)
                    .navigationTitle(file.name)
                    #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(CommonCopy.done) { isOpen = false }
                        }
                    }
            }
            #if os(macOS)
                .frame(minWidth: 520, minHeight: 520)
            #endif
        }
    }
}

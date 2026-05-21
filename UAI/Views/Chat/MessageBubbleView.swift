import SwiftUI

struct MessageBubbleView: View {
    let message: ChatMessage
    var isStreaming: Bool = false
    var modelCapabilities: ModelCapabilities = .standard

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isUser { Spacer(minLength: 48) }

            if !isUser {
                avatar
            }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 6) {
                if let kind = message.attachmentKind, message.attachmentData != nil {
                    attachmentBadge(kind: kind, name: message.attachmentFileName)
                }

                messageContent

            }
            .padding(12)
            .background(bubbleBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            if !isUser { Spacer(minLength: 48) }
        }
        .id(message.id)
    }

    @ViewBuilder
    private var messageContent: some View {
        if isUser {
            Text(message.content)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else if message.content.isEmpty && isStreaming {
            HStack(spacing: 8) {
                Text("…")
                    .font(.body)
                    .foregroundStyle(.secondary)
                ProgressView()
                    .controlSize(.small)
            }
        } else {
            AssistantMessageContentView(
                content: message.content,
                isStreaming: isStreaming,
                renderMarkdown: modelCapabilities.supportsMarkdownResponses
            )
        }
    }

    private var avatar: some View {
        ZStack {
            Circle()
                .fill(YouAITheme.heroGradient)
                .frame(width: 32, height: 32)
            Image(systemName: "sparkles")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
        }
    }

    private var bubbleBackground: Color {
        if isUser {
            YouAITheme.accent.opacity(0.18)
        } else {
            Color(uiColor: .secondarySystemGroupedBackground)
        }
    }

    private func attachmentBadge(kind: AttachmentKind, name: String?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: kind == .pdf ? "doc.fill" : "photo.fill")
            Text(name ?? kind.rawValue.capitalized)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(YouAITheme.accent)
    }
}

import Foundation

enum ChatExportError: LocalizedError {
    case noMessages
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .noMessages: "There are no messages to export yet."
        case .writeFailed(let detail): "Could not save export: \(detail)"
        }
    }
}

enum ChatExportService {
    /// Writes a markdown transcript to `Chat Exports/` and returns the file URL.
    @discardableResult
    static func export(
        conversation: ChatConversation,
        modelName: String,
        exportedAt: Date = .now
    ) throws -> URL {
        let messages = conversation.sortedMessages.filter { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !messages.isEmpty else { throw ChatExportError.noMessages }

        AppFileStorage.prepareDirectories()

        let markdown = buildMarkdown(
            conversation: conversation,
            messages: messages,
            modelName: modelName,
            exportedAt: exportedAt
        )

        let fileName = makeFileName(
            conversation: conversation,
            modelName: modelName,
            exportedAt: exportedAt
        )
        let destination = AppFileStorage.chatExportsDirectory.appendingPathComponent(fileName)

        do {
            try markdown.write(to: destination, atomically: true, encoding: .utf8)
        } catch {
            throw ChatExportError.writeFailed(error.localizedDescription)
        }

        return destination
    }

    // MARK: - Private

    private static func buildMarkdown(
        conversation: ChatConversation,
        messages: [ChatMessage],
        modelName: String,
        exportedAt: Date
    ) -> String {
        var lines: [String] = []
        lines.append("# \(conversation.title)")
        lines.append("")
        lines.append("- **Exported:** \(formatted(exportedAt))")
        lines.append("- **Model:** \(modelName)")
        lines.append("- **Messages:** \(messages.count)")
        lines.append("")
        lines.append("---")
        lines.append("")

        for message in messages {
            switch message.role {
            case .user:
                lines.append("## User")
            case .assistant:
                lines.append("## Assistant")
            case .system:
                lines.append("## System")
            }
            lines.append("")
            lines.append("*\(formatted(message.createdAt))*")
            lines.append("")

            if let kind = message.attachmentKind, let name = message.attachmentFileName, !name.isEmpty {
                lines.append("> **Attachment (\(kind.rawValue)):** \(name)")
                lines.append("")
            }

            let body = messageBody(for: message)
            if body.isEmpty {
                lines.append("*(empty)*")
            } else {
                lines.append(body)
            }
            lines.append("")
            lines.append("---")
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    private static func messageBody(for message: ChatMessage) -> String {
        switch message.role {
        case .assistant:
            let parsed = AssistantResponseParser.parse(message.content)
            if parsed.hasReasoning, let reasoning = parsed.reasoning {
                return """
                ### Reasoning

                \(reasoning)

                ### Response

                \(parsed.body)
                """
            }
            return parsed.body.isEmpty ? message.content : parsed.body
        case .user, .system:
            return message.content
        }
    }

    private static func makeFileName(
        conversation: ChatConversation,
        modelName: String,
        exportedAt: Date
    ) -> String {
        let stampFormatter = DateFormatter()
        stampFormatter.dateFormat = "yyyy-MM-dd_HH-mm"
        stampFormatter.locale = Locale(identifier: "en_US_POSIX")
        let stamp = stampFormatter.string(from: exportedAt)

        let modelSlug = slugify(modelName, fallback: "model")
        let titleSlug = slugify(conversation.title, fallback: "chat")
        return "\(stamp)_\(modelSlug)_\(titleSlug).md"
    }

    private static func slugify(_ text: String, fallback: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var slug = trimmed
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        slug = slug.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        if slug.isEmpty { return fallback }
        return String(slug.prefix(48))
    }

    private static func formatted(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

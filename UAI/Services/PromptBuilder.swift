import Foundation

enum PromptBuilder {
    static func buildChatPrompt(
        model: LLMModelConfiguration,
        messages: [ChatMessage],
        attachmentContexts: [UUID: String] = [:],
        ragContext: RAGContextResult? = nil
    ) -> String {
        ChatTemplate.resolve(for: model).format(
            systemPrompt: model.systemPrompt,
            messages: messages,
            attachmentContexts: attachmentContexts,
            ragContext: ragContext
        )
    }

    static func suggestedTitle(from userMessage: String) -> String {
        let trimmed = userMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "New Chat" }
        if trimmed.count <= 48 { return trimmed }
        return String(trimmed.prefix(45)) + "…"
    }
}

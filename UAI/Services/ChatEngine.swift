import Foundation
import SwiftData

@Observable
@MainActor
final class ChatEngine {
    var isGenerating = false
    var streamingText = ""
    var lastError: String?
    var contextInfo = GenerationContextInfo.empty

    private let inference = LlamaInferenceService.shared

    func send(
        conversation: ChatConversation,
        model: LLMModelConfiguration,
        userText: String,
        attachmentKind: AttachmentKind?,
        attachmentData: Data?,
        attachmentFileName: String?,
        knowledgeDocuments: [KnowledgeDocument],
        context: ModelContext
    ) async {
        guard !isGenerating else { return }
        isGenerating = true
        streamingText = ""
        lastError = nil
        contextInfo = .empty

        let userMessage = ChatMessage(
            role: .user,
            content: userText,
            attachmentKind: attachmentKind,
            attachmentFileName: attachmentFileName,
            attachmentData: attachmentData
        )
        userMessage.conversation = conversation
        conversation.messages.append(userMessage)
        conversation.updatedAt = .now

        if conversation.title == "New Chat", !userText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            conversation.title = PromptBuilder.suggestedTitle(from: userText)
        }

        var attachmentContexts: [UUID: String] = [:]
        if let attachmentKind, let attachmentData {
            if let result = await AttachmentProcessor.processAttachment(
                kind: attachmentKind,
                data: attachmentData,
                fileName: attachmentFileName,
                model: model
            ) {
                attachmentContexts[userMessage.id] = result.contextBlock
                contextInfo.attachmentMode = result.mode
                contextInfo.attachmentSummary = result.summary
            } else {
                lastError = "This model does not support that attachment type."
                isGenerating = false
                return
            }
        }

        var ragResult = RAGContextResult(promptBlock: "", documentTitles: [], chunkCount: 0)
        if AppPreferences.isRAGEnabled, model.capabilities.supportsDocumentRAG, !knowledgeDocuments.isEmpty {
            ragResult = RAGService.retrieve(query: userText, documents: knowledgeDocuments)
            if !ragResult.isEmpty {
                contextInfo.usedRAG = true
                contextInfo.ragLibraryName = RAGLibrary.displayName(for: AppPreferences.selectedRAGLibraryFolder)
                contextInfo.ragDocumentTitles = ragResult.documentTitles
                contextInfo.ragChunkCount = ragResult.chunkCount
            }
        }

        let assistantMessage = ChatMessage(role: .assistant, content: "")
        assistantMessage.conversation = conversation
        conversation.messages.append(assistantMessage)
        conversation.updatedAt = .now

        do {
            try context.save()
        } catch {
            lastError = error.localizedDescription
            isGenerating = false
            return
        }

        let history = conversation.sortedMessages.filter { $0.id != assistantMessage.id }
        let chatTemplate = ChatTemplate.resolve(for: model)
        let prompt = PromptBuilder.buildChatPrompt(
            model: model,
            messages: history,
            attachmentContexts: attachmentContexts,
            ragContext: ragResult.isEmpty ? nil : ragResult
        )

        let inferenceConfig = ModelInferenceConfig(model: model)
        let maxResponseTokens = min(
            chatTemplate.recommendedMaxTokens,
            max(128, model.contextLength / 4)
        )

        do {
            try inference.load(config: inferenceConfig)
            let full = try await inference.generate(
                prompt: prompt,
                maxTokens: maxResponseTokens,
                stopSequences: chatTemplate.stopSequences
            ) { [weak self] token in
                Task { @MainActor in
                    guard let self else { return }
                    self.streamingText += token
                    assistantMessage.content = self.streamingText
                }
            }
            assistantMessage.content = full.isEmpty ? streamingText : full
            conversation.updatedAt = .now
            try context.save()
        } catch {
            lastError = error.localizedDescription
            if assistantMessage.content.isEmpty {
                assistantMessage.content = "Sorry, I couldn't generate a response. \(error.localizedDescription)"
            }
            try? context.save()
        }

        streamingText = ""
        isGenerating = false
    }

    func stop() {
        inference.cancelGeneration()
        isGenerating = false
    }
}

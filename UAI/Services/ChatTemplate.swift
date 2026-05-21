import Foundation

/// Chat formatting and stop sequences aligned with each model family's Hugging Face template.
enum ChatTemplateStyle: String, Codable, CaseIterable {
    case chatML
    case qwen
    case phi3
    case llama3
    case gemma2
    case mistral
    case smolLM

    static func detect(
        family: ModelFamily,
        modelName: String,
        repoID: String? = nil,
        chatTemplateJinja: String? = nil
    ) -> ChatTemplateStyle {
        if let hint = detectFromJinja(chatTemplateJinja) {
            return hint
        }

        let haystack = "\(modelName) \(repoID ?? "")".lowercased()

        if haystack.contains("gemma") { return .gemma2 }
        if haystack.contains("mistral") || haystack.contains("mixtral") { return .mistral }
        if haystack.contains("smollm") || haystack.contains("smolvlm") || haystack.contains("smol-") {
            return .smolLM
        }
        if haystack.contains("llama") || haystack.contains("lfm") { return .llama3 }
        if haystack.contains("phi") { return .phi3 }

        switch family {
        case .qwen: return .qwen
        case .phi: return .phi3
        case .llama: return .llama3
        case .gemma: return .gemma2
        case .mistral: return .mistral
        case .other:
            if haystack.contains("qwen") { return .qwen }
            return .chatML
        }
    }

    private static func detectFromJinja(_ jinja: String?) -> ChatTemplateStyle? {
        guard let jinja, !jinja.isEmpty else { return nil }
        let lower = jinja.lowercased()
        if lower.contains("im_start") || lower.contains("im_end") { return .qwen }
        if lower.contains("start_header_id") || lower.contains("eot_id") { return .llama3 }
        if lower.contains("start_of_turn") { return .gemma2 }
        if lower.contains("[inst]") { return .mistral }
        if lower.contains("<|system|>") && lower.contains("<|end|>") { return .phi3 }
        if lower.contains("smollm") { return .smolLM }
        return nil
    }
}

struct ChatTemplate: Equatable {
    let style: ChatTemplateStyle
    let stopSequences: [String]
    let recommendedMaxTokens: Int

    static func resolve(for model: LLMModelConfiguration) -> ChatTemplate {
        let style: ChatTemplateStyle
        if let raw = model.chatTemplateStyleRaw,
           let stored = ChatTemplateStyle(rawValue: raw) {
            style = stored
        } else {
            style = ChatTemplateStyle.detect(
                family: model.family,
                modelName: model.displayName,
                repoID: model.huggingFaceRepoID
            )
        }
        return ChatTemplate(
            style: style,
            stopSequences: Self.stopSequences(for: style),
            recommendedMaxTokens: Self.recommendedMaxTokens(for: model, style: style)
        )
    }

    init(style: ChatTemplateStyle) {
        self.init(
            style: style,
            stopSequences: Self.stopSequences(for: style),
            recommendedMaxTokens: Self.recommendedMaxTokens(for: style)
        )
    }

    init(style: ChatTemplateStyle, stopSequences: [String], recommendedMaxTokens: Int) {
        self.style = style
        self.stopSequences = stopSequences
        self.recommendedMaxTokens = recommendedMaxTokens
    }

    var defaultSystemPrompt: String {
        Self.defaultSystemPrompt(for: style)
    }

    static func defaultSystemPrompt(for style: ChatTemplateStyle) -> String {
        let brevity = " Give complete, well-structured answers."
        switch style {
        case .qwen:
            return "You are Qwen, created by Alibaba Cloud. You are a helpful assistant." + brevity
        case .phi3:
            return "You are a helpful AI assistant." + brevity
        case .llama3:
            return "You are a helpful, honest, and concise assistant." + brevity
        case .gemma2:
            return "You are a helpful, concise assistant." + brevity
        case .mistral:
            return "You are a helpful assistant. Be accurate and concise." + brevity
        case .smolLM:
            return "You are a helpful AI assistant named SmolLM, trained by Hugging Face. Be concise." + brevity
        case .chatML:
            return SystemPromptLibrary.defaultBody + brevity
        }
    }

    func format(
        systemPrompt: String,
        messages: [ChatMessage],
        attachmentContexts: [UUID: String] = [:],
        ragContext: RAGContextResult? = nil
    ) -> String {
        var systemParts: [String] = []
        let trimmedSystem = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSystem.isEmpty {
            systemParts.append(trimmedSystem)
        }
        if let ragContext, !ragContext.isEmpty {
            systemParts.append(ragContext.promptBlock)
        }
        let systemText = systemParts.joined(separator: "\n\n")

        let turns = messages
            .filter { $0.role != .system }
            .map { message -> (role: MessageRole, content: String) in
                let attachment = attachmentContexts[message.id]
                let body: String
                if let attachment, !attachment.isEmpty {
                    body = "\(message.content)\n\n\(attachment)"
                } else {
                    body = message.content
                }
                return (message.role, body)
            }

        switch style {
        case .qwen:
            return formatQwen(systemText: systemText, turns: turns)
        case .phi3:
            return formatPhi3(systemText: systemText, turns: turns)
        case .llama3:
            return formatLlama3(systemText: systemText, turns: turns)
        case .gemma2:
            return formatGemma2(systemText: systemText, turns: turns)
        case .mistral:
            return formatMistral(systemText: systemText, turns: turns)
        case .smolLM:
            return formatSmolLM(systemText: systemText, turns: turns)
        case .chatML:
            return formatChatML(systemText: systemText, turns: turns)
        }
    }

    /// Truncates when a stop sequence appears at the end of output (avoids mid-text false positives).
    static func truncate(atStopIn text: String, stopSequences: [String]) -> String? {
        for stop in stopSequences where !stop.isEmpty {
            guard let range = text.range(of: stop, options: .backwards) else { continue }
            let afterStop = text[range.upperBound...]
            guard afterStop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            return String(text[..<range.lowerBound])
        }
        return nil
    }

    // MARK: - Private formatting

    private func formatQwen(systemText: String, turns: [(role: MessageRole, content: String)]) -> String {
        var parts: [String] = []
        if !systemText.isEmpty {
            parts.append("<|im_start|>system\n\(systemText)")
        }
        for turn in turns {
            switch turn.role {
            case .user:
                parts.append("<|im_start|>user\n\(turn.content)")
            case .assistant:
                parts.append("<|im_start|>assistant\n\(turn.content)")
            case .system:
                break
            }
        }
        parts.append("<|im_start|>assistant\n")
        return parts.joined(separator: "\n")
    }

    private func formatPhi3(systemText: String, turns: [(role: MessageRole, content: String)]) -> String {
        var parts: [String] = []
        if !systemText.isEmpty {
            parts.append("<|system|>\n\(systemText)<|end|>")
        }
        for turn in turns {
            switch turn.role {
            case .user:
                parts.append("<|user|>\n\(turn.content)<|end|>")
            case .assistant:
                parts.append("<|assistant|>\n\(turn.content)<|end|>")
            case .system:
                break
            }
        }
        parts.append("<|assistant|>\n")
        return parts.joined(separator: "\n")
    }

    private func formatLlama3(systemText: String, turns: [(role: MessageRole, content: String)]) -> String {
        let begin = "<|begin_of_text|>"
        var parts: [String] = [begin]
        if !systemText.isEmpty {
            parts.append("""
            <|start_header_id|>system<|end_header_id|>

            \(systemText)<|eot_id|>
            """)
        }
        for turn in turns {
            switch turn.role {
            case .user:
                parts.append("""
                <|start_header_id|>user<|end_header_id|>

                \(turn.content)<|eot_id|>
                """)
            case .assistant:
                parts.append("""
                <|start_header_id|>assistant<|end_header_id|>

                \(turn.content)<|eot_id|>
                """)
            case .system:
                break
            }
        }
        parts.append("""
        <|start_header_id|>assistant<|end_header_id|>


        """)
        return parts.joined()
    }

    private func formatGemma2(systemText: String, turns: [(role: MessageRole, content: String)]) -> String {
        var parts: [String] = []
        if !systemText.isEmpty {
            parts.append("<start_of_turn>user\n\(systemText)<end_of_turn>")
        }
        for turn in turns {
            switch turn.role {
            case .user:
                parts.append("<start_of_turn>user\n\(turn.content)<end_of_turn>")
            case .assistant:
                parts.append("<start_of_turn>model\n\(turn.content)<end_of_turn>")
            case .system:
                break
            }
        }
        parts.append("<start_of_turn>model\n")
        return parts.joined(separator: "\n")
    }

    private func formatMistral(systemText: String, turns: [(role: MessageRole, content: String)]) -> String {
        var segments: [String] = []
        var system = systemText
        var index = 0

        while index < turns.count {
            if turns[index].role == .user {
                var instruction = "<s>[INST] "
                if !system.isEmpty {
                    instruction += "\(system)\n\n"
                    system = ""
                }
                instruction += "\(turns[index].content) [/INST] "
                segments.append(instruction)
                index += 1
                if index < turns.count, turns[index].role == .assistant {
                    segments.append("\(turns[index].content)</s>")
                    index += 1
                }
            } else if turns[index].role == .assistant {
                segments.append("<s>\(turns[index].content)</s>")
                index += 1
            } else {
                index += 1
            }
        }

        if segments.isEmpty, !system.isEmpty {
            return "<s>[INST] \(system) [/INST] "
        }
        return segments.joined()
    }

    private func formatSmolLM(systemText: String, turns: [(role: MessageRole, content: String)]) -> String {
        // SmolLM2 uses a ChatML-style template on Hugging Face.
        formatChatML(systemText: systemText, turns: turns)
    }

    private func formatChatML(systemText: String, turns: [(role: MessageRole, content: String)]) -> String {
        var parts: [String] = []
        if !systemText.isEmpty {
            parts.append("<|im_start|>system\n\(systemText)")
        }
        for turn in turns {
            switch turn.role {
            case .user:
                parts.append("<|im_start|>user\n\(turn.content)")
            case .assistant:
                parts.append("<|im_start|>assistant\n\(turn.content)")
            case .system:
                break
            }
        }
        parts.append("<|im_start|>assistant\n")
        return parts.joined(separator: "\n")
    }

    private static var imEndToken: String {
        "<" + "|" + "im_end" + "|" + ">"
    }

    private static var imStartToken: String {
        "<" + "|" + "im_start" + "|" + ">"
    }

    private static var eotIdToken: String {
        "<" + "|" + "eot_id" + "|" + ">"
    }

    private static var llamaStartHeaderToken: String {
        "<" + "|" + "start_header_id" + "|" + ">"
    }

    private static func stopSequences(for style: ChatTemplateStyle) -> [String] {
        switch style {
        case .qwen:
            return [imEndToken, imStartToken, "<|endoftext|>"]
        case .phi3:
            return ["<|end|>", "<|endoftext|>"]
        case .llama3:
            return [eotIdToken, "<|end_of_text|>", llamaStartHeaderToken]
        case .gemma2:
            return ["<end_of_turn>", "<start_of_turn>"]
        case .mistral:
            return ["</s>", "[INST]"]
        case .smolLM, .chatML:
            return [imEndToken, imStartToken, "<|endoftext|>"]
        }
    }

    /// Default cap when no model metadata is available.
    private static func recommendedMaxTokens(for style: ChatTemplateStyle) -> Int {
        switch style {
        case .smolLM:
            return 512
        case .phi3:
            return 640
        case .gemma2, .mistral:
            return 768
        case .qwen, .llama3:
            return 896
        case .chatML:
            return 640
        }
    }

    /// Model-aware response budget (parameter size + family).
    static func recommendedMaxTokens(for model: LLMModelConfiguration, style: ChatTemplateStyle) -> Int {
        let haystack = "\(model.displayName) \(model.huggingFaceRepoID ?? "") \(model.fileName)"
            .lowercased()
        let params = parseParameterBillions(from: haystack)

        switch style {
        case .smolLM:
            // SmolLM2 tends to stop cleanly with a moderate cap.
            return 512

        case .qwen:
            if params <= 0.7 { return 640 }
            if params <= 2.0 { return 896 }
            return 1_024

        case .llama3:
            if params <= 1.2 { return 768 }
            if params <= 3.0 { return 896 }
            return 1_024

        case .phi3:
            return params <= 4.0 ? 768 : 896

        case .gemma2, .mistral:
            return params <= 2.5 ? 768 : 896

        case .chatML:
            return 640
        }
    }

    private static func parseParameterBillions(from haystack: String) -> Double {
        if let match = haystack.range(of: #"(\d+(?:\.\d+)?)\s*b"#, options: .regularExpression) {
            let token = String(haystack[match]).replacingOccurrences(of: "b", with: "").trimmingCharacters(in: .whitespaces)
            if let value = Double(token) { return value }
        }
        if haystack.contains("0.6") { return 0.6 }
        if haystack.contains("1.7") || haystack.contains("1.5") { return 1.7 }
        if haystack.contains("4b") { return 4.0 }
        if haystack.contains("1b") { return 1.0 }
        return 3.0
    }
}

enum ModelChatDefaults {
    struct Resolved: Sendable {
        let style: ChatTemplateStyle
        let systemPrompt: String
    }

    static func resolve(
        family: ModelFamily,
        displayName: String,
        repoID: String?
    ) async -> Resolved {
        let jinja = await HuggingFaceService.shared.fetchChatTemplateJinja(repoID: repoID)
        let style = ChatTemplateStyle.detect(
            family: family,
            modelName: displayName,
            repoID: repoID,
            chatTemplateJinja: jinja
        )
        let template = ChatTemplate(style: style)
        return Resolved(style: style, systemPrompt: template.defaultSystemPrompt)
    }

    static func apply(_ resolved: Resolved, to model: LLMModelConfiguration) {
        model.chatTemplateStyleRaw = resolved.style.rawValue
        model.systemPrompt = resolved.systemPrompt
        model.systemPromptTemplateID = SystemPromptLibrary.template(matchingBody: resolved.systemPrompt)?.id
    }

    /// Ensures legacy models get a chat template style; upgrades generic default system prompts once.
    static func syncChatFormatting(_ model: LLMModelConfiguration) {
        if model.chatTemplateStyleRaw?.isEmpty != false {
            let style = ChatTemplateStyle.detect(
                family: model.family,
                modelName: model.displayName,
                repoID: model.huggingFaceRepoID
            )
            model.chatTemplateStyleRaw = style.rawValue
        }

        guard model.systemPromptTemplateID == SystemPromptLibrary.defaultTemplateID else { return }
        let template = ChatTemplate.resolve(for: model)
        model.systemPrompt = template.defaultSystemPrompt
    }
}

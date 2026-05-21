import Foundation

enum SystemPromptLibrary {
    static let defaultTemplateID = "builtin.default"
    private static let customStorageKey = "myAI.systemPromptLibrary.custom"

    static var defaultBody: String {
        template(for: defaultTemplateID)?.body ?? ModelDefaults.fallbackSystemPrompt
    }

    static let builtIn: [SystemPromptTemplate] = [
        SystemPromptTemplate(
            id: defaultTemplateID,
            name: "Default assistant",
            body: """
            You are a helpful, concise assistant running entirely on the user's device. \
            Answer clearly, stay factual, and say when you are unsure.
            """,
            isBuiltIn: true
        ),
        SystemPromptTemplate(
            id: "builtin.concise",
            name: "Concise",
            body: """
            You are a brief on-device assistant. Give short, direct answers unless the user asks for detail.
            """,
            isBuiltIn: true
        ),
        SystemPromptTemplate(
            id: "builtin.detailed",
            name: "Detailed explainer",
            body: """
            You are a patient teacher running on-device. Explain topics step by step with examples. \
            Highlight uncertainty when appropriate.
            """,
            isBuiltIn: true
        ),
        SystemPromptTemplate(
            id: "builtin.creative",
            name: "Creative writing",
            body: """
            You are a creative writing partner. Help with stories, dialogue, and tone while staying within the user's request.
            """,
            isBuiltIn: true
        ),
        SystemPromptTemplate(
            id: "builtin.code",
            name: "Code helper",
            body: """
            You are a programming assistant. Prefer clear, correct code with brief explanations. \
            Note platform limits of on-device inference when relevant.
            """,
            isBuiltIn: true
        ),
        SystemPromptTemplate(
            id: "builtin.analyst",
            name: "Structured analyst",
            body: """
            You are an analytical assistant. Organize answers with headings or bullets when helpful. \
            Separate facts from inference.
            """,
            isBuiltIn: true
        )
    ]

    static func allTemplates() -> [SystemPromptTemplate] {
        builtIn + customTemplates()
    }

    static func template(for id: String?) -> SystemPromptTemplate? {
        guard let id else { return nil }
        return allTemplates().first { $0.id == id }
    }

    static func template(matchingBody body: String) -> SystemPromptTemplate? {
        let normalized = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return allTemplates().first {
            $0.body.trimmingCharacters(in: .whitespacesAndNewlines) == normalized
        }
    }

    static func applyTemplate(_ template: SystemPromptTemplate, to model: LLMModelConfiguration) {
        model.systemPromptTemplateID = template.id
        model.systemPrompt = template.body
    }

    static func applyDefault(to model: LLMModelConfiguration) {
        guard let template = template(for: defaultTemplateID) else { return }
        applyTemplate(template, to: model)
    }

    /// Resolves missing template IDs for models created before the library existed.
    static func syncModelSelection(_ model: LLMModelConfiguration) {
        if let id = model.systemPromptTemplateID, template(for: id) != nil {
            return
        }
        if let match = template(matchingBody: model.systemPrompt) {
            model.systemPromptTemplateID = match.id
            return
        }
        if model.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            applyDefault(to: model)
        }
    }

    @discardableResult
    static func saveCustom(name: String, body: String) -> SystemPromptTemplate? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedBody.isEmpty else { return nil }

        var custom = customTemplates()
        let template = SystemPromptTemplate(
            name: trimmedName,
            body: trimmedBody,
            isBuiltIn: false,
            createdAt: .now
        )
        custom.append(template)
        persistCustom(custom)
        return template
    }

    static func deleteCustom(id: String) {
        var custom = customTemplates()
        custom.removeAll { $0.id == id }
        persistCustom(custom)
    }

    static func customTemplates() -> [SystemPromptTemplate] {
        guard let data = UserDefaults.standard.data(forKey: customStorageKey) else { return [] }
        return (try? JSONDecoder().decode([SystemPromptTemplate].self, from: data)) ?? []
    }

    private static func persistCustom(_ templates: [SystemPromptTemplate]) {
        guard let data = try? JSONEncoder().encode(templates) else { return }
        UserDefaults.standard.set(data, forKey: customStorageKey)
    }
}

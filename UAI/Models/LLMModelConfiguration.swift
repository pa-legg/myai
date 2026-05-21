import Foundation
import SwiftData

enum ModelFamily: String, Codable, CaseIterable, Identifiable {
    case qwen
    case phi
    case llama
    case mistral
    case gemma
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .qwen: "Qwen"
        case .phi: "Phi"
        case .llama: "Llama"
        case .mistral: "Mistral"
        case .gemma: "Gemma"
        case .other: "Other"
        }
    }

    static func detect(from name: String) -> ModelFamily {
        let lower = name.lowercased()
        if lower.contains("qwen") { return .qwen }
        if lower.contains("phi") { return .phi }
        if lower.contains("llama") || lower.contains("meta-llama") { return .llama }
        if lower.contains("mistral") { return .mistral }
        if lower.contains("gemma") { return .gemma }
        if lower.contains("lfm") || lower.contains("liquid") { return .other }
        return .other
    }
}

enum ModelSource: String, Codable {
    case huggingFace
    case localGGUF
}

@Model
final class LLMModelConfiguration {
    var id: UUID
    var displayName: String
    var familyRaw: String
    var sourceRaw: String
    var huggingFaceRepoID: String?
    var fileName: String
    var relativePath: String
    var mmprojFileName: String?
    var systemPrompt: String
    /// ID from `SystemPromptLibrary` when the prompt matches a library entry.
    var systemPromptTemplateID: String?
    /// `ChatTemplateStyle` raw value; empty uses family-based detection.
    var chatTemplateStyleRaw: String?
    var contextLength: Int
    var isMultimodal: Bool
    var addedAt: Date
    var fileSizeBytes: Int64

    init(
        id: UUID = UUID(),
        displayName: String,
        family: ModelFamily = .other,
        source: ModelSource,
        huggingFaceRepoID: String? = nil,
        fileName: String,
        relativePath: String,
        mmprojFileName: String? = nil,
        systemPrompt: String = "",
        systemPromptTemplateID: String? = SystemPromptLibrary.defaultTemplateID,
        chatTemplateStyleRaw: String? = nil,
        contextLength: Int = 4096,
        isMultimodal: Bool = false,
        addedAt: Date = .now,
        fileSizeBytes: Int64 = 0
    ) {
        self.id = id
        self.displayName = displayName
        self.familyRaw = family.rawValue
        self.sourceRaw = source.rawValue
        self.huggingFaceRepoID = huggingFaceRepoID
        self.fileName = fileName
        self.relativePath = relativePath
        self.mmprojFileName = mmprojFileName
        let resolvedPrompt = systemPrompt.isEmpty ? SystemPromptLibrary.defaultBody : systemPrompt
        self.systemPrompt = resolvedPrompt
        self.systemPromptTemplateID = systemPromptTemplateID
            ?? SystemPromptLibrary.template(matchingBody: resolvedPrompt)?.id
        self.chatTemplateStyleRaw = chatTemplateStyleRaw
        self.contextLength = contextLength
        self.isMultimodal = isMultimodal
        self.addedAt = addedAt
        self.fileSizeBytes = fileSizeBytes
    }

    var family: ModelFamily {
        get { ModelFamily(rawValue: familyRaw) ?? .other }
        set { familyRaw = newValue.rawValue }
    }

    var source: ModelSource {
        get { ModelSource(rawValue: sourceRaw) ?? .localGGUF }
        set { sourceRaw = newValue.rawValue }
    }
}

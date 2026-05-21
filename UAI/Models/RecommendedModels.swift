import Foundation

struct ModelCapabilityTag: OptionSet, Hashable {
    let rawValue: Int

    static let chat = ModelCapabilityTag(rawValue: 1 << 0)
    static let imageAnalysis = ModelCapabilityTag(rawValue: 1 << 1)
    static let pdfAnalysis = ModelCapabilityTag(rawValue: 1 << 2)
    static let visionNative = ModelCapabilityTag(rawValue: 1 << 3)
    static let ragFriendly = ModelCapabilityTag(rawValue: 1 << 4)
}

struct RecommendedModel: Identifiable, Codable, Equatable {
    let id: String
    let marketingName: String
    let repoID: String
    let description: String
    let familyRaw: String
    let capabilitiesRaw: Int
    let isMultimodal: Bool
    let parameterBillions: Double
    let recommendedContextLength: Int
    let estimatedDownloadBytesQ4KM: Int64
    let notes: String?
    let isEmbeddingModel: Bool

    var family: ModelFamily {
        ModelFamily(rawValue: familyRaw) ?? .other
    }

    var capabilities: ModelCapabilityTag {
        ModelCapabilityTag(rawValue: capabilitiesRaw)
    }

    init(
        id: String,
        marketingName: String,
        repoID: String,
        description: String,
        family: ModelFamily,
        capabilities: ModelCapabilityTag,
        isMultimodal: Bool,
        parameterBillions: Double,
        recommendedContextLength: Int,
        estimatedDownloadBytesQ4KM: Int64,
        notes: String?,
        isEmbeddingModel: Bool
    ) {
        self.id = id
        self.marketingName = marketingName
        self.repoID = repoID
        self.description = description
        self.familyRaw = family.rawValue
        self.capabilitiesRaw = capabilities.rawValue
        self.isMultimodal = isMultimodal
        self.parameterBillions = parameterBillions
        self.recommendedContextLength = recommendedContextLength
        self.estimatedDownloadBytesQ4KM = estimatedDownloadBytesQ4KM
        self.notes = notes
        self.isEmbeddingModel = isEmbeddingModel
    }

    var suggestedDisplayName: String { marketingName }

    var isChatModel: Bool { !isEmbeddingModel }

    var capabilityLabel: String {
        if isEmbeddingModel { return "Embeddings" }
        var parts: [String] = []
        if capabilities.contains(.visionNative) { parts.append("Vision") }
        if capabilities.contains(.imageAnalysis) { parts.append("Images") }
        if capabilities.contains(.pdfAnalysis) { parts.append("PDF") }
        if capabilities.contains(.ragFriendly) { parts.append("RAG") }
        return parts.isEmpty ? "Chat" : parts.joined(separator: " · ")
    }

    var estimatedDownloadFormatted: String {
        ByteCountFormatter.string(fromByteCount: estimatedDownloadBytesQ4KM, countStyle: .file)
    }

    func deviceFit(snapshot: DeviceMemorySnapshot? = nil) -> ModelDeviceFit {
        DeviceMemoryService.compatibility(for: self, snapshot: snapshot)
    }
}

enum RecommendedModels {
    /// Curated GGUF chat models; explore view merges with Hugging Face discovery.
    static let catalog: [RecommendedModel] = [
        RecommendedModel(
            id: "qwen3-4b-instruct",
            marketingName: "Qwen3-4B-Instruct",
            repoID: "Qwen/Qwen3-4B-GGUF",
            description: "Qwen3 4B instruct — strong reasoning and multilingual chat on device.",
            family: .qwen,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: false,
            parameterBillions: 4.0,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 2_650_000_000,
            notes: nil,
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "gemma3-4b",
            marketingName: "Gemma 3 4B",
            repoID: "google/gemma-3-4b-it-qat-q4_0-gguf",
            description: "Google Gemma 3 4B instruct — efficient assistant (text via OCR/PDF).",
            family: .gemma,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: false,
            parameterBillions: 4.0,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 2_400_000_000,
            notes: "Official Google Q4_0 GGUF build.",
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "lfm2-3b",
            marketingName: "LFM2 2.6B",
            repoID: "LiquidAI/LFM2-2.6B-GGUF",
            description: "Liquid AI LFM2 — fast edge model optimized for phones.",
            family: .other,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: false,
            parameterBillions: 2.6,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 1_700_000_000,
            notes: nil,
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "smolvlm",
            marketingName: "SmolVLM",
            repoID: "mradermacher/SmolVLM-Instruct-GGUF",
            description: "Compact vision-language model for image understanding and chat.",
            family: .other,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .visionNative, .ragFriendly],
            isMultimodal: true,
            parameterBillions: 2.0,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 1_400_000_000,
            notes: "Downloads main GGUF plus mmproj when available.",
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "smollm2-1.7b",
            marketingName: "SmolLM2-1.7B",
            repoID: "HuggingFaceTB/SmolLM2-1.7B-Instruct-GGUF",
            description: "Small instruct model — fast on-device chat.",
            family: .other,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: false,
            parameterBillions: 1.7,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 1_100_000_000,
            notes: nil,
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "phi-3-mini-4b",
            marketingName: "Phi-3-Mini-4B",
            repoID: "microsoft/Phi-3-mini-4k-instruct-gguf",
            description: "Microsoft Phi-3 mini instruct (~3.8B) — efficient reasoning on device.",
            family: .phi,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: false,
            parameterBillions: 3.8,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 2_200_000_000,
            notes: nil,
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "qwen3-0.6b",
            marketingName: "Qwen3-0.6B",
            repoID: "Qwen/Qwen3-0.6B-GGUF",
            description: "Compact Qwen3 model for low-memory devices.",
            family: .qwen,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: false,
            parameterBillions: 0.6,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 450_000_000,
            notes: nil,
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "qwen3-1.7b",
            marketingName: "Qwen3-1.7B",
            repoID: "Qwen/Qwen3-1.7B-GGUF",
            description: "Balanced Qwen3 1.7B — strong reasoning on mid-range devices.",
            family: .qwen,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: false,
            parameterBillions: 1.7,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 1_150_000_000,
            notes: nil,
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "qwen2-vl",
            marketingName: "Qwen2-VL 2B",
            repoID: "Qwen/Qwen2-VL-2B-Instruct-GGUF",
            description: "Qwen2-VL vision-language model.",
            family: .qwen,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .visionNative, .ragFriendly],
            isMultimodal: true,
            parameterBillions: 2.0,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 1_500_000_000,
            notes: "Also downloads mmproj when available.",
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "llava-phi",
            marketingName: "LLaVA Phi-3 Mini",
            repoID: "ggml-org/llava-phi-3-mini-GGUF",
            description: "LLaVA + Phi-3 mini vision model.",
            family: .phi,
            capabilities: [.chat, .imageAnalysis, .visionNative, .ragFriendly],
            isMultimodal: true,
            parameterBillions: 3.8,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 2_300_000_000,
            notes: "Includes vision projector files when available.",
            isEmbeddingModel: false
        ),
        RecommendedModel(
            id: "llama-1b",
            marketingName: "Llama 3.2 1B",
            repoID: "bartowski/Llama-3.2-1B-Instruct-GGUF",
            description: "Meta Llama 3.2 1B — lightweight general assistant.",
            family: .llama,
            capabilities: [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: false,
            parameterBillions: 1.0,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: 800_000_000,
            notes: nil,
            isEmbeddingModel: false
        )
    ]

    /// Three device-aware picks: Qwen, Phi, and the best third option for this device.
    static func suggestedDownloads(snapshot: DeviceMemorySnapshot) -> [RecommendedModel] {
        let explore = HuggingFaceModelCatalog.exploreModels().filter(\.isChatModel)

        let qwen = bestFit(
            from: explore.filter { $0.family == .qwen && !$0.capabilities.contains(.visionNative) },
            snapshot: snapshot,
            preferredIDs: ["qwen3-4b-instruct", "qwen3-1.7b", "qwen3-0.6b"]
        )
        let phi = bestFit(
            from: explore.filter { $0.family == .phi && !$0.capabilities.contains(.visionNative) },
            snapshot: snapshot,
            preferredIDs: ["phi-3-mini-4b"]
        )

        let thirdPool = explore.filter { model in
            model.id != qwen?.id
                && model.id != phi?.id
                && model.family != .qwen
                && model.family != .phi
        }
        let third = bestFit(
            from: thirdPool,
            snapshot: snapshot,
            preferredIDs: ["gemma3-4b", "smollm2-1.7b", "lfm2-3b", "llama-1b", "smolvlm"]
        )

        return [qwen, phi, third].compactMap { $0 }
    }

    private static func bestFit(
        from candidates: [RecommendedModel],
        snapshot: DeviceMemorySnapshot,
        preferredIDs: [String]
    ) -> RecommendedModel? {
        guard !candidates.isEmpty else { return nil }

        for preferredID in preferredIDs {
            if let match = candidates.first(where: { $0.id == preferredID }) {
                if match.deviceFit(snapshot: snapshot).rating != .insufficient { return match }
            }
        }

        return candidates
            .map { ($0, $0.deviceFit(snapshot: snapshot)) }
            .sorted { fitPriority($0.1.rating) > fitPriority($1.1.rating) }
            .first?.0
    }

    private static func fitPriority(_ rating: DeviceFitRating) -> Int {
        switch rating {
        case .excellent: return 4
        case .good: return 3
        case .marginal: return 2
        case .insufficient: return 1
        }
    }
}

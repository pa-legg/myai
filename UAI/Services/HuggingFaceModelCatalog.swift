import Foundation

struct HuggingFaceModelListing: Decodable, Identifiable, Hashable {
    let id: String
    let downloads: Int?
    let lastModified: String?
    let tags: [String]?
    let pipeline_tag: String?
    let isPrivate: Bool
    let requiresAuthentication: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case modelId
        case downloads
        case lastModified
        case tags
        case pipeline_tag
        case isPrivate = "private"
        case gated
    }

    init(
        id: String,
        downloads: Int? = nil,
        lastModified: String? = nil,
        tags: [String]? = nil,
        pipeline_tag: String? = nil,
        isPrivate: Bool = false,
        requiresAuthentication: Bool = false
    ) {
        self.id = id
        self.downloads = downloads
        self.lastModified = lastModified
        self.tags = tags
        self.pipeline_tag = pipeline_tag
        self.isPrivate = isPrivate
        self.requiresAuthentication = requiresAuthentication
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let modelId = try container.decodeIfPresent(String.self, forKey: .modelId) {
            id = modelId
        } else {
            id = try container.decode(String.self, forKey: .id)
        }
        downloads = try container.decodeIfPresent(Int.self, forKey: .downloads)
        lastModified = try container.decodeIfPresent(String.self, forKey: .lastModified)
        tags = try container.decodeIfPresent([String].self, forKey: .tags)
        pipeline_tag = try container.decodeIfPresent(String.self, forKey: .pipeline_tag)
        isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        requiresAuthentication = isPrivate || Self.decodeGatedFlag(from: container)
    }

    private static func decodeGatedFlag(from container: KeyedDecodingContainer<CodingKeys>) -> Bool {
        if let gated = try? container.decodeIfPresent(Bool.self, forKey: .gated) {
            return gated
        }
        if let gated = try? container.decodeIfPresent(String.self, forKey: .gated), !gated.isEmpty {
            return true
        }
        return false
    }
}

enum HuggingFaceModelCatalog {
    private static let cacheKey = "myAI.huggingFace.discoveredModels"
    private static let cacheDateKey = "myAI.huggingFace.discoveredModels.updatedAt"

    private static let discoverySearches = [
        "Qwen GGUF instruct",
        "Phi GGUF instruct",
        "Gemma GGUF instruct",
        "Llama GGUF instruct",
        "SmolLM GGUF",
        "SmolVLM GGUF"
    ]

    static var lastUpdated: Date? {
        let interval = UserDefaults.standard.double(forKey: cacheDateKey)
        guard interval > 0 else { return nil }
        return Date(timeIntervalSince1970: interval)
    }

    /// Curated list plus any models discovered from Hugging Face (cached), excluding repos that need auth.
    static func exploreModels() -> [RecommendedModel] {
        HuggingFaceAccessibility.filter(
            mergeUnique(static: RecommendedModels.catalog, discovered: loadCached())
        )
    }

    static func cachedOrCatalog() -> [RecommendedModel] {
        let cached = loadCached()
        return cached.isEmpty ? RecommendedModels.catalog : mergeUnique(static: RecommendedModels.catalog, discovered: cached)
    }

    @discardableResult
    static func refreshFromHuggingFace() async throws -> [RecommendedModel] {
        let listings = try await HuggingFaceService.shared.searchGGUFModels(
            queries: discoverySearches,
            limitPerQuery: 25
        )
        let mapped = listings.compactMap { mapListingToRecommended($0) }
        let merged = mergeUnique(static: RecommendedModels.catalog, discovered: mapped)
        let accessible = await HuggingFaceService.shared.filterAccessibleModels(merged)
        let discoveredOnly = accessible.filter { model in
            !RecommendedModels.catalog.contains(where: { $0.repoID == model.repoID })
        }
        saveCache(discoveredOnly)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: cacheDateKey)
        return accessible
    }

    /// Validates catalog entries and prunes cached discoveries that require authentication.
    @discardableResult
    static func validateAccessibleModels() async -> [RecommendedModel] {
        let merged = mergeUnique(static: RecommendedModels.catalog, discovered: loadCached())
        let accessible = await HuggingFaceService.shared.filterAccessibleModels(merged)
        let prunedCache = loadCached().filter { model in
            accessible.contains(where: { $0.repoID == model.repoID })
        }
        if prunedCache.count != loadCached().count {
            saveCache(prunedCache)
        }
        return accessible
    }

    // MARK: - Private

    private static func loadCached() -> [RecommendedModel] {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return [] }
        return (try? JSONDecoder().decode([RecommendedModel].self, from: data)) ?? []
    }

    private static func saveCache(_ models: [RecommendedModel]) {
        guard let data = try? JSONEncoder().encode(models) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey)
    }

    private static func mergeUnique(static staticList: [RecommendedModel], discovered: [RecommendedModel]) -> [RecommendedModel] {
        var seen = Set<String>()
        var result: [RecommendedModel] = []
        for model in staticList + discovered {
            guard seen.insert(model.repoID).inserted else { continue }
            result.append(model)
        }
        return result.sorted { lhs, rhs in
            lhs.marketingName.localizedCaseInsensitiveCompare(rhs.marketingName) == .orderedAscending
        }
    }

    private static func mapListingToRecommended(_ listing: HuggingFaceModelListing) -> RecommendedModel? {
        let repoID = listing.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !listing.requiresAuthentication, !listing.isPrivate else { return nil }
        guard !HuggingFaceAccessibility.isBlocked(repoID) else { return nil }
        guard isLikelyChatGGUFRepo(repoID) else { return nil }

        let fileName = repoID.split(separator: "/").last.map(String.init) ?? repoID
        let lower = fileName.lowercased()
        let params = parseParameterBillions(from: lower) ?? 3.0
        let family = ModelFamily.detect(from: fileName)
        let isMultimodal = lower.contains("vl")
            || lower.contains("llava")
            || lower.contains("smolvlm")
            || lower.contains("vision")
            || lower.contains("idefics")
        let isEmbedding = lower.contains("minilm")
            || lower.contains("embedding")
            || lower.contains("bge-")
            || lower.contains("e5-")

        let estimatedBytes = Int64(params * 0.62 * 1_000_000_000 * 1.35)

        return RecommendedModel(
            id: "hf-\(repoID.replacingOccurrences(of: "/", with: "-").lowercased())",
            marketingName: humanizedName(from: fileName),
            repoID: repoID,
            description: "Discovered on Hugging Face — tap to download a mobile-friendly GGUF quantization.",
            family: family,
            capabilities: isMultimodal
                ? [.chat, .imageAnalysis, .pdfAnalysis, .visionNative, .ragFriendly]
                : [.chat, .imageAnalysis, .pdfAnalysis, .ragFriendly],
            isMultimodal: isMultimodal,
            parameterBillions: params,
            recommendedContextLength: 4096,
            estimatedDownloadBytesQ4KM: max(estimatedBytes, 300_000_000),
            notes: listing.lastModified.map { "Updated on Hugging Face: \($0.prefix(10))" },
            isEmbeddingModel: isEmbedding
        )
    }

    private static func isLikelyChatGGUFRepo(_ repoID: String) -> Bool {
        let lower = repoID.lowercased()
        guard lower.contains("gguf") else { return false }
        let blocked = [
            "whisper", "stable-diffusion", "flux", "clip-vit", "wav2vec",
            "embedding", "reranker", "nomic-embed", "imatrix"
        ]
        return !blocked.contains(where: { lower.contains($0) })
    }

    private static func parseParameterBillions(from lower: String) -> Double? {
        if let match = lower.range(of: #"(\d+(?:\.\d+)?)\s*b"#, options: .regularExpression) {
            let token = String(lower[match]).replacingOccurrences(of: "b", with: "").trimmingCharacters(in: .whitespaces)
            return Double(token)
        }
        if lower.contains("0.5b") || lower.contains("0.5-b") { return 0.5 }
        if lower.contains("1.7b") { return 1.7 }
        if lower.contains("2.6b") || lower.contains("2.6-b") { return 2.6 }
        if lower.contains("3.8b") { return 3.8 }
        if lower.contains("4b") { return 4.0 }
        if lower.contains("8b") { return 8.0 }
        return nil
    }

    private static func humanizedName(from repoFileName: String) -> String {
        repoFileName
            .replacingOccurrences(of: "-GGUF", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "_GGUF", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "-gguf", with: "")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
    }
}

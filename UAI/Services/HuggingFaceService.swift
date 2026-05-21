import Foundation

struct HuggingFaceRepoFile: Identifiable, Decodable, Hashable {
    var id: String { path }
    let path: String
    let size: Int64?
    let type: String

    var isGGUF: Bool { path.lowercased().hasSuffix(".gguf") }
}

private struct HuggingFaceTokenizerConfig: Decodable {
    let chat_template: String?
}

struct HuggingFaceModelInfo: Decodable {
    let id: String
    let modelId: String?
    let siblings: [Sibling]?

    struct Sibling: Decodable {
        let rfilename: String
        let size: Int64?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case modelId
        case siblings
    }
}

enum HuggingFaceError: LocalizedError {
    case invalidRepo
    case noGGUFFiles
    case downloadFailed(String)
    case httpError(Int)
    case requiresAuthentication

    var errorDescription: String? {
        switch self {
        case .invalidRepo: "Invalid Hugging Face repository ID."
        case .noGGUFFiles: "No GGUF files found in this repository."
        case .downloadFailed(let msg): "Download failed: \(msg)"
        case .httpError(let code): "Hugging Face returned HTTP \(code)."
        case .requiresAuthentication:
            "This model requires a Hugging Face login and is not available for anonymous download."
        }
    }
}

actor HuggingFaceService {
    static let shared = HuggingFaceService()

    private let session: URLSession
    private let decoder = JSONDecoder()

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Searches Hugging Face for recently updated GGUF model repositories.
    func searchGGUFModels(queries: [String], limitPerQuery: Int = 20) async throws -> [HuggingFaceModelListing] {
        var seen = Set<String>()
        var results: [HuggingFaceModelListing] = []

        for query in queries {
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
            var components = URLComponents(string: "https://huggingface.co/api/models")!
            components.queryItems = [
                URLQueryItem(name: "search", value: encoded),
                URLQueryItem(name: "sort", value: "lastModified"),
                URLQueryItem(name: "direction", value: "-1"),
                URLQueryItem(name: "limit", value: String(limitPerQuery))
            ]
            guard let url = components.url else { continue }

            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                continue
            }

            let batch = (try? decoder.decode([HuggingFaceModelListing].self, from: data)) ?? []
            for listing in batch where seen.insert(listing.id).inserted {
                results.append(listing)
            }
        }

        return results
    }

    /// Returns whether GGUF files can be listed without authentication (401/403 = false).
    func isPubliclyAccessible(repoID: String) async -> Bool {
        let normalized = repoID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return false }
        if HuggingFaceAccessibility.isBlocked(normalized) { return false }
        if HuggingFaceAccessibility.isVerified(normalized) { return true }

        if await modelRequiresAuthentication(repoID: normalized) {
            HuggingFaceAccessibility.markBlocked(normalized)
            return false
        }

        do {
            _ = try await listGGUFFiles(repoID: normalized)
            HuggingFaceAccessibility.markVerified(normalized)
            return true
        } catch HuggingFaceError.httpError(let code) where code == 401 || code == 403 {
            HuggingFaceAccessibility.markBlocked(normalized)
            return false
        } catch HuggingFaceError.noGGUFFiles, HuggingFaceError.invalidRepo {
            HuggingFaceAccessibility.markBlocked(normalized)
            return false
        } catch HuggingFaceError.httpError {
            HuggingFaceAccessibility.markBlocked(normalized)
            return false
        } catch {
            return false
        }
    }

    /// Keeps only models that can be downloaded without a Hugging Face token.
    func filterAccessibleModels(_ models: [RecommendedModel], maxConcurrent: Int = 6) async -> [RecommendedModel] {
        var accessible: [RecommendedModel] = []
        for chunk in models.chunked(into: maxConcurrent) {
            let kept = await withTaskGroup(of: (RecommendedModel, Bool).self) { group in
                for model in chunk {
                    group.addTask {
                        let ok: Bool
                        if HuggingFaceAccessibility.isVerified(model.repoID) {
                            ok = true
                        } else if HuggingFaceAccessibility.isBlocked(model.repoID) {
                            ok = false
                        } else {
                            ok = await self.isPubliclyAccessible(repoID: model.repoID)
                        }
                        return (model, ok)
                    }
                }
                var results: [RecommendedModel] = []
                for await (model, ok) in group where ok {
                    results.append(model)
                }
                return results
            }
            accessible.append(contentsOf: kept)
        }
        return accessible
    }

    private struct HuggingFaceModelMetadata: Decodable {
        let isPrivate: Bool?
        let gated: GatedField?

        enum CodingKeys: String, CodingKey {
            case isPrivate = "private"
            case gated
        }

        enum GatedField: Decodable {
            case bool(Bool)
            case string(String)

            init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let value = try? container.decode(Bool.self) {
                    self = .bool(value)
                } else if let value = try? container.decode(String.self) {
                    self = .string(value)
                } else {
                    throw DecodingError.typeMismatch(
                        GatedField.self,
                        .init(codingPath: decoder.codingPath, debugDescription: "Expected Bool or String")
                    )
                }
            }

            var requiresAuth: Bool {
                switch self {
                case .bool(let value): value
                case .string(let value): !value.isEmpty
                }
            }
        }

        var requiresAuthentication: Bool {
            if isPrivate == true { return true }
            if gated?.requiresAuth == true { return true }
            return false
        }
    }

    private func modelRequiresAuthentication(repoID: String) async -> Bool {
        let encoded = repoID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? repoID
        guard let url = URL(string: "https://huggingface.co/api/models/\(encoded)") else {
            return false
        }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            if http.statusCode == 401 || http.statusCode == 403 { return true }
            guard (200...299).contains(http.statusCode) else { return false }
            let meta = try decoder.decode(HuggingFaceModelMetadata.self, from: data)
            return meta.requiresAuthentication
        } catch {
            return false
        }
    }

    /// Reads `tokenizer_config.json` from a repo when present (used to pick chat formatting).
    func fetchChatTemplateJinja(repoID: String?, revision: String = "main") async -> String? {
        guard let repoID = repoID?.trimmingCharacters(in: .whitespacesAndNewlines), !repoID.isEmpty else {
            return nil
        }

        let encodedRepo = repoID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? repoID
        guard let url = URL(string: "https://huggingface.co/\(encodedRepo)/resolve/\(revision)/tokenizer_config.json") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            let config = try decoder.decode(HuggingFaceTokenizerConfig.self, from: data)
            return config.chat_template
        } catch {
            return nil
        }
    }

    func listGGUFFiles(repoID: String, revision: String = "main") async throws -> [HuggingFaceRepoFile] {
        let normalized = repoID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { throw HuggingFaceError.invalidRepo }

        let encoded = normalized.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? normalized
        var components = URLComponents(string: "https://huggingface.co/api/models/\(encoded)/tree/\(revision)")!
        components.queryItems = [URLQueryItem(name: "recursive", value: "1")]
        let url = components.url!

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HuggingFaceError.downloadFailed("No response")
        }
        guard (200...299).contains(http.statusCode) else {
            throw HuggingFaceError.httpError(http.statusCode)
        }

        let files = try decoder.decode([HuggingFaceRepoFile].self, from: data)
        let gguf = files.filter(\.isGGUF)
        guard !gguf.isEmpty else { throw HuggingFaceError.noGGUFFiles }
        return gguf.sorted { ($0.size ?? 0) < ($1.size ?? 0) }
    }

    /// Picks a mobile-friendly default GGUF (prefers Q4_K_M, then other Q4, then smallest).
    static func preferredGGUFFile(from files: [HuggingFaceRepoFile]) -> HuggingFaceRepoFile? {
        let candidates = languageModelFiles(from: files)
        guard !candidates.isEmpty else { return files.first }

        let preferenceOrder = ["q4_k_m", "q4_k_s", "q4_0", "q5_k_m", "q5_0", "q3_k_m", "q2_k"]
        for token in preferenceOrder {
            if let match = candidates.first(where: { $0.path.lowercased().contains(token) }) {
                return match
            }
        }
        return candidates.min { ($0.size ?? .max) < ($1.size ?? .max) }
    }

    static func preferredMMProjFile(from files: [HuggingFaceRepoFile]) -> HuggingFaceRepoFile? {
        let candidates = files.filter { ModelVisionSupport.isMMProjFileName($0.path) }
        guard !candidates.isEmpty else { return nil }
        return candidates.min { ($0.size ?? .max) < ($1.size ?? .max) }
    }

    private static func languageModelFiles(from files: [HuggingFaceRepoFile]) -> [HuggingFaceRepoFile] {
        files.filter { file in
            let name = file.path.lowercased()
            return !name.contains("imatrix") && !ModelVisionSupport.isMMProjFileName(file.path)
        }
    }

    func download(
        repoID: String,
        filePath: String,
        modelFolderName: String,
        revision: String = "main",
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let normalized = repoID.trimmingCharacters(in: .whitespacesAndNewlines)
        let encodedRepo = normalized.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? normalized
        let encodedPath = filePath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? filePath

        guard let url = URL(string: "https://huggingface.co/\(encodedRepo)/resolve/\(revision)/\(encodedPath)") else {
            throw HuggingFaceError.invalidRepo
        }

        let destName = (filePath as NSString).lastPathComponent
        let dest = try ModelFileManager.prepareDestination(folderName: modelFolderName, fileName: destName)

        var request = URLRequest(url: url)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")

        let delegate = HuggingFaceDownloadDelegate(progressHandler: progress ?? { _ in })
        let downloadSession = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)

        progress?(0)
        let (stagedURL, response): (URL, URLResponse)
        do {
            (stagedURL, response) = try await delegate.download(session: downloadSession, request: request)
        } catch {
            downloadSession.finishTasksAndInvalidate()
            throw error
        }
        downloadSession.finishTasksAndInvalidate()

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: stagedURL)
            throw HuggingFaceError.httpError((response as? HTTPURLResponse)?.statusCode ?? -1)
        }

        do {
            try ModelFileManager.installStagedFile(at: stagedURL, to: dest)
        } catch {
            try? FileManager.default.removeItem(at: stagedURL)
            throw HuggingFaceError.downloadFailed(
                "Could not save the model to the Models folder: \(error.localizedDescription)"
            )
        }

        progress?(1.0)
        return dest
    }

    func downloadRecommendedModel(
        repoID: String,
        displayName: String,
        family: ModelFamily,
        isMultimodal: Bool = false,
        contextLength: Int = ModelDefaults.contextLength,
        progress: @escaping @Sendable (RecommendedDownloadPhase) -> Void
    ) async throws -> LLMModelConfiguration {
        guard await isPubliclyAccessible(repoID: repoID) else {
            throw HuggingFaceError.requiresAuthentication
        }

        progress(.listing)

        let files = try await listGGUFFiles(repoID: repoID)
        guard let file = Self.preferredGGUFFile(from: files) else {
            throw HuggingFaceError.noGGUFFiles
        }

        let fileLabel = (file.path as NSString).lastPathComponent
        progress(.downloading(fileName: fileLabel, progress: 0))

        let modelID = UUID()
        let folderName = AppFileStorage.sanitizedFolderName(from: displayName, id: modelID)
        let dest = try await download(
            repoID: repoID,
            filePath: file.path,
            modelFolderName: folderName
        ) { fraction in
            progress(.downloading(fileName: fileLabel, progress: fraction))
        }

        var totalSize = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? file.size ?? 0
        var mmprojFileName: String?

        if isMultimodal, let mmproj = Self.preferredMMProjFile(from: files) {
            let mmprojLabel = (mmproj.path as NSString).lastPathComponent
            progress(.downloading(fileName: mmprojLabel, progress: 0))
            let mmprojDest = try await download(
                repoID: repoID,
                filePath: mmproj.path,
                modelFolderName: folderName
            ) { fraction in
                progress(.downloading(fileName: mmprojLabel, progress: fraction))
            }
            mmprojFileName = mmprojDest.lastPathComponent
            totalSize += (try? FileManager.default.attributesOfItem(atPath: mmprojDest.path)[.size] as? Int64)
                ?? mmproj.size ?? 0
        }

        progress(.importing(fileName: fileLabel))

        let name = dest.lastPathComponent
        let relativePath = AppFileStorage.relativePath(folderName: folderName, fileName: name)
        let chatDefaults = await ModelChatDefaults.resolve(
            family: family,
            displayName: displayName,
            repoID: repoID
        )
        let configuration = LLMModelConfiguration(
            id: modelID,
            displayName: displayName,
            family: family,
            source: .huggingFace,
            huggingFaceRepoID: repoID,
            fileName: name,
            relativePath: relativePath,
            mmprojFileName: mmprojFileName,
            systemPrompt: chatDefaults.systemPrompt,
            systemPromptTemplateID: SystemPromptLibrary.template(matchingBody: chatDefaults.systemPrompt)?.id,
            chatTemplateStyleRaw: chatDefaults.style.rawValue,
            contextLength: contextLength,
            isMultimodal: isMultimodal,
            fileSizeBytes: totalSize
        )
        return configuration
    }

    func downloadRecommendedModel(
        _ recommendation: RecommendedModel,
        progress: @escaping @Sendable (RecommendedDownloadPhase) -> Void
    ) async throws -> LLMModelConfiguration {
        try await downloadRecommendedModel(
            repoID: recommendation.repoID,
            displayName: recommendation.marketingName,
            family: recommendation.family,
            isMultimodal: recommendation.isMultimodal,
            contextLength: recommendation.recommendedContextLength,
            progress: progress
        )
    }
}

enum RecommendedDownloadPhase: Sendable, Equatable {
    case listing
    case downloading(fileName: String, progress: Double)
    case importing(fileName: String)
    case completed
    case failed(String)

    var statusText: String {
        switch self {
        case .listing: "Finding model file…"
        case .downloading(_, let p): "Downloading… \(Int(p * 100))%"
        case .importing: "Adding to My AI…"
        case .completed: "Ready"
        case .failed(let message): message
        }
    }

    var fileName: String? {
        switch self {
        case .downloading(let name, _), .importing(let name): name
        default: nil
        }
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return isEmpty ? [] : [self] }
        var chunks: [[Element]] = []
        chunks.reserveCapacity((count + size - 1) / size)
        var index = startIndex
        while index < endIndex {
            let end = self.index(index, offsetBy: size, limitedBy: endIndex) ?? endIndex
            chunks.append(Array(self[index..<end]))
            index = end
        }
        return chunks
    }
}

enum ModelDefaults {
    static var systemPrompt: String { SystemPromptLibrary.defaultBody }
    static let fallbackSystemPrompt = "You are a helpful, concise assistant running entirely on the user's device."
    static let contextLength = 4096
}


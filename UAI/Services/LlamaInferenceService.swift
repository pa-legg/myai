import Foundation
import LlamaSwift

enum InferenceError: LocalizedError {
    case modelNotLoaded
    case modelFileMissing
    case tokenizationFailed
    case decodeFailed(Int32)
    case promptTooLong
    case cancelled

    var errorDescription: String? {
        switch self {
        case .modelNotLoaded: "No model is loaded."
        case .modelFileMissing: "Model file is missing on disk."
        case .tokenizationFailed: "Failed to tokenize input."
        case .decodeFailed(let code):
            if code == -1 {
                "Model inference failed: could not read model output. Try a shorter message or reload the model."
            } else {
                "Model inference failed (code \(code))."
            }
        case .promptTooLong: "The conversation is too long for this model's context window."
        case .cancelled: "Generation was cancelled."
        }
    }
}

struct ModelInferenceConfig: Sendable {
    let id: UUID
    let filePath: String
    let contextLength: Int
}

private let llamaInferenceQueue = DispatchQueue(
    label: "com.pa-legg.youai.llama-inference",
    qos: .userInitiated
)

final class LlamaInferenceService: @unchecked Sendable {
    static let shared = LlamaInferenceService()

    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var loadedModelID: UUID?
    private var nBatch: Int32 = 512
    private var generationCancelled = false

    private static let backendLock = NSLock()
    private static var isBackendInitialized = false

    private init() {
        Self.initializeBackendIfNeeded()
    }

    private static func initializeBackendIfNeeded() {
        backendLock.lock()
        defer { backendLock.unlock() }
        guard !isBackendInitialized else { return }
        LlamaBackendConfiguration.prepareBackend()
        llama_backend_init()
        isBackendInitialized = true
    }

    func isLoaded(modelID: UUID) -> Bool {
        llamaInferenceQueue.sync {
            loadedModelID == modelID && model != nil
        }
    }

    func unload() {
        llamaInferenceQueue.sync {
            freeContextAndModel()
        }
    }

    func load(config: ModelInferenceConfig) throws {
        try llamaInferenceQueue.sync {
            if loadedModelID == config.id, model != nil { return }

            freeContextAndModel()

            guard FileManager.default.fileExists(atPath: config.filePath) else {
                throw InferenceError.modelFileMissing
            }

            guard let loaded = LlamaBackendConfiguration.loadModel(from: config.filePath) else {
                throw InferenceError.modelFileMissing
            }

            let contextParams = LlamaBackendConfiguration.makeContextParams(contextLength: config.contextLength)
            guard let ctx = llama_init_from_model(loaded, contextParams) else {
                llama_model_free(loaded)
                throw InferenceError.decodeFailed(-1)
            }

            model = loaded
            context = ctx
            loadedModelID = config.id
            nBatch = Int32(llama_n_batch(ctx))
        }
    }

    func generate(
        prompt: String,
        maxTokens: Int = 512,
        stopSequences: [String] = [],
        onToken: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        generationCancelled = false
        return try await withCheckedThrowingContinuation { continuation in
            llamaInferenceQueue.async {
                do {
                    let result = try self.generateOnQueue(
                        prompt: prompt,
                        maxTokens: maxTokens,
                        stopSequences: stopSequences,
                        onToken: onToken
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func cancelGeneration() {
        generationCancelled = true
    }

    // MARK: - Private

    private func freeContextAndModel() {
        if let context {
            llama_free(context)
            self.context = nil
        }
        if let model {
            llama_model_free(model)
            self.model = nil
        }
        loadedModelID = nil
    }

    private func generateOnQueue(
        prompt: String,
        maxTokens: Int,
        stopSequences: [String],
        onToken: @escaping @Sendable (String) -> Void
    ) throws -> String {
        guard let model, let context else { throw InferenceError.modelNotLoaded }

        clearConversationMemory(context: context)

        guard let vocab = llama_model_get_vocab(model) else {
            throw InferenceError.modelNotLoaded
        }
        var promptTokens = try tokenize(prompt: prompt, vocab: vocab)

        let nCtx = Int(llama_n_ctx(context))
        let reservedForGeneration = maxTokens + 16
        let maxPromptTokens = max(8, nCtx - reservedForGeneration)
        if promptTokens.count > maxPromptTokens {
            promptTokens = Array(promptTokens.suffix(maxPromptTokens))
        }
        guard !promptTokens.isEmpty else { throw InferenceError.tokenizationFailed }

        try decodePromptTokens(promptTokens, context: context)

        var output = ""
        var currentToken = try sampleGreedyToken(context: context)
        let eos = llama_vocab_eos(vocab)

        for _ in 0..<maxTokens {
            if generationCancelled { throw InferenceError.cancelled }
            if currentToken == eos { break }

            if let piece = detokenize(token: currentToken, vocab: vocab) {
                let candidate = output + piece
                if let truncated = ChatTemplate.truncate(atStopIn: candidate, stopSequences: stopSequences) {
                    let prefixCount = output.count
                    if truncated.count > prefixCount {
                        let visible = String(truncated.dropFirst(prefixCount))
                        if !visible.isEmpty { onToken(visible) }
                    }
                    output = truncated
                    break
                }
                output = candidate
                onToken(piece)
            }

            var token = currentToken
            let batch = llama_batch_get_one(&token, 1)
            let status = llama_decode(context, batch)
            guard status == 0 else { throw InferenceError.decodeFailed(status) }

            currentToken = try sampleGreedyToken(context: context)
        }

        return output
    }

    /// Clears KV state without `llama_memory_clear(data: true)`, which can abort in the Metal backend.
    private func clearConversationMemory(context: OpaquePointer) {
        guard let memory = llama_get_memory(context) else { return }
        _ = llama_memory_seq_rm(memory, 0, 0, -1)
    }

    private func tokenize(prompt: String, vocab: OpaquePointer) throws -> [llama_token] {
        let textLength = Int32(prompt.utf8.count)
        var capacity = llama_tokenize(vocab, prompt, textLength, nil, 0, true, true)
        if capacity == 0 { throw InferenceError.tokenizationFailed }
        if capacity < 0 { capacity = -capacity }

        var tokens = [llama_token](repeating: 0, count: Int(capacity))
        let count = llama_tokenize(vocab, prompt, textLength, &tokens, capacity, true, true)
        guard count > 0 else { throw InferenceError.tokenizationFailed }
        return Array(tokens.prefix(Int(count)))
    }

    private func decodePromptTokens(_ tokens: [llama_token], context: OpaquePointer) throws {
        guard !tokens.isEmpty else { return }

        let chunkLimit = Int(nBatch)
        var offset = 0

        while offset < tokens.count {
            if generationCancelled { throw InferenceError.cancelled }

            let chunkLength = min(chunkLimit, tokens.count - offset)
            var batch = llama_batch_init(Int32(chunkLength), 0, 1)
            defer { llama_batch_free(batch) }

            batch.n_tokens = Int32(chunkLength)
            for i in 0..<chunkLength {
                let index = offset + i
                batch.token[i] = tokens[index]
                batch.pos[i] = Int32(index)
                batch.n_seq_id[i] = 1
                if let seqIDs = batch.seq_id, let seqID = seqIDs[i] {
                    seqID[0] = 0
                }
                // Request logits only on the final prompt token.
                let isLastPromptToken = index == tokens.count - 1
                batch.logits[i] = isLastPromptToken ? 1 : 0
            }

            let status = llama_decode(context, batch)
            guard status == 0 else { throw InferenceError.decodeFailed(status) }
            offset += chunkLength
        }

        llama_synchronize(context)
    }

    private func sampleGreedyToken(context: OpaquePointer) throws -> llama_token {
        guard let model else { throw InferenceError.modelNotLoaded }
        guard let vocab = llama_model_get_vocab(model) else {
            throw InferenceError.modelNotLoaded
        }

        llama_synchronize(context)

        // -1 = most recent logit row (required after chunked prompt prefill).
        guard let logits = llama_get_logits_ith(context, -1) else {
            throw InferenceError.decodeFailed(-1)
        }

        let vocabSize = Int(llama_vocab_n_tokens(vocab))
        guard vocabSize > 0 else { throw InferenceError.decodeFailed(-1) }

        var bestToken: llama_token = 0
        var bestLogit = logits[0]
        for i in 1..<vocabSize {
            if logits[i] > bestLogit {
                bestLogit = logits[i]
                bestToken = llama_token(i)
            }
        }
        return bestToken
    }

    private func detokenize(token: llama_token, vocab: OpaquePointer) -> String? {
        var buffer = [CChar](repeating: 0, count: 256)
        var length = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)

        if length < 0 {
            let required = -length
            buffer = [CChar](repeating: 0, count: Int(required))
            length = llama_token_to_piece(vocab, token, &buffer, required, 0, false)
        }

        guard length > 0 else { return nil }
        return String(cString: buffer)
    }
}

extension ModelInferenceConfig {
    init(model: LLMModelConfiguration) {
        self.init(
            id: model.id,
            filePath: ModelFileManager.url(for: model).path,
            contextLength: model.contextLength
        )
    }
}

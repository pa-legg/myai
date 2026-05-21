import Foundation

enum AnalysisMode: String, Codable {
    case visionOCR
    case pdfKitExtraction
    case nativeMultimodal
    case plainText

    var displayName: String {
        switch self {
        case .visionOCR: "Vision OCR"
        case .pdfKitExtraction: "PDFKit"
        case .nativeMultimodal: "Vision model"
        case .plainText: "Text"
        }
    }
}

struct ModelCapabilities {
    let supportsImageAnalysis: Bool
    let supportsPDFAnalysis: Bool
    let supportsDocumentRAG: Bool
    let imageAnalysisMode: AnalysisMode
    let pdfAnalysisMode: AnalysisMode
    /// Renders assistant replies with `AttributedString` Markdown (bold, lists, etc.).
    let supportsMarkdownResponses: Bool

    static let standard = ModelCapabilities(
        supportsImageAnalysis: true,
        supportsPDFAnalysis: true,
        supportsDocumentRAG: true,
        imageAnalysisMode: .visionOCR,
        pdfAnalysisMode: .pdfKitExtraction,
        supportsMarkdownResponses: true
    )

    static func forModel(_ model: LLMModelConfiguration) -> ModelCapabilities {
        let nativeVision = ModelVisionSupport.hasVisionWeights(model)
        let haystack = "\(model.displayName) \(model.fileName)".lowercased()
        let supportsMarkdown = model.family != .other
            || haystack.contains("instruct")
            || haystack.contains("chat")
        return ModelCapabilities(
            supportsImageAnalysis: true,
            supportsPDFAnalysis: true,
            supportsDocumentRAG: true,
            imageAnalysisMode: nativeVision ? .nativeMultimodal : .visionOCR,
            pdfAnalysisMode: .pdfKitExtraction,
            supportsMarkdownResponses: supportsMarkdown
        )
    }
}

extension LLMModelConfiguration {
    var capabilities: ModelCapabilities {
        ModelCapabilities.forModel(self)
    }
}

struct AttachmentProcessingResult {
    let contextBlock: String
    let mode: AnalysisMode
    let summary: String
}

struct RAGContextResult {
    let promptBlock: String
    let documentTitles: [String]
    let chunkCount: Int

    var isEmpty: Bool { chunkCount == 0 }
}

struct GenerationContextInfo: Equatable {
    var usedRAG: Bool = false
    var ragLibraryName: String?
    var ragDocumentTitles: [String] = []
    var ragChunkCount: Int = 0
    var attachmentMode: AnalysisMode?
    var attachmentSummary: String?

    static let empty = GenerationContextInfo()
}

import Foundation
import UniformTypeIdentifiers

enum DocumentTextExtractor {
    static func extractText(from data: Data, fileName: String, kind: KnowledgeDocumentKind) async throws -> String {
        switch kind {
        case .pdf:
            return AttachmentProcessor.extractPDFText(from: data, maxCharacters: 200_000)
        case .image:
            return await AttachmentProcessor.extractImageText(from: data)
        case .plainText, .markdown:
            guard let text = String(data: data, encoding: .utf8) else {
                throw DocumentExtractionError.unreadableEncoding
            }
            return text
        case .other:
            if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                return text
            }
            throw DocumentExtractionError.unsupportedFormat
        }
    }

    static func extractText(from url: URL, kind: KnowledgeDocumentKind) async throws -> String {
        let data = try Data(contentsOf: url)
        return try await extractText(from: data, fileName: url.lastPathComponent, kind: kind)
    }
}

enum DocumentExtractionError: LocalizedError {
    case unreadableEncoding
    case unsupportedFormat

    var errorDescription: String? {
        switch self {
        case .unreadableEncoding: "Could not read the file as text."
        case .unsupportedFormat: "This file format is not supported for the knowledge base."
        }
    }
}

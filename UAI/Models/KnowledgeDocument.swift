import Foundation
import SwiftData

enum KnowledgeDocumentKind: String, Codable, CaseIterable {
    case pdf
    case plainText
    case markdown
    case image
    case other

    var displayName: String {
        switch self {
        case .pdf: "PDF"
        case .plainText: "Text"
        case .markdown: "Markdown"
        case .image: "Image"
        case .other: "Document"
        }
    }
}

@Model
final class KnowledgeDocument {
    var id: UUID
    var title: String
    var fileName: String
    var relativePath: String
    /// Subfolder under `RAG/` for this document's library.
    var libraryFolderName: String
    var kindRaw: String
    var addedAt: Date
    var isEnabled: Bool
    var characterCount: Int

    @Relationship(deleteRule: .cascade, inverse: \KnowledgeChunk.document)
    var chunks: [KnowledgeChunk]

    init(
        id: UUID = UUID(),
        title: String,
        fileName: String,
        relativePath: String,
        libraryFolderName: String = RAGLibrary.defaultFolderName,
        kind: KnowledgeDocumentKind,
        addedAt: Date = .now,
        isEnabled: Bool = true,
        characterCount: Int = 0,
        chunks: [KnowledgeChunk] = []
    ) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.relativePath = relativePath
        self.libraryFolderName = libraryFolderName.isEmpty ? RAGLibrary.defaultFolderName : libraryFolderName
        self.kindRaw = kind.rawValue
        self.addedAt = addedAt
        self.isEnabled = isEnabled
        self.characterCount = characterCount
        self.chunks = chunks
    }

    var kind: KnowledgeDocumentKind {
        get { KnowledgeDocumentKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    var resolvedLibraryFolderName: String {
        if !libraryFolderName.isEmpty { return libraryFolderName }
        if relativePath.contains("/") {
            return relativePath.split(separator: "/").first.map(String.init) ?? RAGLibrary.defaultFolderName
        }
        return RAGLibrary.defaultFolderName
    }
}

@Model
final class KnowledgeChunk {
    var id: UUID
    var index: Int
    var text: String

    var document: KnowledgeDocument?

    init(id: UUID = UUID(), index: Int, text: String) {
        self.id = id
        self.index = index
        self.text = text
    }
}

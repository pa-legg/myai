import Foundation
import SwiftData

struct RAGRetrievalHit: Identifiable {
    let id = UUID()
    let documentTitle: String
    let chunkIndex: Int
    let text: String
    let score: Double
}

enum RAGService {
    private static let chunkSize = 700
    private static let chunkOverlap = 120
    private static let defaultTopK = 4

    static func indexDocument(
        _ document: KnowledgeDocument,
        text: String,
        modelContext: ModelContext
    ) throws {
        for existing in document.chunks {
            modelContext.delete(existing)
        }
        document.chunks.removeAll()

        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        document.characterCount = normalized.count

        let pieces = chunk(text: normalized, size: chunkSize, overlap: chunkOverlap)
        for (index, piece) in pieces.enumerated() {
            let chunk = KnowledgeChunk(index: index, text: piece)
            chunk.document = document
            document.chunks.append(chunk)
            modelContext.insert(chunk)
        }
        try modelContext.save()
    }

    static func retrieve(
        query: String,
        documents: [KnowledgeDocument],
        topK: Int = defaultTopK
    ) -> RAGContextResult {
        let enabled = documents.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            return RAGContextResult(promptBlock: "", documentTitles: [], chunkCount: 0)
        }

        let queryTokens = tokenize(query)
        guard !queryTokens.isEmpty else {
            return RAGContextResult(promptBlock: "", documentTitles: [], chunkCount: 0)
        }

        var hits: [RAGRetrievalHit] = []
        for document in enabled {
            for chunk in document.chunks {
                let score = relevanceScore(queryTokens: queryTokens, chunkText: chunk.text)
                guard score > 0 else { continue }
                hits.append(RAGRetrievalHit(
                    documentTitle: document.title,
                    chunkIndex: chunk.index,
                    text: chunk.text,
                    score: score
                ))
            }
        }

        let top = hits.sorted { $0.score > $1.score }.prefix(topK)
        guard !top.isEmpty else {
            return RAGContextResult(promptBlock: "", documentTitles: [], chunkCount: 0)
        }

        let titles = Array(Set(top.map(\.documentTitle))).sorted()
        let libraryLabel = AppPreferences.selectedRAGLibraryFolder
        var block = """
        --- Knowledge base (RAG · \(libraryLabel)) ---
        The following excerpts were retrieved from your selected reference library. Use them to answer when relevant. Cite the document title when you rely on a passage.

        """
        for hit in top {
            block += """
            [\(hit.documentTitle) · section \(hit.chunkIndex + 1)]
            \(hit.text)

            """
        }
        block += "--- End knowledge base ---"
        return RAGContextResult(
            promptBlock: block,
            documentTitles: titles,
            chunkCount: top.count
        )
    }

    // MARK: - Private

    private static func chunk(text: String, size: Int, overlap: Int) -> [String] {
        guard !text.isEmpty else { return [] }
        if text.count <= size { return [text] }

        var result: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            result.append(String(text[start..<end]))
            if end == text.endIndex { break }
            let overlapStart = text.index(end, offsetBy: -overlap, limitedBy: text.startIndex) ?? text.startIndex
            start = overlapStart
        }
        return result
    }

    private static func tokenize(_ text: String) -> Set<String> {
        let lowered = text.lowercased()
        let parts = lowered.split { !$0.isLetter && !$0.isNumber }
        return Set(parts.filter { $0.count >= 3 }.map(String.init))
    }

    private static func relevanceScore(queryTokens: Set<String>, chunkText: String) -> Double {
        let chunkTokens = tokenize(chunkText)
        guard !chunkTokens.isEmpty else { return 0 }
        let overlap = queryTokens.intersection(chunkTokens)
        if overlap.isEmpty { return 0 }
        return Double(overlap.count) / Double(queryTokens.count)
    }
}

enum AppPreferences {
    static let ragEnabledStorageKey = "myAI.ragEnabled"
    static let selectedRAGLibraryKey = "myAI.rag.selectedLibraryFolder"
    static let ragLibraryDisplayNamesKey = "myAI.rag.libraryDisplayNames"
    private static let legacyRagEnabledKey = "youAI.ragEnabled"

    static var selectedRAGLibraryFolder: String {
        get {
            UserDefaults.standard.string(forKey: selectedRAGLibraryKey) ?? RAGLibrary.defaultFolderName
        }
        set {
            UserDefaults.standard.set(newValue, forKey: selectedRAGLibraryKey)
        }
    }

    static var isRAGEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: ragEnabledStorageKey) == nil {
                if UserDefaults.standard.object(forKey: legacyRagEnabledKey) != nil {
                    return UserDefaults.standard.bool(forKey: legacyRagEnabledKey)
                }
                return true
            }
            return UserDefaults.standard.bool(forKey: ragEnabledStorageKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: ragEnabledStorageKey) }
    }
}

import Foundation
import SwiftData
import UniformTypeIdentifiers

enum KnowledgeBaseStore {
    static var directory: URL {
        AppFileStorage.ragDirectory
    }

    static func libraryDirectory(named folderName: String) -> URL {
        AppFileStorage.ragDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    static func fileURL(for document: KnowledgeDocument) -> URL {
        directory.appendingPathComponent(document.relativePath)
    }

    static func ensureLibraryExists(named folderName: String) throws -> URL {
        AppFileStorage.prepareDirectories()
        let dir = libraryDirectory(named: folderName)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func listLibraries() -> [RAGLibraryInfo] {
        AppFileStorage.prepareDirectories()
        _ = try? ensureLibraryExists(named: RAGLibrary.defaultFolderName)

        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return [RAGLibraryInfo(folderName: RAGLibrary.defaultFolderName, displayName: RAGLibrary.displayName(for: RAGLibrary.defaultFolderName))]
        }

        let folders = urls.compactMap { url -> String? in
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { return nil }
            let name = url.lastPathComponent
            if name.hasPrefix(".") { return nil }
            return name
        }
        .sorted { lhs, rhs in
            if lhs == RAGLibrary.defaultFolderName { return true }
            if rhs == RAGLibrary.defaultFolderName { return false }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }

        if folders.isEmpty {
            return [RAGLibraryInfo(folderName: RAGLibrary.defaultFolderName, displayName: RAGLibrary.displayName(for: RAGLibrary.defaultFolderName))]
        }

        return folders.map { folder in
            RAGLibraryInfo(folderName: folder, displayName: RAGLibrary.displayName(for: folder))
        }
    }

    @discardableResult
    static func createLibrary(displayName: String) throws -> RAGLibraryInfo {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw KnowledgeBaseError.invalidLibraryName
        }

        var folderName = RAGLibrary.sanitizedFolderName(from: trimmed)
        let existing = Set(listLibraries().map(\.folderName))
        if existing.contains(folderName) {
            folderName = "\(folderName)-\(UUID().uuidString.prefix(4).lowercased())"
        }

        _ = try ensureLibraryExists(named: folderName)
        RAGLibrary.setDisplayName(trimmed, for: folderName)
        return RAGLibraryInfo(folderName: folderName, displayName: trimmed)
    }

    static func deleteLibrary(folderName: String, modelContext: ModelContext) throws {
        guard folderName != RAGLibrary.defaultFolderName else {
            throw KnowledgeBaseError.cannotDeleteDefaultLibrary
        }

        let descriptor = FetchDescriptor<KnowledgeDocument>()
        let allDocuments = (try? modelContext.fetch(descriptor)) ?? []
        for document in allDocuments where document.libraryFolderName == folderName {
            try? deleteFile(for: document)
            modelContext.delete(document)
        }
        try? modelContext.save()

        let dir = libraryDirectory(named: folderName)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }

        if AppPreferences.selectedRAGLibraryFolder == folderName {
            AppPreferences.selectedRAGLibraryFolder = RAGLibrary.defaultFolderName
        }
    }

    @discardableResult
    static func importFile(
        from sourceURL: URL,
        libraryFolderName: String
    ) throws -> (relativePath: String, fileName: String) {
        _ = try ensureLibraryExists(named: libraryFolderName)
        let fileName = sourceURL.lastPathComponent
        let dest = libraryDirectory(named: libraryFolderName).appendingPathComponent(fileName)
        if sourceURL.startAccessingSecurityScopedResource() {
            defer { sourceURL.stopAccessingSecurityScopedResource() }
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: sourceURL, to: dest)
        } else {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: sourceURL, to: dest)
        }
        let relativePath = AppFileStorage.relativePath(folderName: libraryFolderName, fileName: fileName)
        return (relativePath, fileName)
    }

    static func deleteFile(for document: KnowledgeDocument) throws {
        let url = fileURL(for: document)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private static let markdownFileType = UTType(filenameExtension: "md") ?? .plainText

    /// Types shown in the knowledge-base document picker (PDF, text, Markdown, images).
    static var supportedImportContentTypes: [UTType] {
        var types: [UTType] = [
            .pdf,
            .plainText,
            .text,
            .utf8PlainText,
            markdownFileType,
            .image,
            .jpeg,
            .png,
            .heic,
            .gif,
            .webP
        ]
        for ext in ["md", "markdown", "txt", "text", "log", "csv", "json", "jpg", "jpeg", "png", "heic", "webp", "gif"] {
            if let type = UTType(filenameExtension: ext) {
                types.append(type)
            }
        }
        var seen = Set<String>()
        return types.filter { seen.insert($0.identifier).inserted }
    }

    static func contentType(for url: URL) -> UTType? {
        if let values = try? url.resourceValues(forKeys: [.contentTypeKey]),
           let type = values.contentType {
            return type
        }
        let ext = url.pathExtension
        guard !ext.isEmpty else { return nil }
        return UTType(filenameExtension: ext)
    }

    static func detectKind(fileName: String, contentType: UTType?) -> KnowledgeDocumentKind {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if ext == "pdf" { return .pdf }
        if ext == "md" || ext == "markdown" { return .markdown }
        if ["txt", "text", "log", "csv", "json"].contains(ext) { return .plainText }
        if ["png", "jpg", "jpeg", "heic", "webp", "gif"].contains(ext) { return .image }
        if let contentType {
            if contentType.conforms(to: .pdf) { return .pdf }
            if contentType.conforms(to: markdownFileType) { return .markdown }
            if contentType.conforms(to: .image) { return .image }
            if contentType.conforms(to: .plainText) || contentType.conforms(to: .text) { return .plainText }
        }
        return .other
    }
}

enum KnowledgeBaseError: LocalizedError {
    case invalidLibraryName
    case cannotDeleteDefaultLibrary

    var errorDescription: String? {
        switch self {
        case .invalidLibraryName: "Enter a name for the library."
        case .cannotDeleteDefaultLibrary: "The Default library cannot be deleted."
        }
    }
}

import Foundation
import SwiftData

/// On-disk layout exposed in the iOS Files app:
/// `On My iPhone › My AI › Models/`, `RAG/`, and `Chat Exports/`.
enum AppFileStorage {
    static let modelsFolderName = "Models"
    static let ragFolderName = "RAG"
    static let chatExportsFolderName = "Chat Exports"

    private static let legacyNestedFolderName = "MyAI"
    private static let legacyKnowledgeFolderName = "KnowledgeBase"
    private static let migrationKey = "myAI.didMigrateToMyAIFileLayout"
    private static let flatLayoutMigrationKey = "myAI.didMigrateFlatDocumentsLayout"
    private static let ragLibrariesMigrationKey = "myAI.didMigrateRAGLibraries"

    /// Hidden marker so empty folders remain on disk (and in Files) without visible readme files.
    private static let hiddenKeepName = ".myai-keep"

    private static let legacyDocumentsMarkerName = "MyAI-Files-Visible.txt"
    private static let legacyRootReadmeName = "About MyAI.txt"
    private static let legacyModelsReadmeName = "About Models folder.txt"
    private static let legacyRagReadmeName = "About RAG folder.txt"

    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Documents root (same as the Files app container for this app).
    static var rootDirectory: URL {
        documentsDirectory
    }

    static var modelsDirectory: URL {
        documentsDirectory.appendingPathComponent(modelsFolderName, isDirectory: true)
    }

    static var ragDirectory: URL {
        documentsDirectory.appendingPathComponent(ragFolderName, isDirectory: true)
    }

    static var chatExportsDirectory: URL {
        documentsDirectory.appendingPathComponent(chatExportsFolderName, isDirectory: true)
    }

    private static var legacyNestedDirectory: URL {
        documentsDirectory.appendingPathComponent(legacyNestedFolderName, isDirectory: true)
    }

    static func prepareDirectories() {
        let fm = FileManager.default
        let directories = [modelsDirectory, ragDirectory, chatExportsDirectory]

        for url in directories {
            if !fm.fileExists(atPath: url.path) {
                try? fm.createDirectory(at: url, withIntermediateDirectories: true)
            }
        }

        ensureDirectoryMarkers()
    }

    static func sanitizedFolderName(from displayName: String, id: UUID) -> String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        var slug = trimmed
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        slug = slug.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        if slug.isEmpty { slug = "model" }
        let suffix = id.uuidString.prefix(8)
        return "\(slug)-\(suffix)"
    }

    static func relativePath(folderName: String, fileName: String) -> String {
        "\(folderName)/\(fileName)"
    }

    // MARK: - Directory markers (hidden from Files)

    private static func ensureDirectoryMarkers() {
        removeLegacyVisiblePlaceholderFiles()
        writeHiddenKeepIfMissing(at: documentsDirectory)
        writeHiddenKeepIfMissing(at: modelsDirectory)
        writeHiddenKeepIfMissing(at: ragDirectory)
        writeHiddenKeepIfMissing(at: chatExportsDirectory)
    }

    private static func removeLegacyVisiblePlaceholderFiles() {
        let fm = FileManager.default
        let legacyFiles = [
            documentsDirectory.appendingPathComponent(legacyDocumentsMarkerName),
            legacyNestedDirectory.appendingPathComponent(legacyRootReadmeName),
            modelsDirectory.appendingPathComponent(legacyModelsReadmeName),
            ragDirectory.appendingPathComponent(legacyRagReadmeName),
            legacyNestedDirectory.appendingPathComponent(modelsFolderName).appendingPathComponent(legacyModelsReadmeName),
            legacyNestedDirectory.appendingPathComponent(ragFolderName).appendingPathComponent(legacyRagReadmeName)
        ]
        for url in legacyFiles where fm.fileExists(atPath: url.path) {
            try? fm.removeItem(at: url)
        }
    }

    private static func writeHiddenKeepIfMissing(at directory: URL) {
        let fm = FileManager.default
        let url = directory.appendingPathComponent(hiddenKeepName)
        guard !fm.fileExists(atPath: url.path) else { return }
        do {
            try Data().write(to: url)
            var resourceValues = URLResourceValues()
            resourceValues.isHidden = true
            resourceValues.isExcludedFromBackup = false
            var mutableURL = url
            try mutableURL.setResourceValues(resourceValues)
        } catch {
            // Best-effort; directories still work for in-app storage.
        }
    }

    // MARK: - Migration

    static func migrateLegacyStorageIfNeeded(modelContext: ModelContext) {
        prepareDirectories()
        migrateToFlatDocumentsLayoutIfNeeded()
        migrateToRAGLibrariesIfNeeded(modelContext: modelContext)

        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

        let docs = documentsDirectory

        migrateLegacyFolder(
            from: docs.appendingPathComponent(modelsFolderName, isDirectory: true),
            into: modelsDirectory,
            perItemSubfolder: true,
            skipIfSame: true
        )

        migrateLegacyFolder(
            from: docs.appendingPathComponent(legacyKnowledgeFolderName, isDirectory: true),
            into: ragDirectory,
            perItemSubfolder: false,
            skipIfSame: true
        )

        migrateStoredModelPaths(modelContext: modelContext)
        migrateStoredKnowledgePaths(modelContext: modelContext)

        UserDefaults.standard.set(true, forKey: migrationKey)
        ensureDirectoryMarkers()
    }

    private static func migrateToFlatDocumentsLayoutIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: flatLayoutMigrationKey) else { return }

        let nested = legacyNestedDirectory
        let fm = FileManager.default
        guard fm.fileExists(atPath: nested.path) else {
            UserDefaults.standard.set(true, forKey: flatLayoutMigrationKey)
            return
        }

        migrateLegacyFolder(
            from: nested.appendingPathComponent(modelsFolderName, isDirectory: true),
            into: modelsDirectory,
            perItemSubfolder: true,
            skipIfSame: false
        )

        migrateLegacyFolder(
            from: nested.appendingPathComponent(ragFolderName, isDirectory: true),
            into: ragDirectory,
            perItemSubfolder: false,
            skipIfSame: false
        )

        if (try? fm.contentsOfDirectory(atPath: nested.path))?.isEmpty == true {
            try? fm.removeItem(at: nested)
        }

        UserDefaults.standard.set(true, forKey: flatLayoutMigrationKey)
        ensureDirectoryMarkers()
    }

    private static func migrateLegacyFolder(
        from source: URL,
        into destination: URL,
        perItemSubfolder: Bool,
        skipIfSame: Bool
    ) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { return }
        if skipIfSame, source.standardizedFileURL == destination.standardizedFileURL { return }

        guard let items = try? fm.contentsOfDirectory(
            at: source,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        for item in items {
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir && perItemSubfolder {
                let targetDir = destination.appendingPathComponent(item.lastPathComponent, isDirectory: true)
                if fm.fileExists(atPath: targetDir.path) {
                    mergeDirectoryContents(from: item, into: targetDir)
                } else {
                    try? fm.moveItem(at: item, to: targetDir)
                }
            } else if isDir {
                mergeDirectoryContents(from: item, into: destination)
            } else if perItemSubfolder {
                let folderName = sanitizedFolderName(
                    from: item.deletingPathExtension().lastPathComponent,
                    id: UUID()
                )
                let targetDir = destination.appendingPathComponent(folderName, isDirectory: true)
                try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
                let target = targetDir.appendingPathComponent(item.lastPathComponent)
                if fm.fileExists(atPath: target.path) {
                    try? fm.removeItem(at: target)
                }
                try? fm.moveItem(at: item, to: target)
            } else {
                let target = destination.appendingPathComponent(item.lastPathComponent)
                if fm.fileExists(atPath: target.path) {
                    try? fm.removeItem(at: target)
                }
                try? fm.moveItem(at: item, to: target)
            }
        }

        if (try? fm.contentsOfDirectory(atPath: source.path))?.isEmpty == true {
            try? fm.removeItem(at: source)
        }
    }

    private static func mergeDirectoryContents(from source: URL, into destination: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: destination, withIntermediateDirectories: true)
        guard let items = try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) else { return }
        for item in items {
            let target = destination.appendingPathComponent(item.lastPathComponent)
            if fm.fileExists(atPath: target.path) {
                try? fm.removeItem(at: target)
            }
            try? fm.moveItem(at: item, to: target)
        }
        try? fm.removeItem(at: source)
    }

    private static func migrateStoredModelPaths(modelContext: ModelContext) {
        guard let models = try? modelContext.fetch(FetchDescriptor<LLMModelConfiguration>()) else { return }
        let fm = FileManager.default

        for model in models {
            guard !model.relativePath.contains("/") else { continue }

            let folderName = sanitizedFolderName(from: model.displayName, id: model.id)
            let modelDir = modelsDirectory.appendingPathComponent(folderName, isDirectory: true)
            try? fm.createDirectory(at: modelDir, withIntermediateDirectories: true)

            let nestedModelsDir = legacyNestedDirectory.appendingPathComponent(modelsFolderName, isDirectory: true)
            let oldURL = modelsDirectory.appendingPathComponent(model.relativePath)
            let legacyFlatURL = documentsDirectory
                .appendingPathComponent(modelsFolderName, isDirectory: true)
                .appendingPathComponent(model.relativePath)
            let nestedURL = nestedModelsDir.appendingPathComponent(model.relativePath)
            let sourceURL: URL? = [oldURL, legacyFlatURL, nestedURL].first { fm.fileExists(atPath: $0.path) }

            let destURL = modelDir.appendingPathComponent(model.fileName)
            if let sourceURL, sourceURL != destURL {
                if fm.fileExists(atPath: destURL.path) { try? fm.removeItem(at: destURL) }
                try? fm.moveItem(at: sourceURL, to: destURL)
            }

            if let mmproj = model.mmprojFileName {
                let mmprojDest = modelDir.appendingPathComponent(mmproj)
                let mmprojSources = [
                    modelsDirectory.appendingPathComponent(mmproj),
                    nestedModelsDir.appendingPathComponent(mmproj),
                    documentsDirectory.appendingPathComponent(modelsFolderName).appendingPathComponent(mmproj)
                ]
                if let mmprojSource = mmprojSources.first(where: { fm.fileExists(atPath: $0.path) }),
                   mmprojSource != mmprojDest {
                    if fm.fileExists(atPath: mmprojDest.path) { try? fm.removeItem(at: mmprojDest) }
                    try? fm.moveItem(at: mmprojSource, to: mmprojDest)
                }
            }

            model.relativePath = relativePath(folderName: folderName, fileName: model.fileName)

            if let discovered = ModelVisionSupport.discoverMMProjFileName(in: modelDir) {
                model.mmprojFileName = discovered
                model.isMultimodal = true
            }
        }

        try? modelContext.save()
    }

    private static func migrateStoredKnowledgePaths(modelContext: ModelContext) {
        migrateToRAGLibrariesIfNeeded(modelContext: modelContext)
    }

    /// Moves loose RAG files into `RAG/Default/<file>` and assigns library metadata.
    static func migrateToRAGLibrariesIfNeeded(modelContext: ModelContext) {
        guard !UserDefaults.standard.bool(forKey: ragLibrariesMigrationKey) else { return }

        let fm = FileManager.default
        let defaultFolder = RAGLibrary.defaultFolderName
        let defaultDir = ragDirectory.appendingPathComponent(defaultFolder, isDirectory: true)
        try? fm.createDirectory(at: defaultDir, withIntermediateDirectories: true)

        if let rootItems = try? fm.contentsOfDirectory(
            at: ragDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for item in rootItems {
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard !isDir else { continue }
                let dest = defaultDir.appendingPathComponent(item.lastPathComponent)
                if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                try? fm.moveItem(at: item, to: dest)
            }
        }

        if let documents = try? modelContext.fetch(FetchDescriptor<KnowledgeDocument>()) {
            for document in documents {
                let fileName = (document.relativePath as NSString).lastPathComponent
                let libraryFolder: String
                let relativePath: String

                if document.relativePath.contains("/") {
                    let parts = document.relativePath.split(separator: "/").map(String.init)
                    libraryFolder = parts.first ?? defaultFolder
                    relativePath = document.relativePath
                } else {
                    libraryFolder = defaultFolder
                    relativePath = Self.relativePath(folderName: defaultFolder, fileName: fileName)
                }

                document.libraryFolderName = libraryFolder

                let sourceCandidates = [
                    ragDirectory.appendingPathComponent(document.relativePath),
                    ragDirectory.appendingPathComponent(fileName),
                    defaultDir.appendingPathComponent(fileName),
                    legacyNestedDirectory.appendingPathComponent(ragFolderName).appendingPathComponent(fileName),
                    documentsDirectory.appendingPathComponent(legacyKnowledgeFolderName).appendingPathComponent(fileName)
                ]

                let destURL = ragDirectory.appendingPathComponent(relativePath)
                try? fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let source = sourceCandidates.first(where: { fm.fileExists(atPath: $0.path) }),
                   source.standardizedFileURL != destURL.standardizedFileURL {
                    if fm.fileExists(atPath: destURL.path) { try? fm.removeItem(at: destURL) }
                    try? fm.moveItem(at: source, to: destURL)
                }

                document.relativePath = relativePath
            }
            try? modelContext.save()
        }

        if !KnowledgeBaseStore.listLibraries().contains(where: { $0.folderName == AppPreferences.selectedRAGLibraryFolder }) {
            AppPreferences.selectedRAGLibraryFolder = defaultFolder
        }

        UserDefaults.standard.set(true, forKey: ragLibrariesMigrationKey)
        ensureDirectoryMarkers()
    }
}

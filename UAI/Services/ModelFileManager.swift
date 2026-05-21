import Foundation

enum ModelFileManager {
    static var modelsDirectory: URL {
        AppFileStorage.modelsDirectory
    }

    static func ensureModelsDirectory() throws {
        AppFileStorage.prepareDirectories()
    }

    static func modelDirectory(folderName: String) throws -> URL {
        try ensureModelsDirectory()
        let dir = modelsDirectory.appendingPathComponent(folderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func prepareDestination(folderName: String, fileName: String) throws -> URL {
        let dir = try modelDirectory(folderName: folderName)
        let dest = dir.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        return dest
    }

    /// Moves a staged download into `Models/<folder>/`, falling back to copy when needed.
    static func installStagedFile(at stagedURL: URL, to dest: URL) throws {
        let fileManager = FileManager.default
        defer { try? fileManager.removeItem(at: stagedURL) }

        do {
            try fileManager.moveItem(at: stagedURL, to: dest)
        } catch {
            try fileManager.copyItem(at: stagedURL, to: dest)
        }
    }

    static func url(for model: LLMModelConfiguration) -> URL {
        modelsDirectory.appendingPathComponent(model.relativePath)
    }

    static func mmprojURL(for model: LLMModelConfiguration) -> URL? {
        let modelDir = url(for: model).deletingLastPathComponent()
        if let mmprojFileName = model.mmprojFileName {
            return modelDir.appendingPathComponent(mmprojFileName)
        }
        if let discovered = ModelVisionSupport.discoverMMProjFileName(in: modelDir) {
            return modelDir.appendingPathComponent(discovered)
        }
        return nil
    }

    static func mmprojFileExists(for model: LLMModelConfiguration) -> Bool {
        guard let url = mmprojURL(for: model) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    @discardableResult
    static func importGGUF(
        from sourceURL: URL,
        displayName: String,
        modelID: UUID,
        preferredName: String? = nil
    ) throws -> (relativePath: String, fileName: String, size: Int64) {
        let fileName = preferredName ?? sourceURL.lastPathComponent
        let folderName = AppFileStorage.sanitizedFolderName(from: displayName, id: modelID)
        let dest = try prepareDestination(folderName: folderName, fileName: fileName)
        let relativePath = AppFileStorage.relativePath(folderName: folderName, fileName: fileName)

        if sourceURL.startAccessingSecurityScopedResource() {
            defer { sourceURL.stopAccessingSecurityScopedResource() }
            try FileManager.default.copyItem(at: sourceURL, to: dest)
        } else {
            try FileManager.default.copyItem(at: sourceURL, to: dest)
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: dest.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        return (relativePath, fileName, size)
    }

    static func deleteFiles(for model: LLMModelConfiguration) throws {
        let modelDir = url(for: model).deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: modelDir.path) {
            try FileManager.default.removeItem(at: modelDir)
            return
        }

        let main = url(for: model)
        if FileManager.default.fileExists(atPath: main.path) {
            try FileManager.default.removeItem(at: main)
        }
        if let mmproj = mmprojURL(for: model), FileManager.default.fileExists(atPath: mmproj.path) {
            try FileManager.default.removeItem(at: mmproj)
        }
    }

    static func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

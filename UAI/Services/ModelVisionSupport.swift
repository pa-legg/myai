import Foundation

/// Vision model metadata: mmproj on disk, Hugging Face download pairing, and config sync.
enum ModelVisionSupport {
    static func isMMProjFileName(_ pathOrFileName: String) -> Bool {
        let name = (pathOrFileName as NSString).lastPathComponent.lowercased()
        return name.contains("mmproj") && name.hasSuffix(".gguf")
    }

    static func discoverMMProjFileName(in modelDirectory: URL) -> String? {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: modelDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return nil }

        return urls
            .map(\.lastPathComponent)
            .filter(isMMProjFileName)
            .sorted()
            .first
    }

    static func modelDirectory(for model: LLMModelConfiguration) -> URL {
        ModelFileManager.url(for: model).deletingLastPathComponent()
    }

    /// Aligns `isMultimodal` and `mmprojFileName` with files in the model folder.
    static func syncFromDisk(_ model: LLMModelConfiguration) {
        let directory = modelDirectory(for: model)
        if let discovered = discoverMMProjFileName(in: directory) {
            model.mmprojFileName = discovered
            model.isMultimodal = true
            return
        }

        if model.isMultimodal, model.mmprojFileName != nil {
            let expected = directory.appendingPathComponent(model.mmprojFileName!)
            if !FileManager.default.fileExists(atPath: expected.path) {
                model.mmprojFileName = nil
            }
        }
    }

    static func autofillMMProjIfNeeded(_ model: LLMModelConfiguration) {
        if model.mmprojFileName == nil {
            model.mmprojFileName = discoverMMProjFileName(in: modelDirectory(for: model))
        }
    }

    static func hasMMProjOnDisk(_ model: LLMModelConfiguration) -> Bool {
        guard let url = ModelFileManager.mmprojURL(for: model) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Vision weights are present; pixel encoder pipeline may still use OCR until mtmd is integrated.
    static func hasVisionWeights(_ model: LLMModelConfiguration) -> Bool {
        model.isMultimodal && hasMMProjOnDisk(model)
    }
}

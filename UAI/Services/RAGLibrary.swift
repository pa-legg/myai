import Foundation

struct RAGLibraryInfo: Identifiable, Hashable {
    let folderName: String
    let displayName: String

    var id: String { folderName }
}

enum RAGLibrary {
    static let defaultFolderName = "Default"

    static func sanitizedFolderName(from displayName: String) -> String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        var slug = trimmed
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        slug = slug.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        if slug.isEmpty { slug = "library" }
        return slug
    }

    static func displayName(for folderName: String) -> String {
        let overrides = UserDefaults.standard.dictionary(forKey: AppPreferences.ragLibraryDisplayNamesKey) as? [String: String]
        return overrides?[folderName] ?? folderName.replacingOccurrences(of: "-", with: " ").capitalized
    }

    static func setDisplayName(_ name: String, for folderName: String) {
        var overrides = UserDefaults.standard.dictionary(forKey: AppPreferences.ragLibraryDisplayNamesKey) as? [String: String] ?? [:]
        overrides[folderName] = name
        UserDefaults.standard.set(overrides, forKey: AppPreferences.ragLibraryDisplayNamesKey)
    }
}

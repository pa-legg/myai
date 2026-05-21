import SwiftUI

struct AppStorageFolder: Hashable {
    let title: String
    let url: URL
    let filesAppPath: String
    let systemImage: String
    let emptyDescription: String

    private static let filesRoot = "On My iPhone › My AI"

    static let models = AppStorageFolder(
        title: AppFileStorage.modelsFolderName,
        url: AppFileStorage.modelsDirectory,
        filesAppPath: "\(filesRoot) › \(AppFileStorage.modelsFolderName)",
        systemImage: "externaldrive.fill",
        emptyDescription: "Each subfolder holds one on-device model."
    )

    static let rag = AppStorageFolder(
        title: AppFileStorage.ragFolderName,
        url: AppFileStorage.ragDirectory,
        filesAppPath: "\(filesRoot) › \(AppFileStorage.ragFolderName)",
        systemImage: "books.vertical.fill",
        emptyDescription: "Each subfolder is a reference library. Add documents from Knowledge Base in Settings."
    )

    static let chatExports = AppStorageFolder(
        title: AppFileStorage.chatExportsFolderName,
        url: AppFileStorage.chatExportsDirectory,
        filesAppPath: "\(filesRoot) › \(AppFileStorage.chatExportsFolderName)",
        systemImage: "square.and.arrow.up.on.square",
        emptyDescription: "Exported chat transcripts appear here as Markdown files."
    )

    static func custom(url: URL, title: String) -> AppStorageFolder {
        let relative = url.path
            .replacingOccurrences(of: AppFileStorage.documentsDirectory.path + "/", with: "")
        let breadcrumb = relative.replacingOccurrences(of: "/", with: " › ")
        return AppStorageFolder(
            title: title,
            url: url,
            filesAppPath: "\(filesRoot) › \(breadcrumb)",
            systemImage: "folder.fill",
            emptyDescription: "This folder is empty."
        )
    }
}

struct AppStorageFolderView: View {
    let folder: AppStorageFolder

    @State private var items: [StorageFolderItem] = []
    @State private var showShareSheet = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("In the Files app")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(folder.filesAppPath)
                        .font(.subheadline)
                        .foregroundStyle(YouAITheme.accent)
                }
                .padding(.vertical, 4)
            }

            if items.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No files yet",
                        systemImage: folder.systemImage,
                        description: Text(folder.emptyDescription)
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                Section("Contents") {
                    ForEach(items) { item in
                        row(for: item)
                    }
                }
            }
        }
        .navigationTitle(folder.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showShareSheet = true
                } label: {
                    Label("Open in Files", systemImage: "arrow.up.forward.app")
                }
            }
        }
        .sheet(isPresented: $showShareSheet) {
            StorageFolderShareSheet(folderURL: folder.url, title: folder.title)
        }
        .onAppear {
            AppFileStorage.prepareDirectories()
            items = StorageFolderItem.list(in: folder.url)
        }
    }

    @ViewBuilder
    private func row(for item: StorageFolderItem) -> some View {
        if item.isDirectory {
            NavigationLink {
                libraryDestination(for: item)
            } label: {
                StorageFolderRow(item: item)
            }
        } else if item.isMarkdown {
            NavigationLink {
                ExportedMarkdownFileView(fileURL: item.url, title: item.name)
            } label: {
                StorageFolderRow(item: item)
            }
        } else {
            StorageFolderRow(item: item)
        }
    }

    @ViewBuilder
    private func libraryDestination(for item: StorageFolderItem) -> some View {
        if folder.url.standardizedFileURL == AppFileStorage.ragDirectory.standardizedFileURL {
            AppStorageFolderView(folder: .custom(url: item.url, title: RAGLibrary.displayName(for: item.name)))
        } else {
            AppStorageFolderView(folder: .custom(url: item.url, title: item.name))
        }
    }
}

// MARK: - Rows & listing

private struct StorageFolderRow: View {
    let item: StorageFolderItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
                .foregroundStyle(item.isDirectory ? YouAITheme.accent : .secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                if let detail = item.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct StorageFolderItem: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let isDirectory: Bool
    let detail: String?

    var isMarkdown: Bool {
        url.pathExtension.lowercased() == "md"
    }

    static func list(in directory: URL) -> [StorageFolderItem] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return urls
            .sorted { lhs, rhs in
                let lDir = (try? lhs.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                let rDir = (try? rhs.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if lDir != rDir { return lDir && !rDir }
                return lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent) == .orderedAscending
            }
            .compactMap { url -> StorageFolderItem? in
                let name = url.lastPathComponent
                if name.hasPrefix(".") { return nil }
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDirectory {
                    return StorageFolderItem(url: url, name: name, isDirectory: true, detail: "Folder")
                }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                let detail = size.map { ModelFileManager.formattedSize($0) }
                return StorageFolderItem(url: url, name: name, isDirectory: false, detail: detail)
            }
    }
}

// MARK: - Share / Files

private struct StorageFolderShareSheet: UIViewControllerRepresentable {
    let folderURL: URL
    let title: String
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: [folderURL],
            applicationActivities: nil
        )
        controller.completionWithItemsHandler = { _, _, _, _ in
            dismiss()
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Settings row

struct AppStorageFolderLink: View {
    let folder: AppStorageFolder

    var body: some View {
        NavigationLink {
            AppStorageFolderView(folder: folder)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.title)
                        .font(.body)
                    Text(folder.filesAppPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            } icon: {
                Image(systemName: folder.systemImage)
                    .foregroundStyle(YouAITheme.accent)
            }
        }
    }
}

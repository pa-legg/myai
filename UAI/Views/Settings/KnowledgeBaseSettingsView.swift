import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct KnowledgeBaseSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \KnowledgeDocument.addedAt, order: .reverse) private var documents: [KnowledgeDocument]

    @AppStorage(AppPreferences.ragEnabledStorageKey) private var ragEnabled = true
    @AppStorage(AppPreferences.selectedRAGLibraryKey) private var selectedLibraryFolder: String = RAGLibrary.defaultFolderName

    @State private var libraries: [RAGLibraryInfo] = []
    @State private var showImporter = false
    @State private var showNewLibraryAlert = false
    @State private var newLibraryName = ""
    @State private var isIndexing = false
    @State private var indexingProgress = ""
    @State private var statusMessage: String?
    @State private var statusIsError = false

    private var libraryDocuments: [KnowledgeDocument] {
        documents.filter { $0.resolvedLibraryFolderName == selectedLibraryFolder }
    }

    private var selectedLibraryDisplayName: String {
        libraries.first(where: { $0.folderName == selectedLibraryFolder })?.displayName
            ?? RAGLibrary.displayName(for: selectedLibraryFolder)
    }

    private var documentsSectionTitle: String {
        let count = libraryDocuments.count
        let fileWord = count == 1 ? "file" : "files"
        return "Documents in “\(selectedLibraryDisplayName)” (\(count) \(fileWord))"
    }

    var body: some View {
        List {
            Section {
                Toggle("Use knowledge base (RAG)", isOn: $ragEnabled)
                Text("When enabled, relevant excerpts from the selected reference library are retrieved during chat.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Reference library", selection: $selectedLibraryFolder) {
                    ForEach(libraries) { library in
                        Text(library.displayName).tag(library.folderName)
                    }
                }

                Button {
                    newLibraryName = ""
                    showNewLibraryAlert = true
                } label: {
                    Label("New library", systemImage: "folder.badge.plus")
                }

                if selectedLibraryFolder != RAGLibrary.defaultFolderName {
                    Button(role: .destructive) {
                        deleteSelectedLibrary()
                    } label: {
                        Label("Delete “\(selectedLibraryDisplayName)”", systemImage: "trash")
                    }
                }
            } header: {
                Text("Libraries")
            } footer: {
                Text("Each library is a folder under RAG in the Files app. Only documents in the selected library are used for retrieval.")
            }

            Section {
                if libraryDocuments.isEmpty {
                    ContentUnavailableView(
                        "No Documents",
                        systemImage: "books.vertical",
                        description: Text("Add PDFs, text, markdown, or images to “\(selectedLibraryDisplayName)”.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(libraryDocuments, id: \.id) { doc in
                        KnowledgeDocumentRow(document: doc)
                    }
                    .onDelete(perform: deleteDocuments)
                }

                Button {
                    showImporter = true
                } label: {
                    Label("Add documents", systemImage: "plus.circle.fill")
                }
                .disabled(isIndexing)
            } header: {
                Text(documentsSectionTitle)
            } footer: {
                Text("Supported: PDF, TXT, MD, images (OCR). You can select multiple files at once. All processing stays on device.")
            }

            if isIndexing {
                Section {
                    HStack {
                        ProgressView()
                        Text(indexingProgress.isEmpty ? "Indexing documents…" : indexingProgress)
                    }
                }
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .foregroundStyle(statusIsError ? .red : .secondary)
                        .font(.subheadline)
                }
            }
        }
        .navigationTitle("Knowledge Base")
        .onAppear {
            refreshLibraries()
        }
        .onChange(of: selectedLibraryFolder) { _, newValue in
            AppPreferences.selectedRAGLibraryFolder = newValue
        }
        .alert("New library", isPresented: $showNewLibraryAlert) {
            TextField("Library name", text: $newLibraryName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { createLibrary() }
        } message: {
            Text("Creates a new folder under RAG in the Files app.")
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: KnowledgeBaseStore.supportedImportContentTypes,
            allowsMultipleSelection: true
        ) { result in
            Task { await importDocuments(result) }
        }
    }

    private func refreshLibraries() {
        AppFileStorage.migrateToRAGLibrariesIfNeeded(modelContext: modelContext)
        libraries = KnowledgeBaseStore.listLibraries()
        if !libraries.contains(where: { $0.folderName == selectedLibraryFolder }) {
            selectedLibraryFolder = RAGLibrary.defaultFolderName
        }
        AppPreferences.selectedRAGLibraryFolder = selectedLibraryFolder
    }

    private func createLibrary() {
        statusMessage = nil
        do {
            let library = try KnowledgeBaseStore.createLibrary(displayName: newLibraryName)
            refreshLibraries()
            selectedLibraryFolder = library.folderName
            AppPreferences.selectedRAGLibraryFolder = library.folderName
        } catch {
            statusMessage = error.localizedDescription
            statusIsError = true
        }
    }

    private func deleteSelectedLibrary() {
        statusMessage = nil
        do {
            try KnowledgeBaseStore.deleteLibrary(folderName: selectedLibraryFolder, modelContext: modelContext)
            refreshLibraries()
            selectedLibraryFolder = RAGLibrary.defaultFolderName
        } catch {
            statusMessage = error.localizedDescription
            statusIsError = true
        }
    }

    private func importDocuments(_ result: Result<[URL], Error>) async {
        let urls: [URL]
        switch result {
        case .failure(let error):
            statusMessage = error.localizedDescription
            statusIsError = true
            return
        case .success(let selected):
            guard !selected.isEmpty else { return }
            urls = selected
        }

        isIndexing = true
        statusMessage = nil
        indexingProgress = ""
        defer {
            isIndexing = false
            indexingProgress = ""
        }

        var successCount = 0
        var failures: [(name: String, message: String)] = []

        for (index, url) in urls.enumerated() {
            indexingProgress = urls.count == 1
                ? "Indexing…"
                : "Indexing \(index + 1) of \(urls.count)…"

            let accessed = url.startAccessingSecurityScopedResource()
            do {
                try await importSingleDocument(from: url)
                successCount += 1
            } catch {
                failures.append((url.lastPathComponent, error.localizedDescription))
            }
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        if successCount > 0 {
            let added = successCount == 1 ? "1 document" : "\(successCount) documents"
            if failures.isEmpty {
                statusMessage = "Added \(added) to “\(selectedLibraryDisplayName)”."
                statusIsError = false
            } else {
                let failedList = failures.map { "• \($0.name): \($0.message)" }.joined(separator: "\n")
                statusMessage = "Added \(added). Some files could not be imported:\n\(failedList)"
                statusIsError = true
            }
        } else if let first = failures.first {
            statusMessage = failures.count == 1
                ? first.message
                : failures.map { "• \($0.name): \($0.message)" }.joined(separator: "\n")
            statusIsError = true
        }
    }

    private func importSingleDocument(from url: URL) async throws {
        let imported = try KnowledgeBaseStore.importFile(
            from: url,
            libraryFolderName: selectedLibraryFolder
        )
        let kind = KnowledgeBaseStore.detectKind(
            fileName: imported.fileName,
            contentType: KnowledgeBaseStore.contentType(for: url)
        )
        let destURL = KnowledgeBaseStore.libraryDirectory(named: selectedLibraryFolder)
            .appendingPathComponent(imported.fileName)
        let text = try await DocumentTextExtractor.extractText(from: destURL, kind: kind)

        let title = (imported.fileName as NSString).deletingPathExtension
        let document = KnowledgeDocument(
            title: title,
            fileName: imported.fileName,
            relativePath: imported.relativePath,
            libraryFolderName: selectedLibraryFolder,
            kind: kind
        )
        modelContext.insert(document)
        try RAGService.indexDocument(document, text: text, modelContext: modelContext)
    }

    private func deleteDocuments(at offsets: IndexSet) {
        for index in offsets {
            let doc = libraryDocuments[index]
            try? KnowledgeBaseStore.deleteFile(for: doc)
            modelContext.delete(doc)
        }
        try? modelContext.save()
    }
}

private struct KnowledgeDocumentRow: View {
    @Bindable var document: KnowledgeDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(document.title)
                    .font(.headline)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { document.isEnabled },
                    set: { document.isEnabled = $0 }
                ))
                .labelsHidden()
            }
            HStack(spacing: 6) {
                Text(document.kind.displayName)
                Text("•")
                Text("\(document.chunks.count) chunks")
                Text("•")
                Text(ByteCountFormatter.string(fromByteCount: Int64(document.characterCount), countStyle: .file))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

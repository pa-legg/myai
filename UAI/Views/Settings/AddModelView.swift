import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct AddModelView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    enum SourceTab: String, CaseIterable {
        case huggingFace = "Hugging Face"
        case localFile = "GGUF File"
    }

    @State private var tab: SourceTab = .huggingFace
    @State private var repoID = ""
    @State private var displayName = ""
    @State private var systemPrompt = SystemPromptLibrary.defaultBody
    @State private var systemPromptTemplateID: String? = SystemPromptLibrary.defaultTemplateID
    @State private var contextLength = 4096
    @State private var files: [HuggingFaceRepoFile] = []
    @State private var selectedFile: HuggingFaceRepoFile?
    @State private var isLoadingFiles = false
    @State private var isDownloading = false
    @State private var downloadProgress: Double = 0
    @State private var errorMessage: String?
    @State private var showGGUFImporter = false
    @State private var importedPath: String?
    @State private var pendingLocalFileURL: URL?

    var body: some View {
        NavigationStack {
            Form {
                Picker("Source", selection: $tab) {
                    ForEach(SourceTab.allCases, id: \.self) { t in
                        Text(t.rawValue).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                Section("Details") {
                    TextField("Display name", text: $displayName)
                    Stepper("Context: \(contextLength)", value: $contextLength, in: 1024...32768, step: 1024)
                }

                SystemPromptSection(
                    systemPrompt: $systemPrompt,
                    templateID: $systemPromptTemplateID
                )

                switch tab {
                case .huggingFace:
                    huggingFaceSection
                case .localFile:
                    localFileSection
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                }
            }
            .navigationTitle("Add Model")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(!canSave)
                }
            }
            .fileImporter(
                isPresented: $showGGUFImporter,
                allowedContentTypes: [UTType(filenameExtension: "gguf") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                handleGGUFImport(result)
            }
        }
    }

    private var huggingFaceSection: some View {
        Group {
            Section("Repository") {
                TextField("e.g. Qwen/Qwen3-1.7B-GGUF", text: $repoID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("List GGUF files") {
                    Task { await fetchFiles() }
                }
                .disabled(repoID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoadingFiles)
            }

            if isLoadingFiles {
                Section { ProgressView("Fetching file list…") }
            }

            if !files.isEmpty {
                Section("Select quantization") {
                    ForEach(files) { file in
                        Button {
                            selectedFile = file
                            if displayName.isEmpty {
                                displayName = (file.path as NSString).deletingPathExtension
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text((file.path as NSString).lastPathComponent)
                                        .font(.subheadline.weight(.medium))
                                    if let size = file.size {
                                        Text(ModelFileManager.formattedSize(size))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if selectedFile == file {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(YouAITheme.accent)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }

            if isDownloading {
                Section {
                    ProgressView(value: downloadProgress) {
                        Text("Downloading…")
                    }
                }
            }
        }
    }

    private var localFileSection: some View {
        Section("GGUF file") {
            Button("Choose file…") { showGGUFImporter = true }
            if let importedPath {
                Label(importedPath, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
    }

    private var canSave: Bool {
        switch tab {
        case .huggingFace:
            selectedFile != nil && !displayName.isEmpty
        case .localFile:
            pendingLocalFileURL != nil && !displayName.isEmpty
        }
    }

    private func fetchFiles() async {
        isLoadingFiles = true
        errorMessage = nil
        files = []
        selectedFile = nil
        defer { isLoadingFiles = false }

        do {
            let list = try await HuggingFaceService.shared.listGGUFFiles(repoID: repoID)
            files = list
            if displayName.isEmpty {
                displayName = repoID.split(separator: "/").last.map(String.init) ?? repoID
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() async {
        errorMessage = nil
        isDownloading = true
        downloadProgress = 0
        defer { isDownloading = false }

        do {
            let config: LLMModelConfiguration
            switch tab {
            case .huggingFace:
                guard let file = selectedFile else { return }
                let modelID = UUID()
                let folderName = AppFileStorage.sanitizedFolderName(from: displayName, id: modelID)
                let dest = try await HuggingFaceService.shared.download(
                    repoID: repoID,
                    filePath: file.path,
                    modelFolderName: folderName,
                    progress: { downloadProgress = $0 }
                )
                let name = dest.lastPathComponent
                let relativePath = AppFileStorage.relativePath(folderName: folderName, fileName: name)
                let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? file.size ?? 0
                let family = ModelFamily.detect(from: name)
                let chatDefaults = await ModelChatDefaults.resolve(
                    family: family,
                    displayName: displayName,
                    repoID: repoID
                )
                config = LLMModelConfiguration(
                    id: modelID,
                    displayName: displayName,
                    family: family,
                    source: .huggingFace,
                    huggingFaceRepoID: repoID,
                    fileName: name,
                    relativePath: relativePath,
                    systemPrompt: systemPromptTemplateID == SystemPromptLibrary.defaultTemplateID
                        ? chatDefaults.systemPrompt
                        : systemPrompt,
                    systemPromptTemplateID: systemPromptTemplateID,
                    chatTemplateStyleRaw: chatDefaults.style.rawValue,
                    contextLength: contextLength,
                    fileSizeBytes: size
                )
            case .localFile:
                guard let pendingLocalFileURL else { return }
                let modelID = UUID()
                let imported = try ModelFileManager.importGGUF(
                    from: pendingLocalFileURL,
                    displayName: displayName,
                    modelID: modelID
                )
                let family = ModelFamily.detect(from: imported.fileName)
                config = LLMModelConfiguration(
                    id: modelID,
                    displayName: displayName,
                    family: family,
                    source: .localGGUF,
                    fileName: imported.fileName,
                    relativePath: imported.relativePath,
                    systemPrompt: systemPrompt,
                    systemPromptTemplateID: systemPromptTemplateID,
                    chatTemplateStyleRaw: ChatTemplateStyle.detect(
                        family: family,
                        modelName: displayName
                    ).rawValue,
                    contextLength: contextLength,
                    fileSizeBytes: imported.size
                )
            }

            ModelChatDefaults.syncChatFormatting(config)
            modelContext.insert(config)
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleGGUFImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        pendingLocalFileURL = url
        importedPath = url.lastPathComponent
        if displayName.isEmpty {
            displayName = (url.lastPathComponent as NSString).deletingPathExtension
        }
    }
}

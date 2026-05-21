import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

struct ChatView: View {
    @Bindable var conversation: ChatConversation
    let models: [LLMModelConfiguration]
    let onOpenSettings: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \KnowledgeDocument.addedAt, order: .reverse) private var knowledgeDocuments: [KnowledgeDocument]
    @AppStorage(AppPreferences.ragEnabledStorageKey) private var ragEnabled = true
    @AppStorage(AppPreferences.selectedRAGLibraryKey) private var selectedRAGLibraryFolder = RAGLibrary.defaultFolderName

    @State private var chatEngine = ChatEngine()
    @State private var inputText = ""
    @State private var selectedModelID: UUID?
    @State private var pendingAttachmentKind: AttachmentKind?
    @State private var pendingAttachmentData: Data?
    @State private var pendingAttachmentName: String?
    @State private var photoPickerItems: [PhotosPickerItem] = []
    @State private var showAttachmentOptions = false
    @State private var showPhotoLibrary = false
    @State private var showImageFileImporter = false
    @State private var showPDFImporter = false
    @State private var showCamera = false
    @State private var showExportResult = false
    @State private var exportResultMessage = ""

    private var activeModel: LLMModelConfiguration? {
        if let selectedModelID, let m = models.first(where: { $0.id == selectedModelID }) {
            return m
        }
        if let cid = conversation.modelConfigID, let m = models.first(where: { $0.id == cid }) {
            return m
        }
        return models.first
    }

    private var activeRAGDocuments: [KnowledgeDocument] {
        knowledgeDocuments.filter { $0.resolvedLibraryFolderName == selectedRAGLibraryFolder }
    }

    private var modelCapabilities: ModelCapabilities {
        activeModel?.capabilities ?? ModelCapabilities(
            supportsImageAnalysis: false,
            supportsPDFAnalysis: false,
            supportsDocumentRAG: false,
            imageAnalysisMode: .visionOCR,
            pdfAnalysisMode: .pdfKitExtraction,
            supportsMarkdownResponses: true
        )
    }

    private var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        chatMainStack
            .navigationTitle(conversation.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { chatToolbar }
            .modifier(attachmentModifiers)
            .onAppear { applyInitialModelSelection() }
            .onChange(of: selectedModelID) { _, newValue in
                conversation.modelConfigID = newValue
                try? modelContext.save()
            }
            .onChange(of: photoPickerItems) { _, items in
                Task { await loadPhotoFromLibrary(items.first) }
            }
            .alert("Chat export", isPresented: $showExportResult) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exportResultMessage)
            }
    }

    private var chatMainStack: some View {
        VStack(spacing: 0) {
            if models.isEmpty {
                emptyModelsBanner
            }

            if chatEngine.isGenerating && (chatEngine.contextInfo.usedRAG || chatEngine.contextInfo.attachmentSummary != nil) {
                ContextBannerView(contextInfo: chatEngine.contextInfo, modelCapabilities: modelCapabilities)
            }

            messageScrollView

            if pendingAttachmentKind != nil, pendingAttachmentData != nil {
                attachmentPreview
            }

            composerBar
        }
    }

    private var messageScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    Text("Please consider that AI responses can sometimes be inaccurate.")
                        .font(.caption)
                        .italic()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 4)

                    ForEach(conversation.sortedMessages, id: \.id) { message in
                        MessageBubbleView(
                            message: message,
                            isStreaming: chatEngine.isGenerating
                                && message.role == .assistant
                                && conversation.sortedMessages.last?.id == message.id,
                            modelCapabilities: modelCapabilities
                        )
                    }
                }
                .padding()
            }
            .background(YouAITheme.subtleBackground)
            .onChange(of: conversation.messages.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: chatEngine.streamingText) { _, _ in
                scrollToBottom(proxy: proxy)
            }
        }
    }

    private var attachmentModifiers: ChatAttachmentModifiers {
        ChatAttachmentModifiers(
            showAttachmentOptions: $showAttachmentOptions,
            showPhotoLibrary: $showPhotoLibrary,
            showImageFileImporter: $showImageFileImporter,
            showPDFImporter: $showPDFImporter,
            showCamera: $showCamera,
            photoPickerItems: $photoPickerItems,
            supportsImages: modelCapabilities.supportsImageAnalysis,
            supportsPDF: modelCapabilities.supportsPDFAnalysis,
            isCameraAvailable: isCameraAvailable,
            onCameraImage: handleCameraImage,
            onImageFileImport: handleImageFileImport,
            onPDFImport: handlePDFImport
        )
    }

    private func applyInitialModelSelection() {
        if selectedModelID == nil {
            selectedModelID = conversation.modelConfigID ?? models.first?.id
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        if let last = conversation.sortedMessages.last {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    private var emptyModelsBanner: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("Add a GGUF model in Settings to start chatting.")
                .font(.subheadline)
            Spacer()
            Button("Settings", action: onOpenSettings)
                .font(.subheadline.weight(.semibold))
        }
        .padding()
        .background(Color.orange.opacity(0.12))
    }

    private var attachmentPreview: some View {
        HStack {
            Image(systemName: pendingAttachmentKind == .pdf ? "doc.fill" : "photo.fill")
                .foregroundStyle(YouAITheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(pendingAttachmentName ?? "Attachment")
                    .lineLimit(1)
                if let kind = pendingAttachmentKind {
                    Text(previewProcessingLabel(for: kind))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(action: clearAttachment) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(YouAITheme.surface)
    }

    private func previewProcessingLabel(for kind: AttachmentKind) -> String {
        switch kind {
        case .pdf:
            "Will analyze with \(modelCapabilities.pdfAnalysisMode.displayName)"
        case .image:
            "Will analyze with \(modelCapabilities.imageAnalysisMode.displayName)"
        }
    }

    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            Button {
                if canAttach { showAttachmentOptions = true }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(canAttach ? YouAITheme.accent : .secondary)
            }
            .disabled(!canAttach)

            TextField("Message", text: $inputText, axis: .vertical)
                .lineLimit(1...6)
                .padding(10)
                .background(YouAITheme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if chatEngine.isGenerating {
                Button(action: { chatEngine.stop() }) {
                    Image(systemName: "stop.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.red)
                }
            } else {
                Button(action: sendMessage) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(canSend ? YouAITheme.accent : .secondary)
                }
                .disabled(!canSend)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    @ToolbarContentBuilder
    private var chatToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: exportConversation) {
                Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("Export chat")
            .disabled(conversation.sortedMessages.isEmpty)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Model", selection: $selectedModelID) {
                    ForEach(models, id: \.id) { model in
                        Text(model.displayName).tag(Optional(model.id))
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "cpu")
                    Text(activeModel?.displayName ?? "No model")
                        .lineLimit(1)
                }
                .font(.subheadline)
            }
            .disabled(models.isEmpty)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
            }
        }
    }

    private var canAttach: Bool {
        activeModel != nil && (modelCapabilities.supportsImageAnalysis || modelCapabilities.supportsPDFAnalysis)
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && activeModel != nil
    }

    private func exportConversation() {
        let modelName = activeModel?.displayName ?? "Unknown model"
        do {
            let url = try ChatExportService.export(conversation: conversation, modelName: modelName)
            exportResultMessage = "Saved to Chat Exports as “\(url.lastPathComponent)”."
            showExportResult = true
        } catch {
            exportResultMessage = error.localizedDescription
            showExportResult = true
        }
    }

    private func sendMessage() {
        guard let model = activeModel else {
            onOpenSettings()
            return
        }
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        inputText = ""
        let kind = pendingAttachmentKind
        let data = pendingAttachmentData
        let name = pendingAttachmentName
        clearAttachment()

        Task {
            await chatEngine.send(
                conversation: conversation,
                model: model,
                userText: text,
                attachmentKind: kind,
                attachmentData: data,
                attachmentFileName: name,
                knowledgeDocuments: ragEnabled ? activeRAGDocuments : [],
                context: modelContext
            )
        }
    }

    private func clearAttachment() {
        pendingAttachmentKind = nil
        pendingAttachmentData = nil
        pendingAttachmentName = nil
        photoPickerItems = []
    }

    private func attachImageData(_ data: Data?, fileName: String) {
        guard let data, modelCapabilities.supportsImageAnalysis else { return }
        pendingAttachmentKind = .image
        pendingAttachmentData = data
        pendingAttachmentName = fileName
    }

    private func handleCameraImage(_ image: UIImage) {
        let data = image.jpegData(compressionQuality: 0.9) ?? image.pngData()
        attachImageData(data, fileName: "Camera Photo.jpg")
    }

    private func loadPhotoFromLibrary(_ item: PhotosPickerItem?) async {
        guard let item, modelCapabilities.supportsImageAnalysis else { return }

        if let picked = try? await item.loadTransferable(type: PickedImageData.self) {
            await MainActor.run {
                attachImageData(picked.data, fileName: "Photo.jpg")
                photoPickerItems = []
            }
            return
        }

        if let data = try? await item.loadTransferable(type: Data.self) {
            await MainActor.run {
                attachImageData(data, fileName: "Photo.jpg")
                photoPickerItems = []
            }
        }
    }

    private func handleImageFileImport(_ result: Result<[URL], Error>) {
        guard modelCapabilities.supportsImageAnalysis else { return }
        guard case .success(let urls) = result, let url = urls.first else { return }
        guard url.startAccessingSecurityScopedResource() else { return }
        defer { url.stopAccessingSecurityScopedResource() }
        if let data = try? Data(contentsOf: url) {
            attachImageData(data, fileName: url.lastPathComponent)
        }
    }

    private func handlePDFImport(_ result: Result<[URL], Error>) {
        guard modelCapabilities.supportsPDFAnalysis else { return }
        guard case .success(let urls) = result, let url = urls.first else { return }
        guard url.startAccessingSecurityScopedResource() else { return }
        defer { url.stopAccessingSecurityScopedResource() }
        if let data = try? Data(contentsOf: url) {
            pendingAttachmentKind = .pdf
            pendingAttachmentData = data
            pendingAttachmentName = url.lastPathComponent
        }
    }
}

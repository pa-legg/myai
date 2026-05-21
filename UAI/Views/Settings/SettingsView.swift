import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LLMModelConfiguration.addedAt, order: .reverse) private var models: [LLMModelConfiguration]

    @State private var showAddModel = false
    @State private var activeDownloadID: String?
    @State private var downloadPhase: RecommendedDownloadPhase?
    @State private var deviceMemory = DeviceMemoryService.currentSnapshot()
    @State private var catalogAccessValidated = false

    private var suggestedDownloads: [RecommendedModel] {
        _ = catalogAccessValidated
        return RecommendedModels.suggestedDownloads(snapshot: deviceMemory)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(YouAITheme.heroGradient)
                                .frame(width: 52, height: 52)
                            Image(systemName: "sparkles")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(YouAIBranding.name)
                                .font(.title3.weight(.semibold))
                            Text("Private on-device intelligence · \(LlamaBackendConfiguration.metalDescription)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Models") {
                    if models.isEmpty {
                        ContentUnavailableView(
                            "No Models",
                            systemImage: "cpu",
                            description: Text("Download from Hugging Face or import a GGUF file.")
                        )
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(models, id: \.id) { model in
                            NavigationLink {
                                ModelDetailSettingsView(model: model)
                            } label: {
                                ModelRowView(model: model)
                            }
                        }
                        .onDelete(perform: deleteModels)
                    }

                    Button {
                        showAddModel = true
                    } label: {
                        Label("Add Model", systemImage: "plus.circle.fill")
                    }
                }

                Section {
                    DeviceMemorySummaryView(snapshot: deviceMemory)
                } header: {
                    Text("Device compatibility")
                }

                Section {
                    Text("Suggested for this \(deviceMemory.physicalFormatted) device based on available RAM and recent Hugging Face GGUF releases.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)

                    ForEach(suggestedDownloads) { rec in
                        recommendedRow(rec)
                    }

                    NavigationLink {
                        ExploreModelsView(installedModels: models)
                    } label: {
                        Label("Explore more models", systemImage: "magnifyingglass")
                    }
                } header: {
                    Text("Download models")
                } footer: {
                    Text("Tap a model to download from Hugging Face. Open Explore to refresh the full list.")
                }

                Section {
                    NavigationLink {
                        KnowledgeBaseSettingsView()
                    } label: {
                        Label("Knowledge Base (RAG)", systemImage: "books.vertical.fill")
                    }
                } footer: {
                    Text("Organize reference documents into libraries (folders under RAG) and choose which library to use during chat.")
                }

                Section("Local File Storage") {
                    AppStorageFolderLink(folder: .models)
                    AppStorageFolderLink(folder: .rag)
                    AppStorageFolderLink(folder: .chatExports)
                }

                Section("Privacy") {
                    Label("All chats stored on device", systemImage: "lock.shield")
                    Label("Inference runs locally", systemImage: "iphone")
                }

                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("About", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showAddModel) {
                AddModelView()
            }
            .onAppear {
                deviceMemory = DeviceMemoryService.currentSnapshot()
            }
            .task {
                _ = await HuggingFaceModelCatalog.validateAccessibleModels()
                catalogAccessValidated = true
            }
            .refreshable {
                deviceMemory = DeviceMemoryService.currentSnapshot()
            }
        }
    }

    private func recommendedRow(_ rec: RecommendedModel) -> some View {
        RecommendedModelRowView(
            recommendation: rec,
            deviceMemory: deviceMemory,
            isDownloading: activeDownloadID == rec.id,
            phase: activeDownloadID == rec.id ? downloadPhase : nil,
            fileName: activeDownloadID == rec.id ? downloadPhase?.fileName : nil,
            isInstalled: models.contains { $0.huggingFaceRepoID == rec.repoID },
            onDownload: {
                ModelDownloadSupport.download(
                    rec,
                    installedModels: models,
                    modelContext: modelContext,
                    activeDownloadID: $activeDownloadID,
                    downloadPhase: $downloadPhase
                )
            }
        )
    }

    private func deleteModels(at offsets: IndexSet) {
        for index in offsets {
            let model = models[index]
            try? ModelFileManager.deleteFiles(for: model)
            modelContext.delete(model)
        }
        try? modelContext.save()
        LlamaInferenceService.shared.unload()
    }
}

struct ModelRowView: View {
    let model: LLMModelConfiguration

    private var capabilities: ModelCapabilities { model.capabilities }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.displayName)
                .font(.headline)
            HStack {
                Text(model.family.displayName)
                Text("•")
                Text(ModelFileManager.formattedSize(model.fileSizeBytes))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                CapabilityChip(text: "PDF", icon: "doc.text")
                CapabilityChip(text: "Image", icon: "photo")
                if ModelVisionSupport.hasVisionWeights(model) {
                    CapabilityChip(text: "Vision", icon: "eye")
                }
                CapabilityChip(text: "RAG", icon: "books.vertical")
            }
        }
        .padding(.vertical, 2)
    }
}

private struct CapabilityChip: View {
    let text: String
    let icon: String

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(YouAITheme.accent.opacity(0.12), in: Capsule())
            .foregroundStyle(YouAITheme.accent)
    }
}

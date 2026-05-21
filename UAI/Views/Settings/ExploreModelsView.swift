import SwiftUI
import SwiftData

struct ExploreModelsView: View {
    let installedModels: [LLMModelConfiguration]

    @Environment(\.modelContext) private var modelContext
    @State private var deviceMemory = DeviceMemoryService.currentSnapshot()
    @State private var exploreModels: [RecommendedModel] = HuggingFaceModelCatalog.exploreModels()
    @State private var isRefreshing = false
    @State private var errorMessage: String?
    @State private var activeDownloadID: String?
    @State private var downloadPhase: RecommendedDownloadPhase?
    @State private var searchText = ""

    private var filteredModels: [RecommendedModel] {
        let chatModels = exploreModels.filter(\.isChatModel)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return chatModels }
        return chatModels.filter {
            $0.marketingName.localizedCaseInsensitiveContains(query)
                || $0.repoID.localizedCaseInsensitiveContains(query)
                || $0.family.displayName.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        List {
            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            }

            Section {
                if let updated = HuggingFaceModelCatalog.lastUpdated {
                    LabeledContent("Last updated") {
                        Text(updated, style: .relative)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Lists curated models plus recent GGUF repositories from Hugging Face. Tap refresh to fetch the latest.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(filteredModels) { rec in
                    RecommendedModelRowView(
                        recommendation: rec,
                        deviceMemory: deviceMemory,
                        isDownloading: activeDownloadID == rec.id,
                        phase: activeDownloadID == rec.id ? downloadPhase : nil,
                        fileName: activeDownloadID == rec.id ? downloadPhase?.fileName : nil,
                        isInstalled: installedModels.contains { $0.huggingFaceRepoID == rec.repoID },
                        onDownload: { download(rec) }
                    )
                }
            } header: {
                Text("\(filteredModels.count) models")
            }
        }
        .navigationTitle("Explore models")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search models")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await refreshFromHuggingFace() }
                } label: {
                    if isRefreshing {
                        ProgressView()
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(isRefreshing)
            }
        }
        .refreshable {
            await refreshFromHuggingFace()
        }
        .task {
            deviceMemory = DeviceMemoryService.currentSnapshot()
            let validated = await HuggingFaceModelCatalog.validateAccessibleModels()
            if validated.count != exploreModels.count
                || Set(validated.map(\.repoID)) != Set(exploreModels.map(\.repoID)) {
                exploreModels = validated
            }
        }
    }

    private func refreshFromHuggingFace() async {
        isRefreshing = true
        errorMessage = nil
        defer { isRefreshing = false }

        do {
            exploreModels = try await HuggingFaceModelCatalog.refreshFromHuggingFace()
            deviceMemory = DeviceMemoryService.currentSnapshot()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func download(_ rec: RecommendedModel) {
        ModelDownloadSupport.download(
            rec,
            installedModels: installedModels,
            modelContext: modelContext,
            activeDownloadID: $activeDownloadID,
            downloadPhase: $downloadPhase
        )
    }
}

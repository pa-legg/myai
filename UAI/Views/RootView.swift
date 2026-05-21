import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ChatConversation.updatedAt, order: .reverse) private var conversations: [ChatConversation]
    @Query(sort: \LLMModelConfiguration.addedAt, order: .reverse) private var models: [LLMModelConfiguration]

    @State private var selectedConversationID: UUID?
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @State private var showSettings = false

    private var selectedConversation: ChatConversation? {
        guard let selectedConversationID else { return nil }
        return conversations.first { $0.id == selectedConversationID }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            ConversationSidebarView(
                conversations: conversations,
                selectedConversationID: $selectedConversationID,
                models: models,
                onNewChat: createConversation,
                onDelete: deleteConversation,
                onOpenSettings: { showSettings = true }
            )
        } detail: {
            if let conversation = selectedConversation {
                ChatView(
                    conversation: conversation,
                    models: models,
                    onOpenSettings: { showSettings = true }
                )
            } else {
                ContentUnavailableView {
                    Label(YouAIBranding.name, systemImage: "sparkles")
                } description: {
                    Text("Start a private on-device conversation. Your chats stay on this device.")
                } actions: {
                    Button("New Chat", action: createConversation)
                        .buttonStyle(.borderedProminent)
                        .tint(YouAITheme.accent)
                }
                .background(YouAITheme.subtleBackground)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onAppear {
            if selectedConversationID == nil, let first = conversations.first {
                selectedConversationID = first.id
            }
            seedDefaultModelsIfNeeded()
        }
        .task {
            AppFileStorage.migrateLegacyStorageIfNeeded(modelContext: modelContext)
            syncInstalledModelVisionMetadata()
        }
    }

    private func createConversation() {
        let modelID = models.first?.id
        let conversation = ChatConversation(modelConfigID: modelID)
        modelContext.insert(conversation)
        try? modelContext.save()
        selectedConversationID = conversation.id
    }

    private func deleteConversation(_ conversation: ChatConversation) {
        if selectedConversationID == conversation.id {
            selectedConversationID = nil
        }
        modelContext.delete(conversation)
        try? modelContext.save()
    }

    private func seedDefaultModelsIfNeeded() {
        // Models are added by the user via Settings; no bundled weights.
    }

    private func syncInstalledModelVisionMetadata() {
        for model in models {
            ModelVisionSupport.syncFromDisk(model)
            SystemPromptLibrary.syncModelSelection(model)
            ModelChatDefaults.syncChatFormatting(model)
        }
        try? modelContext.save()
    }
}

#Preview {
    RootView()
        .modelContainer(for: [
            ChatConversation.self,
            ChatMessage.self,
            LLMModelConfiguration.self,
            KnowledgeDocument.self,
            KnowledgeChunk.self
        ], inMemory: true)
}

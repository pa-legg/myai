import SwiftUI

struct ConversationSidebarView: View {
    let conversations: [ChatConversation]
    @Binding var selectedConversationID: UUID?
    let models: [LLMModelConfiguration]
    let onNewChat: () -> Void
    let onDelete: (ChatConversation) -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        List(selection: $selectedConversationID) {
            Section {
                Button(action: onNewChat) {
                    Label("New Chat", systemImage: "square.and.pencil")
                        .font(.headline)
                }
                .foregroundStyle(YouAITheme.accent)
            }

            Section("Conversations") {
                if conversations.isEmpty {
                    Text("No chats yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(conversations, id: \.id) { conversation in
                        Button {
                            selectedConversationID = conversation.id
                        } label: {
                            ConversationRow(conversation: conversation, models: models)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            selectedConversationID == conversation.id
                                ? YouAITheme.accent.opacity(0.12)
                                : Color.clear
                        )
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            onDelete(conversations[index])
                        }
                    }
                }
            }
        }
        .navigationTitle(YouAIBranding.name)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(YouAITheme.heroGradient)
                    Text(YouAIBranding.name)
                        .font(.headline.weight(.semibold))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                }
            }
        }
        .listStyle(.sidebar)
    }
}

private struct ConversationRow: View {
    let conversation: ChatConversation
    let models: [LLMModelConfiguration]

    private var modelName: String? {
        guard let id = conversation.modelConfigID else { return nil }
        return models.first { $0.id == id }?.displayName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(conversation.title)
                .font(.body.weight(.medium))
                .lineLimit(1)
            HStack {
                if let modelName {
                    Text(modelName)
                        .font(.caption)
                        .foregroundStyle(YouAITheme.accent)
                }
                Text(conversation.updatedAt, style: .relative)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

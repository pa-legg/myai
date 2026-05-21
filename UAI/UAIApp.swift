//
//  UAIApp.swift
//  UAI
//

import SwiftUI
import SwiftData

@main
struct UAIApp: App {
    init() {
        // Environment variables must be set before any llama/ggml backend initialization.
        LlamaBackendConfiguration.prepareBackend()
        AppFileStorage.prepareDirectories()
        Task {
            _ = await HuggingFaceModelCatalog.validateAccessibleModels()
        }
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            ChatConversation.self,
            ChatMessage.self,
            LLMModelConfiguration.self,
            KnowledgeDocument.self,
            KnowledgeChunk.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(sharedModelContainer)
    }
}

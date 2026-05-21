import SwiftUI
import SwiftData

struct ModelDetailSettingsView: View {
    @Bindable var model: LLMModelConfiguration
    @Environment(\.modelContext) private var modelContext

    private var capabilities: ModelCapabilities { model.capabilities }
    private var mmprojOnDisk: Bool { ModelVisionSupport.hasMMProjOnDisk(model) }
    private var visionReady: Bool { ModelVisionSupport.hasVisionWeights(model) }

    var body: some View {
        Form {
            Section("Model") {
                TextField("Display name", text: $model.displayName)
                LabeledContent("File", value: model.fileName)
                LabeledContent("Size", value: ModelFileManager.formattedSize(model.fileSizeBytes))
                if let repo = model.huggingFaceRepoID {
                    LabeledContent("Hugging Face", value: repo)
                }
            }

            Section("Capabilities") {
                LabeledContent("Images") {
                    Text(capabilities.imageAnalysisMode.displayName)
                }
                LabeledContent("PDFs") {
                    Text(capabilities.pdfAnalysisMode.displayName)
                }
                LabeledContent("Knowledge base (RAG)") {
                    Text(capabilities.supportsDocumentRAG ? "Supported" : "Not supported")
                }
                LabeledContent("Vision") {
                    visionStatusLabel
                }
            }

            if model.isMultimodal {
                Section("Vision projector (mmproj)") {
                    if let mmprojFileName = model.mmprojFileName, !mmprojFileName.isEmpty {
                        LabeledContent("File", value: mmprojFileName)
                        LabeledContent("On disk") {
                            if mmprojOnDisk {
                                Label("Present", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            } else {
                                Label("Missing", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                            }
                        }
                    } else {
                        Text("No mmproj file is configured. Re-download this model from Settings, or copy a matching mmproj GGUF into the model folder in Files.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    TextField("mmproj file name", text: Binding(
                        get: { model.mmprojFileName ?? "" },
                        set: { model.mmprojFileName = $0.isEmpty ? nil : $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    if let repo = model.huggingFaceRepoID, !mmprojOnDisk {
                        Button("Look for mmproj in repository") {
                            Task { await fetchMMProjFromRepo(repo) }
                        }
                    }
                }
            }

            SystemPromptSection(
                systemPrompt: $model.systemPrompt,
                templateID: Binding(
                    get: { model.systemPromptTemplateID },
                    set: { model.systemPromptTemplateID = $0 }
                )
            )

            Section("Inference") {
                Stepper("Context: \(model.contextLength)", value: $model.contextLength, in: 1024...32768, step: 1024)
                Toggle("Multimodal (vision)", isOn: $model.isMultimodal)
                    .onChange(of: model.isMultimodal) { _, enabled in
                        if enabled {
                            ModelVisionSupport.autofillMMProjIfNeeded(model)
                        }
                    }
                if visionReady {
                    Text("Vision weights are installed. Images use enhanced analysis; attach photos in chat to try vision models.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if model.isMultimodal {
                    Text("Enable vision by adding the matching mmproj GGUF to this model’s folder (downloaded automatically for vision models from Settings).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Turn on for Qwen-VL, LLaVA, and other vision-language GGUF models.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(model.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            ModelVisionSupport.syncFromDisk(model)
            SystemPromptLibrary.syncModelSelection(model)
            ModelChatDefaults.syncChatFormatting(model)
        }
        .onDisappear {
            ModelVisionSupport.syncFromDisk(model)
            try? modelContext.save()
        }
    }

    @ViewBuilder
    private var visionStatusLabel: some View {
        if visionReady {
            Label("On (mmproj installed)", systemImage: "eye.fill")
                .foregroundStyle(.green)
        } else if model.isMultimodal {
            Label("On (mmproj missing)", systemImage: "eye.slash")
                .foregroundStyle(.orange)
        } else {
            Text("Off")
                .foregroundStyle(.secondary)
        }
    }

    private func fetchMMProjFromRepo(_ repoID: String) async {
        do {
            let files = try await HuggingFaceService.shared.listGGUFFiles(repoID: repoID)
            guard let mmproj = HuggingFaceService.preferredMMProjFile(from: files) else { return }

            let folderName = model.relativePath
                .split(separator: "/")
                .first
                .map(String.init)
                ?? AppFileStorage.sanitizedFolderName(from: model.displayName, id: model.id)

            _ = try await HuggingFaceService.shared.download(
                repoID: repoID,
                filePath: mmproj.path,
                modelFolderName: folderName
            )
            model.mmprojFileName = (mmproj.path as NSString).lastPathComponent
            model.isMultimodal = true
            try? modelContext.save()
        } catch {
            // Silent failure; user can retry or use Files app.
        }
    }
}

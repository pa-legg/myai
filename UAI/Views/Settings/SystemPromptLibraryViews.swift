import SwiftUI

/// Picker + editor for assigning a library prompt to a model.
struct SystemPromptSection: View {
    @Binding var systemPrompt: String
    @Binding var templateID: String?

    @State private var showSaveSheet = false

    private var selectedTemplate: SystemPromptTemplate? {
        SystemPromptLibrary.template(for: templateID)
    }

    var body: some View {
        Section("System prompt") {
            NavigationLink {
                SystemPromptLibraryPickerView(
                    selectedTemplateID: $templateID,
                    systemPrompt: $systemPrompt
                )
            } label: {
                HStack {
                    Label("Prompt library", systemImage: "text.book.closed")
                    Spacer()
                    Text(selectedTemplate?.name ?? "Custom")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            TextEditor(text: $systemPrompt)
                .frame(minHeight: 120)
                .onChange(of: systemPrompt) { _, newValue in
                    reconcileTemplateID(for: newValue)
                }

            Button("Save current prompt to library…") {
                showSaveSheet = true
            }

            Text("Choose a preset or saved prompt, or edit the text below. Changes that no longer match a library entry are kept as a custom prompt.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .sheet(isPresented: $showSaveSheet) {
            SaveSystemPromptSheet(
                initialBody: systemPrompt,
                onSave: { template in
                    templateID = template.id
                    systemPrompt = template.body
                }
            )
        }
    }

    private func reconcileTemplateID(for body: String) {
        if let match = SystemPromptLibrary.template(matchingBody: body) {
            templateID = match.id
        } else if templateID != nil,
                  let selected = selectedTemplate,
                  selected.body.trimmingCharacters(in: .whitespacesAndNewlines)
                      != body.trimmingCharacters(in: .whitespacesAndNewlines) {
            templateID = nil
        }
    }
}

struct SystemPromptLibraryPickerView: View {
    @Binding var selectedTemplateID: String?
    @Binding var systemPrompt: String
    @Environment(\.dismiss) private var dismiss

    @State private var showSaveSheet = false

    private var customTemplates: [SystemPromptTemplate] {
        SystemPromptLibrary.customTemplates()
    }

    var body: some View {
        List {
            Section {
                ForEach(SystemPromptLibrary.builtIn) { template in
                    templateRow(template)
                }
            } header: {
                Text("Built-in")
            }

            if customTemplates.isEmpty {
                Section {
                    Text("No saved prompts yet. Save one from a model’s system prompt section.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Your library")
                }
            } else {
                Section {
                    ForEach(customTemplates) { template in
                        templateRow(template)
                    }
                    .onDelete(perform: deleteCustom)
                } header: {
                    Text("Your library")
                }
            }
        }
        .navigationTitle("Prompt library")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showSaveSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New prompt")
            }
        }
        .sheet(isPresented: $showSaveSheet) {
            SaveSystemPromptSheet(
                initialBody: systemPrompt,
                onSave: { template in
                    selectedTemplateID = template.id
                    systemPrompt = template.body
                }
            )
        }
    }

    private func templateRow(_ template: SystemPromptTemplate) -> some View {
        Button {
            selectedTemplateID = template.id
            systemPrompt = template.body
            dismiss()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(template.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(template.body)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                if selectedTemplateID == template.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(YouAITheme.accent)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private func deleteCustom(at offsets: IndexSet) {
        let templates = customTemplates
        for index in offsets {
            let id = templates[index].id
            if selectedTemplateID == id {
                selectedTemplateID = nil
            }
            SystemPromptLibrary.deleteCustom(id: id)
        }
    }
}

private struct SaveSystemPromptSheet: View {
    let initialBody: String
    let onSave: (SystemPromptTemplate) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var bodyText: String

    init(initialBody: String, onSave: @escaping (SystemPromptTemplate) -> Void) {
        self.initialBody = initialBody
        self.onSave = onSave
        _bodyText = State(initialValue: initialBody)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Research assistant", text: $name)
                }
                Section("Prompt") {
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 160)
                }
            }
            .navigationTitle("Save prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let template = SystemPromptLibrary.saveCustom(name: name, body: bodyText) {
                            onSave(template)
                            dismiss()
                        }
                    }
                    .disabled(
                        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }
}

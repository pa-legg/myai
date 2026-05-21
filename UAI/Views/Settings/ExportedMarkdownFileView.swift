import SwiftUI

/// Renders an on-disk chat export as plain text with navigation back to the folder list.
struct ExportedMarkdownFileView: View {
    let fileURL: URL
    let title: String

    @State private var content: String?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let loadError {
                ContentUnavailableView(
                    "Could not open file",
                    systemImage: "exclamationmark.triangle",
                    description: Text(loadError)
                )
            } else if let content {
                ScrollView {
                    Text(content)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            } else {
                ProgressView("Loading…")
            }
        }
        .background(YouAITheme.subtleBackground)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: fileURL) {
            await loadContent()
        }
    }

    private func loadContent() async {
        loadError = nil
        content = nil
        do {
            content = try String(contentsOf: fileURL, encoding: .utf8)
        } catch {
            loadError = error.localizedDescription
        }
    }
}

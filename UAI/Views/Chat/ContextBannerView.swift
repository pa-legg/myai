import SwiftUI

struct ContextBannerView: View {
    let contextInfo: GenerationContextInfo
    let modelCapabilities: ModelCapabilities

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if contextInfo.usedRAG {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("RAG active")
                            .font(.caption.weight(.semibold))
                        Text(ragDetail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "books.vertical.fill")
                }
                .foregroundStyle(YouAITheme.accentSecondary)
            }

            if let summary = contextInfo.attachmentSummary, let mode = contextInfo.attachmentMode {
                Label {
                    Text("\(summary) · \(mode.displayName)")
                        .font(.caption2)
                } icon: {
                    Image(systemName: mode == .pdfKitExtraction ? "doc.text.fill" : "photo.fill")
                }
                .foregroundStyle(YouAITheme.accent)
            } else if modelCapabilities.supportsImageAnalysis || modelCapabilities.supportsPDFAnalysis {
                Text("Attachments use \(modelCapabilities.imageAnalysisMode.displayName) & \(modelCapabilities.pdfAnalysisMode.displayName)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(YouAITheme.accent.opacity(0.08))
    }

    private var ragDetail: String {
        let names = contextInfo.ragDocumentTitles.joined(separator: ", ")
        let library = contextInfo.ragLibraryName.map { " · \($0)" } ?? ""
        if names.isEmpty {
            return "\(contextInfo.ragChunkCount) excerpt(s) from your reference library\(library)"
        }
        return "\(contextInfo.ragChunkCount) excerpt(s)\(library): \(names)"
    }
}

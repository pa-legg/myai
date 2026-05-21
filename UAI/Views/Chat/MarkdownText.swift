import SwiftUI
import UIKit

/// Renders assistant message body text with Markdown (bold, bullets, headings where supported).
struct MarkdownText: View {
    let content: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                paragraphView(paragraph)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var paragraphs: [String] {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n")
        let parts = normalized.components(separatedBy: "\n\n")
        if parts.count <= 1 {
            return normalized.isEmpty ? [] : [normalized]
        }
        return parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    @ViewBuilder
    private func paragraphView(_ paragraph: String) -> some View {
        if let attributed = makeAttributedMarkdown(from: MarkdownFormatting.preservingLineBreaks(paragraph)) {
            Text(attributed)
                .textSelection(.enabled)
        } else {
            Text(paragraph)
                .textSelection(.enabled)
        }
    }

    private func makeAttributedMarkdown(from source: String) -> AttributedString? {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return try? AttributedString(markdown: source, options: options)
    }
}

struct ReasoningText: View {
    let content: String

    var body: some View {
        Text(reasoningAttributedString)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var reasoningAttributedString: AttributedString {
        let baseSize = UIFont.preferredFont(forTextStyle: .footnote).pointSize
        let font = UIFont.italicSystemFont(ofSize: baseSize)
        var attributed = AttributedString(content)
        attributed.font = font
        attributed.foregroundColor = UIColor.secondaryLabel
        return attributed
    }
}

struct AssistantMessageContentView: View {
    let content: String
    var isStreaming: Bool = false
    var renderMarkdown: Bool = true

    private var parsed: ParsedAssistantResponse {
        AssistantResponseParser.parse(content)
    }

    private var streamingReasoningFallback: String? {
        guard isStreaming, !content.isEmpty else { return nil }
        let parsed = AssistantResponseParser.parse(content)
        if parsed.hasReasoning { return parsed.reasoning }
        if parsed.body.isEmpty { return content.trimmingCharacters(in: .whitespacesAndNewlines) }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if parsed.hasReasoning {
                ReasoningText(content: parsed.reasoning ?? "")
            } else if let fallback = streamingReasoningFallback {
                ReasoningText(content: fallback)
            }

            if parsed.body.isEmpty {
                if isStreaming && parsed.hasReasoning == false && streamingReasoningFallback != nil {
                    EmptyView()
                } else if isStreaming && content.isEmpty {
                    Text("…")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            } else if renderMarkdown {
                MarkdownText(content: parsed.body)
            } else {
                PlainFormattedText(content: parsed.body)
            }

            if isStreaming {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    private func stripLeadingAssistantEcho(from text: String) -> String {
        AssistantResponseParser.parse(text).reasoning
            ?? text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Plain text with preserved paragraph and line breaks (no Markdown).
struct PlainFormattedText: View {
    let content: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(paragraph.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.body)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var paragraphs: [ParagraphBlock] {
        content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { block in
                let lines = block
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                return ParagraphBlock(lines: lines)
            }
            .filter { !$0.lines.isEmpty }
    }

    private struct ParagraphBlock {
        let lines: [String]
    }
}

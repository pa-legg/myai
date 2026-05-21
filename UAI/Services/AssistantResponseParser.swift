import Foundation

struct ParsedAssistantResponse: Equatable {
    let reasoning: String?
    let body: String

    var hasReasoning: Bool {
        guard let reasoning else { return false }
        return !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum AssistantResponseParser {
    private static let thinkOpen = "<" + "think" + ">"
    private static let thinkClose = "<" + "/" + "think" + ">"
    private static let assistantTag = "<" + "|" + "assistant" + "|" + ">"
    private static let redactedEnd = "<" + "|" + "redacted_im_end" + "|" + ">"
    private static let imEnd = "<" + "|" + "im_end" + "|" + ">"
    private static let eotID = "<" + "|" + "eot_id" + "|" + ">"
    private static let endTurn = "<end_of_turn>"

    private static let answerDelimiters: [String] = {
        let redactedThinkingClose = "<" + "/" + "redacted_thinking" + ">"
        return [
            thinkClose,
            redactedEnd,
            redactedThinkingClose,
            imEnd,
            eotID,
            endTurn,
            "<|end|>"
        ]
    }()

    private static let stripTokens: [String] = {
        let user = "<" + "|" + "user" + "|" + ">"
        let system = "<" + "|" + "system" + "|" + ">"
        let imStart = "<" + "|" + "im_start" + "|" + ">"
        return [
            assistantTag, user, system, imStart, imEnd, redactedEnd, eotID, endTurn,
            "<|end|>", "<|endoftext|>", "<start_of_turn>", thinkOpen, thinkClose
        ] + answerDelimiters
    }()

    static func parse(_ raw: String) -> ParsedAssistantResponse {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = dropLeadingAssistantTag(from: text)

        guard !text.isEmpty else {
            return ParsedAssistantResponse(reasoning: nil, body: "")
        }

        var reasoningParts: [String] = []
        text = extractThinkBlocks(from: text, into: &reasoningParts)

        for delimiter in answerDelimiters {
            if let split = splitOnDelimiter(text, marker: delimiter) {
                if !split.before.isEmpty {
                    reasoningParts.append(split.before)
                }
                text = split.after
            }
        }

        if reasoningParts.isEmpty, let heuristic = splitHeuristicReasoning(from: text) {
            reasoningParts.append(heuristic.reasoning)
            text = heuristic.body
        }

        let reasoning = mergedReasoning(reasoningParts).map(stripControlTokens)
        let body = stripControlTokens(text).trimmingCharacters(in: .whitespacesAndNewlines)

        return ParsedAssistantResponse(reasoning: reasoning, body: body)
    }

    // MARK: - Private

    private static func dropLeadingAssistantTag(from text: String) -> String {
        var result = text
        while let range = result.range(of: assistantTag, options: [.caseInsensitive, .anchored]) {
            result = String(result[range.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    private static func stripControlTokens(_ text: String) -> String {
        var result = text
        for token in stripTokens {
            result = result.replacingOccurrences(of: token, with: "", options: .caseInsensitive)
        }
        return result
    }

    private static func extractThinkBlocks(from text: String, into reasoningParts: inout [String]) -> String {
        let openEscaped = NSRegularExpression.escapedPattern(for: thinkOpen)
        let closeEscaped = NSRegularExpression.escapedPattern(for: thinkClose)
        let pattern = "(?is)\(openEscaped)(.*?)(?:\(closeEscaped)|$)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }

        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: nsRange)
        guard !matches.isEmpty else { return text }

        var remaining = text
        for match in matches.reversed() {
            guard let fullRange = Range(match.range, in: text) else { continue }
            if match.numberOfRanges > 1, let captureRange = Range(match.range(at: 1), in: text) {
                let captured = String(text[captureRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !captured.isEmpty {
                    reasoningParts.append(captured)
                }
            }
            remaining.removeSubrange(fullRange)
        }

        return remaining.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func splitOnDelimiter(_ text: String, marker: String) -> (before: String, after: String)? {
        guard let range = text.range(of: marker, options: .caseInsensitive) else { return nil }

        let before = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        var after = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        after = after.trimmingCharacters(in: CharacterSet(charactersIn: "\n\r"))

        return (before: before, after: after)
    }

    /// When models emit plain-text reasoning before the formatted answer (no think tags).
    private static func splitHeuristicReasoning(from text: String) -> (reasoning: String, body: String)? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")

        if let split = splitOnMarkdownAnswerStart(normalized) {
            return split
        }

        let segments = normalized.components(separatedBy: "\n\n")
        if segments.count >= 2 {
            let first = segments[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let rest = segments.dropFirst().joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if first.count >= 24, !rest.isEmpty, looksLikeAnswerStart(rest) {
                return (reasoning: first, body: rest)
            }
        }

        let lines = normalized.components(separatedBy: "\n")
        if lines.count >= 2 {
            let firstLine = lines[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let rest = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if firstLine.count >= 24, !rest.isEmpty, looksLikeAnswerStart(rest) {
                return (reasoning: firstLine, body: rest)
            }
        }

        return nil
    }

    private static func splitOnMarkdownAnswerStart(_ text: String) -> (reasoning: String, body: String)? {
        guard let range = text.range(of: "**") else { return nil }
        let before = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let after = String(text[range.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard before.count >= 24, !after.isEmpty else { return nil }
        return (reasoning: before, body: after)
    }

    private static func looksLikeAnswerStart(_ text: String) -> Bool {
        let firstLine = text
            .split(whereSeparator: \.isNewline)
            .first
            .map { String($0).trimmingCharacters(in: .whitespaces) } ?? text.trimmingCharacters(in: .whitespaces)

        if firstLine.isEmpty { return false }
        if firstLine.hasPrefix("**") || firstLine.hasPrefix("#") { return true }
        if firstLine.hasPrefix("- ") || firstLine.hasPrefix("* ") || firstLine.hasPrefix("• ") { return true }
        if firstLine.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil { return true }

        let lower = firstLine.lowercased()
        let answerPrefixes = [
            "here ", "the answer", "in summary", "to summarize", "sure,", "certainly,", "yes,", "no,"
        ]
        return answerPrefixes.contains { lower.hasPrefix($0) }
    }

    private static func mergedReasoning(_ parts: [String]) -> String? {
        let merged = parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        return merged.isEmpty ? nil : merged
    }
}

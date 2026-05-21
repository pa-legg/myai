import Foundation

enum MarkdownFormatting {
    /// Markdown collapses single newlines; insert hard-break markers so prose keeps line structure.
    static func preservingLineBreaks(_ source: String) -> String {
        var inCodeFence = false
        var output: [String] = []

        for line in source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inCodeFence.toggle()
                output.append(line)
                continue
            }

            if inCodeFence || line.isEmpty || isBlockMarkdownLine(line) {
                output.append(line)
            } else {
                output.append(line + "  ")
            }
        }

        return output.joined(separator: "\n")
    }

    private static func isBlockMarkdownLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        if trimmed.hasPrefix("#") { return true }
        if trimmed.hasPrefix("> ") { return true }
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") { return true }
        if trimmed.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil { return true }
        if trimmed.hasPrefix("|") { return true }
        return false
    }
}

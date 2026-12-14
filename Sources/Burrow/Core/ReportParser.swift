import Foundation

/// Parses Mole's human-readable section output (clean, optimize, purge,
/// installer, uninstall previews) into sections, items and a summary.
///
///     ➤ Developer tools
///       → npm cache · 3 items, 101.0MB dry
///       ◎ Codex daemon · skipped (open-file check unavailable)
///     ======
///     Dry run complete - no changes made
///     Potential space: 2.97GB | Items: 200 | Categories: 4
struct Report {
    enum Kind { case action, ok, skipped, warning, info, detail }

    struct Item: Identifiable {
        let id = UUID()
        var kind: Kind
        var title: String
        var detail: String
        var children: [String] = []
        var bytes: Double {
            // Pull the first size-looking token out of the detail.
            guard let r = detail.range(of: #"[0-9.]+\s?(TB|GB|MB|KB|B)\b"#, options: .regularExpression) else { return 0 }
            return ByteFormat.parse(String(detail[r]).replacingOccurrences(of: " ", with: ""))
        }
    }

    struct Section: Identifiable {
        let id = UUID()
        var title: String
        var items: [Item] = []
        var totalBytes: Double { items.reduce(0) { $0 + $1.bytes } }
        var isEmpty: Bool { items.allSatisfy { $0.kind == .ok } }
    }

    var preamble: [String] = []
    var sections: [Section] = []
    var summary: [String] = []
    var detailListPath: String?

    static func parse(_ raw: String) -> Report {
        var r = Report()
        var inSummary = false
        var summaryRules = 0
        var lastItemIndent = 0
        let lines = raw.strippingANSI.components(separatedBy: .newlines)
        // Sectioned output (clean, optimize) keeps everything before the first
        // ➤ heading as preamble; flat output (purge) gets an implicit section.
        let sectioned = lines.contains {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix("➤") && !isPromptNoise(t)
        }
        for rawLine in lines {
            let line = rawLine.replacingOccurrences(of: "\r", with: "")
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || isPromptNoise(trimmed) { continue }
            if trimmed.allSatisfy({ $0 == "=" }) && trimmed.count > 10 {
                summaryRules += 1
                inSummary = summaryRules % 2 == 1
                continue
            }
            if inSummary || (summaryRules >= 2 && summaryRules % 2 == 0) {
                r.summary.append(trimmed)
                if let range = trimmed.range(of: "Detailed file list: ") {
                    r.detailListPath = (String(trimmed[range.upperBound...]) as NSString).expandingTildeInPath
                }
                continue
            }
            if trimmed.hasPrefix("➤") {
                r.sections.append(Section(title: trimmed.dropFirst().trimmingCharacters(in: .whitespaces)))
                lastItemIndent = 0
                continue
            }
            let indent = line.prefix(while: { $0 == " " }).count
            // "Files to be removed:" style headings (uninstall review).
            if indent == 0, trimmed.hasSuffix(":"), kind(for: trimmed.first) == nil, trimmed.count < 60, !r.sections.isEmpty || !r.preamble.isEmpty {
                r.sections.append(Section(title: String(trimmed.dropLast())))
                lastItemIndent = 0
                continue
            }
            trimmed = trimmed.replacingOccurrences(of: "[DRY RUN] ", with: "")
            if let kind = kind(for: trimmed.first) {
                if r.sections.isEmpty {
                    // Flat output (purge): keep notes in the preamble, results in one section.
                    guard !sectioned, kind == .ok || kind == .action else { r.preamble.append(trimmed); continue }
                    r.sections.append(Section(title: "Results"))
                }
                let body = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
                let (title, detail) = split(body)
                let s = r.sections.count - 1
                if indent > lastItemIndent, let parent = r.sections[s].items.indices.last,
                   isChildContext(r.sections[s].items[parent]) {
                    r.sections[s].items[parent].children.append(detail.isEmpty ? title : "\(title) · \(detail)")
                } else {
                    r.sections[s].items.append(Item(kind: kind, title: title, detail: detail))
                    lastItemIndent = indent
                }
            } else if r.sections.isEmpty {
                r.preamble.append(trimmed)
            } else if indent >= 4, !r.sections[r.sections.count - 1].items.isEmpty {
                let s = r.sections.count - 1
                r.sections[s].items[r.sections[s].items.count - 1].children.append(trimmed)
            } else {
                r.sections[r.sections.count - 1].items.append(Item(kind: .info, title: trimmed, detail: ""))
            }
        }
        return r
    }

    /// In the uninstall review an app line ("◎ Slack , 120MB") owns the
    /// indented "✓ path , size" lines under it.
    private static func isChildContext(_ parent: Item) -> Bool {
        parent.kind == .skipped && !parent.title.hasPrefix("/") && !parent.title.hasPrefix("~")
    }

    /// Splits "title · detail" or "title, 12.3MB" / "title , 12.3MB".
    private static func split(_ body: String) -> (String, String) {
        let parts = body.components(separatedBy: " · ")
        if parts.count > 1 { return (parts[0], parts.dropFirst().joined(separator: " · ")) }
        if let comma = body.range(of: ",", options: .backwards) {
            let tail = body[comma.upperBound...].trimmingCharacters(in: .whitespaces)
            if tail.range(of: #"^[0-9.]+\s?(TB|GB|MB|KB|B)$"#, options: .regularExpression) != nil {
                return (body[..<comma.lowerBound].trimmingCharacters(in: .whitespaces), tail)
            }
        }
        return (body, "")
    }

    private static func isPromptNoise(_ line: String) -> Bool {
        line.contains("DRY RUN MODE") || line.contains("[y/N]") || line.contains("Enter confirm") ||
            line == "D choose personal data" || line.hasPrefix("Dry Run Mode")
    }

    private static func kind(for c: Character?) -> Kind? {
        switch c {
        case "→": return .action
        case "✓": return .ok
        case "◎": return .skipped
        case "⚠", "!", "✗", "✘", "×": return .warning
        case "-", "•", "○", "●", "⊙": return .info
        default: return nil
        }
    }

    var actionableCount: Int { sections.reduce(0) { $0 + $1.items.filter { $0.kind == .action }.count } }
}

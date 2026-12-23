import Foundation

/// The parts of Markdown that chat answers use, as plain data. HTML is never interpreted.
indirect enum MarkdownBlock: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        var level: Int
        var marker: String
        var text: String
    }

    case heading(Int, String)
    case paragraph(String)
    case code(language: String, text: String)
    case list([Item])
    case quote([MarkdownBlock])
    case table(header: [String], rows: [[String]])
    case rule
}

enum Markdown {
    static func parse(_ source: String, depth: Int = 0) -> [MarkdownBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var index = 0

        func endParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                endParagraph()
                index += 1
            } else if let fence = fenceMark(trimmed) {
                endParagraph()
                let indent = line.prefix { $0 == " " }.count
                let language = trimmed.dropFirst(fence.count).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                // An unclosed fence runs to the end, which is what a half-streamed answer needs.
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.count >= fence.count, candidate.allSatisfy({ $0 == fence.first }) { break }
                    let removable = min(indent, lines[index].prefix { $0 == " " }.count)
                    code.append(String(lines[index].dropFirst(removable)))
                    index += 1
                }
                index += 1
                blocks.append(.code(language: String(language.prefix { !$0.isWhitespace }), text: code.joined(separator: "\n")))
            } else if let match = trimmed.wholeMatch(of: /(#{1,6})\s+(.*?)\s*#*/) {
                endParagraph()
                blocks.append(.heading(match.1.count, String(match.2)))
                index += 1
            } else if isRule(trimmed) {
                endParagraph()
                blocks.append(.rule)
                index += 1
            } else if trimmed.hasPrefix(">"), depth < 8 {
                endParagraph()
                var inner: [String] = []
                while index < lines.count {
                    let next = lines[index].trimmingCharacters(in: .whitespaces)
                    guard next.hasPrefix(">") else { break }
                    let content = next.dropFirst()
                    inner.append(String(content.first == " " ? content.dropFirst() : content))
                    index += 1
                }
                blocks.append(.quote(parse(inner.joined(separator: "\n"), depth: depth + 1)))
            } else if trimmed.contains("|"), index + 1 < lines.count, isTableDivider(lines[index + 1]) {
                endParagraph()
                let header = cells(trimmed)
                var rows: [[String]] = []
                index += 2
                while index < lines.count, lines[index].contains("|"), !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                    var row = Array(cells(lines[index]).prefix(header.count))
                    row += Array(repeating: "", count: header.count - row.count)
                    rows.append(row)
                    index += 1
                }
                blocks.append(.table(header: header, rows: rows))
            } else if listItem(line) != nil {
                endParagraph()
                var items: [MarkdownBlock.Item] = []
                var indents: [Int] = []
                while index < lines.count {
                    let text = lines[index]
                    if let (indent, item) = listItem(text) {
                        while let last = indents.last, indent < last { indents.removeLast() }
                        if indents.last.map({ indent > $0 }) ?? true { indents.append(indent) }
                        items.append(.init(level: min(indents.count - 1, 6), marker: item.marker, text: item.text))
                    } else {
                        let content = text.trimmingCharacters(in: .whitespaces)
                        if content.isEmpty {
                            // A blank line ends the list unless another item follows.
                            guard index + 1 < lines.count, listItem(lines[index + 1]) != nil else { break }
                        } else if text.first == " " || text.first == "\t", fenceMark(content) == nil {
                            items[items.count - 1].text += "\n" + content
                        } else { break }
                    }
                    index += 1
                }
                blocks.append(.list(items))
            } else {
                paragraph.append(trimmed)
                index += 1
            }
        }
        endParagraph()
        return blocks
    }

    /// Bold, italic, code and links. Only safe link types survive, and images become plain links.
    static func inline(_ source: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        var text = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
        for run in text.runs {
            if let image = run.imageURL {
                text[run.range].imageURL = nil
                text[run.range].link = isSafe(image) ? image : nil
            } else if let link = run.link, !isSafe(link) {
                text[run.range].link = nil
            }
        }
        return text
    }

    static func isSafe(_ url: URL) -> Bool { ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") }

    /// Whether the first letter belongs to a right-to-left script such as Hebrew or Arabic.
    static func isRightToLeft(_ text: String) -> Bool {
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            return (0x0590...0x08FF).contains(scalar.value) || (0xFB1D...0xFDFF).contains(scalar.value) || (0xFE70...0xFEFF).contains(scalar.value)
        }
        return false
    }

    /// The direction of a quote or table as a whole: that of its first text.
    static func isRightToLeft(_ blocks: [MarkdownBlock]) -> Bool {
        for block in blocks {
            switch block {
            case .heading(_, let text), .paragraph(let text): return isRightToLeft(text)
            case .list(let items): return isRightToLeft(items.first?.text ?? "")
            case .quote(let inner): return isRightToLeft(inner)
            case .table(let header, let rows): return isRightToLeft((header + rows.joined()).joined(separator: " "))
            case .code, .rule: continue
            }
        }
        return false
    }

    private static func fenceMark(_ line: String) -> String? {
        for mark in ["`", "~"] where line.hasPrefix(String(repeating: mark, count: 3)) {
            let run = String(line.prefix { String($0) == mark })
            // Inline code such as ```x``` on one line isn't a fence.
            return mark == "`" && line.dropFirst(run.count).contains("`") ? nil : run
        }
        return nil
    }

    private static func isRule(_ line: String) -> Bool {
        let marks = line.filter { !$0.isWhitespace }
        return marks.count >= 3 && Set(marks).count == 1 && "-*_".contains(marks.first!)
    }

    private static func isTableDivider(_ line: String) -> Bool {
        let parts = cells(line)
        return line.contains("|") && line.contains("-") && parts.allSatisfy { $0.wholeMatch(of: /:?-+:?/) != nil }
    }

    private static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|"), !text.hasSuffix("\\|") { text.removeLast() }
        return text.replacingOccurrences(of: "\\|", with: "\u{1}").components(separatedBy: "|")
            .map { $0.replacingOccurrences(of: "\u{1}", with: "|").trimmingCharacters(in: .whitespaces) }
    }

    private static func listItem(_ line: String) -> (indent: Int, item: (marker: String, text: String))? {
        guard let match = line.wholeMatch(of: /([ \t]*)([-*+]|\d{1,9}[.)])[ \t]+(.*)/) else { return nil }
        let indent = match.1.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        var text = String(match.3)
        var marker = "-*+".contains(match.2) ? "•" : String(match.2)
        for (box, symbol) in [("[ ] ", "☐"), ("[x] ", "☑"), ("[X] ", "☑")] where text.hasPrefix(box) {
            marker = symbol
            text = String(text.dropFirst(box.count))
        }
        return (indent, (marker, text))
    }
}

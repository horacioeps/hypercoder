import Foundation

/// Block-level Markdown, enough for Claude's answers: headings, lists, tables, code and rules.
enum MDBlock: Hashable {
    case heading(Int, String)
    case paragraph(String)
    case item(indent: Int, marker: String, text: String)
    case code(String)
    case table(header: [String], rows: [[String]])
    case quote(String)
    case rule
}

private let itemRE = try! NSRegularExpression(pattern: "^(\\s*)([-*+•]|\\d+[.)])\\s+(.*)$")

func parseMarkdown(_ source: String) -> [MDBlock] {
    let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    var blocks: [MDBlock] = []
    var para: [String] = []
    var i = 0

    func flushPara() {
        if !para.isEmpty { blocks.append(.paragraph(para.joined(separator: "\n"))); para = [] }
    }
    func cells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
    func isSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("|") && t.contains("-") && t.allSatisfy { "|-: ".contains($0) }
    }
    func itemMatch(_ line: String) -> NSTextCheckingResult? {
        itemRE.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
    }

    while i < lines.count {
        let line = lines[i]
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if trimmed.hasPrefix("```") {
            flushPara()
            var code: [String] = []
            i += 1
            while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                code.append(lines[i]); i += 1
            }
            blocks.append(.code(code.joined(separator: "\n")))
            i += 1
            continue
        }
        if trimmed.isEmpty { flushPara(); i += 1; continue }
        if trimmed.hasPrefix("#") {
            let level = trimmed.prefix { $0 == "#" }.count
            let rest = trimmed.dropFirst(level)
            if level <= 6, rest.hasPrefix(" ") {
                flushPara()
                blocks.append(.heading(level, rest.trimmingCharacters(in: .whitespaces)))
                i += 1; continue
            }
        }
        if trimmed.hasPrefix("|"), i + 1 < lines.count, isSeparator(lines[i + 1]) {
            flushPara()
            let header = cells(line)
            var rows: [[String]] = []
            i += 2
            while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                rows.append(cells(lines[i])); i += 1
            }
            blocks.append(.table(header: header, rows: rows))
            continue
        }
        if trimmed == "---" || trimmed == "***" || trimmed == "___" {
            flushPara(); blocks.append(.rule); i += 1; continue
        }
        if trimmed.hasPrefix(">") {
            flushPara()
            var q: [String] = []
            while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                q.append(String(lines[i].trimmingCharacters(in: .whitespaces).dropFirst()).trimmingCharacters(in: .whitespaces))
                i += 1
            }
            blocks.append(.quote(q.joined(separator: "\n")))
            continue
        }
        if let m = itemMatch(line) {
            flushPara()
            let ns = line as NSString
            let indent = ns.substring(with: m.range(at: 1)).count / 2
            var marker = ns.substring(with: m.range(at: 2))
            if "-*+•".contains(marker) { marker = "•" }
            var text = ns.substring(with: m.range(at: 3))
            i += 1
            // Indented lines without a marker that follow a list item belong to it.
            while i < lines.count {
                let next = lines[i]
                let nt = next.trimmingCharacters(in: .whitespaces)
                guard !nt.isEmpty, next.hasPrefix("  "), itemMatch(next) == nil,
                      !nt.hasPrefix("```"), !nt.hasPrefix("|") else { break }
                text += "\n" + nt
                i += 1
            }
            blocks.append(.item(indent: indent, marker: marker, text: text))
            continue
        }
        para.append(trimmed)
        i += 1
    }
    flushPara()
    return blocks
}

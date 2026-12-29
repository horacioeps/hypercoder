import SwiftUI
import AppKit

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

/// Text with bold, italics, links and `code` (with a background, as in Cursor).
@MainActor func inlineMarkdown(_ text: String, folder: String) -> AttributedString {
    let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    guard var s = try? AttributedString(markdown: text, options: opts) else { return addingLinks(AttributedString(text), folder: folder) }
    for run in s.runs where run.inlinePresentationIntent?.contains(.code) == true {
        s[run.range].backgroundColor = Color.primary.opacity(0.07)
        s[run.range].font = .system(size: fc(13) * 0.88, design: .monospaced)
    }
    return addingLinks(s, folder: folder)
}

struct MarkdownView: View {
    @Environment(\.linkFolder) private var folder
    @Environment(AppStore.self) private var store
    let blocks: [MDBlock]

    /// Body size: every gap is a proportion of it, so the rhythm holds at any zoom.
    private var em: CGFloat { fc(13) }
    /// Line height ≈ 1.5.
    private var lineGap: CGFloat { em * 0.34 }
    private var design: Font.Design { store.style.serif ? .serif : .default }

    init(_ text: String) { blocks = parseMarkdown(text) }
    init(blocks: [MDBlock]) { self.blocks = blocks }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in
                block(b).padding(.top, i == 0 ? 0 : (em * Self.gap(after: blocks[i - 1], before: b)).rounded())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Space between two blocks, in ems: clearly more than between lines, so paragraphs don't run together;
    /// list items stay close to each other, and a heading closer to its text than to what precedes it.
    static func gap(after a: MDBlock, before b: MDBlock) -> CGFloat {
        switch (a, b) {
        case (.heading, _): return 0.7
        case (_, .heading): return 1.9
        case (.rule, _), (_, .rule): return 1.5
        case (.item, .item): return 0.65
        case (.paragraph, .item): return 0.8
        default: return 1.15
        }
    }

    @ViewBuilder
    private func block(_ b: MDBlock) -> some View {
        switch b {
        case .heading(let level, let text):
            Text(inlineMarkdown(text, folder: folder))
                .font(.system(size: em * (level == 1 ? 1.45 : level == 2 ? 1.25 : 1.1), weight: .semibold, design: design))
                .lineSpacing(em * 0.15)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let text):
            Text(inlineMarkdown(text, folder: folder)).lineSpacing(lineGap)
                .fixedSize(horizontal: false, vertical: true)
        case .item(let indent, let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: em * 0.55) {
                Text(marker).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: em * 1.1, alignment: .trailing)
                Text(inlineMarkdown(text, folder: folder)).lineSpacing(lineGap)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(indent) * em * 1.6)
        case .code(let code):
            Text(addingLinks(AttributedString(code), folder: folder)).font(.system(size: em * 0.86, design: .monospaced)).lineSpacing(em * 0.25)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, em).padding(.vertical, em * 0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: rad(8), style: .continuous).fill(Color.primary.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: rad(8), style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        case .table(let header, let rows):
            TableBlock(header: header, rows: rows)
        case .quote(let text):
            Text(inlineMarkdown(text, folder: folder)).foregroundStyle(Color.primary.opacity(0.72)).lineSpacing(lineGap)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, em * 1.1).padding(.vertical, em * 0.15)
                .overlay(alignment: .leading) { Capsule().fill(Color.primary.opacity(0.18)).frame(width: 3) }
        case .rule:
            Divider()
        }
    }
}

/// Splits the width between columns according to their text length, like Cursor's tables.
struct ColumnsLayout: Layout {
    let weights: [CGFloat]

    private func widths(_ total: CGFloat) -> [CGFloat] {
        let sum = weights.reduce(0, +)
        return weights.map { total * $0 / max(sum, 1) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? 600
        let w = widths(total)
        var h: CGFloat = 0
        for (i, sv) in subviews.enumerated() where i < w.count {
            h = max(h, sv.sizeThatFits(ProposedViewSize(width: w[i], height: nil)).height)
        }
        return CGSize(width: total, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = widths(bounds.width)
        var x = bounds.minX
        for (i, sv) in subviews.enumerated() where i < w.count {
            sv.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: w[i], height: bounds.height))
            x += w[i]
        }
    }
}

struct TableBlock: View {
    @Environment(\.linkFolder) private var folder
    let header: [String]
    let rows: [[String]]

    var body: some View {
        let cols = max(header.count, rows.map(\.count).max() ?? 0)
        let weights: [CGFloat] = (0..<cols).map { c in
            let longest = ([header] + rows).map { c < $0.count ? $0[c].count : 0 }.max() ?? 0
            return CGFloat(min(max(longest, 4), 60) + 4)
        }
        VStack(spacing: sp(0)) {
            ColumnsLayout(weights: weights) {
                ForEach(0..<cols, id: \.self) { c in cell(c < header.count ? header[c] : "", bold: true) }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                Divider().opacity(0.6)
                ColumnsLayout(weights: weights) {
                    ForEach(0..<cols, id: \.self) { c in cell(c < r.count ? r[c] : "", bold: false) }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: rad(8)).stroke(Color.primary.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: rad(8)))
        // A table with little text doesn't stretch across the whole window.
        .frame(maxWidth: weights.reduce(0, +) * fc(12.5) * 0.7, alignment: .leading)
    }

    private func cell(_ text: String, bold: Bool) -> some View {
        Text(inlineMarkdown(text, folder: folder))
            .font(.system(size: fc(12.5), weight: bold ? .semibold : .regular))
            .lineSpacing(3)
            .padding(.horizontal, sp(12)).padding(.vertical, sp(8))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Surface the conversations are read on: the same as the terminal's card.
let readingSurface = Color(nsColor: NSColor(name: nil) { a in
    a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? terminalCardDark : terminalCardLight
})

/// A preview message, styled like the Claude Code panel in Cursor.
struct PreviewItemView: View {
    @Environment(\.linkFolder) private var folder
    @Environment(AppStore.self) private var store
    let item: PreviewMessage
    /// If set, your messages get "Fork from here" in their context menu.
    var onFork: ((String) -> Void)? = nil
    /// Whether to show when the answer ended (not while Claude is still writing it).
    var showsTime = true
    @State private var expanded = false

    var body: some View {
        switch item.kind {
        case .user:
            let (mine, answers) = ConsensusText.split(item.text)
            let long = mine.count > 600
            // A band across the conversation, as in the terminal.
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: "❯").font(.system(size: fc(13), weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: ChatLayout.gutter)
                VStack(alignment: .leading, spacing: sp(4)) {
                    Text(inlineMarkdown(long && !expanded ? String(mine.prefix(600)) + "…" : mine, folder: folder))
                        .font(.system(size: fc(13))).lineSpacing(fc(13) * 0.28)
                        .textSelection(.enabled)
                    if long {
                        Button(expanded ? "Show less" : "Show all") { expanded.toggle() }
                            .buttonStyle(.link).font(.system(size: fc(11)))
                    }
                    if !answers.isEmpty { ConsensusAnswers(answers: answers) }
                }
                Spacer(minLength: ChatLayout.gutter)
            }
            .padding(.vertical, fc(13) * 0.7)
            .background(RoundedRectangle(cornerRadius: rad(8), style: .continuous).fill(Color.primary.opacity(0.065)))
            .padding(.horizontal, -ChatLayout.gutter)
            .padding(.top, fc(13) * 0.7)
            .contextMenu {
                if let onFork, let u = item.uuid {
                    Button("Fork from Here") { onFork(u) }
                }
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.text, forType: .string)
                }
            }
        case .assistant:
            VStack(alignment: .leading, spacing: fc(13) * 0.9) {
                MarkdownView(blocks: item.blocks)
                    .font(.system(size: fc(13), design: store.style.serif ? .serif : .default))
                    .textSelection(.enabled)
                if showsTime, let at = item.finished {
                    Text(verbatim: "✓ " + finishedText(at)).font(.system(size: fc(11))).foregroundStyle(.tertiary)
                        .help("When this answer ended")
                }
            }
        case .tools:
            HStack(spacing: sp(7)) {
                Circle().fill(Color.green).frame(width: 6, height: 6)
                Text(item.text).font(.system(size: fc(12.5))).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.system(size: fc(9), weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, sp(2))
        }
    }
}

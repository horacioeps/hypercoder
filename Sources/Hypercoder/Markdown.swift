import SwiftUI
import AppKit

/// Markdown por bloques, suficiente para las respuestas de Claude: títulos, listas, tablas, código y separadores.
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
            // Las líneas sangradas sin marcador que siguen a un punto son parte de él.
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

/// Texto con negritas, cursivas, enlaces y `código` (con fondo, como en Cursor).
@MainActor func inlineMarkdown(_ text: String) -> AttributedString {
    let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    guard var s = try? AttributedString(markdown: text, options: opts) else { return AttributedString(text) }
    for run in s.runs where run.inlinePresentationIntent?.contains(.code) == true {
        s[run.range].backgroundColor = Color.primary.opacity(0.09)
        s[run.range].font = .system(size: fc(12), design: .monospaced)
    }
    return s
}

struct MarkdownView: View {
    @Environment(AppStore.self) private var store
    let blocks: [MDBlock]
    /// Espacio extra entre líneas: con «Lectura del chat», interlineado ≈ 1,45.
    private var lineGap: CGFloat { store.style.lectura ? fc(13) * 0.3 : 4.5 }

    init(_ text: String) { blocks = parseMarkdown(text) }
    init(blocks: [MDBlock]) { self.blocks = blocks }

    var body: some View {
        VStack(alignment: .leading, spacing: sp(12)) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                block(b)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func block(_ b: MDBlock) -> some View {
        switch b {
        case .heading(let level, let text):
            Text(inlineMarkdown(text))
                .font(.system(size: fc(level == 1 ? 19 : level == 2 ? 16.5 : 14.5), weight: .semibold))
                .padding(.top, sp(6))
        case .paragraph(let text):
            Text(inlineMarkdown(text)).lineSpacing(lineGap)
        case .item(let indent, let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: sp(7)) {
                Text(marker).foregroundStyle(.secondary).frame(minWidth: 12, alignment: .trailing)
                Text(inlineMarkdown(text)).lineSpacing(lineGap)
            }
            .padding(.leading, CGFloat(indent) * 18 + 4)
        case .code(let code):
            Text(code).font(.system(size: fc(12), design: .monospaced)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(sp(12))
                .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: rad(6)).fill(Color.primary.opacity(0.06)))
        case .table(let header, let rows):
            TableBlock(header: header, rows: rows)
        case .quote(let text):
            Text(inlineMarkdown(text)).foregroundStyle(.secondary)
                .padding(.leading, sp(12))
                .overlay(alignment: .leading) { Rectangle().fill(Color.secondary.opacity(0.4)).frame(width: 3) }
        case .rule:
            Divider().padding(.vertical, sp(4))
        }
    }
}

/// Reparte el ancho entre columnas según lo largo de su texto, como las tablas de Cursor.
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
    }

    private func cell(_ text: String, bold: Bool) -> some View {
        Text(inlineMarkdown(text))
            .font(.system(size: fc(12.5), weight: bold ? .semibold : .regular))
            .lineSpacing(3)
            .padding(.horizontal, sp(12)).padding(.vertical, sp(8))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Un mensaje de la vista previa, con el aspecto del panel de Claude Code en Cursor.
struct PreviewItemView: View {
    @Environment(AppStore.self) private var store
    let item: PreviewMessage
    /// Si se da, los mensajes tuyos llevan «Hacer fork desde aquí» en el clic derecho.
    var onFork: ((String) -> Void)? = nil
    @State private var expanded = false

    var body: some View {
        switch item.kind {
        case .user:
            let long = item.text.count > 600
            HStack {
                Spacer(minLength: 80)
                VStack(alignment: .trailing, spacing: sp(4)) {
                    Text(inlineMarkdown(long && !expanded ? String(item.text.prefix(600)) + "…" : item.text))
                        .font(.system(size: fc(13))).lineSpacing(4.5)
                        .textSelection(.enabled)
                    if long {
                        Button(expanded ? "Ver menos" : "Ver todo") { expanded.toggle() }
                            .buttonStyle(.link).font(.system(size: fc(11)))
                    }
                }
                .padding(.horizontal, sp(14)).padding(.vertical, sp(10))
                .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.primary.opacity(0.08)))
            }
            .padding(.vertical, sp(6))
            .contextMenu {
                if let onFork, let u = item.uuid {
                    Button("Hacer fork desde aquí") { onFork(u) }
                }
                Button("Copiar") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.text, forType: .string)
                }
            }
        case .assistant:
            MarkdownView(blocks: item.blocks)
                .font(.system(size: fc(13), design: store.style.serif ? .serif : .default))
                .textSelection(.enabled)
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

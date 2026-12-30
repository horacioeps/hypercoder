import SwiftUI

struct MessageView: View {
    let message: PhoneMessage
    @State private var expanded = false

    var body: some View {
        switch message.kind {
        case .user:
            let long = message.text.count > 600
            VStack(alignment: .leading, spacing: 4) {
                Text(long && !expanded ? String(message.text.prefix(600)) + "…" : message.text).textSelection(.enabled)
                if long { Button(expanded ? "Show less" : "Show all") { expanded.toggle() }.font(.footnote) }
                if message.unread == true { Text("Sent: the agent will read it as soon as it can.").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.07)))
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                MarkdownText(source: message.text).equatable()
                if let at = message.finished { Text("✓ \(at.formatted(date: Calendar.current.isDateInToday(at) ? .omitted : .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary) }
            }
            .contextMenu { Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text } }
        case .tools:
            VStack(alignment: .leading, spacing: 6) {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 6) { Text(message.text); Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.caption2) }.font(.footnote).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                if expanded {
                    ForEach(Array((message.tools ?? []).enumerated()), id: \.offset) { _, t in
                        (Text(t.name).bold() + Text("  " + t.what)).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
            }
        }
    }
}

struct MarkdownText: View, Equatable {
    let source: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(parseMarkdown(source).enumerated()), id: \.offset) { _, b in block(b) }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder private func block(_ b: MDBlock) -> some View {
        switch b {
        case .heading(let level, let t): Text(Self.inline(t)).font(level <= 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline).padding(.top, 4)
        case .paragraph(let t): Text(Self.inline(t))
        case .item(let indent, let marker, let t):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(marker).foregroundStyle(.secondary).monospacedDigit()
                Text(Self.inline(t))
            }
            .padding(.leading, CGFloat(indent) * 16)
        case .code(let t):
            ScrollView(.horizontal, showsIndicators: false) { Text(t).font(.footnote.monospaced()).fixedSize().padding(10) }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
        case .table(let header, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow { ForEach(Array(header.enumerated()), id: \.offset) { cell($0.element).bold() } }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(Array(rows.enumerated()), id: \.offset) { r in GridRow { ForEach(Array(r.element.enumerated()), id: \.offset) { cell($0.element) } } }
                }
                .font(.subheadline)
            }
        case .quote(let t): Text(Self.inline(t)).foregroundStyle(.secondary).padding(.leading, 12).overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 3) }
        case .rule: Divider()
        }
    }

    private func cell(_ t: String) -> some View { Text(Self.inline(t)).frame(maxWidth: 240, alignment: .leading) }

    /// Bold, italics, `code` and web links. Paths of files on the Mac can't be opened from here.
    static func inline(_ t: String) -> AttributedString {
        guard var s = try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(t) }
        for r in s.runs {
            if r.inlinePresentationIntent?.contains(.code) == true { s[r.range].backgroundColor = Color.primary.opacity(0.07) }
            if let l = r.link, !["http", "https"].contains(l.scheme?.lowercased() ?? "") { s[r.range].link = nil }
        }
        return s
    }
}

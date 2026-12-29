import SwiftUI
import AppKit

/// The manual, from `MANUAL.md` in Resources/<language>.lproj: chapters (##) with sections (###). Each title ends with
/// its name in braces, `### Chat or terminal {#chat-terminal}`; `.explains("chat-terminal")` leads to it. The first paragraph
/// of a section is also what the card over a button says.
struct ManualBook {
    struct Section: Identifiable, Equatable {
        let id: String
        let title: String
        let isChapter: Bool
        var text = ""
        var blocks: [MDBlock] = []

        /// The first paragraph.
        var summary: String {
            for case .paragraph(let t) in blocks { return t }
            return ""
        }
    }
    struct Chapter: Identifiable {
        var sections: [Section]
        var id: String { sections[0].id }
    }

    private(set) var title = ""
    private(set) var chapters: [Chapter] = []
    var sections: [Section] { chapters.flatMap(\.sections) }

    func section(_ id: String) -> Section? { sections.first { $0.id == id } }
    func chapter(of id: String) -> Chapter? { chapters.first { $0.sections.contains { $0.id == id } } }

    /// Sections with every word, accents and capitals aside.
    func search(_ query: String) -> [Section] {
        let words = query.split(separator: " ")
        guard !words.isEmpty else { return [] }
        return sections.filter { s in words.allSatisfy { s.title.localizedStandardContains($0) || s.text.localizedStandardContains($0) } }
    }

    static let shared = ManualBook(Bundle.main.url(forResource: "MANUAL", withExtension: "md")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")

    init(_ source: String) {
        var found: [Section] = []
        for line in source.components(separatedBy: "\n") {
            if line.hasPrefix("# ") { title = String(line.dropFirst(2)); continue }
            let level = line.hasPrefix("## ") ? 2 : line.hasPrefix("### ") ? 3 : 0
            if level > 0, line.hasSuffix("}"), let brace = line.range(of: " {#", options: .backwards) {
                found.append(Section(id: String(line[brace.upperBound...].dropLast()),
                                     title: String(line[..<brace.lowerBound].dropFirst(level + 1)), isChapter: level == 2))
            } else if !found.isEmpty {
                found[found.count - 1].text += line + "\n"
            }
        }
        for var s in found {
            s.blocks = parseMarkdown(s.text)
            if s.isChapter || chapters.isEmpty { chapters.append(Chapter(sections: [s])) } else { chapters[chapters.count - 1].sections.append(s) }
        }
    }
}

extension AppStore {
    /// Opens the manual at a section, or where you left it.
    func openManual(_ topic: String? = nil) {
        let book = ManualBook.shared
        guard let to = [topic, manualLast, book.sections.first?.id].compactMap({ $0 }).first(where: { book.section($0) != nil }) else { return }
        showPicker = false
        showTasks = false
        ReviewStore.shared.isShown = false
        Journal.shared.isShown = false
        ProjectCreator.shared.isShown = false
        if snoozeTarget != nil { closeSnoozePanel() }
        manualAt = to
        manualLast = to
    }

    func closeManual() {
        manualAt = nil
        keyboardToSession()
    }

    func zoomManual(_ step: Int) {
        let next = step == 0 ? 1 : manualScale + Double(step) * 0.1
        manualScale = min(Self.maxScale, max(Self.minScale, (next * 10).rounded() / 10))
    }

    /// ⌘+ and ⌘− change the text you are reading: the manual's while it is open.
    func zoomShown(_ step: Int) { if readsChangelog { zoomChangelog(step) } else if manualAt == nil { zoom(step) } else { zoomManual(step) } }
}

struct ManualMenuItem: View {
    var body: some View { Button("Hypercoder Manual") { AppStore.shared.openManual() } }
}

/// In the top bar: opens and closes the manual.
struct ManualButton: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Button { if store.manualAt == nil { store.openManual() } else { store.closeManual() } } label: {
            Image(systemName: "questionmark.circle").font(.system(size: fs(12)))
                .foregroundStyle(store.manualAt == nil ? Color.secondary : Color.accentColor)
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Hypercoder Manual").explains("help")
        .accessibilityLabel(Text("Hypercoder Manual"))
    }
}

/// The manual in the center, instead of the session: contents and search on the left, one chapter on the right.
struct ManualPane: View {
    @Environment(AppStore.self) private var store
    let at: String
    @State private var query = ""
    private var book: ManualBook { .shared }
    private var em: CGFloat { 14 * CGFloat(store.manualScale) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                contents.frame(width: 190 + 40 * CGFloat(store.manualScale))
                Divider()
                chapter
            }
        }
        .background(readingSurface)
        .environment(\.openURL, OpenURLAction { url in
            guard let to = url.fragment, url.scheme == nil else { return .systemAction }
            store.openManual(to)
            return .handled
        })
    }

    private var header: some View {
        HStack(spacing: sp(10)) {
            Image(systemName: "book").foregroundStyle(Color.accentColor)
            Text("Hypercoder Manual").font(.system(size: fs(14), weight: .bold)).lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: sp(2)) {
                Button { store.zoomManual(-1) } label: { Text(verbatim: "A").font(.system(size: 11, weight: .medium)).frame(width: 24, height: 22).contentShape(Rectangle()) }
                    .help("Smaller text (⌘-)").disabled(store.manualScale <= AppStore.minScale)
                Text(verbatim: "\(Int((store.manualScale * 100).rounded())) %").font(.system(size: 11).monospacedDigit()).frame(minWidth: 40)
                    .onTapGesture(count: 2) { store.zoomManual(0) }
                    .help("Double-click: actual size (⌘0)")
                Button { store.zoomManual(1) } label: { Text(verbatim: "A").font(.system(size: 16, weight: .medium)).frame(width: 24, height: 22).contentShape(Rectangle()) }
                    .help("Larger text (⌘+)").disabled(store.manualScale >= AppStore.maxScale)
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            Button { store.closeManual() } label: { Image(systemName: "xmark").font(.system(size: fs(11), weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction).help("Close the manual (Esc)")
                .accessibilityLabel(Text("Close the manual (Esc)"))
        }
        .padding(.horizontal, sp(16)).frame(height: PanelRows.top + PanelRows.title + PanelRows.boxInset + PanelRows.header)
    }

    // MARK: Contents

    private var contents: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Search the manual", text: $query).textFieldStyle(.roundedBorder).font(.system(size: em * 0.9))
                .onSubmit { if let f = book.search(query).first { store.openManual(f.id) } }
                .padding(sp(10))
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        if query.trimmingCharacters(in: .whitespaces).isEmpty {
                            let open = book.chapter(of: at)?.id
                            ForEach(book.chapters) { c in
                                entry(c.sections[0])
                                if c.id == open { ForEach(c.sections.dropFirst()) { entry($0) } }
                            }
                        } else {
                            let found = book.search(query)
                            if found.isEmpty { Text("Not in the manual").font(.system(size: em * 0.85)).foregroundStyle(.secondary).padding(sp(8)) }
                            ForEach(found) { entry($0) }
                        }
                    }
                    .padding(.horizontal, sp(8)).padding(.bottom, sp(12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear { proxy.scrollTo("contents-" + at) }
                .onChange(of: at) { proxy.scrollTo("contents-" + at) }
            }
        }
    }

    private func entry(_ s: ManualBook.Section) -> some View {
        Button { store.openManual(s.id) } label: {
            Text(verbatim: s.title).font(.system(size: em * 0.9, weight: s.isChapter ? .semibold : .regular))
                .foregroundStyle(s.isChapter || s.id == at ? Color.primary : Color.secondary)
                .multilineTextAlignment(.leading)
                .padding(.leading, s.isChapter ? sp(8) : sp(20)).padding(.trailing, sp(6)).padding(.vertical, sp(4))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: rad(5)).fill(s.id == at ? Color.accentColor.opacity(0.18) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id("contents-" + s.id)
        .accessibilityAddTraits(s.id == at ? .isSelected : [])
    }

    // MARK: Text

    private var chapter: some View {
        GeometryReader { g in ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: em * 0.75) {
                    if let c = book.chapter(of: at) {
                        ForEach(c.sections) { s in
                            Text(verbatim: s.title).font(.system(size: em * (s.isChapter ? 1.6 : 1.2), weight: .bold))
                                .padding(.top, s.isChapter ? 0 : em * 1.1)
                                .id(s.id)
                            ForEach(Array(s.blocks.enumerated()), id: \.offset) { ManualBlock(block: $1, em: em) }
                        }
                    } else {
                        Text("The manual is missing from this copy of the app.").font(.system(size: em))
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: em * 48, alignment: .leading)
                .padding(.horizontal, sp(28)).padding(.top, sp(20))
                .padding(.bottom, g.size.height * 0.85) // so the last section can reach the top too
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(book.chapter(of: at)?.id)
            .onAppear { go(proxy) }
            .onChange(of: at) { go(proxy) }
        } }
    }

    /// The chapter may have just changed: to the section once it is in place.
    private func go(_ proxy: ScrollViewProxy) { DispatchQueue.main.async { proxy.scrollTo(at, anchor: .top) } }
}

/// Markdown with a text size of its own, not the chat's.
private struct ManualBlock: View {
    let block: MDBlock
    let em: CGFloat

    static func rich(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    private func text(_ t: String, _ size: CGFloat = 1) -> some View {
        Text(Self.rich(t.replacingOccurrences(of: "\n", with: " "))).font(.system(size: em * size)).lineSpacing(em * 0.3)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        switch block {
        case .heading(_, let t): text(t).fontWeight(.semibold)
        case .paragraph(let t): text(t)
        case .item(let indent, let marker, let t):
            HStack(alignment: .firstTextBaseline, spacing: em * 0.5) {
                Text(verbatim: marker).font(.system(size: em)).foregroundStyle(.secondary).frame(minWidth: em, alignment: .trailing)
                text(t)
            }
            .padding(.leading, CGFloat(indent) * em * 1.5)
        case .code(let t):
            Text(verbatim: t).font(.system(size: em * 0.9, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
                .padding(em * 0.7).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: rad(6)).fill(Color.primary.opacity(0.05)))
        case .quote(let t):
            text(t).padding(.leading, em).overlay(alignment: .leading) { Capsule().fill(Color.accentColor.opacity(0.6)).frame(width: 3) }
        case .rule: Divider()
        case .table(let header, let rows):
            Grid(alignment: .topLeading, horizontalSpacing: em * 1.3, verticalSpacing: em * 0.5) {
                GridRow { ForEach(header.indices, id: \.self) { text(header[$0], 0.92).fontWeight(.semibold).foregroundStyle(.secondary) } }
                ForEach(rows.indices, id: \.self) { r in
                    Divider()
                    GridRow { ForEach(rows[r].indices, id: \.self) { text(rows[r][$0], 0.92) } }
                }
            }
            .padding(em * 0.8)
            .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.04)))
        }
    }
}

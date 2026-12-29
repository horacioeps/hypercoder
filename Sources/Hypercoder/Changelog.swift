import SwiftUI

/// What each version brought, from `CHANGELOG.md` in Resources/<language>.lproj.
struct Release: Identifiable, Equatable {
    let version: String
    let date: String
    var changes: [Change] = []
    var id: String { version }

    /// What changed, and the section of the manual it belongs to.
    struct Change: Hashable { let text: String, topic: String }

    /// `## 1.2.3 · 2026-12-25` and, below it, one `- ` line for each change, which ends with its section: `{#chat}`.
    static func parse(_ text: String) -> [Release] {
        var out: [Release] = []
        for line in text.split(separator: "\n") {
            if line.hasPrefix("## ") {
                let p = line.dropFirst(3).components(separatedBy: " · ")
                out.append(Release(version: p[0], date: p.count > 1 ? p[1] : ""))
            } else if line.hasPrefix("- "), !out.isEmpty {
                out[out.count - 1].changes.append(change(line.dropFirst(2)))
            }
        }
        return out
    }

    private static func change(_ line: Substring) -> Change {
        guard line.hasSuffix("}"), let b = line.range(of: " {#", options: .backwards) else { return Change(text: String(line), topic: "") }
        return Change(text: String(line[..<b.lowerBound]), topic: String(line[b.upperBound...].dropLast()))
    }

    /// Those with every word, in the text, the version or the name of the section, and of those topics (nil, all).
    static func find(_ query: String, topics: Set<String>?, in all: [Release], names: (String) -> String) -> [Release] {
        let words = query.split(separator: " ")
        return all.compactMap { r in
            var r = r
            r.changes = r.changes.filter { c in
                topics?.contains(c.topic) != false && words.allSatisfy { w in c.text.localizedStandardContains(w) || r.version.hasPrefix(w) || names(c.topic).localizedStandardContains(w) }
            }
            return r.changes.isEmpty ? nil : r
        }
    }

    static let all: [Release] = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(parse) ?? []

    var shownDate: String {
        guard let d = try? Date(date, strategy: .iso8601.year().month().day()) else { return date }
        var style = Date.FormatStyle(date: .long, time: .omitted).locale(Locale(identifier: AppLanguage.isSpanish ? "es_ES" : "en_GB"))
        style.timeZone = .gmt // the text has no time: read and written in the same zone, the day doesn't move
        return d.formatted(style)
    }
}

/// Window opened from the top bar, the version number and the Help menu.
struct ChangelogView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @AppStorage("changelogByTopic") private var byTopic = false
    @State private var query = ""
    /// Section of the manual whose changes are shown; a chapter includes its sections.
    @State private var topic: String?
    @State private var goTo: String?
    private var book: ManualBook { .shared }
    /// Its text has its own size, like the manual's.
    private func size(_ v: CGFloat) -> CGFloat { v * CGFloat(store.changelogScale) }

    private func name(_ topic: String) -> String { book.section(topic)?.title ?? "" }
    private var topics: Set<String>? {
        guard byTopic, let topic else { return nil }
        guard let c = book.chapter(of: topic), c.id == topic else { return [topic] }
        return Set(c.sections.map(\.id))
    }

    var body: some View {
        let found = Release.find(query, topics: topics, in: Release.all, names: name)
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text("What’s new").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { store.zoomChangelog(-1) } label: { Text(verbatim: "A").font(.system(size: 11, weight: .medium)).frame(width: 26, height: 24).contentShape(Rectangle()) }
                    .help("Smaller text (⌘-)").disabled(store.changelogScale <= AppStore.minScale)
                Text(verbatim: "\(Int((store.changelogScale * 100).rounded())) %").font(.system(size: 12).monospacedDigit()).frame(minWidth: 44)
                    .onTapGesture(count: 2) { store.zoomChangelog(0) }.help("Double-click: actual size (⌘0)")
                Button { store.zoomChangelog(1) } label: { Text(verbatim: "A").font(.system(size: 17, weight: .medium)).frame(width: 26, height: 24).contentShape(Rectangle()) }
                    .help("Larger text (⌘+)").disabled(store.changelogScale >= AppStore.maxScale)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20).padding(.vertical, 10)
            Divider()
            HStack(spacing: 0) {
                contents.frame(width: 170 + 60 * CGFloat(store.changelogScale))
                Divider()
                list(found)
            }
        }
        .frame(minWidth: 620, idealWidth: 960, minHeight: 360, idealHeight: 720)
    }

    // MARK: Contents

    private var contents: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search the changes", text: $query).textFieldStyle(.roundedBorder).font(.system(size: size(13)))
            Picker("", selection: $byTopic) { Text("Versions").tag(false); Text("Topics").tag(true) }.pickerStyle(.segmented).labelsHidden()
            // What the search leaves, whatever the topic chosen.
            let found = Release.find(query, topics: nil, in: Release.all, names: name)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    if byTopic {
                        let count = found.flatMap(\.changes).reduce(into: [String: Int]()) { $0[$1.topic, default: 0] += 1 }
                        entry(tr("Everything"), detail: count.values.reduce(0, +), chapter: true, on: topic == nil) { topic = nil }
                        ForEach(book.chapters) { c in
                            let n = c.sections.reduce(0) { $0 + (count[$1.id] ?? 0) }
                            if n > 0 {
                                entry(c.sections[0].title, detail: n, chapter: true, on: topic == c.id) { topic = c.id }
                                ForEach(c.sections.dropFirst()) { s in
                                    if let k = count[s.id] { entry(s.title, detail: k, chapter: false, on: topic == s.id) { topic = s.id } }
                                }
                            }
                        }
                    } else {
                        ForEach(found) { r in
                            // The day, over its versions.
                            if r.id == found.first(where: { $0.date == r.date })?.id {
                                Text(verbatim: r.shownDate).font(.system(size: size(12), weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 2)
                            }
                            entry(r.version, detail: nil, chapter: false, on: goTo == r.id, about: Release.plain(r.changes[0].text)) { goTo = nil; DispatchQueue.main.async { goTo = r.id } }
                        }
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .padding(.horizontal, 10).padding(.top, 12)
    }

    private func entry(_ title: String, detail: Int?, chapter: Bool, on: Bool, about: String? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.system(size: size(13), weight: chapter || about != nil ? .semibold : .regular))
                    if let about { Text(verbatim: about).font(.system(size: size(12))).foregroundStyle(.secondary).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let detail { Text(verbatim: "\(detail)").font(.system(size: size(11)).monospacedDigit()).foregroundStyle(.tertiary) }
            }
            .padding(.leading, chapter || about != nil ? 8 : 20).padding(.trailing, 6).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? Color.accentColor.opacity(0.18) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Changes

    private func list(_ found: [Release]) -> some View {
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return GeometryReader { g in ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: size(26)) {
                    if found.isEmpty { Text("No change says that").font(.system(size: size(15))).foregroundStyle(.secondary) }
                    ForEach(found) { r in
                        VStack(alignment: .leading, spacing: size(9)) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(verbatim: r.version).font(.system(size: size(17), weight: .semibold)).monospacedDigit()
                                Text(verbatim: r.shownDate).font(.system(size: size(13))).foregroundStyle(.secondary)
                                if r.version == current { Text("the one you use").font(.system(size: size(13), weight: .medium)).foregroundStyle(Color.accentColor) }
                            }
                            ForEach(r.changes, id: \.self) { c in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(verbatim: "•").foregroundStyle(.tertiary)
                                    VStack(alignment: .leading, spacing: size(2)) {
                                        Text(Release.styled(c.text, marking: query)).lineSpacing(size(3)).fixedSize(horizontal: false, vertical: true)
                                        if book.section(c.topic) != nil {
                                            Button { store.openManual(c.topic); openWindow(id: "main") } label: { Label(name(c.topic), systemImage: "book").font(.system(size: size(12))) }
                                                .buttonStyle(.plain).foregroundStyle(.secondary).help("Read it in the manual")
                                        }
                                    }
                                }
                                .font(.system(size: size(15)))
                            }
                        }
                        .id(r.id)
                    }
                }
                .textSelection(.enabled)
                .padding(24)
                .padding(.bottom, found.count > 1 ? g.size.height * 0.7 : 0) // so the last ones can reach the top too
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: goTo) { _, v in if let v { proxy.scrollTo(v, anchor: .top) } }
            .onChange(of: topic) { if let f = found.first { proxy.scrollTo(f.id, anchor: .top) } }
        } }
    }
}

extension Release {
    /// Paths and commands come between backticks.
    static func styled(_ s: String, marking query: String = "") -> AttributedString {
        var a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        for w in query.split(separator: " ") {
            var from = a.startIndex
            while from < a.endIndex, let r = a[from...].range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) {
                a[r].backgroundColor = Color.yellow.opacity(0.4)
                from = r.upperBound
            }
        }
        return a
    }
    static func plain(_ s: String) -> String { String(styled(s).characters) }
}

extension AppStore {
    func zoomChangelog(_ step: Int) {
        let next = step == 0 ? 1 : changelogScale + Double(step) * 0.1
        changelogScale = min(Self.maxScale, max(Self.minScale, (next * 10).rounded() / 10))
    }
    /// The window of the changes is the one in use.
    var readsChangelog: Bool { NSApp.keyWindow?.identifier?.rawValue.contains("novedades") == true }
}

struct ChangelogMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("What’s new") { openWindow(id: "novedades") } }
}

/// The version at the foot of the right panel; a click shows what each one brought.
struct VersionButton: View {
    @Environment(\.openWindow) private var openWindow
    let version: String
    var body: some View {
        Button { openWindow(id: "novedades") } label: {
            Text(verbatim: version).font(.system(size: fs(10))).foregroundStyle(.tertiary)
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, sp(14)).padding(.vertical, sp(6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("See what’s new in each version").explains("version")
    }
}

/// Next to «Workflows» and «Agentic Swarms», in the top bar.
struct ChangelogButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button { openWindow(id: "novedades") } label: {
            TopTab(icon: "list.bullet.clipboard", name: "Changelog")
        }
        .buttonStyle(.plain)
        .help("What each version of Hypercoder brought").explains("version")
    }
}

/// Looks like the buttons of the workflows, beside them.
struct TopTab: View {
    let icon: String
    let name: LocalizedStringKey
    var on = false
    @Environment(\.namesInBar) private var names
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: fs(10.5), weight: .semibold))
            if names { Text(name).font(.system(size: fs(11), weight: .semibold)) }
        }
        .padding(.horizontal, names ? 9 : 7).frame(height: 21)
        .background(RoundedRectangle(cornerRadius: rad(6)).fill(Color.accentColor.opacity(on ? 0.45 : 0.22)))
        .overlay(RoundedRectangle(cornerRadius: rad(6)).strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(name))
    }
}

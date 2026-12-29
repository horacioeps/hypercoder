import SwiftUI

/// What each version brought, from `CHANGELOG.md` in Resources/<language>.lproj.
struct Release: Identifiable, Equatable {
    let version: String
    let date: String
    var changes: [String] = []
    var id: String { version }

    /// `## 1.2.3 · 2026-12-25` and, below it, one `- ` line for each change.
    static func parse(_ text: String) -> [Release] {
        var out: [Release] = []
        for line in text.split(separator: "\n") {
            if line.hasPrefix("## ") {
                let p = line.dropFirst(3).components(separatedBy: " · ")
                out.append(Release(version: p[0], date: p.count > 1 ? p[1] : ""))
            } else if line.hasPrefix("- "), !out.isEmpty {
                out[out.count - 1].changes.append(String(line.dropFirst(2)))
            }
        }
        return out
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
    /// Its text has its own size, like the manual's.
    private func size(_ v: CGFloat) -> CGFloat { v * CGFloat(store.changelogScale) }

    var body: some View {
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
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
            .padding(.horizontal, 28).padding(.vertical, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: size(26)) {
                    ForEach(Release.all) { r in
                        VStack(alignment: .leading, spacing: size(9)) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(verbatim: r.version).font(.system(size: size(17), weight: .semibold)).monospacedDigit()
                                Text(verbatim: r.shownDate).font(.system(size: size(13))).foregroundStyle(.secondary)
                                if r.version == current { Text("the one you use").font(.system(size: size(13), weight: .medium)).foregroundStyle(Color.accentColor) }
                            }
                            ForEach(r.changes, id: \.self) { c in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(verbatim: "•").foregroundStyle(.tertiary)
                                    Text(Release.styled(c)).lineSpacing(size(3)).fixedSize(horizontal: false, vertical: true)
                                }
                                .font(.system(size: size(15)))
                            }
                        }
                    }
                }
                .textSelection(.enabled)
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 420, idealWidth: 720, minHeight: 320, idealHeight: 720)
    }
}

extension Release {
    /// Paths and commands come between backticks.
    static func styled(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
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
            HStack(spacing: 5) {
                Image(systemName: "list.bullet.clipboard").font(.system(size: fs(10.5), weight: .semibold))
                Text("Changelog").font(.system(size: fs(11), weight: .semibold))
            }
            .padding(.horizontal, 9).frame(height: 21)
            .background(RoundedRectangle(cornerRadius: rad(6)).fill(Color.accentColor.opacity(0.22)))
            .overlay(RoundedRectangle(cornerRadius: rad(6)).strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("What each version of Hypercoder brought").explains("version")
    }
}

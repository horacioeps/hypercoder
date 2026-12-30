import AppKit
import SwiftUI
import SwiftTerm

/// Something clickable in an answer: a web address or a file that exists.
enum LinkTarget: Equatable {
    case url(URL)
    case file(String)
    /// A file or folder of another machine: a click brings it here.
    case remote(RemoteFiles.Entry)

    /// Schemes a click may open; the text comes from a model, so anything else is ignored.
    private static let schemes: Set<String> = ["http", "https", "mailto", "obsidian", "vscode", "cursor", "hypercoder", "faena"]

    /// Target written explicitly in a link: address, file:// or a path, absolute or relative to `folder`.
    static func resolve(_ text: String, folder: String, home: String = Paths.home.path, exists: (String) -> Bool = LinkFinder.fileExists) -> LinkTarget? {
        if text.hasPrefix("file://") {
            guard let path = URL(string: text)?.path, exists(path) else { return nil }
            return .file(path)
        }
        if let u = URL(string: text), let s = u.scheme?.lowercased(), schemes.contains(s) { return .url(u) }
        let raw = text.removingPercentEncoding ?? text
        for p in [raw, raw.replacingOccurrences(of: "(:\\d+){1,2}$|#L\\d+.*$", with: "", options: .regularExpression)] {
            let path = LinkFinder.absolute(p, folder: folder, home: home)
            if !p.isEmpty, exists(path) { return .file(path) }
        }
        return nil
    }

    /// Testing only: receives the target instead of opening it.
    @MainActor static var intercept: ((LinkTarget) -> Void)?

    @MainActor func open() {
        if let i = Self.intercept { i(self); return }
        switch self {
        case .url(let u): NSWorkspace.shared.open(u)
        case .remote: break // the terminal it is in knows the machine
        case .file(let path):
            let u = URL(fileURLWithPath: path)
            // Opening a program or a script would run it: those are only shown in the Finder.
            if Self.wouldRun(path) { NSWorkspace.shared.activateFileViewerSelecting([u]) } else { NSWorkspace.shared.open(u) }
        }
    }

    static func wouldRun(_ path: String) -> Bool {
        var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &dir) else { return false }
        let ext = (path as NSString).pathExtension.lowercased()
        if ["app", "command", "tool", "terminal", "workflow", "action", "scpt", "applescript", "pkg", "mpkg", "dmg", "jar", "sh", "zsh", "bash",
            "webloc", "inetloc", "fileloc", "url", "mobileconfig", "prefpane"].contains(ext) { return true }
        return !dir.boolValue && FileManager.default.isExecutableFile(atPath: path)
    }
}

/// Finds addresses and existing files in plain text.
enum LinkFinder {
    /// Line break added by the terminal: it may stand for a space or for nothing.
    static let softBreak: Character = "\u{2028}"
    /// Same, on a row filled to its last column: a long address goes on in the next row.
    static let fullBreak: Character = "\u{2029}"

    struct Found: Equatable {
        let range: Range<Int>
        let target: LinkTarget
    }

    static func fileExists(_ path: String) -> Bool {
        // Looking inside these may try to mount a network disk.
        for p in ["/net/", "/home/", "/Network/"] where path.hasPrefix(p) { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    static func absolute(_ path: String, folder: String, home: String = Paths.home.path) -> String {
        if path.hasPrefix("/") { return path }
        if path.hasPrefix("~/") { return home + path.dropFirst(1) }
        return folder + "/" + path
    }

    private static let openers = Set<Character>("\"'`(<[{«“‘:=,;|*→>")
    private static let closers = Set<Character>("\"'`)<>]}»”’:,;.|*!?…")

    static func isBreak(_ c: Character) -> Bool { c == softBreak || c == fullBreak }
    private static func isSpace(_ c: Character) -> Bool { c.isWhitespace || isBreak(c) }

    /// Every path that could be written there, for when asking about them one by one would take too long.
    static func candidates(in text: [Character], folder: String, home: String) -> Set<String> {
        var out: Set<String> = []
        for i in text.indices where !isSpace(text[i]) && (i == 0 || isSpace(text[i - 1]) || openers.contains(text[i - 1])) {
            guard out.count < 4000, url(in: text, at: i) == nil else { continue }
            _ = file(in: text, at: i, folder: folder, home: home, budget: 3000, all: true) { out.insert($0); return true }
        }
        return out
    }

    static func links(in text: [Character], folder: String, home: String = Paths.home.path, exists: (String) -> Bool = fileExists) -> [Found] {
        var out: [Found] = []
        var i = 0
        while i < text.count {
            guard !isSpace(text[i]), i == 0 || isSpace(text[i - 1]) || openers.contains(text[i - 1]) else { i += 1; continue }
            if let f = url(in: text, at: i) ?? file(in: text, at: i, folder: folder, home: home, exists: exists) {
                out.append(f)
                i = f.range.upperBound
            } else {
                i += 1
            }
        }
        return out
    }

    private static func starts(_ text: [Character], _ i: Int, _ prefix: String) -> Bool {
        i + prefix.count <= text.count && zip(text[i...], prefix).allSatisfy { $0 == $1 }
    }

    private static func url(in text: [Character], at start: Int) -> Found? {
        guard starts(text, start, "https://") || starts(text, start, "http://") else { return nil }
        var s: [Character] = []
        var ends: [Int] = [] // position after each character of `s`
        var i = start
        while i < text.count {
            let c = text[i]
            if isBreak(c) {
                guard c == fullBreak || s.last == "-" else { break }
            } else if c.isWhitespace || "\"`<>«»“”|".contains(c) {
                break
            } else {
                s.append(c); ends.append(i + 1)
            }
            i += 1
        }
        while let l = s.last {
            let unbalanced = (l == ")" && !s.contains("(")) || (l == "]" && !s.contains("["))
            guard ".,;:!?'*_…’".contains(l) || unbalanced else { break }
            s.removeLast(); ends.removeLast()
        }
        guard let end = ends.last, let u = URL(string: String(s)), u.host?.isEmpty == false else { return nil }
        return Found(range: start..<end, target: .url(u))
    }

    /// The longest existing path that starts there. Checking the disk settles what the text can't:
    /// names with spaces and paths cut by the terminal's line breaks. `all`: keeps none, so every one is asked about.
    private static func file(in text: [Character], at start: Int, folder: String, home: String, budget limit: Int = 400, all: Bool = false, exists: (String) -> Bool) -> Found? {
        let rooted = text[start] == "/" || starts(text, start, "~/")
        if !rooted {
            // Relative: only words that look like a path, so prose isn't checked against the disk.
            let word = text[start...].prefix { !isSpace($0) }
            guard word.first != "-", !starts(text, start, "//"),
                  word.indices.dropLast().contains(where: { (word[$0] == "/" || word[$0] == ".") && $0 > start && (word[$0 + 1].isLetter || word[$0 + 1].isNumber) })
            else { return nil }
        }
        var best: (end: Int, path: String)?
        var budget = limit

        func walk(_ from: Int, _ path: String, _ sinceSlash: Int) {
            var i = from, path = path, segment = sinceSlash
            while i < text.count, budget > 0, segment < 160 {
                let c = text[i]
                if c == "\n" || c == "\t" || c == "\r" { return }
                if isBreak(c) {
                    walk(i + 1, path, segment)
                    guard path.last != " " else { return }
                    walk(i + 1, path + " ", segment + 1)
                    return
                }
                path.append(c)
                i += 1
                segment += 1
                if c == "/" {
                    if path.count > 1, path != "~/" {
                        budget -= 1
                        guard exists(absolute(String(path.dropLast()), folder: folder, home: home)) else { return }
                    }
                    segment = 0
                }
                let next = i < text.count ? text[i] : " "
                guard c != " ", path.count > 1, isSpace(next) || closers.contains(next), i > (best?.end ?? 0) else { continue }
                budget -= 1
                if exists(absolute(path, folder: folder, home: home)), !all { best = (i, path) }
            }
        }
        walk(start, "", 0)

        guard let best, case let path = best.path, path != "~/", path.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        guard rooted || path.contains("/") || path.contains(".") else { return nil }
        // «file.swift:12:3» is one link.
        var end = best.end
        for _ in 0..<2 where end + 1 < text.count && text[end] == ":" && text[end + 1].isNumber {
            end += 1
            while end < text.count, text[end].isNumber { end += 1 }
        }
        return Found(range: start..<end, target: .file(absolute(path, folder: folder, home: home)))
    }

    /// Text around a cell of the terminal and the cell of each character. Each row has one character per
    /// column; "\0" marks the second half of a wide one.
    static func paragraph(rows: [[Character]], row: Int, col: Int) -> (text: [Character], place: [(row: Int, col: Int)])? {
        func blank(_ r: Int) -> Bool { rows[r].allSatisfy { $0 == " " || $0 == "\0" } }
        guard rows.indices.contains(row), rows[row].indices.contains(col), !blank(row), rows[row][col] != " " else { return nil }
        var first = row, last = row
        while first > 0, row - first < 4, !blank(first - 1) { first -= 1 }
        while last + 1 < rows.count, last - row < 4, !blank(last + 1) { last += 1 }
        var text: [Character] = []
        var place: [(row: Int, col: Int)] = []
        for r in first...last {
            guard let a = rows[r].firstIndex(where: { $0 != " " }), let b = rows[r].lastIndex(where: { $0 != " " && $0 != "\0" }) else { continue }
            for c in a...b where rows[r][c] != "\0" { text.append(rows[r][c]); place.append((r, c)) }
            if r < last { text.append(b >= rows[r].count - 3 ? fullBreak : softBreak); place.append((r, -1)) }
        }
        return (text, place)
    }

    /// Link under a cell of the terminal, with the cells it takes.
    static func onScreen(rows: [[Character]], row: Int, col: Int, folder: String, home: String = Paths.home.path,
                         exists: (String) -> Bool = fileExists) -> (target: LinkTarget, cells: [Int: ClosedRange<Int>])? {
        guard let (text, place) = paragraph(rows: rows, row: row, col: col) else { return nil }
        guard let at = place.firstIndex(where: { $0.row == row && $0.col == col }),
              let f = links(in: text, folder: folder, home: home, exists: exists).first(where: { $0.range.contains(at) }) else { return nil }
        var cells: [Int: ClosedRange<Int>] = [:]
        for p in place[f.range] where p.col >= 0 { cells[p.row] = (cells[p.row]?.lowerBound ?? p.col)...p.col }
        return (f.target, cells)
    }
}

// MARK: - Chat

/// Folder the relative paths of a conversation start from.
private struct LinkFolderKey: EnvironmentKey { static let defaultValue = "" }
extension EnvironmentValues {
    var linkFolder: String {
        get { self[LinkFolderKey.self] }
        set { self[LinkFolderKey.self] = newValue }
    }
}

extension View {
    /// Makes the addresses and files of a conversation clickable.
    func opensLinks(from folder: String) -> some View {
        environment(\.linkFolder, folder)
            .environment(\.openURL, OpenURLAction { u in
                LinkTarget.resolve(u.absoluteString, folder: folder)?.open()
                return .handled
            })
    }
}

/// Links already looked for, so redrawing a conversation doesn't go to the disk again and again.
@MainActor private enum LinkCache {
    static var found: [String: (at: Date, links: [LinkFinder.Found])] = [:]

    static func links(in text: String, folder: String) -> [LinkFinder.Found] {
        let key = folder + "\n" + text
        if let c = found[key], Date().timeIntervalSince(c.at) < 60 { return c.links }
        if found.count > 3000 { found = [:] }
        let l = LinkFinder.links(in: Array(text), folder: folder)
        found[key] = (Date(), l)
        return l
    }
}

@MainActor func addingLinks(_ s: AttributedString, folder: String) -> AttributedString {
    let text = String(s.characters)
    guard text.contains("/") || text.contains(".") else { return s }
    var s = s
    for f in LinkCache.links(in: text, folder: folder) {
        let a = s.index(s.startIndex, offsetByCharacters: f.range.lowerBound)
        let r = a..<s.index(a, offsetByCharacters: f.range.count)
        guard s[r].runs.allSatisfy({ $0.link == nil }) else { continue }
        switch f.target {
        case .url(let u): s[r].link = u
        case .file(let p): s[r].link = URL(fileURLWithPath: p)
        case .remote: break
        }
    }
    return s
}

// MARK: - Terminal

/// Follows the mouse over a terminal to underline the link below it and show the hand.
@MainActor final class LinkHover: NSResponder {
    private weak var view: HCTerminalView?
    private var lines: [NSView] = []
    private var cell: (row: Int, col: Int)?
    private var shown: [Int: ClosedRange<Int>] = [:]
    private var onLink: Bool { !shown.isEmpty }
    private var checking = false

    init(_ view: HCTerminalView) {
        self.view = view
        super.init()
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseMoved(with event: NSEvent) {
        guard let view else { return }
        let p = view.cell(at: event)
        if let p, let cell, p == cell { if onLink { NSCursor.pointingHand.set() }; return }
        cell = p
        show(p.flatMap { view.link(row: $0.row, col: $0.col) }?.cells ?? [:])
    }
    override func mouseEntered(with event: NSEvent) {}
    override func mouseExited(with event: NSEvent) { clear() }

    func clear() { cell = nil; if onLink { show([:]) } }

    /// More is known about what is on screen: the link under the still mouse may have appeared.
    func recheck() {
        guard let cell, let view else { return }
        let now = view.link(row: cell.row, col: cell.col)?.cells ?? [:]
        if now != shown { show(now) }
    }

    /// The screen moved or was rewritten under the mouse: the underline follows.
    func contentChanged() {
        guard onLink, !checking else { return }
        checking = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            checking = false
            guard onLink, let cell, let view else { return }
            let now = view.link(row: cell.row, col: cell.col)?.cells ?? [:]
            if now != shown { show(now) }
        }
    }

    func show(_ cells: [Int: ClosedRange<Int>]) {
        guard let view else { return }
        if !cells.isEmpty { NSCursor.pointingHand.set() } else if onLink { NSCursor.iBeam.set() }
        shown = cells
        lines.forEach { $0.removeFromSuperview() }
        lines = cells.map { row, cols in
            let a = view.rect(row: row, col: cols.lowerBound), b = view.rect(row: row, col: cols.upperBound)
            let l = LinkUnderline(frame: NSRect(x: a.minX, y: a.minY + 1, width: b.maxX - a.minX, height: 1))
            l.wantsLayer = true
            l.layer?.backgroundColor = view.nativeForegroundColor.withAlphaComponent(0.7).cgColor
            view.addSubview(l)
            return l
        }
    }
}

private final class LinkUnderline: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

extension HCTerminalView {
    private var cellSize: CGSize {
        let cols = CGFloat(max(1, getTerminal().cols))
        // The terminal's optimal width includes its scroller.
        let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        return CGSize(width: caretFrame.width > 0 ? caretFrame.width : (getOptimalFrameSize().width - scroller) / cols, height: caretFrame.height)
    }

    func cell(at event: NSEvent) -> (row: Int, col: Int)? {
        let p = convert(event.locationInWindow, from: nil), size = cellSize, term = getTerminal()
        guard size.width > 0, size.height > 0, bounds.contains(p) else { return nil }
        let col = Int(p.x / size.width), row = Int((frame.height - p.y) / size.height)
        return row < term.rows && col < term.cols ? (row, col) : nil
    }

    func rect(row: Int, col: Int) -> NSRect {
        let s = cellSize
        return NSRect(x: CGFloat(col) * s.width, y: frame.height - CGFloat(row + 1) * s.height, width: s.width, height: s.height)
    }

    /// The link on a cell of the screen: one marked by the program (OSC 8), or an address or file in its text.
    func link(row: Int, col: Int) -> (target: LinkTarget, cells: [Int: ClosedRange<Int>])? {
        let term = getTerminal()
        func marked(_ r: Int, _ c: Int) -> String? { term.link(at: .screen(Position(col: c, row: r)), mode: .explicitOnly) }
        if let text = marked(row, col), let target = target(written: text) {
            var cells: [Int: ClosedRange<Int>] = [:]
            for r in max(0, row - 4)...min(term.rows - 1, row + 4) {
                let cols = (0..<term.cols).filter { marked(r, $0) == text }
                if let a = cols.first, let b = cols.last { cells[r] = a...b }
            }
            return (target, cells)
        }
        let near = max(0, row - 5)...min(term.rows - 1, row + 5)
        let rows: [[Character]] = near.map { r in
            guard let line = term.getLine(row: r) else { return [] }
            return (0..<term.cols).map { c in
                let ch = line[c].getCharacter()
                guard ch == "\0" else { return ch }
                return c > 0 && line[c - 1].width == 2 ? ch : " "
            }
        }
        let at = row - near.lowerBound
        if let host = remoteHost {
            let files = RemoteFiles.of(host)
            if let text = LinkFinder.paragraph(rows: rows, row: at, col: col)?.text { lookThere(text, files) }
            guard let f = LinkFinder.onScreen(rows: rows, row: at, col: col, folder: linkFolder, home: "~", exists: { files.entry($0) != nil }),
                  let target = there(f.target) else { return nil }
            return (target, Dictionary(uniqueKeysWithValues: f.cells.map { ($0.key + near.lowerBound, $0.value) }))
        }
        guard let f = LinkFinder.onScreen(rows: rows, row: at, col: col, folder: linkFolder) else { return nil }
        return (f.target, Dictionary(uniqueKeysWithValues: f.cells.map { ($0.key + near.lowerBound, $0.value) }))
    }
    /// Target of a link marked by the program.
    func target(written text: String) -> LinkTarget? {
        guard let host = remoteHost else { return LinkTarget.resolve(text, folder: linkFolder) }
        let files = RemoteFiles.of(host)
        var asked: Set<String> = []
        let t = LinkTarget.resolve(text, folder: linkFolder, home: "~") { asked.insert($0); return files.entry($0) != nil }
        if t == nil { files.look(for: asked) { [weak self] in self?.foundThere() } }
        return t.flatMap(there)
    }

    private func there(_ t: LinkTarget) -> LinkTarget? {
        guard case .file(let p) = t, let host = remoteHost else { return t }
        return RemoteFiles.of(host).entry(p).map { .remote($0) }
    }

    private func lookThere(_ text: [Character], _ files: RemoteFiles) {
        if text != lookedText { lookedText = text; lookedPaths = LinkFinder.candidates(in: text, folder: linkFolder, home: "~") }
        files.look(for: lookedPaths) { [weak self] in self?.foundThere() }
    }
}

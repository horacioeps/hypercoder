import SwiftUI

// Threads: a project's Claude sessions as lines, one dot per message of yours. A child session leaves its parent's
// line at the message it was made from. Nothing extra is saved: a child starts as a copy of its parent's messages,
// ids included, so the shared beginning says where they part (also in the ones made before this existed).

struct ThreadMessage: Equatable {
    let uuid: String
    let text: String
    var date: Date? = nil
    /// Where it is in the file, to read its answer when asked for.
    var offset = 0
}

/// Your messages in a session.
struct SessionThread: Equatable {
    let id: String
    let created: Date
    let messages: [ThreadMessage]
}

/// A session in the drawing. Its first `start` messages are its parent's.
struct ThreadLane: Identifiable, Equatable {
    let id: String
    let parent: String?
    let start: Int
    let depth: Int
    let own: [ThreadMessage]
    var end: Int { start + own.count }
}

struct ThreadTree: Identifiable, Equatable {
    /// From top to bottom; the first is the original session.
    let lanes: [ThreadLane]
    var id: String { lanes[0].id }
    var columns: Int { lanes.map { max($0.end, $0.start + 1) }.max() ?? 1 }

    /// Sessions that begin with the same message are a tree; the oldest file is the original.
    static func build(_ sessions: [SessionThread]) -> [ThreadTree] {
        Dictionary(grouping: sessions.filter { !$0.messages.isEmpty }) { $0.messages[0].uuid }.values.map { group in
            let all = group.sorted { ($0.created, $0.id) < ($1.created, $1.id) }
            var children: [String: [(session: SessionThread, start: Int)]] = [:]
            for (i, s) in all.enumerated().dropFirst() {
                var best = (id: all[0].id, common: 0)
                for p in all[..<i] {
                    let common = zip(p.messages, s.messages).prefix { $0.uuid == $1.uuid }.count
                    if common > best.common { best = (p.id, common) }
                }
                children[best.id, default: []].append((s, best.common))
            }
            var lanes: [ThreadLane] = []
            func add(_ s: SessionThread, parent: String?, start: Int, depth: Int) {
                lanes.append(ThreadLane(id: s.id, parent: parent, start: start, depth: depth, own: Array(s.messages.dropFirst(start))))
                // The ones that part later go nearer, so no line crosses another.
                for c in (children[s.id] ?? []).sorted(by: { $0.start > $1.start }) { add(c.session, parent: s.id, start: c.start, depth: depth + 1) }
            }
            add(all[0], parent: nil, start: 0, depth: 0)
            return ThreadTree(lanes: lanes)
        }
    }
}

enum ThreadReader {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: (size: Int, thread: SessionThread)] = [:]

    static func read(_ file: URL) -> SessionThread? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: file.path), let size = a[.size] as? Int else { return nil }
        lock.lock(); let known = cache[file.path]; lock.unlock()
        if let known, known.size == size { return known.thread }
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        let t = SessionThread(id: file.deletingPathExtension().lastPathComponent, created: a[.creationDate] as? Date ?? .distantPast, messages: messages(data))
        lock.lock(); cache[file.path] = (size, t); lock.unlock()
        return t
    }

    static func messages(_ data: Data) -> [ThreadMessage] {
        var out: [ThreadMessage] = []
        eachLine(data, from: data.startIndex) { line, offset in
            if let m = message(line, offset: offset) { out.append(m) }
            return true
        }
        return out
    }

    /// One written by you: neither a tool's result nor something Claude Code adds.
    private static func message(_ line: Data, offset: Int) -> ThreadMessage? {
        guard fastFirst(Data("\"type\":\"user\"".utf8), in: line, from: line.startIndex) != nil,
              fastFirst(Data("\"tool_use_id\"".utf8), in: line, from: line.startIndex) == nil,
              let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any], o["type"] as? String == "user",
              (o["isMeta"] as? Bool) != true, (o["isSidechain"] as? Bool) != true, let uuid = o["uuid"] as? String,
              let text = readableText((o["message"] as? [String: Any])?["content"]) else { return nil }
        return ThreadMessage(uuid: uuid, text: String(text.prefix(4000)), date: (o["timestamp"] as? String).flatMap(parseISODate), offset: offset)
    }

    /// Last text Claude wrote before your next message.
    static func answer(_ data: Data, after offset: Int) -> String? {
        guard offset < data.endIndex else { return nil }
        var last: String?
        var first = true
        eachLine(data, from: offset) { line, at in
            if first { first = false; return true }
            if message(line, offset: at) != nil { return false }
            if fastFirst(Data("\"type\":\"assistant\"".utf8), in: line, from: line.startIndex) != nil,
               let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any], o["type"] as? String == "assistant", (o["isSidechain"] as? Bool) != true,
               let t = readableText((o["message"] as? [String: Any])?["content"]) { last = t }
            return true
        }
        return last
    }

    /// Until `body` gives false.
    private static func eachLine(_ data: Data, from: Int, _ body: (Data, Int) -> Bool) {
        var i = from
        let newline = Data([10])
        while i < data.endIndex {
            let end = fastFirst(newline, in: data, from: i)?.lowerBound ?? data.endIndex
            if end > i, !body(data.subdata(in: i..<end), i) { return }
            i = end + 1
        }
    }
}

struct ThreadsButton: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Button { store.toggleThreads() } label: {
            Image(systemName: "arrow.triangle.branch").font(.system(size: fs(12)))
                .foregroundStyle(store.showThreads ? Color.accentColor : Color.primary)
                .frame(width: sp(22), height: PanelRows.header).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help("Threads: your sessions and the ones that come out of them (⌥⌘T)").explains("threads")
    }
}

struct ThreadsPane: View {
    @Environment(AppStore.self) private var store
    let project: Project
    @State private var trees: [ThreadTree]?
    @State private var selected: Selection?
    @State private var answer: String?
    @State private var onlyForked = false

    struct Selection: Equatable { let session: String; let message: ThreadMessage }

    private static let column: CGFloat = 18, lane: CGFloat = 46

    var body: some View {
        let _ = store.tick
        let r = store.rows(for: project.path)
        let archived = Set(r.archived.map(\.id))
        let rows = Dictionary((r.active + r.archived).filter { $0.kind == .claude && $0.host == nil && $0.file != nil }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = (trees ?? []).filter { t in t.lanes.count > 1 || (!onlyForked && !archived.contains(t.id)) }
        VStack(spacing: 0) {
            header
            Divider()
            if trees == nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                Text(onlyForked ? "No session in this project has children yet." : "This project has no Claude sessions with messages yet.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: sp(10)) {
                        ForEach(shown) { tree($0, rows: rows) }
                    }
                    .padding(sp(16))
                }
            }
            if let selected { Divider(); detail(selected, rows: rows) }
        }
        .background(readingSurface)
        .task(id: rows.values.map { "\($0.id)\($0.modified.timeIntervalSince1970)" }.sorted().joined()) { await load(rows.values.compactMap(\.file)) }
        .onChange(of: project.path) { trees = nil; selected = nil }
    }

    private func load(_ files: [URL]) async {
        let built = await Task.detached(priority: .userInitiated) {
            ThreadTree.build(files.compactMap(ThreadReader.read)).sorted { Self.last($0) > Self.last($1) }
        }.value
        guard !Task.isCancelled else { return }
        if trees != built { trees = built }
    }

    nonisolated private static func last(_ t: ThreadTree) -> Date { t.lanes.compactMap { $0.own.last?.date }.max() ?? .distantPast }

    private var header: some View {
        HStack(spacing: sp(10)) {
            Image(systemName: "arrow.triangle.branch").foregroundStyle(Color.accentColor)
            Text("Threads of \(project.name)").font(.system(size: fs(14), weight: .bold)).lineLimit(1)
            Text("Each dot is a message of yours").font(.system(size: fs(11.5))).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            Toggle("Only those with children", isOn: $onlyForked).toggleStyle(.checkbox).font(.system(size: fs(12))).fixedSize()
            Button { store.toggleThreads() } label: { Image(systemName: "xmark").font(.system(size: fs(11), weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Back to the session")
        }
        .padding(.horizontal, sp(16)).frame(height: PanelRows.top + PanelRows.title + PanelRows.boxInset + PanelRows.header)
    }

    // MARK: Drawing

    private func color(_ i: Int) -> Color { i == 0 ? .accentColor : Color(hue: AppStore.tabHues[i % AppStore.tabHues.count], saturation: 0.65, brightness: 0.75) }
    private func x(_ column: Int) -> CGFloat { (CGFloat(column) + 0.5) * Self.column }
    private func y(_ lane: Int) -> CGFloat { (CGFloat(lane) + 0.5) * Self.lane }

    private func tree(_ t: ThreadTree, rows: [String: SessionRow]) -> some View {
        HStack(alignment: .top, spacing: sp(10)) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(t.lanes.enumerated()), id: \.element.id) { i, l in name(l, color(i), rows[l.id]) }
            }
            .frame(width: 240 * max(1, CGFloat(store.panelScale) * 0.9), alignment: .leading)
            GeometryReader { g in
                ScrollView(.horizontal) {
                    ZStack(alignment: .topLeading) {
                        Canvas { c, _ in draw(t, in: c) }
                        ForEach(Array(t.lanes.enumerated()), id: \.element.id) { i, l in
                            ForEach(Array(l.own.enumerated()), id: \.element.uuid) { n, m in
                                dot(m, l, color(i)).position(x: x(l.start + n), y: y(i))
                            }
                        }
                    }
                    .frame(width: CGFloat(t.columns) * Self.column, height: CGFloat(t.lanes.count) * Self.lane)
                    .frame(minWidth: g.size.width, alignment: .leading)
                }
                .defaultScrollAnchor(.trailing)
                .scrollIndicators(.automatic)
            }
            .frame(height: CGFloat(t.lanes.count) * Self.lane)
        }
        .padding(sp(8))
        .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(t.lanes.count > 1 ? 0.05 : 0.02)))
    }

    private func draw(_ t: ThreadTree, in c: GraphicsContext) {
        let index = Dictionary(uniqueKeysWithValues: t.lanes.enumerated().map { ($1.id, $0) })
        for (i, l) in t.lanes.enumerated() {
            var p = Path()
            if let parent = l.parent.flatMap({ index[$0] }) {
                let from = CGPoint(x: x(l.start - 1), y: y(parent)), to = CGPoint(x: x(l.start), y: y(i))
                p.move(to: from)
                p.addLine(to: CGPoint(x: from.x, y: to.y - Self.column / 2))
                p.addQuadCurve(to: CGPoint(x: from.x + Self.column / 2, y: to.y), control: CGPoint(x: from.x, y: to.y))
                p.addLine(to: to)
            } else {
                p.move(to: CGPoint(x: x(0), y: y(i)))
            }
            if l.own.count > 1 { p.addLine(to: CGPoint(x: x(l.end - 1), y: y(i))) }
            c.stroke(p, with: .color(color(i).opacity(0.55)), lineWidth: 2)
            // A child without messages of its own yet.
            if l.own.isEmpty { c.stroke(Path(ellipseIn: CGRect(x: x(l.start) - 4, y: y(i) - 4, width: 8, height: 8)), with: .color(color(i)), lineWidth: 1.5) }
        }
    }

    private func dot(_ m: ThreadMessage, _ l: ThreadLane, _ color: Color) -> some View {
        let on = selected?.session == l.id && selected?.message.uuid == m.uuid
        return Button { pick(m, in: l.id) } label: {
            Circle().fill(color).frame(width: on ? 13 : 8, height: on ? 13 : 8)
                .overlay { if on { Circle().strokeBorder(Color.primary.opacity(0.7), lineWidth: 2) } }
                .frame(width: Self.column, height: Self.column + 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(String(m.text.prefix(300)))
        .contextMenu { Button("New child session from here") { child(of: l.id, at: m) } }
    }

    private func name(_ l: ThreadLane, _ color: Color, _ row: SessionRow?) -> some View {
        let state = store.state(of: l.id)
        return Button { store.clicked(l.id, in: project.path) } label: {
            HStack(spacing: sp(6)) {
                if l.depth > 0 { Image(systemName: "arrow.turn.down.right").font(.system(size: fs(9), weight: .semibold)).foregroundStyle(color) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: row?.title ?? String(l.id.prefix(8))).font(.system(size: fs(12), weight: .medium)).lineLimit(store.wrapLines ? 2 : 1)
                    HStack(spacing: sp(4)) {
                        if state.isActive { Circle().fill(state.color).frame(width: 6, height: 6) }
                        Text(verbatim: count(l)).lineLimit(1)
                        if let d = l.own.last?.date { Text(verbatim: "· " + compactAge(d)) }
                    }
                    .font(.system(size: fs(10.5))).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, CGFloat(min(l.depth, 4)) * sp(12))
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: Self.lane).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Open this session")
    }

    private func count(_ l: ThreadLane) -> String {
        let n = l.own.count
        if l.parent == nil { return n == 1 ? tr("1 message") : tr("\(n) messages") }
        return n == 1 ? tr("1 message of its own") : tr("\(n) messages of its own")
    }

    // MARK: The chosen message

    private func pick(_ m: ThreadMessage, in id: String) {
        selected = Selection(session: id, message: m)
        answer = nil
        guard let file = store.file(of: id, in: project.path) else { return }
        let want = selected
        Task {
            let a = await Task.detached { (try? Data(contentsOf: file, options: .mappedIfSafe)).flatMap { ThreadReader.answer($0, after: m.offset) } }.value
            if selected == want { answer = a ?? "—" }
        }
    }

    private func child(of id: String, at m: ThreadMessage) { store.fork(id, in: project.path, atUserUuid: m.uuid) }

    private func detail(_ s: Selection, rows: [String: SessionRow]) -> some View {
        VStack(alignment: .leading, spacing: sp(8)) {
            HStack(spacing: sp(10)) {
                Text(verbatim: rows[s.session]?.title ?? "").font(.system(size: fs(12.5), weight: .semibold)).lineLimit(1)
                if let d = s.message.date { Text(verbatim: d.formatted(date: .abbreviated, time: .shortened)).font(.system(size: fs(11.5))).foregroundStyle(.secondary).fixedSize() }
                Spacer(minLength: 0)
                Button { store.clicked(s.session, in: project.path) } label: { Text("Open the session") }
                Button { child(of: s.session, at: s.message) } label: { Label("New child session from here", systemImage: "arrow.triangle.branch") }
                    .buttonStyle(.borderedProminent)
                    .help("Starts another session that remembers everything up to the answer to this message. The original does not change")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: sp(8)) {
                    Text(verbatim: "❯ " + s.message.text).font(.system(size: fs(12.5), weight: .medium))
                    if let answer { Text(verbatim: answer).font(.system(size: fs(12.5))).foregroundStyle(.secondary) } else { ProgressView().controlSize(.small) }
                }
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(sp(14)).frame(height: 230)
    }
}

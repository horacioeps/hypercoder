import AppKit
import SwiftUI

/// In the bar of a session: opens its note.
struct SummaryButton: View {
    var body: some View {
        Button { FlowStore.shared.panel = .summary } label: { Label("Session Summary", systemImage: "text.alignleft") }
            .buttonStyle(.bordered).controlSize(.small).fixedSize()
            .help("What was asked and done in this session, from one line to the whole conversation (⌥⌘Y)").explains("summary")
    }
}

/// «Summary»: the note of the session on screen, or those of the whole project together.
struct SummaryPane: View {
    let project: Project
    @Environment(AppStore.self) private var store
    /// What you opened or closed by hand in each session.
    @State private var flipped: [String: Set<String>] = [:]
    @State private var chosen = Set<String>()
    private var notes: SessionNotes { .shared }

    private var sessions: [ScannedSession] { (store.scanned[project.path] ?? []).sorted { $0.modified > $1.modified } }
    private var current: ScannedSession? { store.selection[project.path].flatMap { id in store.remotes[id] == nil ? store.scannedSession(id) : nil } }
    private var level: NoteLevel { notes.ofProject && notes.level == .everything ? .requests : notes.level }

    var body: some View {
        @Bindable var n = notes
        let _ = store.tick
        VStack(spacing: 0) {
            CenterHeader(icon: "text.alignleft", title: "Session Summary") {
                Picker("", selection: $n.ofProject) { Text("This Session").tag(false); Text("Project").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    .help("The note of one session, or those of all the sessions of the project together")
                share
            }
            Divider()
            levels.padding(.horizontal, sp(16)).padding(.vertical, sp(8))
            Divider()
            if notes.ofProject { whole } else if let s = current { one(s) } else {
                said(store.selection[project.path] == nil ? tr("Choose a session in the list on the left.") : tr("There is no conversation of this session on this Mac yet. The ones that run on a server or in the cloud have no summary."))
                Spacer(minLength: 0)
            }
        }
        .background(readingSurface)
        .onChange(of: notes.level) { flipped = [:] }
        .onChange(of: project.path) { chosen = [] }
    }

    private func said(_ t: String, _ c: Color = .secondary) -> some View {
        Text(verbatim: t).font(.system(size: fs(12.5))).foregroundStyle(c).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(sp(16))
    }

    // MARK: Depth

    private var levels: some View {
        HStack(spacing: sp(10)) {
            Text("Depth").foregroundStyle(.secondary)
            Picker("", selection: Binding(get: { level }, set: { notes.level = $0 })) {
                Text("One line").tag(NoteLevel.line)
                Text("Main points").tag(NoteLevel.points)
                Text("Each request").tag(NoteLevel.requests)
                if !notes.ofProject { Text("Everything").tag(NoteLevel.everything) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Spacer(minLength: 0)
        }
        .font(.system(size: fs(12)))
    }

    // MARK: One session

    private func one(_ s: ScannedSession) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: sp(6)) {
                Text(verbatim: store.title(of: s)).font(.system(size: fs(17), weight: .bold)).textSelection(.enabled)
                status(s)
                rows(s)
            }
            .font(.system(size: fc(13))).padding(sp(16)).frame(maxWidth: ChatLayout.maxWidth ?? .infinity, alignment: .leading).frame(maxWidth: .infinity)
        }
        .id(s.id)
        // Again when the session says something new.
        .task(id: "\(s.id) \(s.modified.timeIntervalSince1970)") { notes.look(s.id); notes.load(s) }
    }

    private func status(_ s: ScannedSession) -> some View {
        let note = notes.notes[s.id], turns = notes.turns[s.id], new = turns.map { t in note.map { $0.missing(t).count } ?? t.count } ?? 0
        return VStack(alignment: .leading, spacing: sp(6)) {
            HStack(spacing: sp(10)) {
                if let w = notes.work, w.id == s.id { progress(w) } else if notes.queue.contains(s.id) {
                    Text("Waiting its turn…").foregroundStyle(.secondary); Button("Cancel") { notes.stop() }
                } else {
                    if note?.isWhole != true {
                        Button { notes.write([s.id]) } label: { Label("Write the Summary", systemImage: "sparkles") }.buttonStyle(.borderedProminent).disabled(turns?.isEmpty != false)
                            .help("Claude reads the conversation and sums it up. It counts towards the limits of your plan.")
                    } else if new > 0 { Button { notes.write([s.id]) } label: { Label("Bring It Up to Date", systemImage: "arrow.clockwise") }.help("It only reads what is new") }
                    if let note, note.isWhole {
                        Text(verbatim: [tr("Written on \(note.updated.formatted(date: .abbreviated, time: .shortened))"), new > 0 ? (new == 1 ? tr("1 request since then") : tr("\(new) requests since then")) : nil].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                    } else if let turns { Text(turns.count == 1 ? tr("1 request, not summed up yet") : tr("\(turns.count) requests, not summed up yet")).foregroundStyle(.secondary) }
                    else { ProgressView().controlSize(.small); Text("Reading the conversation…").foregroundStyle(.secondary) }
                }
            }
            if let p = notes.problems[s.id] { Text(verbatim: p).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
        .font(.system(size: fs(12))).padding(.bottom, sp(8))
    }

    private func progress(_ w: SessionNotes.Work) -> some View {
        HStack(spacing: sp(8)) {
            ProgressView().controlSize(.small)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(verbatim: tr("Summing up…") + (w.total > 1 ? " \(w.done)/\(w.total)" : "") + " · " + FlowPane.time(w.since, nil)).monospacedDigit().foregroundStyle(.secondary)
            }
            Button("Cancel") { notes.stop() }
        }
    }

    // MARK: Rows

    private func rich(_ t: String) -> AttributedString { inlineMarkdown(t, folder: project.path) }

    @ViewBuilder private func rows(_ s: ScannedSession) -> some View {
        let note = notes.notes[s.id], turns = notes.turns[s.id] ?? []
        if let note, note.isWhole { Text(rich(note.line)).font(.system(size: fc(15))).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.bottom, sp(6)) }
        ForEach(NoteRow.make(note, turns: turns, level: level, flipped: flipped[s.id] ?? [])) { r in row(s, r, note, turns) }
        if let note, note.isWhole, level != .line, !note.left.isEmpty {
            Text("Left to do").font(.system(size: fc(13.5), weight: .semibold)).padding(.top, sp(10))
            ForEach(note.left, id: \.self) { l in
                HStack(alignment: .firstTextBaseline, spacing: sp(7)) {
                    Image(systemName: "circle").font(.system(size: fc(10))).foregroundStyle(.orange)
                    Text(rich(l)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func flip(_ s: String, _ id: String) { if flipped[s, default: []].remove(id) == nil { flipped[s, default: []].insert(id) } }

    private func fold(_ s: ScannedSession, _ r: NoteRow) -> some View {
        Image(systemName: "chevron.right").font(.system(size: fc(9), weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(r.isOpen ? 90 : 0)).frame(width: 14)
    }

    @ViewBuilder private func row(_ s: ScannedSession, _ r: NoteRow, _ note: SessionNote?, _ turns: [SessionTurn]) -> some View {
        switch r.kind {
        case .point(let p):
            open(s, r) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
                        Text(verbatim: p.title).font(.system(size: fc(13.5), weight: .semibold))
                        if !p.requests.isEmpty { Text(verbatim: "\(p.requests.count)").font(.system(size: fc(11)).monospacedDigit()).foregroundStyle(.secondary).help("Requests") }
                    }
                    if !p.text.isEmpty { Text(rich(p.text)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .padding(.top, sp(6))
        case .others:
            open(s, r) { Text("Other requests").font(.system(size: fc(13.5), weight: .semibold)).foregroundStyle(.secondary) }.padding(.top, sp(6))
        case .request(let k):
            let q = note?.request(k), t = turns.first { $0.key == k }
            open(s, r) {
                HStack(alignment: .firstTextBaseline, spacing: sp(7)) {
                    state(q?.state)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(rich(q?.asked ?? shortTitle(t?.asked ?? ""))).fixedSize(horizontal: false, vertical: true)
                        if let d = q?.done, !d.isEmpty { Text(rich(d)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: sp(8))
                    if let d = q?.date ?? t?.date { Text(d.formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(.system(size: fc(10.5)).monospacedDigit()).foregroundStyle(.tertiary) }
                }
            }
            .padding(.leading, note?.isWhole == true ? 20 : 0)
        case .talk(let k):
            if let t = turns.first(where: { $0.key == k }) {
                VStack(alignment: .leading, spacing: fc(13)) {
                    PreviewItemView(item: PreviewMessage(id: 0, kind: .user, text: t.asked), showsTime: false)
                    ForEach(Array(t.said.enumerated()), id: \.offset) { i, a in PreviewItemView(item: PreviewMessage(id: i + 1, kind: .assistant, text: a), showsTime: false) }
                }
                .environment(\.likeTerminal, store.chatLikeTerminal)
                .padding(.leading, (note?.isWhole == true ? 40 : 20) + ChatLayout.gutter).padding(.trailing, ChatLayout.gutter).padding(.bottom, sp(12))
            } else {
                ProgressView().controlSize(.small).padding(.leading, 40).onAppear { notes.load(s) }
            }
        }
    }

    private func open<C: View>(_ s: ScannedSession, _ r: NoteRow, @ViewBuilder _ content: () -> C) -> some View {
        Button { flip(s.id, r.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: sp(4)) { fold(s, r); content(); Spacer(minLength: 0) }.multilineTextAlignment(.leading).padding(.vertical, 2).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint(Text(r.isOpen ? "Shows less" : "Shows more"))
    }

    @ViewBuilder private func state(_ s: SessionNote.State?) -> some View {
        switch s {
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("Done")
        case .part: Image(systemName: "circle.lefthalf.filled").foregroundStyle(.orange).help("Done in part")
        case .no: Image(systemName: "circle").foregroundStyle(.orange).help("Not done")
        case .talk: Image(systemName: "bubble.left").foregroundStyle(.secondary).help("A question or a remark")
        case nil: Image(systemName: "ellipsis.circle").foregroundStyle(.tertiary).help("Not summed up yet")
        }
    }

    // MARK: The project

    private var whole: some View {
        let list = sessions, behind = list.filter { chosen.contains($0.id) && notes.isBehind($0) }
        return VStack(spacing: 0) {
            HStack(spacing: sp(10)) {
                Button { chosen = chosen.count == list.count ? [] : Set(list.map(\.id)) } label: { Text(chosen.count == list.count ? "Choose None" : "Choose All") }.disabled(list.isEmpty)
                Button { notes.write(behind.map(\.id)) } label: { Label("Write the Chosen Ones · \(behind.count)", systemImage: "sparkles") }.disabled(behind.isEmpty)
                    .help("Writes the summaries that are missing or have fallen behind. They count towards the limits of your plan.")
                if let w = notes.work { progress(w); if !notes.queue.isEmpty { Text("\(notes.queue.count) more after this one").foregroundStyle(.secondary) } }
                Spacer(minLength: 0)
            }
            .font(.system(size: fs(12))).padding(.horizontal, sp(16)).padding(.vertical, sp(8))
            Divider()
            if list.isEmpty { said(tr("This project has no sessions on this Mac yet.")) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: sp(4)) {
                    ForEach(list, id: \.id) { s in
                        session(s).onAppear { notes.look(s.id) }
                    }
                }
                .font(.system(size: fc(13))).padding(sp(16)).frame(maxWidth: ChatLayout.maxWidth ?? .infinity, alignment: .leading).frame(maxWidth: .infinity)
            }
        }
    }

    private func session(_ s: ScannedSession) -> some View {
        let note = notes.notes[s.id], isWhole = note?.isWhole == true
        return HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
            Toggle("", isOn: Binding(get: { chosen.contains(s.id) }, set: { if $0 { chosen.insert(s.id) } else { chosen.remove(s.id) } })).toggleStyle(.checkbox).labelsHidden()
            VStack(alignment: .leading, spacing: sp(3)) {
                HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
                    Button { store.select(session: s.id, in: project.path); notes.ofProject = false; FlowStore.shared.panel = .summary } label: {
                        Text(verbatim: store.title(of: s)).font(.system(size: fc(14), weight: .bold)).foregroundStyle(isWhole ? .primary : .secondary).multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain).help("Only this one")
                    if isWhole, notes.isBehind(s) { Text("It has gone on since").font(.system(size: fc(11))).foregroundStyle(.orange) }
                    Spacer(minLength: sp(8))
                    Text(s.modified.formatted(date: .abbreviated, time: .omitted)).font(.system(size: fc(11))).foregroundStyle(.secondary)
                }
                if notes.work?.id == s.id { Text("Summing up…").foregroundStyle(.secondary) } else if let p = notes.problems[s.id] { Text(verbatim: p).foregroundStyle(.orange) }
                if isWhole { rows(s) }
            }
        }
        .padding(.vertical, sp(6))
    }

    // MARK: Out of here

    /// What is on the screen, as Markdown: this session, or the chosen ones (all, if none is).
    private func written(_ then: @escaping (_ text: String, _ name: String) -> Void) {
        let level = level
        if !notes.ofProject {
            guard let s = current, let n = notes.notes[s.id], n.isWhole else { return }
            let title = store.title(of: s)
            notes.load(s) { then(NoteText.markdown(n, title: title, turns: $0, level: level), title) }
            return
        }
        let name = ProjectNames.shown(project.path)
        then("# \(name)\n\n" + ready.map { NoteText.markdown(notes.notes[$0.id]!, title: "\(store.title(of: $0)) · \($0.modified.formatted(.iso8601.year().month().day()))", turns: [], level: level, heading: 2) }.joined(separator: "\n"), name)
    }
    /// In the order they were used, for a text that is read from the beginning.
    private var ready: [ScannedSession] { sessions.filter { notes.notes[$0.id]?.isWhole == true && (chosen.isEmpty || chosen.contains($0.id)) }.reversed() }

    private var share: some View {
        Menu {
            Button("Copy") { written { t, _ in NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string) } }
            Button("Save as a Note…") { written { t, name in Self.save(t, name) } }
        } label: { Label("Take It Out", systemImage: "square.and.arrow.up") }
            .menuStyle(.button).buttonStyle(.borderless).fixedSize()
            .disabled(notes.ofProject ? ready.isEmpty : current.map { notes.notes[$0.id]?.isWhole != true } ?? true)
            .help("Copies or saves, in Markdown, what you see at this depth")
    }

    private static func save(_ text: String, _ name: String) {
        let p = NSSavePanel()
        if let v = ProjectNotes.shared.vault { p.directoryURL = URL(fileURLWithPath: v) }
        p.nameFieldStringValue = name.replacingOccurrences(of: "[/:\\\\#^|\\[\\]]", with: "-", options: .regularExpression) + ".md"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { NSAlert(error: error).runModal() }
    }
}

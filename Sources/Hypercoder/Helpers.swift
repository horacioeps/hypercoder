import Foundation
import SwiftUI

// Helpers: a project of yours gets a name, and any agent, from any other project, can ask it for something by that
// name («tell Alma to resize these pictures»). The agents know them because each helper is written as a skill, and
// they call this same program with `--ask`, which runs an agent in the helper's folder and prints its answer.

struct Helper: Codable, Equatable, Identifiable {
    var id = UUID().uuidString.lowercased()
    var name: String
    var project: String
    /// What it can do, for the agents to know when to ask it.
    var about: String
    var agent = AgentKind.claude
    /// It can run things and change files in its own project; if not, it only reads and answers.
    var acts = true

    /// How it is called on the command line and in the skill's folder.
    var slug: String { Self.slug(name) }

    static func slug(_ s: String) -> String {
        let plain = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        let l = plain.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        return String(String(l).split(separator: "-").joined(separator: "-").prefix(40))
    }

    /// What is wrong with it, to save it; nil = nothing.
    func problem(among others: [Helper]) -> String? {
        if slug.isEmpty { return tr("Give it a name.") }
        if others.contains(where: { $0.id != id && $0.slug == slug }) { return tr("There is already a helper with that name.") }
        if project.isEmpty { return tr("Choose its project.") }
        if about.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return tr("Say what it can do: that is how the agents know when to ask it.") }
        return nil
    }
}

/// One time a helper was asked.
struct HelperCall: Codable, Equatable, Identifiable {
    var id = UUID().uuidString.lowercased()
    var helper: String
    var name: String
    var agent: AgentKind
    /// Folder of who asked; nil = you, from Hypercoder.
    var from: String?
    var task: String
    var started = Date()
    var ended: Date?
    var answer = ""
    var error: String?
    var tokens: Int?
    /// To know whether it is still at it.
    var pid: Int32 = 0

    var isRunning: Bool { ended == nil && pid > 0 && kill(pid, 0) == 0 }
}

/// What is kept on disk, which the window and the command share.
enum HelperFiles {
    static var folder: URL {
        if let p = ProcessInfo.processInfo.environment["HYPERCODER_HELPERS"] { return URL(fileURLWithPath: p) }
        if DebugSnapshot.isOn { return FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-helpers") }
        return Paths.home.appendingPathComponent("Library/Application Support/Hypercoder/helpers")
    }
    private static var list: URL { folder.appendingPathComponent("helpers.json") }
    private static var calls: URL { folder.appendingPathComponent("calls") }

    private static func make(_ u: URL) { try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }

    static func read() -> [Helper] { (try? Data(contentsOf: list)).flatMap { try? JSONDecoder().decode([Helper].self, from: $0) } ?? [] }
    static func write(_ h: [Helper]) { make(folder); if let d = try? JSONEncoder().encode(h) { try? d.write(to: list, options: .atomic) } }

    static func readCalls() -> [HelperCall] {
        ((try? FileManager.default.contentsOfDirectory(at: calls, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(HelperCall.self, from: $0) } }.sorted { $0.started > $1.started }
    }
    static func write(_ c: HelperCall) {
        make(calls)
        if let d = try? JSONEncoder().encode(c) { try? d.write(to: calls.appendingPathComponent(c.id + ".json"), options: .atomic) }
        guard c.ended != nil else { return }
        for old in readCalls().dropFirst(100) where !old.isRunning { try? FileManager.default.removeItem(at: calls.appendingPathComponent(old.id + ".json")) }
    }

    /// One that changes files does one thing at a time: waits for its turn. The file is let go when the process ends.
    static func turn(_ h: Helper) -> Int32 {
        guard h.acts else { return -1 }
        make(folder)
        let fd = open(folder.appendingPathComponent(h.id + ".lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        if fd >= 0 { flock(fd, LOCK_EX) }
        return fd
    }
}

/// How the agents learn about them.
enum HelperSkill {
    static let mark = "<!-- Written by Hypercoder. Change it there, in Helpers. -->"

    /// Cursor reads Claude's.
    static var roots: [URL] {
        if ProcessInfo.processInfo.environment["HYPERCODER_HELPERS"] != nil || DebugSnapshot.isOn { return [HelperFiles.folder.appendingPathComponent("skills")] }
        return [".claude", ".codex"].map { Paths.home.appendingPathComponent($0) }.filter { FileManager.default.fileExists(atPath: $0.path) }.map { $0.appendingPathComponent("skills") }
    }

    static func text(_ h: Helper, program: String) -> String {
        // In one line and quoted, so that nothing in it is read as anything else.
        func line(_ s: String) -> String {
            let one = s.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "\"" + one.prefix(900) + "\""
        }
        let about = h.about.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        ---
        name: helper-\(h.slug)
        description: \(line("Asks \(h.name), a helper that works in another project of this Mac. What it does: \(about) Use it when the person names \(h.name) (tell \(h.name) to…, ask \(h.name)…, in any language) or when the work needs exactly that."))
        ---
        \(mark)

        # \(h.name)

        \(about)

        \(h.name) is an agent with its own project. It does not see this conversation or this folder, so write a complete request: what is needed, the full paths of the files it has to read, and where you want the result or in what form. Run:

        ```bash
        "\(program)" --ask \(h.slug) <<'REQUEST'
        the complete request
        REQUEST
        ```

        - It may take several minutes: give the command the longest time limit you can (10 minutes), or run it in the background and wait for it to end.
        - What it prints is its answer. If it ends with an error, say so; do not do its work instead without telling the person.
        - \(h.acts ? "It can run things and change files in its own project only. If it makes a file you need here, copy it from the path it gives." : "It only reads and answers: it changes nothing.")
        - It starts from nothing each time: to go on with something, tell it again what matters.
        """ + "\n"
    }

    /// Leaves one skill per helper, and takes away those of the ones that are gone. Only touches what it wrote.
    static func sync(_ list: [Helper], program: String, roots: [URL] = roots) {
        let fm = FileManager.default
        for r in roots {
            let wanted = Dictionary(list.map { ("helper-" + $0.slug, text($0, program: program)) }, uniquingKeysWith: { a, _ in a })
            for d in (try? fm.contentsOfDirectory(atPath: r.path)) ?? [] where d.hasPrefix("helper-") && wanted[d] == nil && isOurs(r.appendingPathComponent(d)) {
                try? fm.removeItem(at: r.appendingPathComponent(d))
            }
            for (name, text) in wanted {
                let d = r.appendingPathComponent(name), f = d.appendingPathComponent("SKILL.md")
                if fm.fileExists(atPath: d.path), !isOurs(d) { continue }
                if (try? String(contentsOf: f, encoding: .utf8)) == text { continue }
                try? fm.createDirectory(at: d, withIntermediateDirectories: true)
                try? Data(text.utf8).write(to: f, options: .atomic)
            }
        }
    }
    private static func isOurs(_ d: URL) -> Bool { (try? String(contentsOf: d.appendingPathComponent("SKILL.md"), encoding: .utf8))?.contains(mark) == true }
}

enum HelperRun {
    static let depthKey = "HYPERCODER_ASK_DEPTH"
    /// One may ask another, but not go round in circles.
    static let deepest = 2

    static func prompt(_ h: Helper, task: String, from: String?) -> String {
        var p = tr("You are \(h.name). This folder is your project, and this is what you do:") + "\n\n\(h.about)\n\n"
        p += from.map { tr("An agent that works in \($0) asks you for this:") } ?? tr("You are asked for this:")
        p += "\n\n\(task)\n\n"
        p += h.acts ? tr("Do it with what your project has. Do not change files outside it: if the result is a file, leave it in your project and say its full path.") : tr("Answer from what your project has. You cannot change anything.")
        return p + " " + tr("If something is missing to do it, say exactly what. Answer only with the result, in the language of the request.")
    }

    /// Off the main thread: it waits until the end.
    static func ask(_ h: Helper, task: String, from: String?, started: @escaping (Process) -> Void = { _ in }) -> HelperCall {
        var c = HelperCall(helper: h.id, name: h.name, agent: h.agent, from: from, task: task, pid: getpid())
        HelperFiles.write(c)
        let turn = HelperFiles.turn(h)
        defer { if turn >= 0 { close(turn) } }
        let end = DispatchSemaphore(value: 0)
        var a = HeadlessAgent.Answer()
        HeadlessAgent.run(FlowStep(name: h.name, agent: h.agent, canEdit: h.acts), prompt: prompt(h, task: task, from: from), cwd: h.project, claude: ShellEnv.get().claude, started: started) { a = $0; end.signal() }
        end.wait()
        c.ended = Date(); c.answer = a.text; c.error = a.error; c.tokens = a.tokens
        HelperFiles.write(c)
        return c
    }

    /// `Hypercoder --ask <name>`, with the request after it or in the standard input. The window is not opened.
    static func runIfAsked() {
        let a = CommandLine.arguments
        guard a.count > 1, a[1] == "--ask" else { return }
        func fail(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }
        let all = HelperFiles.read(), known = tr("Helpers:") + " " + (all.isEmpty ? "–" : all.map(\.slug).joined(separator: ", "))
        guard a.count > 2, let h = all.first(where: { $0.slug == Helper.slug(a[2]) }) else { fail(tr("There is no helper with that name.") + " " + known) }
        guard FileManager.default.fileExists(atPath: h.project) else { fail(tr("The folder of its project is not there:") + " " + h.project) }
        let depth = Int(ProcessInfo.processInfo.environment[depthKey] ?? "") ?? 0
        guard depth < deepest else { fail(tr("The helpers are asking one another: this one is not run.")) }
        setenv(depthKey, String(depth + 1), 1) // before its programs' environment is read
        var task = a.dropFirst(3).joined(separator: " ")
        if task.isEmpty, isatty(0) == 0 { task = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) }
        task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty else { fail(tr("Say what you want it to do.")) }
        // If whoever asked gets tired of waiting, the agent stops too.
        let lock = NSLock()
        var child: Process?
        let signals = [SIGTERM, SIGINT, SIGHUP].map { s -> DispatchSourceSignal in
            signal(s, SIG_IGN)
            let d = DispatchSource.makeSignalSource(signal: s, queue: .global())
            d.setEventHandler { lock.lock(); child?.terminate(); lock.unlock(); usleep(300_000); exit(130) }
            d.resume(); return d
        }
        let c = withExtendedLifetime(signals) { ask(h, task: task, from: FileManager.default.currentDirectoryPath) { p in lock.lock(); child = p; lock.unlock() } }
        if let e = c.error { fail(e) }
        print(c.answer)
        exit(0)
    }
}

@MainActor @Observable final class HelperStore {
    static let shared = HelperStore()
    private(set) var list = HelperFiles.read()
    private(set) var calls: [HelperCall] = []
    /// Being made or changed.
    var draft: Helper?
    private(set) var isWriting = false
    var note: String?
    /// The one you are asking from the panel, and what.
    var asking: String?
    var question = ""
    var shownCall: String?

    static var program: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    /// At launch: the app may have moved.
    func start() { if !list.isEmpty { sync() } }
    private func sync() { let l = list, p = Self.program; DispatchQueue.global(qos: .utility).async { HelperSkill.sync(l, program: p) } }

    func reload() {
        DispatchQueue.global(qos: .userInitiated).async {
            let c = HelperFiles.readCalls()
            DispatchQueue.main.async { MainActor.assumeIsolated { if self.calls != c { self.calls = c } } }
        }
    }

    func new(project: String = "") { note = nil; draft = Helper(name: "", project: project, about: "") }

    func save() {
        guard var d = draft else { return }
        if let p = d.problem(among: list) { note = p; return }
        d.name = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = list.firstIndex(where: { $0.id == d.id }) { list[i] = d } else { list.append(d) }
        HelperFiles.write(list); sync()
        draft = nil; note = nil
    }

    func remove(_ h: Helper) {
        let a = NSAlert()
        a.messageText = tr("Remove the helper “\(h.name)”?")
        a.informativeText = tr("Its project stays as it is; the agents just stop knowing it by this name.")
        a.addButton(withTitle: tr("Remove")); a.addButton(withTitle: tr("Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        list.removeAll { $0.id == h.id }
        HelperFiles.write(list); sync()
    }

    /// An agent reads the project and says what it can do.
    func writeAbout() {
        guard let d = draft, !d.project.isEmpty, !isWriting else { return }
        isWriting = true; note = nil
        let ask = tr("Look at this project and say, in two or three plain sentences, what it can do for someone who asks from another project: what to give it and what it returns. No headings or lists. Answer only with those sentences.")
        HeadlessAgent.run(FlowStep(name: d.name, agent: d.agent), prompt: ask, cwd: d.project, claude: AppStore.shared.claudeProgram, started: { _ in }) { a in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.isWriting = false
                guard self.draft?.id == d.id, self.draft?.project == d.project else { return }
                if let e = a.error { self.note = e } else { self.draft?.about = a.text }
            } }
        }
    }

    func ask(_ h: Helper) {
        let t = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        question = ""; asking = nil
        Thread.detachNewThread {
            _ = HelperRun.ask(h, task: t, from: nil)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.reload() } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { self.reload() } }
    }
}

// MARK: Panel

struct HelpersPane: View {
    @Environment(AppStore.self) private var store
    let project: Project
    private var helpers: HelperStore { .shared }

    var body: some View {
        VStack(spacing: 0) {
            CenterHeader(icon: "person.wave.2", title: "Helpers") {
                if helpers.draft == nil { Button { helpers.new(project: project.path) } label: { Label("New Helper", systemImage: "plus") }.buttonStyle(.borderless) }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: sp(18)) {
                    if helpers.draft != nil { HelperForm() } else {
                        let list = helpers.list.filter { !store.isHidden($0.project) }
                        if list.isEmpty {
                            Text("Give a name to a project that already does something well. Then, from a session of any other project, tell the agent “ask that name to do it”, and it gets it done there.")
                                .font(.system(size: fs(13))).fixedSize(horizontal: false, vertical: true)
                            Button { helpers.new(project: project.path) } label: { Label("New Helper", systemImage: "plus") }.buttonStyle(.borderedProminent)
                        }
                        ForEach(list) { row($0) }
                        let calls = helpers.calls.filter { c in !store.isHidden(c.from ?? "") && list.contains { $0.id == c.helper } }
                        if !calls.isEmpty {
                            VStack(alignment: .leading, spacing: sp(4)) {
                                Text("Last requests").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
                                ForEach(calls.prefix(40)) { call($0) }
                            }
                        }
                    }
                }
                .padding(sp(16)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(readingSurface)
        // Others write them, from their own processes.
        .task { while !Task.isCancelled { helpers.reload(); try? await Task.sleep(nanoseconds: 3_000_000_000) } }
    }

    private func row(_ h: Helper) -> some View {
        VStack(alignment: .leading, spacing: sp(6)) {
            HStack(spacing: sp(8)) {
                Text(verbatim: h.name).font(.system(size: fs(14), weight: .bold))
                Text(verbatim: "\(ProjectNames.shown(h.project)) · \(h.agent.short)").font(.system(size: fs(11))).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Button("Ask It…") { helpers.asking = helpers.asking == h.id ? nil : h.id }
                Button("Change…") { helpers.note = nil; helpers.draft = h }
                Button { helpers.remove(h) } label: { Image(systemName: "trash") }.help("Remove this helper")
            }
            .controlSize(.small)
            Text(verbatim: h.about).font(.system(size: fs(12))).fixedSize(horizontal: false, vertical: true)
            Text(h.acts ? "Can run things and change files in its project" : "Only reads and answers").font(.system(size: fs(11))).foregroundStyle(.secondary)
            if helpers.asking == h.id { HelperQuestion(helper: h) }
        }
        .padding(sp(12)).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: rad(10)).strokeBorder(Color.primary.opacity(0.1)))
    }

    private func call(_ c: HelperCall) -> some View {
        let open = helpers.shownCall == c.id, running = c.isRunning
        return VStack(alignment: .leading, spacing: sp(6)) {
            Button { helpers.shownCall = open ? nil : c.id } label: {
                HStack(spacing: sp(8)) {
                    if running { ProgressView().controlSize(.mini) } else {
                        Image(systemName: c.error != nil || c.ended == nil ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(c.error != nil || c.ended == nil ? .orange : .green)
                    }
                    Text(verbatim: c.name).fontWeight(.semibold)
                    Text(verbatim: c.task.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                    Spacer(minLength: sp(8))
                    Text(verbatim: [c.from.map(ProjectNames.shown) ?? tr("You"), c.started.formatted(date: .abbreviated, time: .shortened), FlowPane.time(c.started, running ? nil : c.ended ?? c.started)].joined(separator: " · "))
                        .foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                }
                .font(.system(size: fs(12))).padding(.vertical, sp(3)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                VStack(alignment: .leading, spacing: sp(8)) {
                    Text(verbatim: c.task).font(.system(size: fs(12))).foregroundStyle(.secondary).textSelection(.enabled)
                    if let e = c.error { Text(verbatim: e).font(.system(size: fs(12), design: .monospaced)).foregroundStyle(.red).textSelection(.enabled) }
                    else if !c.answer.isEmpty { MarkdownView(c.answer) }
                    else { Text(running ? "Working…" : "It was cut off before answering.").font(.system(size: fs(12))).foregroundStyle(.secondary) }
                }
                .padding(sp(12)).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.04)))
            }
        }
    }
}

private struct HelperQuestion: View {
    let helper: Helper
    @FocusState private var focused: Bool
    var body: some View {
        @Bindable var s = HelperStore.shared
        HStack {
            TextField("What do you want it to do?", text: $s.question, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(1...5)
                .focused($focused).takesKeyboard($focused).onSubmit { s.ask(helper) }
            Button("Ask") { s.ask(helper) }.buttonStyle(.borderedProminent)
        }
        .font(.system(size: fs(12)))
    }
}

private struct HelperForm: View {
    @Environment(AppStore.self) private var store
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var s = HelperStore.shared
        let d = Binding(get: { s.draft ?? Helper(name: "", project: "", about: "") }, set: { s.draft = $0 })
        VStack(alignment: .leading, spacing: sp(12)) {
            field("Name") {
                TextField("Short and easy to say", text: d.name).textFieldStyle(.roundedBorder).frame(width: 260 * CGFloat(AppStore.shared.panelScale)).focused($focused).takesKeyboard($focused)
            }
            field("Project") {
                Picker("", selection: d.project) {
                    if !store.projects.contains(where: { $0.path == d.wrappedValue.project }) {
                        Text(verbatim: d.wrappedValue.project.isEmpty ? "–" : ProjectNames.shown(d.wrappedValue.project)).tag(d.wrappedValue.project)
                    }
                    ForEach(store.shownProjects) { Text(verbatim: ProjectNames.shown($0.path)).tag($0.path) }
                }
                .labelsHidden().fixedSize()
                Button("Another Folder…") {
                    let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
                    if p.runModal() == .OK, let u = p.url { s.draft?.project = u.path }
                }
            }
            field("What it can do") {
                VStack(alignment: .leading, spacing: sp(6)) {
                    TextEditor(text: d.about).font(.system(size: fc(13))).frame(height: 96).scrollContentBackground(.hidden).padding(sp(6))
                        .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.06)))
                    HStack(spacing: sp(8)) {
                        Button("Write It for Me") { s.writeAbout() }.disabled(s.isWriting || d.wrappedValue.project.isEmpty).help("An agent looks at the project and describes it; you can change the text")
                        if s.isWriting { ProgressView().controlSize(.small) }
                    }
                }
            }
            field("Agent") {
                Picker("", selection: d.agent) { ForEach([AgentKind.claude, .codex, .cursor], id: \.self) { Text(verbatim: $0.short).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Toggle("It can run things and change files in its project", isOn: d.acts)
            if let n = s.note { Text(verbatim: n).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Save") { s.save() }.buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                Button("Cancel") { s.draft = nil; s.note = nil }
            }
            Text("When you save it, Hypercoder writes a skill with its name for Claude, Codex and Cursor. Sessions already open in Codex or Cursor may need to be opened again to know it.")
                .font(.system(size: fs(11))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: fs(12)))
    }

    private func field<C: View>(_ name: LocalizedStringKey, @ViewBuilder _ c: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: sp(10)) {
            Text(name).font(.system(size: fs(11), weight: .semibold)).foregroundStyle(.secondary).frame(width: 110 * CGFloat(AppStore.shared.panelScale), alignment: .trailing)
            c()
        }
    }
}

/// Title of a panel shown in the center, with its own buttons and the one that closes it.
struct CenterHeader<C: View>: View {
    let icon: String
    let title: LocalizedStringKey
    @ViewBuilder let extra: () -> C
    var body: some View {
        HStack(spacing: sp(10)) {
            Image(systemName: icon).foregroundStyle(Color.accentColor)
            Text(title).font(.system(size: fs(14), weight: .bold))
            Spacer(minLength: 0)
            extra().font(.system(size: fs(12)))
            Button { FlowStore.shared.panel = nil } label: { Image(systemName: "xmark").font(.system(size: fs(11), weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Back to the session")
        }
        .padding(.horizontal, sp(16)).frame(height: PanelRows.top + PanelRows.title + PanelRows.boxInset + PanelRows.header)
    }
}

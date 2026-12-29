import SwiftUI

// A project from nothing: you write its name and the idea, and it makes the folder, starts git, creates the repository on
// GitHub if you want one, and opens the first session with the idea. It uses GitHub's own program (`gh`), with your account.

struct NewProject: Equatable {
    enum Repo: String, CaseIterable {
        case none, `private`, `public`
        var label: String { self == .none ? tr("None") : self == .private ? tr("Private") : tr("Public") }
    }
    struct Account: Equatable, Identifiable { let name: String, active: Bool; var id: String { name } }

    var name = "", idea = "", base = "", repo = Repo.none, account = "", agent = AgentKind.claude

    /// Its folder. Without what would make another folder, or hide it.
    var folder: String {
        let n = name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.newlines)).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        return String(n.drop { $0 == "." || $0 == " " })
    }
    var path: String { (base as NSString).appendingPathComponent(folder) }

    /// GitHub only takes letters without accents, numbers, dots, hyphens and underscores.
    var repoName: String {
        let plain = folder.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
        let parts = plain.unicodeScalars.split { !($0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || "._".unicodeScalars.contains($0))) }
        return parts.map { String(String.UnicodeScalarView($0)) }.joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-."))
    }

    /// What is missing to be able to create it.
    var isReady: Bool { !folder.isEmpty && !base.isEmpty && (repo == .none || !repoName.isEmpty && !account.isEmpty) }

    /// From what `gh auth status` says.
    static func accounts(_ status: String) -> [Account] {
        var out: [Account] = []
        for l in status.split(separator: "\n") {
            if let m = l.firstMatch(of: #/Logged in to github\.com account ([\w-]+)/#) { out.append(Account(name: String(m.1), active: false)) }
            if l.contains("Active account: true"), let last = out.popLast() { out.append(Account(name: last.name, active: true)) }
        }
        return out.sorted { $0.active && !$1.active }
    }

    /// Where most of your projects are.
    static func usualBase(_ projects: [String]) -> String? {
        let parents = Dictionary(grouping: projects.map { (normPath($0) as NSString).deletingLastPathComponent }, by: { $0 })
        return parents.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key
    }

    /// First message of the first session. The idea stays out of the files: the repository may be public.
    var opening: String? {
        let i = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !i.isEmpty else { return nil }
        let place = repo == .none ? tr("It has git, without a remote repository.") : repo == .private ? tr("Its repository is \(account)/\(repoName) on GitHub, private.") : tr("Its repository is \(account)/\(repoName) on GitHub, public: nothing private can go there.")
        return tr("New project: \(folder)") + "\n\n" + i + "\n\n" + tr("The folder has just been created and only has a README.md and a .gitignore.") + " " + place + " "
            + tr("Before writing any code, ask me what you need to know, propose a short plan that starts with the smallest version that is already useful, and wait for my answer.")
    }

    static let ignored = """
    .DS_Store
    .env
    .env.*
    !.env.example
    *.pem
    *.key
    *.p12
    *.log
    node_modules/
    __pycache__/
    .venv/
    .build/
    build/

    """
}

/// The steps, in order. Each one can be repeated: what is done is left as it is.
enum ProjectMaker {
    struct Failure: Error { let text: String }

    static func run(_ exe: String, _ args: [String], in folder: String?, more: [String: String] = [:]) -> (text: String, ok: Bool) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var env = ShellEnv.get().env.merging(more) { $1 }
        // Nobody is there to answer it.
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GH_PROMPT_DISABLED"] = "1"
        p.environment = env
        if let folder { p.currentDirectoryURL = URL(fileURLWithPath: folder) }
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = out
        do { try p.run() } catch { return (error.localizedDescription, false) }
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), p.terminationStatus == 0)
    }

    static var gh: String? {
        // A copy under test must not create anything in your account.
        if DebugSnapshot.isOn { return ProcessInfo.processInfo.environment["HYPERCODER_TEST_GH"] }
        return ShellEnv.which("gh", env: ShellEnv.get().env)
    }
    private static func git(_ args: [String], in folder: String, more: [String: String] = [:]) throws {
        let r = run("/usr/bin/git", args, in: folder, more: more)
        if !r.ok { throw Failure(text: String(r.text.suffix(600))) }
    }

    /// `mine`: the folder is from an earlier try of this same project.
    static func folder(_ n: NewProject, mine: Bool) throws {
        let fm = FileManager.default, url = URL(fileURLWithPath: n.path)
        var dir: ObjCBool = false
        guard fm.fileExists(atPath: n.base, isDirectory: &dir), dir.boolValue else { throw Failure(text: tr("“\(n.base)” doesn't exist.")) }
        if !mine, fm.fileExists(atPath: n.path) { throw Failure(text: tr("There is already a “\(n.folder)” there. Choose another name, or add it with ⌘O.")) }
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        for (name, text) in [("README.md", "# \(n.folder)\n"), (".gitignore", NewProject.ignored)] where !fm.fileExists(atPath: url.appendingPathComponent(name).path) {
            try text.write(to: url.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
    }

    static func start(_ n: NewProject) throws {
        if !FileManager.default.fileExists(atPath: n.path + "/.git") { try git(["init", "-q", "-b", "main"], in: n.path) }
        guard !run("/usr/bin/git", ["rev-parse", "-q", "--verify", "HEAD"], in: n.path).ok else { return }
        try git(["add", "README.md", ".gitignore"], in: n.path)
        try git(["commit", "-q", "-m", "First commit"], in: n.path)
    }

    static func publish(_ n: NewProject) throws {
        guard let gh else { throw Failure(text: tr("GitHub's program (gh) isn't installed.")) }
        // The key of that account goes only to these two programs, whichever is the active one.
        let key = run(gh, ["auth", "token", "--hostname", "github.com", "--user", n.account], in: nil)
        guard key.ok, !key.text.isEmpty else { throw Failure(text: tr("There is no access to \(n.account). Sign in from a terminal with “gh auth login”.")) }
        let more = ["GH_TOKEN": key.text]
        if !run("/usr/bin/git", ["remote", "get-url", "origin"], in: n.path).ok {
            let r = run(gh, ["repo", "create", "\(n.account)/\(n.repoName)", n.repo == .public ? "--public" : "--private", "--source", ".", "--remote", "origin"], in: n.path, more: more)
            if !r.ok { throw Failure(text: String(r.text.suffix(600))) }
        }
        try git(["-c", "credential.helper=", "-c", "credential.helper=!'\(gh)' auth git-credential", "push", "-q", "-u", "origin", "main"], in: n.path, more: more)
    }
}

@MainActor @Observable
final class ProjectCreator {
    static let shared = ProjectCreator()
    enum Step: Int, CaseIterable {
        case folder, git, repo
        func label(_ n: NewProject) -> String {
            switch self {
            case .folder: return tr("Folder")
            case .git: return tr("Git, with a first commit")
            case .repo: return tr("Repository \(n.account)/\(n.repoName) on GitHub")
            }
        }
    }

    var isShown = false
    var new = NewProject()
    var kind = ProjectKind.work
    private(set) var accounts: [NewProject.Account] = []
    /// Of your commits: in a public repository anyone can see it.
    private(set) var email = ""
    private(set) var working: Step?
    private(set) var done: Set<Step> = []
    private(set) var failure: String?
    /// The folder that this panel created, if it has to go on with it.
    @ObservationIgnored private var made: String?
    @ObservationIgnored private let defaults = UserDefaults.standard

    var hasGitHub: Bool { !accounts.isEmpty }

    func open(name: String = "") {
        guard working == nil else { isShown = true; return }
        let s = AppStore.shared
        s.showPicker = false; s.showTasks = false
        ReviewStore.shared.isShown = false; Journal.shared.isShown = false
        // Left halfway: it is still there.
        if made == nil {
            new = NewProject(name: name)
            new.base = defaults.string(forKey: "newProjectBase").flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil } ?? NewProject.usualBase(s.projects.map(\.path)) ?? Paths.home.path
            new.agent = s.currentPath.map(s.agent(for:)) ?? .claude
            kind = ProjectKind.of(new.base, kinds: s.projectKinds) ?? ProjectKind.guess(new.base)
            done = []; failure = nil
        }
        isShown = true
        Task {
            let found = await Task.detached { () -> ([NewProject.Account], String) in
                (ProjectMaker.gh.map { NewProject.accounts(ProjectMaker.run($0, ["auth", "status"], in: nil).text) } ?? [], ProjectMaker.run("/usr/bin/git", ["config", "user.email"], in: nil).text)
            }.value
            (accounts, email) = found
            guard made == nil else { return }
            let last = defaults.string(forKey: "newProjectAccount")
            new.account = (accounts.first { $0.name == last } ?? accounts.first)?.name ?? ""
            new.repo = hasGitHub ? defaults.string(forKey: "newProjectRepo").flatMap(NewProject.Repo.init) ?? .private : .none
        }
    }

    func chooseBase() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.directoryURL = URL(fileURLWithPath: new.base)
        p.prompt = tr("Choose")
        if p.runModal() == .OK, let u = p.url { new.base = normPath(u.path) }
    }

    func create() {
        guard new.isReady, working == nil else { return }
        let n = new, steps = Step.allCases.filter { $0 != .repo || n.repo != .none }, mine = made == n.path
        if !mine { done = [] }
        failure = nil
        Task {
            for step in steps where !done.contains(step) {
                working = step
                let error = await Task.detached { () -> String? in
                    do {
                        switch step {
                        case .folder: try ProjectMaker.folder(n, mine: mine)
                        case .git: try ProjectMaker.start(n)
                        case .repo: try ProjectMaker.publish(n)
                        }
                        return nil
                    } catch { return (error as? ProjectMaker.Failure)?.text ?? error.localizedDescription }
                }.value
                working = nil
                if let error { failure = error; return }
                done.insert(step)
                if step == .folder { made = n.path }
            }
            finish(n)
        }
    }

    /// Goes on without what failed.
    func openAnyway() {
        var n = new
        n.repo = .none
        finish(n)
    }
    var canOpenAnyway: Bool { failure != nil && done.contains(.git) }

    private func finish(_ n: NewProject) {
        let s = AppStore.shared
        defaults.set(n.base, forKey: "newProjectBase")
        if failure == nil { defaults.set(n.repo.rawValue, forKey: "newProjectRepo"); defaults.set(n.account, forKey: "newProjectAccount") }
        isShown = false
        made = nil; done = []; failure = nil
        if !s.projectKinds.isEmpty { s.setKind(kind, of: n.path) }
        s.addProject(n.path, via: "new")
        guard let project = s.currentPath, normPath(project) == normPath(n.path), s.isInstalled(n.agent) else { return }
        FlowStore.shared.panel = nil
        s.launch(id: UUID().uuidString.lowercased(), project: project, cwd: project, resume: false, kind: n.agent, opening: n.opening.map { ["--", $0] } ?? [])
    }
}

struct NewProjectPanel: View {
    @Environment(AppStore.self) private var store
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var c = ProjectCreator.shared
        let busy = c.working != nil, begun = busy || !c.done.isEmpty
        VStack(alignment: .leading, spacing: sp(14)) {
            Text("New project").font(.system(size: fs(15), weight: .semibold))
            VStack(alignment: .leading, spacing: sp(12)) {
                TextField("Name", text: $c.new.name).textFieldStyle(.roundedBorder).font(.system(size: fs(14))).focused($focused)
                field("The idea") {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $c.new.idea).font(.system(size: fs(13))).scrollContentBackground(.hidden).padding(sp(4))
                        if c.new.idea.isEmpty { Text("What it is for, who will use it, what it has to do first…").font(.system(size: fs(13))).foregroundStyle(.tertiary).padding(.horizontal, sp(9)).padding(.vertical, sp(4)).allowsHitTesting(false) }
                    }
                    .frame(height: 96 * CGFloat(store.panelScale))
                    .background(RoundedRectangle(cornerRadius: rad(6)).fill(Color.primary.opacity(0.05)))
                }
                field("Folder") {
                    HStack {
                        Text(verbatim: ((c.new.base as NSString).abbreviatingWithTildeInPath as NSString).appendingPathComponent(c.new.folder)).lineLimit(2).truncationMode(.middle).foregroundStyle(.secondary)
                        Spacer(minLength: sp(8))
                        Button("Choose…") { c.chooseBase() }
                    }
                }
                field("Repository on GitHub") {
                    if c.hasGitHub {
                        HStack {
                            Picker("", selection: $c.new.repo) { ForEach(NewProject.Repo.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
                            if c.new.repo != .none {
                                if c.accounts.count > 1 {
                                    Picker("", selection: $c.new.account) { ForEach(c.accounts) { Text(verbatim: $0.name).tag($0.name) } }.labelsHidden().fixedSize()
                                } else { Text(verbatim: c.new.account).foregroundStyle(.secondary) }
                                if !c.new.repoName.isEmpty { Text(verbatim: "/ " + c.new.repoName).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                            }
                        }
                        if c.new.repo == .public {
                            Label(c.email.isEmpty ? tr("Anyone will see its files and its commits. The idea isn't put there.") : tr("Anyone will see its files and its commits, signed with \(c.email). The idea isn't put there."), systemImage: "eye")
                                .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        }
                    } else { Text("To create it from here, install GitHub's program (gh) and sign in with “gh auth login”.").foregroundStyle(.secondary) }
                }
                HStack(spacing: sp(20)) {
                    field("First session") {
                        Picker("", selection: $c.new.agent) { ForEach([AgentKind.claude, .codex, .cursor], id: \.self) { Text(verbatim: $0.label).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    if !store.projectKinds.isEmpty {
                        field("Kind") { Picker("", selection: $c.kind) { ForEach(ProjectKind.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize() }
                    }
                }
            }
            .disabled(begun)
            if begun || c.failure != nil {
                VStack(alignment: .leading, spacing: sp(4)) {
                    ForEach(ProjectCreator.Step.allCases.filter { $0 != .repo || c.new.repo != .none }, id: \.self) { s in
                        HStack(spacing: sp(6)) {
                            if c.working == s { ProgressView().controlSize(.small).frame(width: 14, height: 14) } else {
                                Image(systemName: c.done.contains(s) ? "checkmark.circle.fill" : "circle").foregroundStyle(c.done.contains(s) ? .green : .secondary).frame(width: 14)
                            }
                            Text(verbatim: s.label(c.new))
                        }
                    }
                    if let f = c.failure { Text(verbatim: f).foregroundStyle(.red).textSelection(.enabled).lineLimit(8).fixedSize(horizontal: false, vertical: true) }
                }
            }
            HStack {
                Text(c.new.idea.isEmpty ? "Without an idea, the session opens empty." : "The session starts with the idea, and asks you before writing code.").font(.system(size: fs(11.5))).foregroundStyle(.secondary)
                Spacer()
                Button("Close") { c.isShown = false }.keyboardShortcut(.cancelAction)
                if c.canOpenAnyway { Button("Open Without a Repository") { c.openAnyway() } }
                Button(c.failure == nil ? "Create and Start" : "Try Again") { c.create() }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent).disabled(!c.new.isReady || busy)
                Hint("⌘⏎")
            }
        }
        .font(.system(size: fs(12.5)))
        .padding(sp(18))
        .frame(width: min(620 * CGFloat(max(1, store.panelScale)), 860))
        .pickerCard()
        .takesKeyboard($focused)
        .explains("new-project")
    }

    private func field<C: View>(_ name: LocalizedStringKey, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: sp(4)) {
            Text(name).font(.system(size: fs(11.5), weight: .medium)).foregroundStyle(.secondary)
            content()
        }
    }
}

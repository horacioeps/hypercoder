import SwiftUI

// The last work of several sessions, checked at once by a different agent: what Codex did is read by Claude, and so on.
// Each check is a workflow run of one step, so its answer is also kept in the results of the workflows.

enum CrossReview {
    /// How far back a session counts as recent.
    static let hours = 24.0

    /// Without a choice of yours, one that isn't the one that did the work.
    static func reviewer(of kind: AgentKind, chosen: AgentKind?) -> AgentKind { chosen ?? (kind == .claude ? .codex : .claude) }

    static func step(_ kind: AgentKind) -> FlowStep {
        FlowStep(name: tr("\(kind.label) reviews"), agent: kind, prompt: tr("Another agent did this work in this folder. Check it: read the files it says it has changed or used, and look for mistakes, things left undone, unsupported claims and anything that isn't what was asked. Don't change anything.") + "\n\n"
                 + tr("Your first line must be exactly “FAULTS: n”, where n is how many real problems you have found (0 if none). Then explain each one in a few lines, from most to least serious: what is wrong, where (file and line) and how to see it. Leave out matters of taste.") + "\n\n{{prompt}}",
                 x: FlowLayout.x(0), y: FlowLayout.y(0))
    }

    /// The number in its first line, and the rest. Nil: it didn't say it.
    static func read(_ answer: String) -> (faults: Int?, text: String) {
        guard let m = answer.firstMatch(of: #/(?m)^[\s*#`“"]*FAULTS:\s*\**\s*(\d+)[*`”".]*\s*$/#) else { return (nil, answer) }
        var rest = answer
        rest.removeSubrange(m.range)
        return (Int(m.1), rest.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// What goes to the session that did the work.
    static func feedback(_ text: String, from kind: AgentKind) -> String {
        tr("\(kind.label) has reviewed your last work and says this. Check each point: correct the ones that are right and tell me which ones you dismiss, and why.") + "\n\n" + text
    }
}

@MainActor @Observable
final class ReviewStore {
    static let shared = ReviewStore()
    struct Item: Identifiable, Equatable { let id: String, title: String, cwd: String, project: String, kind: AgentKind, at: Date, waiting: Bool, file: URL }

    var isShown = false
    var chosen: Set<String> = []
    /// Nil: another one than the one that did the work.
    var reviewer: AgentKind?
    private(set) var items: [Item] = []
    /// Waiting for their turn: two at a time, or the limits of the plans and the memory would go at once.
    private var queue: [Item] = []
    static let atOnce = 2

    func open() {
        let s = AppStore.shared
        s.showPicker = false
        s.showTasks = false
        Journal.shared.isShown = false
        ProjectCreator.shared.isShown = false
        load()
        chosen = Set(items.filter { $0.waiting && !isReviewed($0) }.map(\.id))
        isShown = true
    }

    func load() {
        let s = AppStore.shared, now = Date()
        var seen = Set<String>()
        items = s.scanned.values.joined().filter { x in
            now.timeIntervalSince(x.modified) < CrossReview.hours * 3600 && !s.isHidden(x.cwd) && !s.isArchived(x.id)
                && !Self.isBusy(s.state(of: x.id)) && seen.insert(x.id).inserted
        }.map { x in
            Item(id: x.id, title: s.title(of: x), cwd: x.cwd, project: s.projectPath(of: x), kind: x.kind ?? .claude, at: x.modified,
                 waiting: s.attention.contains(x.id) || s.toReview.contains(x.id) || s.state(of: x.id) == .waiting, file: x.file)
        }.sorted { ($0.waiting ? 1 : 0, $0.at) > ($1.waiting ? 1 : 0, $1.at) }
    }

    private static func isBusy(_ state: RowState) -> Bool {
        if case .elsewhere(_, let busy) = state { return busy }
        return state == .working
    }

    /// Its last review, whatever its result.
    func run(_ id: String) -> FlowRun? { FlowStore.shared.runs.first { $0.data.review == true && $0.data.origin == id } }
    /// Nothing has been said in it since its last review.
    func isReviewed(_ i: Item) -> Bool { run(i.id).map { !$0.wasStopped && !$0.failed && $0.data.started > i.at } ?? false }
    func isQueued(_ id: String) -> Bool { queue.contains { $0.id == id } }
    var running: Int { FlowStore.shared.running.filter { $0.data.review == true }.count }
    var isWorking: Bool { running > 0 || !queue.isEmpty }

    func start() {
        queue += items.filter { chosen.contains($0.id) && !isQueued($0.id) && run($0.id)?.isRunning != true }
        chosen = []
        next()
    }

    func stop() {
        queue = []
        for r in FlowStore.shared.running where r.data.review == true { r.stop() }
    }

    private func next() {
        while running < Self.atOnce, !queue.isEmpty {
            let i = queue.removeFirst(), s = AppStore.shared
            let text = FlowStore.starting(s.messages(of: i.kind, file: i.file))
            guard !text.isEmpty else { continue } // nothing answered yet
            let k = CrossReview.reviewer(of: i.kind, chosen: reviewer)
            // A very long answer: its end, where it says what it did.
            let w = Workflow(name: tr("Review: \(i.title)"), steps: [CrossReview.step(k)])
            FlowStore.shared.startReview(FlowRun(w, prompt: text.count > 60_000 ? "…" + text.suffix(60_000) : text, project: i.project, origin: i.id)) { ReviewStore.shared.next() }
        }
    }

    /// Opens the session and leaves the review written in it, without sending it.
    func handOver(_ i: Item, _ r: FlowRun) {
        isShown = false
        let s = AppStore.shared, text = CrossReview.feedback(CrossReview.read(r.final).text, from: r.data.steps.first?.agent ?? .claude)
        s.jump(to: i.id, cwd: i.cwd)
        if s.terminals[i.id]?.running != true, let row = s.row(i.id, in: i.project) { s.open(row, project: i.project) }
        Task {
            // Just opened, it takes a while to take text.
            for n in 0..<60 {
                if let t = s.terminals[i.id], t.running, t.view.getTerminal().bracketedPasteMode, n == 0 || s.live.contains(where: { $0.pid == t.pid }) {
                    if n > 0 { try? await Task.sleep(for: .seconds(1)) }
                    FlowStore.shared.insert(text, into: i.id)
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
            NSSound.beep()
        }
    }
}

struct ReviewPanel: View {
    @Environment(AppStore.self) private var store
    @State private var open: String?
    private var review: ReviewStore { .shared }

    var body: some View {
        @Bindable var r = ReviewStore.shared
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: sp(10)) {
                VStack(alignment: .leading, spacing: sp(2)) {
                    Text("Review with another model").font(.system(size: fs(15), weight: .semibold))
                    Text("Another agent reads the last work of each session you choose and lists its faults. It changes nothing.")
                        .font(.system(size: fs(11.5))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Picker("Checked by", selection: $r.reviewer) {
                    Text("A different one").tag(AgentKind?.none)
                    Divider()
                    ForEach([AgentKind.claude, .codex, .cursor], id: \.self) { Text(verbatim: $0.label).tag(AgentKind?.some($0)) }
                }
                .fixedSize()
            }
            .padding(sp(14))
            Divider()
            if review.items.isEmpty {
                Text("No session has answered in the last 24 hours.").font(.system(size: fs(12.5))).foregroundStyle(.secondary).padding(sp(16))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: sp(2)) {
                    ForEach(review.items) { i in row(i) }
                }
                .padding(sp(8))
            }
            .frame(maxHeight: 460).fixedSize(horizontal: false, vertical: review.items.count < 7 && open == nil)
            Divider()
            HStack {
                let n = review.chosen.count
                Button(n == review.items.count && n > 0 ? "Choose none" : "Choose all") { r.chosen = n == review.items.count ? [] : Set(review.items.map(\.id)) }
                    .buttonStyle(.link).font(.system(size: fs(11.5)))
                Text("Each review counts towards the limits of the plan of its agent. Two run at once.")
                    .font(.system(size: fs(11))).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
                if review.isWorking { Button("Stop") { review.stop() } }
                Button("Close") { r.isShown = false }.keyboardShortcut(.cancelAction)
                Button(n == 1 ? tr("Review 1 session") : tr("Review \(n) sessions")) { review.start() }
                    .keyboardShortcut(.defaultAction).disabled(n == 0)
            }
            .padding(sp(12))
        }
        .frame(width: 760)
        .pickerCard()
        .explains("review-sessions")
    }

    @ViewBuilder private func row(_ i: ReviewStore.Item) -> some View {
        let run = review.run(i.id), queued = review.isQueued(i.id), busy = queued || run?.isRunning == true
        VStack(alignment: .leading, spacing: sp(6)) {
            HStack(spacing: sp(8)) {
                Toggle("", isOn: Binding(get: { review.chosen.contains(i.id) }, set: { if $0 { review.chosen.insert(i.id) } else { review.chosen.remove(i.id) } }))
                    .toggleStyle(.checkbox).labelsHidden().disabled(busy)
                Circle().fill(i.waiting ? Color.orange : Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: sp(1)) {
                    Text(verbatim: i.title).font(.system(size: fs(12.5), weight: .medium)).lineLimit(1)
                    Text(verbatim: "\(ProjectNames.shown(i.project)) · \(compactAge(i.at)) · \(i.kind.short) → \(CrossReview.reviewer(of: i.kind, chosen: review.reviewer).short)")
                        .font(.system(size: fs(10.5))).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: sp(8))
                if queued { Text("In the queue").font(.system(size: fs(11))).foregroundStyle(.secondary) }
                else if let run { result(i, run) }
            }
            if open == i.id, let run, !run.isRunning, !queued {
                let step = run.data.steps.first
                VStack(alignment: .leading, spacing: sp(8)) {
                    ScrollView {
                        MarkdownView(run.failed ? step.map { run.result($0.id).text } ?? "" : CrossReview.read(run.final).text).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 260)
                    if !run.failed, !run.wasStopped {
                        Button("Take it to the session") { review.handOver(i, run) }.controlSize(.small)
                            .help("Opens the session with the review written, for you to send it")
                    }
                }
                .padding(sp(10)).background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.04)))
            }
        }
        .padding(.horizontal, sp(8)).padding(.vertical, sp(5))
    }

    @ViewBuilder private func result(_ i: ReviewStore.Item, _ run: FlowRun) -> some View {
        if run.isRunning {
            HStack(spacing: sp(5)) { ProgressView().controlSize(.mini); Text("Reviewing…").font(.system(size: fs(11))).foregroundStyle(.secondary) }
        } else if !run.wasStopped {
            let n = CrossReview.read(run.final).faults
            Button { open = open == i.id ? nil : i.id } label: {
                HStack(spacing: sp(4)) {
                    if run.failed { Text("It couldn't").foregroundStyle(.orange) }
                    else if n == 0 { Label("No faults", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    else if let n { Text(n == 1 ? tr("1 fault") : tr("\(n) faults")).foregroundStyle(.red) }
                    else { Text("Reviewed") }
                    if run.data.started < i.at { Text("(before its last answer)").foregroundStyle(.secondary) }
                    Image(systemName: open == i.id ? "chevron.down" : "chevron.right").font(.system(size: fs(9), weight: .semibold)).foregroundStyle(.secondary)
                }
                .font(.system(size: fs(11.5), weight: .medium)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// At the top of the open sessions: how the reviews are going, or the way in.
struct ReviewButton: View {
    var body: some View {
        let r = ReviewStore.shared
        Button { r.open() } label: {
            HStack(spacing: sp(5)) {
                if r.isWorking { ProgressView().controlSize(.mini) } else { Image(systemName: "checklist.checked").font(.system(size: fs(11))) }
                Text(r.isWorking ? "Reviewing…" : "Review…").font(.system(size: fs(11.5)))
                Hint("⌥⌘R")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered).controlSize(.small)
        .help("Another agent looks for faults in the work of the sessions you choose").explains("review-sessions")
    }
}

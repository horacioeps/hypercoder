import SwiftUI

// After a restart, the sessions that were working when Hypercoder closed are told to go on, and carry a mark until you write in them.

enum ContinueRules {
    /// Older than this, you may not want it any more: it only goes to the reminder.
    static let oldest = 24.0 * 3600
    /// Cut again so soon after going on by itself: maybe that is what brings the app down.
    static let again = 10.0 * 60
    /// How long to wait for a session to be ready.
    static let patience = 10.0 * 60

    /// Of the cut ones, those that go on: cut this time, open here, recent, and not in a loop.
    static func chosen(_ cut: [CutSession], before: [CutSession], openHere: Set<String>, continued: [String: Double], now: Date) -> [CutSession] {
        let old = Set(before.map(\.info.sessionId))
        return cut.filter { c in
            let id = c.info.sessionId
            return !old.contains(id) && openHere.contains(id) && now.timeIntervalSince(c.at) < oldest
                && c.at.timeIntervalSince1970 - (continued[id] ?? 0) > again
        }
    }

    /// The marks that stay: you haven't written since. Its own message also counts as one, a moment after.
    static func marked(_ continued: [String: Double], live: [LiveInfo]) -> Set<String> {
        Set(continued.keys).subtracting(live.filter { l in continued[l.sessionId].map { l.promptedAt / 1000 > $0 + 30 } ?? false }.map(\.sessionId))
    }

    static var usual: String {
        tr("Hypercoder was restarted while you were working, and this message is sent automatically. Go on from where you were: first check what was already done, so as not to repeat it. If you were waiting for an answer from me, ask me again. Write in the language of our conversation.")
    }
}

@MainActor @Observable
final class AutoContinue {
    static let shared = AutoContinue()
    @ObservationIgnored private let defaults = UserDefaults.standard

    var isOn = UserDefaults.standard.object(forKey: "autoContinue") as? Bool ?? true { didSet { defaults.set(isOn, forKey: "autoContinue"); if !isOn { waiting = [] } } }
    /// Nil, the usual one.
    var ownText = UserDefaults.standard.string(forKey: "autoContinueText") { didSet { defaults.set(ownText, forKey: "autoContinueText") } }
    /// Sessions that went on by themselves and you haven't written in since.
    private(set) var marked = Set(UserDefaults.standard.stringArray(forKey: "autoContinuedMarks") ?? [])
    @ObservationIgnored private var continued = UserDefaults.standard.dictionary(forKey: "autoContinuedAt") as? [String: Double] ?? [:]
    @ObservationIgnored private var waiting: [CutSession] = []
    @ObservationIgnored private var since = Date()

    /// Once the open ones have been launched again.
    func plan(before: [CutSession]) {
        guard isOn else { return }
        let s = AppStore.shared
        since = Date()
        waiting = ContinueRules.chosen(s.cutSessions.filter { !NightStore.shared.keeps($0.info.sessionId) }, before: before, openHere: Set(s.terminals.values.filter { $0.remote == nil }.map(\.sessionId)), continued: continued, now: since)
    }

    /// Every few seconds: one at a time, when it is ready to be written to.
    func tick() {
        let s = AppStore.shared
        let left = marked.intersection(ContinueRules.marked(continued.filter { marked.contains($0.key) }, live: s.live))
        if left != marked { keep(left) }
        guard !waiting.isEmpty else { return }
        if Date().timeIntervalSince(since) > ContinueRules.patience { waiting = []; return }
        // Taken off the reminder, or written in by you: it is yours already.
        waiting.removeAll { c in !s.cutSessions.contains { $0.info.sessionId == c.info.sessionId } || s.terminals[c.info.sessionId].map { !$0.running || $0.draft.hasDraft } ?? true }
        guard let i = waiting.firstIndex(where: { c in
            guard let t = s.terminals[c.info.sessionId], t.hasBox, TerminalPrompt.detect(in: t.view.getTerminal()) == nil else { return false }
            return t.kind != .claude || s.live.contains { $0.sessionId == t.sessionId && $0.pid == t.pid && $0.status == "idle" }
        }) else { return }
        let id = waiting.remove(at: i).info.sessionId, now = Date().timeIntervalSince1970
        continued = continued.filter { now - $0.value < 7 * 86_400 }
        continued[id] = now
        defaults.set(continued, forKey: "autoContinuedAt")
        keep(marked.union([id]))
        let own = ownText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        s.send(own.isEmpty ? ContinueRules.usual : own, to: id)
        // The agents that don't say when they were written to would stay in the reminder.
        s.forgetCut(id)
        ActivityLog.write("session-continued", project: s.terminals[id]?.project ?? "", "id=\(id)")
    }

    func unmark(_ id: String) { keep(marked.subtracting([id])) }
    private func keep(_ m: Set<String>) {
        marked = m
        defaults.set(Array(m), forKey: "autoContinuedMarks")
        AppStore.shared.tick += 1
    }
}

/// Beside the name of the session, in every list.
struct ContinuedMark: View {
    let id: String
    var body: some View {
        if AutoContinue.shared.marked.contains(id) {
            Button { AutoContinue.shared.unmark(id) } label: {
                Image(systemName: "arrow.clockwise.circle.fill").font(.system(size: fs(11.5), weight: .semibold)).foregroundStyle(.mint)
            }
            .buttonStyle(.plain)
            .help("It went on by itself after a restart. The mark goes when you write in it, or with a click.")
            .accessibilityLabel(Text("It went on by itself after a restart"))
            .explains("cut")
        }
    }
}

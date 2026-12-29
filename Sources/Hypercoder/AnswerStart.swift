import AppKit
import SwiftTerm

// ⌘↑ goes to the start of the agent's last answer, and again to the one before; ⌘↓ comes back to the end.
// The agents draw their own screen and scroll it themselves, so in the terminal the wheel is turned for you
// until the first words of the answer show up.

/// What tells where each answer starts.
enum AnswerStart {
    /// Rows of the screen joined to compare: the terminal breaks lines where it likes.
    static let length = 36

    /// The last text of each of the agent's turns: what it says before, between tools, is not the answer.
    static func answers(_ msgs: [PreviewMessage]) -> [PreviewMessage] {
        var out: [PreviewMessage] = [], last: PreviewMessage?
        for m in msgs {
            switch m.kind {
            case .user: if let l = last { out.append(l) }; last = nil
            case .assistant: if !m.text.allSatisfy(\.isWhitespace) { last = m }
            case .tools: break
            }
        }
        return out + (last.map { [$0] } ?? [])
    }

    /// Letters and digits an answer begins with, without what the terminal doesn't draw.
    static func key(_ markdown: String) -> String {
        let shown = markdown.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }.joined(separator: "\n")
            .replacingOccurrences(of: "\\]\\([^)]*\\)", with: "]", options: .regularExpression)
        return String(FinishedTurn.key(shown).prefix(length))
    }

    /// Rows where an answer starts, from the top: the row and which answer. The lowest gets the most recent of the equal ones.
    static func visible(rows: [String], keys: [String]) -> [(row: Int, answer: Int)] {
        let drawn = rows.map { FinishedTurn.key($0) }
        var out: [(row: Int, answer: Int)] = [], before = keys.count
        for r in rows.indices.reversed() where !drawn[r].isEmpty {
            var text = ""
            for d in drawn[r...] { text += d; if text.count >= length { break } }
            guard let i = keys[..<before].lastIndex(where: { !$0.isEmpty && text.hasPrefix($0) }) else { continue }
            out.append((r, i)); before = i
        }
        return out.reversed()
    }

    /// Your last message, when the conversation can't be read here (sessions on a server). Not the box where you write,
    /// nor the first rows, where Claude keeps your message in sight while its answer goes by.
    static func lastPrompt(rows: [String]) -> Int? {
        rows.indices.last { r in
            guard r >= 2, let c = rows[r].first(where: { !$0.isWhitespace }), "❯›".contains(c), rows[r].count > 3 else { return false }
            return !rows[r - 1].contains("──")
        }
    }
}

/// Turns the wheel of a terminal until what is looked for shows up.
@MainActor final class AnswerJump {
    static let shared = AnswerJump()
    private var task: Task<Void, Never>?
    /// For the tests: how the last one ended.
    private(set) var result = ""

    /// `keys`: how each answer begins, the oldest first; empty = go by your last message.
    func up(_ view: TerminalView, keys: [String], failed: @escaping () -> Void) {
        task?.cancel()
        task = Task {
            let found = await self.search(view, keys)
            if !Task.isCancelled { result = found ? "found" : "not found"; if !found { failed() } }
        }
    }

    func down(_ view: TerminalView) {
        task?.cancel()
        task = Task { await self.toEnd(view); result = "end" }
    }

    private func search(_ v: TerminalView, _ keys: [String]) async -> Bool {
        var target = keys.count - 1
        func place() -> Int? {
            let rows = Self.rows(v)
            return keys.isEmpty ? AnswerStart.lastPrompt(rows: rows) : AnswerStart.visible(rows: rows, keys: keys).first { $0.answer <= target }?.row
        }
        if let first = AnswerStart.visible(rows: Self.rows(v), keys: keys).first {
            guard first.answer > 0 else { target = 0; return await settle(v, place) }
            target = first.answer - 1
        } else {
            await toEnd(v)
            if place() != nil { return await settle(v, place) }
        }
        let until = Date().addingTimeInterval(20)
        while Date() < until, !Task.isCancelled {
            guard await turn(v, 4) else { return false }
            if place() != nil { return await settle(v, place) }
        }
        return false
    }

    /// Leaves it near the top, so what follows can be read.
    private func settle(_ v: TerminalView, _ place: () -> Int?) async -> Bool {
        while !Task.isCancelled, let r = place(), r > 4 { guard await turn(v, -1) else { break } }
        if place() == nil { _ = await turn(v, 1) }
        return true
    }

    private func toEnd(_ v: TerminalView) async {
        let until = Date().addingTimeInterval(8)
        while Date() < until, !Task.isCancelled { guard await turn(v, -20) else { return } }
    }

    /// Several notches of the wheel, upwards if positive; false if nothing moved: there is no more.
    private func turn(_ v: TerminalView, _ notches: Int) async -> Bool {
        let before = Self.moving(v)
        Self.wheel(v, notches)
        for _ in 0..<20 {
            try? await Task.sleep(nanoseconds: 15_000_000)
            if Task.isCancelled { return false }
            if Self.moving(v) != before {
                try? await Task.sleep(nanoseconds: 20_000_000) // it may be halfway through drawing
                return true
            }
        }
        return false
    }

    private static func wheel(_ v: TerminalView, _ notches: Int) {
        let t = v.getTerminal(), up = notches > 0
        if t.mouseMode != .off {
            let flags = t.encodeButton(button: up ? 4 : 5, release: false, shift: false, meta: false, control: false)
            for _ in 0..<abs(notches) { t.sendEvent(buttonFlags: flags, x: t.cols / 2, y: t.rows / 3, pixelX: Int(v.bounds.width / 2), pixelY: Int(v.bounds.height / 3)) }
        } else if t.isCurrentBufferAlternate {
            v.send(txt: up ? "\u{1b}[5~" : "\u{1b}[6~")
        } else if up { v.scrollUp(lines: notches * 3) } else { v.scrollDown(lines: -notches * 3) }
    }

    static func rows(_ v: TerminalView) -> [String] {
        let t = v.getTerminal()
        return (0..<t.rows).map { t.getLine(row: $0)?.translateToString(trimRight: true) ?? "" }
    }
    /// The upper part: below, the agent may be moving its clock.
    private static func moving(_ v: TerminalView) -> [String] { let r = rows(v); return Array(r.prefix(r.count * 3 / 5)) }
}

extension AppStore {
    /// ⌘↑ and ⌘↓. False = nothing to do with them here, so the key goes on its way.
    func answerKey(up: Bool) -> Bool {
        guard promptSession != nil else { return false }
        // With something written, they move through that text.
        if let t = NSApp.keyWindow?.firstResponder as? NSTextView, !t.string.isEmpty { return false }
        perform(up ? .answerStart : .answerEnd)
        return true
    }

    func goToAnswer(up: Bool, in t: TerminalSession, tries: Int = 15) {
        if showsChat(t) { chatJump = ChatJump(up: up); return }
        guard up else { AnswerJump.shared.down(t.view); return }
        refreshPreviewIfNeeded()
        // With the last answer missing, it would go to the one before.
        if loadingConversation.contains(t.sessionId), tries > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                MainActor.assumeIsolated { if self?.promptSession === t { self?.goToAnswer(up: up, in: t, tries: tries - 1) } }
            }
            return
        }
        let keys = (t.remote == nil ? conversations[t.sessionId] : nil).map { AnswerStart.answers($0).map { AnswerStart.key($0.text) } } ?? []
        AnswerJump.shared.up(t.view, keys: keys) { [weak self] in self?.say(tr("The start of the answer was not found")) }
    }
}

/// Asked to the chat on screen; the id makes two in a row different.
struct ChatJump: Equatable { let up: Bool; let id = UUID() }

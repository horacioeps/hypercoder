import AppKit

/// One of Claude's finished answers: when it ended and what identifies it on the terminal's screen.
struct FinishedTurn: Equatable {
    let date: Date
    /// Letters and digits of the answer (the terminal draws the same text with other line breaks and symbols).
    let answer: String
    /// Letters and digits of your next message; nil for the last answer.
    let next: String?

    static func key(_ s: some StringProtocol) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })).lowercased()
    }

    /// Text of an answer without the parts the terminal doesn't show (link targets).
    private static func plain(_ markdown: String) -> String {
        markdown.replacingOccurrences(of: "\\]\\([^)]*\\)", with: "]", options: .regularExpression)
    }

    static func from(_ msgs: [PreviewMessage]) -> [FinishedTurn] {
        msgs.indices.compactMap { i in
            guard let date = msgs[i].finished else { return nil }
            let next = msgs[(i + 1)...].first { $0.kind == .user }
            return FinishedTurn(date: date, answer: key(plain(msgs[i].text)), next: next.map { key($0.text) })
        }
    }

    /// Where to write each time: the blank row between an answer and your next message, or the input box.
    /// Only when the answer is recognised without doubt; a time in the wrong place is worse than none.
    static func labels(rows: [String], turns: [FinishedTurn]) -> [Int: Date] {
        var out: [Int: Date] = [:]
        for r in rows.indices.dropFirst(2) where rows[r - 1].allSatisfy(\.isWhitespace) {
            let isPrompt = rows[r].hasPrefix("❯")
            let isInputBox = rows[r].hasPrefix("──") && r + 1 < rows.count && rows[r + 1].hasPrefix("❯")
            guard isPrompt || isInputBox else { continue }
            guard let above = rows[..<(r - 1)].last(where: { !$0.allSatisfy(\.isWhitespace) }) else { continue }
            // Claude Code already says when it ended («✻ Cogitated for 1s · done 9:58 PM»).
            if let c = above.first, "✻✽✶✳✢".contains(c) { continue }
            let tail = key(above)
            let ends = turns.filter { !tail.isEmpty && $0.answer.hasSuffix(tail) }
            let found: [FinishedTurn]
            if isInputBox {
                found = ends.filter { $0.next == nil }
            } else {
                let prompt = key(rows[r])
                let asked = turns.filter { !prompt.isEmpty && $0.next?.hasPrefix(prompt) == true }
                let both = ends.filter { asked.contains($0) }
                // Commands such as /model aren't in the conversation: the answer alone, if long enough.
                found = !both.isEmpty ? both : tail.isEmpty ? asked : tail.count >= 12 ? ends : []
            }
            if found.count == 1 { out[r - 1] = found[0].date }
        }
        return out
    }
}

/// «23 dic, 16:26», with the year only when it isn't this one.
func finishedText(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: AppLanguage.isSpanish ? "es_ES" : "en_US")
    let sameYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
    f.setLocalizedDateFormatFromTemplate(sameYear ? "dMMMjmm" : "dMMMyyyyjmm")
    return f.string(from: date)
}

/// Small text over a blank row of the terminal; clicks go through it.
final class TurnTimeLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

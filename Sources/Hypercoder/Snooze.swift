import SwiftUI

// Snoozing a session: the panel to choose when it comes back, and the reminder on that day.

/// How far a session was sent, whatever the day it was done: «tomorrow at 9:00», «Monday next week at 9:00».
struct SnoozeRule: Codable, Hashable {
    /// Exactly one is used: hours from now, days from today, or a weekday (1 = Sunday) of next week.
    var hours: Int?
    var days: Int?
    var weekday: Int?
    /// Minutes since midnight; not for hours.
    var time = 0

    static func from(_ now: Date, to until: Date, calendar: Calendar = .current) -> SnoozeRule {
        let c = calendar.dateComponents([.hour, .minute, .weekday], from: until)
        let time = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: until)).day ?? 0
        if days > 2, let next = calendar.date(byAdding: .weekOfYear, value: 1, to: now), calendar.isDate(next, equalTo: until, toGranularity: .weekOfYear) {
            return SnoozeRule(weekday: c.weekday, time: time)
        }
        return SnoozeRule(days: days, time: time)
    }

    func date(from now: Date, calendar: Calendar = .current) -> Date? {
        if let hours { return now.addingTimeInterval(Double(hours) * 3600) }
        let day: Date?
        if let days { day = calendar.date(byAdding: .day, value: days, to: now) }
        else if let weekday, let next = calendar.date(byAdding: .weekOfYear, value: 1, to: now), let week = calendar.dateInterval(of: .weekOfYear, for: next) {
            day = calendar.date(byAdding: .day, value: (weekday - calendar.firstWeekday + 7) % 7, to: week.start)
        } else { day = nil }
        return day.flatMap { calendar.date(bySettingHour: time / 60, minute: time % 60, second: 0, of: $0) }
    }

    @MainActor var label: String {
        if let hours { return hours == 1 ? tr("In 1 hour") : tr("In \(hours) hours") }
        let at = String(format: "%d:%02d", time / 60, time % 60)
        if let weekday { return tr("\(Calendar.current.weekdaySymbols[(weekday - 1) % 7]) next week, \(at)") }
        switch days ?? 0 {
        case 0: return tr("Today at \(at)")
        case 1: return tr("Tomorrow at \(at)")
        default: return tr("In \(days ?? 0) days at \(at)")
        }
    }
}

/// What you choose most, to have it at hand.
struct SnoozeUse: Codable, Equatable {
    let rule: SnoozeRule
    var count: Int
    var last: Date

    static func adding(_ rule: SnoozeRule, to list: [SnoozeUse], now: Date) -> [SnoozeUse] {
        var l = list
        if let i = l.firstIndex(where: { $0.rule == rule }) { l[i].count += 1; l[i].last = now } else { l.append(SnoozeUse(rule: rule, count: 1, last: now)) }
        return Array(l.sorted { ($0.count, $0.last) > ($1.count, $1.last) }.prefix(40))
    }
    /// The ones that still make sense now, each moment only once.
    static func top(_ list: [SnoozeUse], now: Date, calendar: Calendar = .current, max: Int = 6) -> [(rule: SnoozeRule, date: Date)] {
        var seen = Set<Date>()
        return Array(list.compactMap { u in u.rule.date(from: now, calendar: calendar).map { (rule: u.rule, date: $0) } }
            .filter { $0.date > now && seen.insert($0.date).inserted }.prefix(max))
    }
}

/// A month as the calendar draws it: empty cells before day 1.
struct SnoozeMonth {
    let first: Date
    let blanks: Int
    let days: [Date]

    static func from(_ now: Date, count: Int = 3, calendar: Calendar = .current) -> [SnoozeMonth] {
        guard let start = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        return (0..<count).compactMap { i in
            guard let first = calendar.date(byAdding: .month, value: i, to: start), let n = calendar.range(of: .day, in: .month, for: first)?.count else { return nil }
            return SnoozeMonth(first: first, blanks: (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7,
                               days: (0..<n).compactMap { calendar.date(byAdding: .day, value: $0, to: first) })
        }
    }
}

/// The session the panel is open for.
struct SnoozeTarget: Equatable {
    let id: String
    let title: String
    let cwd: String
}

/// Like the one for postponing mail: what you use most, the usual moments and a three-month calendar.
struct SnoozePanel: View {
    @Environment(AppStore.self) private var store
    let target: SnoozeTarget
    /// Fixed while the panel is open, so that what you read is what you get.
    @State private var now = Date()
    @State private var date = SnoozeOption.tomorrow.date(from: Date())
    /// The marked option, moved with the arrows; nil once you choose a day or a time.
    @State private var option: SnoozeOption? = .tomorrow
    @FocusState private var focused: Bool
    private let calendar = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: sp(8)) {
                Image(systemName: "clock.fill").foregroundStyle(.secondary)
                Text("Snooze “\(target.title)”").font(.system(size: fs(14), weight: .semibold)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: sp(12))
                Button { close() } label: { Image(systemName: "xmark").font(.system(size: fs(11), weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction).help("Cancel (Esc)")
                    .accessibilityLabel(Text("Cancel (Esc)"))
            }
            .padding(.horizontal, sp(14)).padding(.vertical, sp(10)).explains("snooze")
            Divider()
            HStack(alignment: .top, spacing: 0) {
                most.frame(width: 200 * scale)
                Divider()
                moments.frame(width: 300 * scale)
                Divider()
                months.padding(sp(12))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize()
        .pickerCard()
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.return) { snooze(date); return .handled }
        .onKeyPress(.escape) { close(); return .handled }
        .takesKeyboard($focused)
    }

    private var scale: CGFloat { fs(12) / 12 }

    // MARK: Columns

    private var most: some View {
        let top = SnoozeUse.top(DayStore.shared.uses, now: now)
        return VStack(alignment: .leading, spacing: sp(1)) {
            heading("Most used")
            if top.isEmpty {
                Text("The ones you use most will appear here.").font(.system(size: fs(11))).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, sp(8))
            }
            ForEach(top, id: \.rule) { u in
                SnoozeChoice(marked: false) { snooze(u.rule.date(from: Date()) ?? u.date, rule: u.rule) } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: u.rule.label).font(.system(size: fs(12), weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: day(u.date)).font(.system(size: fs(10.5))).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(sp(8))
    }

    private var moments: some View {
        VStack(alignment: .leading, spacing: sp(1)) {
            heading("When it comes back")
            ForEach(SnoozeOption.allCases, id: \.self) { o in
                let d = o.date(from: now)
                SnoozeChoice(marked: option == o) { snooze(o.date(from: Date()), rule: o.rule) } label: {
                    HStack {
                        Label(o.label, systemImage: o.icon).font(.system(size: fs(12), weight: .medium)).lineLimit(1)
                        Spacer(minLength: sp(6))
                        Text(verbatim: day(d)).font(.system(size: fs(10.5)).monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                    }
                }
            }
            Divider().padding(.vertical, sp(6))
            HStack {
                Text("Another time").font(.system(size: fs(12), weight: .medium))
                Spacer(minLength: sp(6))
                DatePicker("", selection: Binding(get: { date }, set: { date = $0; option = nil }), displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden().datePickerStyle(.field).font(.system(size: fs(12)))
            }
            .padding(.horizontal, sp(8))
            Button { snooze(date) } label: { Text("Snooze until \(snoozeText(date))").lineLimit(1).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(date <= now)
                .padding(.horizontal, sp(8)).padding(.top, sp(6))
        }
        .padding(sp(8))
    }

    private var months: some View {
        // Dots on the days that already have something coming back.
        let busy = Set(DayStore.shared.plan.snoozed.filter { !store.isHidden($0.value.cwd) }.map { calendar.startOfDay(for: $0.value.until) })
        let symbols = calendar.veryShortStandaloneWeekdaySymbols, today = calendar.startOfDay(for: now)
        return VStack(alignment: .leading, spacing: sp(9)) {
            ForEach(SnoozeMonth.from(now), id: \.first) { m in
                VStack(alignment: .leading, spacing: sp(2)) {
                    Text(verbatim: m.first.formatted(.dateTime.month(.wide).year())).font(.system(size: fs(12), weight: .semibold))
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(27 * scale), spacing: 0), count: 7), spacing: 1) {
                        ForEach(0..<7, id: \.self) { i in
                            Text(verbatim: symbols[(i + calendar.firstWeekday - 1) % 7]).font(.system(size: fs(9.5))).foregroundStyle(.tertiary)
                        }
                        ForEach(0..<m.blanks, id: \.self) { i in Color.clear.frame(height: 1).id("blank\(i)") }
                        ForEach(m.days, id: \.self) { d in cell(d, today: today, busy: busy.contains(d)) }
                    }
                    .frame(width: 27 * 7 * scale)
                }
            }
        }
    }

    private func cell(_ d: Date, today: Date, busy: Bool) -> some View {
        let picked = calendar.isDate(d, inSameDayAs: date), past = d < today
        return Text(verbatim: "\(calendar.component(.day, from: d))")
            .font(.system(size: fs(11.5), weight: d == today ? .bold : .regular).monospacedDigit())
            .foregroundStyle(past ? AnyShapeStyle(.quaternary) : picked ? AnyShapeStyle(Color.white) : d == today ? AnyShapeStyle(Color.accentColor)
                             : calendar.isDateInWeekend(d) ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .frame(width: 25 * scale, height: 19 * scale)
            .background(RoundedRectangle(cornerRadius: rad(5)).fill(picked && !past ? Color.accentColor : .clear))
            .overlay(alignment: .bottom) { if busy { Circle().fill(picked ? Color.white : .pink).frame(width: 4, height: 4) } }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { if !past { pick(d); snooze(date) } }
            .simultaneousGesture(TapGesture().onEnded { if !past { pick(d) } })
            .help(busy ? tr("Some sessions already come back that day") : "")
            .accessibilityAddTraits(.isButton)
    }

    // MARK: Actions

    private func heading(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.system(size: fs(10.5), weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, sp(8)).padding(.vertical, sp(4))
    }

    private func day(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) + " · " + d.formatted(date: .omitted, time: .shortened)
    }

    private func move(_ by: Int) {
        let all = SnoozeOption.allCases, i = option.flatMap { all.firstIndex(of: $0) } ?? (by > 0 ? -1 : all.count)
        let o = all[min(max(i + by, 0), all.count - 1)]
        option = o; date = o.date(from: now)
    }

    /// The day, keeping the time already chosen.
    private func pick(_ d: Date) {
        let t = calendar.dateComponents([.hour, .minute], from: option == .hour || option == .laterToday ? SnoozeOption.tomorrow.date(from: now) : date)
        date = calendar.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: d) ?? d
        option = nil
    }

    private func snooze(_ until: Date, rule: SnoozeRule? = nil) {
        guard until > Date() else { NSSound.beep(); return }
        DayStore.shared.count(rule ?? option?.rule ?? .from(Date(), to: until))
        DayStore.shared.snooze(target.id, until: until, title: target.title, cwd: target.cwd)
        close()
    }

    private func close() { store.closeSnoozePanel() }
}

/// A line of the panel: one click and it is done.
private struct SnoozeChoice<L: View>: View {
    let marked: Bool
    let action: () -> Void
    @ViewBuilder let label: L
    @State private var over = false
    var body: some View {
        Button(action: action) {
            label.padding(.horizontal, sp(8)).padding(.vertical, sp(5))
                .background(RoundedRectangle(cornerRadius: rad(6)).fill(marked ? Color.accentColor.opacity(0.2) : over ? Color.primary.opacity(0.07) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }
    }
}

// MARK: - The day it comes back

/// The last thing said in a conversation, to remember where it was.
struct LastSaid: Equatable {
    var you: String?
    var agent: String?

    static func from(_ msgs: [PreviewMessage]) -> LastSaid {
        LastSaid(you: msgs.last { $0.kind == .user }.map { plain($0.text) }, agent: msgs.last { $0.kind == .assistant }.map { plain($0.text) })
    }

    /// Without Markdown marks and on one line.
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "\\]\\([^)]*\\)", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?m)^\\s*(#+|[-*>]) +|\\*\\*|`|\\[(?=\\w)", with: "", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Beside the name: a clock while it is snoozed and a bell the day it comes back. A click, and it is one more.
struct SnoozeMark: View {
    let id: String
    var body: some View {
        let day = DayStore.shared
        if day.returned[id] != nil {
            mark("bell.fill", .backToday, tr("Back today: you had snoozed it. Click to take the bell off; the session isn’t touched"))
        } else if let z = day.plan.snoozed[id] {
            mark("clock.fill", .secondary, tr("Snoozed until \(snoozeText(z.until)). Click to have it back to normal now; the session isn’t touched"))
        }
    }

    private func mark(_ icon: String, _ color: Color, _ help: String) -> some View {
        Button { DayStore.shared.backToNormal(id) } label: {
            Image(systemName: icon).font(.system(size: fs(13))).foregroundStyle(color).padding(.horizontal, sp(4)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).explains("snooze").accessibilityLabel(Text("Back to Normal"))
    }
}

/// A row that is a button. If it has another one inside, a real button would keep its clicks.
struct RowButton<C: View>: View {
    let action: () -> Void
    let holdsButton: Bool
    @ViewBuilder let label: () -> C
    var body: some View {
        if holdsButton { label().onTapGesture(perform: action).accessibilityAddTraits(.isButton).accessibilityAction(.default, action) } else { Button(action: action, label: label).buttonStyle(.plain) }
    }
}

/// Over a session that came back today, or that is still snoozed: what to do with it, and the last thing done.
struct ReturnedBanner: View {
    @Environment(AppStore.self) private var store
    let id: String
    let title: String
    let cwd: String

    var body: some View {
        let day = DayStore.shared
        if let r = day.returned[id] {
            let last = LastSaid.from(store.conversations[id] ?? [])
            strip("bell.fill", .backToday, Text("Back today: you snoozed it until \(snoozeText(r.at)). What’s next?")) {
                if let you = last.you { line("The last thing you asked:", you, 2) }
                if let agent = last.agent { line("The last thing it did:", agent, 4) }
            }
        } else if let z = day.plan.snoozed[id] {
            strip("clock.fill", .secondary, Text("Snoozed until \(snoozeText(z.until)). If you write in it, it goes back to normal.")) {}
        }
    }

    private func strip(_ icon: String, _ color: Color, _ text: Text, @ViewBuilder _ said: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: sp(6)) {
            HStack(spacing: sp(7)) {
                Image(systemName: icon).foregroundStyle(color)
                text.font(.system(size: fs(12.5), weight: .semibold))
                Spacer(minLength: 0)
            }
            said()
            HStack(spacing: sp(8)) {
                Button("Back to Normal") { DayStore.shared.backToNormal(id) }
                    .help("It is one more session again; the session isn’t touched")
                if store.recapAsked[id] != nil {
                    ProgressView().controlSize(.small)
                    Text("Asking the session…").font(.system(size: fs(11.5))).foregroundStyle(.secondary)
                } else {
                    Button("Recap and ask me") { store.askRecap(id) }
                        .help("Tells the session to remind you what was done last and what is pending, and to ask you how to go on, without doing anything else")
                }
                Button("Snooze again…") { store.snoozeTarget = SnoozeTarget(id: id, title: title, cwd: cwd) }
                Button("Archive") { store.archive(id) }
            }
            .explains("snooze")
        }
        .padding(.horizontal, sp(14)).padding(.vertical, sp(9))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.13))
    }

    private func line(_ label: LocalizedStringKey, _ text: String, _ lines: Int) -> some View {
        (Text(label).fontWeight(.semibold) + Text(verbatim: " " + String(text.prefix(1500)))).font(.system(size: fs(12)))
            .lineLimit(lines).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
}

extension AppStore {
    func closeSnoozePanel() { snoozeTarget = nil }

    /// The ones that came back and you haven't taken up yet; those working are already on their way.
    var shownReturned: [(id: String, info: DayPlan.Returned)] {
        DayStore.shared.returned.filter { id, r in
            !isHidden(r.cwd) && !hiddenAsArchived(id) && !live.contains { $0.sessionId == id && $0.status == "busy" }
        }.map { ($0.key, $0.value) }.sorted { ($0.info.at, $0.id) > ($1.info.at, $1.id) }
    }

    /// Opens the session if needed and, once it is ready, asks it where you were.
    func askRecap(_ id: String) {
        guard let project = currentPath else { return }
        if let t = terminals[id] {
            if !t.running { reopen(id) }
        } else if let r = row(id, in: project) { open(r, project: project) }
        guard terminals[id]?.running == true else { return } // open somewhere else, and you chose to leave it there
        recapAsked[id] = Date()
    }

    /// Never over a text of yours or a question on screen.
    func deliverRecaps() {
        for (id, since) in recapAsked {
            guard let t = terminals[id], t.running, Date().timeIntervalSince(since) < 90 else { recapAsked[id] = nil; continue }
            guard Date().timeIntervalSince(since) > 1, let l = live.first(where: { $0.pid == t.pid }), l.status == "idle",
                  t.view.getTerminal().bracketedPasteMode, TerminalPrompt.detect(in: t.view.getTerminal()) == nil else { continue }
            recapAsked[id] = nil
            guard !t.draft.hasDraft else { NSSound.beep(); continue }
            send(tr("Remind me in a few lines what we did last and what is still pending, and ask me what to do now. Don’t do anything else yet."), to: id)
            DayStore.shared.backToNormal(id)
        }
    }
}

extension Color {
    /// Sessions whose day has come: a paler orange than «waiting for you», so that they are told apart.
    static let backToday = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 1, green: 0.78, blue: 0.5, alpha: 1) : NSColor(srgbRed: 0.96, green: 0.65, blue: 0.32, alpha: 1)
    })
}

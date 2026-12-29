import SwiftUI
import UserNotifications

// Your day, session by session: snooze one until later, and set how long to spend on it today.

/// What is saved. Minutes and limits are only for today; snoozed sessions stay until their time.
struct DayPlan: Codable, Equatable {
    struct Snooze: Codable, Equatable {
        let until: Date
        let title: String
        let cwd: String
        /// When you snoozed it. Optional: plans saved by earlier versions don’t have it.
        var at: Date?
    }
    var snoozed: [String: Snooze] = [:]
    /// Back after being snoozed, until you write in it, snooze it again or dismiss it.
    struct Returned: Codable, Equatable {
        /// When it was due, even if Hypercoder was closed then.
        let at: Date
        let title: String
        let cwd: String
    }
    /// Optional: plans saved by earlier versions don't have it.
    var returned: [String: Returned]?
    var day = ""
    /// Minutes at most, today.
    var limits: [String: Int] = [:]
    /// Seconds on screen, today.
    var spent: [String: Double] = [:]
    var warned: Set<String> = []

    static func dayKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    mutating func startDay(_ now: Date, calendar: Calendar = .current) {
        let key = Self.dayKey(now, calendar: calendar)
        guard key != day else { return }
        day = key; limits = [:]; spent = [:]; warned = []
    }

    /// True the moment it reaches its limit.
    mutating func add(_ seconds: Double, to id: String) -> Bool {
        spent[id, default: 0] += seconds
        guard isOver(id), !warned.contains(id) else { return false }
        warned.insert(id)
        return true
    }

    func minutes(_ id: String) -> Int { Int((spent[id] ?? 0) / 60) }
    func isOver(_ id: String) -> Bool { limits[id].map { (spent[id] ?? 0) >= Double($0 * 60) } ?? false }

    mutating func setLimit(_ minutes: Int?, for id: String) {
        limits[id] = minutes
        // A longer limit warns again; one already passed doesn't need to.
        if isOver(id) { warned.insert(id) } else { warned.remove(id) }
    }

    /// Takes out the ones whose time has come.
    mutating func due(_ now: Date) -> [(id: String, snooze: Snooze)] {
        let d = snoozed.filter { $0.value.until <= now }
        for (id, z) in d { snoozed[id] = nil; returned = (returned ?? [:]).merging([id: .init(at: z.until, title: z.title, cwd: z.cwd)]) { $1 } }
        return d.map { ($0.key, $0.value) }
    }

    /// Opening one isn't taking it up again: it stays until you write in it.
    mutating func takeUp(live: [LiveInfo]) {
        guard let r = returned, !r.isEmpty else { return }
        returned = r.filter { id, x in !live.contains { $0.sessionId == id && $0.promptedAt / 1000 > x.at.timeIntervalSince1970 } }
    }

    /// The snoozed ones you have written in since: they are no longer for later. `rested`: those seen without working since you snoozed them.
    func resumed(live: [LiveInfo], rested: inout Set<String>) -> [String] {
        rested.formIntersection(snoozed.keys)
        return snoozed.keys.sorted().filter { id in
            guard let l = live.first(where: { $0.sessionId == id }) else { return false }
            // Claude says when you wrote; it can also start working by itself, when something it had left running ends.
            if l.agent == .claude, l.host == nil { return snoozed[id]?.at.map { l.promptedAt / 1000 > $0.timeIntervalSince1970 } ?? false }
            if l.status == "busy" { return rested.contains(id) }
            rested.insert(id)
            return false
        }
    }

    /// A session got its final id.
    mutating func move(_ old: String, to new: String) {
        if let v = returned?.removeValue(forKey: old) { returned?[new] = v }
        if let v = snoozed.removeValue(forKey: old) { snoozed[new] = v }
        if let v = limits.removeValue(forKey: old) { limits[new] = v }
        if let v = spent.removeValue(forKey: old) { spent[new, default: 0] += v }
        if warned.remove(old) != nil { warned.insert(new) }
    }
}

enum SnoozeOption: CaseIterable {
    case hour, laterToday, tomorrow, twoDays, monday, week

    var label: String {
        switch self {
        case .hour: return tr("In 1 hour")
        case .laterToday: return tr("Later")
        case .tomorrow: return tr("Tomorrow")
        case .twoDays: return tr("In 2 days")
        case .monday: return tr("Next Monday")
        case .week: return tr("In a week")
        }
    }

    var icon: String {
        switch self {
        case .hour: return "clock"
        case .laterToday: return "sunset"
        case .tomorrow: return "sunrise"
        case .twoDays: return "2.square"
        case .monday: return "calendar"
        case .week: return "7.square"
        }
    }

    /// These two depend on the hour, not on the day.
    var rule: SnoozeRule? { self == .hour ? SnoozeRule(hours: 1) : self == .laterToday ? SnoozeRule(hours: 3) : nil }

    func date(from now: Date, calendar: Calendar = .current) -> Date {
        func morning(in days: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now)) ?? now
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        switch self {
        case .hour: return now.addingTimeInterval(3600)
        case .laterToday: // three hours, on the hour
            let d = now.addingTimeInterval(3 * 3600)
            return calendar.dateInterval(of: .hour, for: d)?.start ?? d
        case .tomorrow: return morning(in: 1)
        case .twoDays: return morning(in: 2)
        case .monday:
            let days = (2 - calendar.component(.weekday, from: now) + 7) % 7
            return morning(in: days == 0 ? 7 : days)
        case .week: return morning(in: 7)
        }
    }
}

@MainActor @Observable
final class DayStore {
    static let shared = DayStore()
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var lastSample: Date?
    @ObservationIgnored private var rested: Set<String> = []
    /// Testing: counts without taking the focus.
    @ObservationIgnored var assumeFront = false
    private(set) var plan = DayPlan() {
        didSet { if plan != oldValue, let d = try? JSONEncoder().encode(plan) { defaults.set(d, forKey: "dayPlan") } }
    }

    /// How you usually snooze, the most used first.
    private(set) var uses: [SnoozeUse] = [] {
        didSet { if let d = try? JSONEncoder().encode(uses) { defaults.set(d, forKey: "snoozeUses") } }
    }

    private init() {
        if let d = defaults.data(forKey: "snoozeUses"), let u = try? JSONDecoder().decode([SnoozeUse].self, from: d) { uses = u }
        if let d = defaults.data(forKey: "dayPlan"), let p = try? JSONDecoder().decode(DayPlan.self, from: d) { plan = p }
        plan.startDay(Date())
        for (id, z) in plan.snoozed where z.at == nil { plan.snoozed[id]?.at = Date() }
    }

    func isSnoozed(_ id: String) -> Bool { plan.snoozed[id] != nil }
    var returned: [String: DayPlan.Returned] { plan.returned ?? [:] }
    func forgetReturned(_ id: String) { if plan.returned?[id] != nil { plan.returned?[id] = nil } }
    func count(_ rule: SnoozeRule) { uses = SnoozeUse.adding(rule, to: uses, now: Date()) }

    func snooze(_ id: String, until: Date, title: String, cwd: String, tellFaena: Bool = true) {
        plan.snoozed[id] = .init(until: until, title: title, cwd: cwd, at: Date())
        rested.remove(id)
        forgetReturned(id)
        AppStore.shared.snoozedChanged(id)
        if tellFaena { FaenaStore.shared.snoozed(id, until: until) }
    }
    func wake(_ id: String, tellFaena: Bool = true) {
        guard plan.snoozed.removeValue(forKey: id) != nil else { return }
        AppStore.shared.snoozedChanged(id)
        if tellFaena { FaenaStore.shared.woken(id) }
    }
    /// Neither snoozed nor back from it: one more.
    func backToNormal(_ id: String) { forgetReturned(id); wake(id) }
    func setLimit(_ minutes: Int?, for id: String) { plan.setLimit(minutes, for: id) }
    func move(_ old: String, to new: String) { plan.move(old, to: new) }

    /// Every 5 s. Time counts while the session is in front of you and you have touched the Mac in the last 2 minutes.
    func sample(visible: String?) {
        let now = Date()
        var p = plan
        p.startDay(now)
        let elapsed = lastSample.map { min(10, now.timeIntervalSince($0)) } ?? 0
        lastSample = now
        var reached: String?
        if NSApp.isActive || assumeFront, let any = CGEventType(rawValue: ~0),
           CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) < 120 {
            if let id = visible, p.add(elapsed, to: id) { reached = id }
            if let project = AppStore.shared.currentPath { Journal.shared.add(elapsed, project: project, session: visible, now: now) }
        }
        p.takeUp(live: AppStore.shared.live)
        let back = p.due(now)
        if p != plan { plan = p }
        for id in p.resumed(live: AppStore.shared.live, rested: &rested) { wake(id) }
        for b in back { AppStore.shared.snoozeEnded(b.id, b.snooze) }
        if let reached, let m = p.limits[reached] { AppStore.shared.limitReached(reached, minutes: m) }
    }
}

/// When it comes back: the time if it's today, otherwise the day too.
func snoozeText(_ d: Date) -> String {
    let time = d.formatted(date: .omitted, time: .shortened)
    if Calendar.current.isDateInToday(d) { return time }
    if Calendar.current.isDateInTomorrow(d) { return tr("tomorrow, \(time)") }
    // Within a week the weekday is enough.
    let near = d.timeIntervalSinceNow < 6 * 86_400
    return d.formatted(near ? .dateTime.weekday(.wide) : .dateTime.day().month(.abbreviated)) + ", " + time
}

/// In the menus of a session.
struct DayItems: View {
    let id: String
    let title: String
    let cwd: String
    var body: some View {
        let day = DayStore.shared
        if let z = day.plan.snoozed[id] {
            Button(tr("Back to Normal (snoozed until \(snoozeText(z.until)))")) { day.backToNormal(id) }
        } else if day.returned[id] != nil {
            Button("Back to Normal") { day.backToNormal(id) }
        }
        Button("Snooze…") { AppStore.shared.snoozeTarget = SnoozeTarget(id: id, title: title, cwd: cwd) }
        Menu("Maximum time today") {
            ForEach([15, 30, 60, 90, 120, 180], id: \.self) { m in
                Toggle(tr("\(m) minutes"), isOn: Binding(get: { day.plan.limits[id] == m }, set: { _ in day.setLimit(m, for: id) }))
            }
            Divider()
            Toggle("No maximum", isOn: Binding(get: { day.plan.limits[id] == nil }, set: { _ in day.setLimit(nil, for: id) }))
        }
    }
}

/// Over the session: today's minutes, and the menu.
struct DayMenu: View {
    let id: String
    let title: String
    let cwd: String
    var body: some View {
        let p = DayStore.shared.plan
        let minutes = p.minutes(id)
        Menu { DayItems(id: id, title: title, cwd: cwd) } label: {
            Label {
                Text(verbatim: p.limits[id].map { "\(minutes) / \($0) min" } ?? "\(minutes) min").monospacedDigit()
            } icon: { Image(systemName: p.snoozed[id] != nil ? "clock.badge.checkmark" : "clock") }
                .font(.system(size: fs(11), weight: .semibold))
        }
        .controlSize(.small).fixedSize()
        .tint(p.isOver(id) ? .red : nil)
        .foregroundStyle(p.isOver(id) ? Color.red : Color.primary)
        .help("Today's time with this session in front of you. Snooze it or set a maximum here").explains("time")
    }
}

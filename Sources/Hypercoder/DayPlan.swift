import SwiftUI
import UserNotifications

// Your day, session by session: snooze one until later, and set how long to spend on it today.

/// What is saved. Minutes and limits are only for today; snoozed sessions stay until their time.
struct DayPlan: Codable, Equatable {
    struct Snooze: Codable, Equatable {
        let until: Date
        let title: String
        let cwd: String
    }
    var snoozed: [String: Snooze] = [:]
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
        for id in d.keys { snoozed[id] = nil }
        return d.map { ($0.key, $0.value) }
    }

    /// A session got its final id.
    mutating func move(_ old: String, to new: String) {
        if let v = snoozed.removeValue(forKey: old) { snoozed[new] = v }
        if let v = limits.removeValue(forKey: old) { limits[new] = v }
        if let v = spent.removeValue(forKey: old) { spent[new, default: 0] += v }
        if warned.remove(old) != nil { warned.insert(new) }
    }
}

enum SnoozeOption: CaseIterable {
    case hour, threeHours, tomorrow, monday

    var label: String {
        switch self {
        case .hour: return tr("1 hora")
        case .threeHours: return tr("3 horas")
        case .tomorrow: return tr("Hasta mañana a las 9:00")
        case .monday: return tr("Hasta el lunes a las 9:00")
        }
    }

    func date(from now: Date, calendar: Calendar = .current) -> Date {
        func next(_ c: DateComponents) -> Date { calendar.nextDate(after: now, matching: c, matchingPolicy: .nextTime) ?? now.addingTimeInterval(86_400) }
        switch self {
        case .hour: return now.addingTimeInterval(3600)
        case .threeHours: return now.addingTimeInterval(3 * 3600)
        case .tomorrow:
            let day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        case .monday: return next(DateComponents(hour: 9, minute: 0, weekday: 2))
        }
    }
}

@MainActor @Observable
final class DayStore {
    static let shared = DayStore()
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var lastSample: Date?
    /// Testing: counts without taking the focus.
    @ObservationIgnored var assumeFront = false
    private(set) var plan = DayPlan() {
        didSet { if plan != oldValue, let d = try? JSONEncoder().encode(plan) { defaults.set(d, forKey: "dayPlan") } }
    }

    private init() {
        if let d = defaults.data(forKey: "dayPlan"), let p = try? JSONDecoder().decode(DayPlan.self, from: d) { plan = p }
        plan.startDay(Date())
    }

    func isSnoozed(_ id: String) -> Bool { plan.snoozed[id] != nil }

    func snooze(_ id: String, until: Date, title: String, cwd: String, tellFaena: Bool = true) {
        plan.snoozed[id] = .init(until: until, title: title, cwd: cwd)
        AppStore.shared.snoozedChanged(id)
        if tellFaena { FaenaStore.shared.snoozed(id, until: until) }
    }
    func wake(_ id: String, tellFaena: Bool = true) {
        guard plan.snoozed.removeValue(forKey: id) != nil else { return }
        AppStore.shared.snoozedChanged(id)
        if tellFaena { FaenaStore.shared.woken(id) }
    }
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
        if let id = visible, NSApp.isActive || assumeFront, let any = CGEventType(rawValue: ~0),
           CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) < 120,
           p.add(elapsed, to: id) { reached = id }
        let back = p.due(now)
        if p != plan { plan = p }
        for b in back { AppStore.shared.snoozeEnded(b.id, b.snooze) }
        if let reached, let m = p.limits[reached] { AppStore.shared.limitReached(reached, minutes: m) }
    }
}

/// When it comes back: the time if it's today, otherwise the day too.
func snoozeText(_ d: Date) -> String {
    let time = d.formatted(date: .omitted, time: .shortened)
    if Calendar.current.isDateInToday(d) { return time }
    if Calendar.current.isDateInTomorrow(d) { return tr("mañana, \(time)") }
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
            Button(tr("Quitar «pospuesta» (vuelve: \(snoozeText(z.until)))")) { day.wake(id) }
        }
        Menu("Posponer") {
            ForEach(SnoozeOption.allCases, id: \.self) { o in
                Button(o.label) { day.snooze(id, until: o.date(from: Date()), title: title, cwd: cwd) }
            }
        }
        Menu("Tiempo máximo hoy") {
            ForEach([15, 30, 60, 90, 120, 180], id: \.self) { m in
                Toggle(tr("\(m) minutos"), isOn: Binding(get: { day.plan.limits[id] == m }, set: { _ in day.setLimit(m, for: id) }))
            }
            Divider()
            Toggle("Sin máximo", isOn: Binding(get: { day.plan.limits[id] == nil }, set: { _ in day.setLimit(nil, for: id) }))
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
        .help("Tiempo de hoy con esta sesión delante. Aquí la pospones o le pones un máximo")
    }
}

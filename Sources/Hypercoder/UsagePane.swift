import SwiftUI

// Usage: the tokens of each agent, day by day and by model, project and session, with the limits of the plans together.
// It is read from the same files as «Your days» (Journal.swift).

struct UsageReport: Equatable {
    struct Row: Equatable, Identifiable { let id: String; var kind: AgentKind?; var use = ModelUse(), sessions = 0 }
    struct Day: Equatable, Identifiable { let id: String; var agents: [AgentKind: ModelUse] = [:]; var total: Int { agents.values.map(\.total).reduce(0, +) } }
    /// The oldest first, with the empty ones.
    var days: [Day] = []
    var agents: [Row] = [], models: [Row] = [], projects: [Row] = [], sessions: [Row] = []
    /// Folder of each session.
    var places: [String: String] = [:]
    var use = ModelUse()

    static func make(_ all: [DaySummary], last: [String], agent: AgentKind?) -> UsageReport {
        var r = UsageReport(), by: [String: [String: Row]] = [:], seen: [String: Set<String>] = [:]
        func add(_ table: String, _ id: String, _ kind: AgentKind?, _ u: ModelUse, session: String) {
            var row = by[table, default: [:]][id] ?? Row(id: id, kind: kind)
            row.use += u
            if seen[table + "\n" + id, default: []].insert(session).inserted { row.sessions += 1 }
            by[table, default: [:]][id] = row
        }
        let days = Dictionary(all.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        for d in last {
            var out = Day(id: d)
            for s in days[d]?.sessions ?? [] where agent == nil || s.kind == agent {
                out.agents[s.kind, default: ModelUse()] += s.use
                r.use += s.use
                r.places[s.id] = s.project
                add("agents", s.kind.rawValue, s.kind, s.use, session: s.id)
                add("projects", s.project, nil, s.use, session: s.id)
                add("sessions", s.id, s.kind, s.use, session: s.id)
                for (m, u) in s.models { add("models", m, s.kind, u, session: s.id) }
            }
            r.days.append(out)
        }
        func sorted(_ t: String) -> [Row] { (by[t] ?? [:]).values.sorted { ($0.use.total, $0.sessions, $0.id) > ($1.use.total, $1.sessions, $1.id) } }
        r.agents = sorted("agents"); r.models = sorted("models")
        // Without a count there is nothing to compare: they only show in their agent's row.
        r.projects = sorted("projects").filter { $0.use.total > 0 }; r.sessions = sorted("sessions").filter { $0.use.total > 0 }
        return r
    }

    /// The last `n` days, the oldest first.
    static func last(_ n: Int, now: Date = Date()) -> [String] {
        (0..<n).reversed().map { UsageScan.day(Calendar.current.date(byAdding: .day, value: -$0, to: now)!) }
    }
}

struct UsagePane: View {
    @Environment(AppStore.self) private var store
    @AppStorage("usageDays") private var span = 7
    @State private var agent: AgentKind?
    @State private var more = false
    private var journal: Journal { .shared }

    var body: some View {
        @Bindable var j = journal
        VStack(spacing: 0) {
            CenterHeader(icon: "chart.bar.xaxis", title: "Usage") {
                if let p = journal.progress { ProgressView(value: p).frame(width: 90).controlSize(.small) }
                Picker("", selection: $j.showsDays) { Text("Tokens").tag(false); Text("Your days").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Button { journal.load() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).disabled(journal.progress != nil).help("Read again")
            }
            Divider()
            if journal.showsDays { DaysView().explains("journal") } else { tokens }
        }
        .background(readingSurface)
        .onAppear { journal.load() }
    }

    private var tokens: some View {
        let r = UsageReport.make(journal.days.map { $0.only { !store.isHidden($0) } }, last: UsageReport.last(span), agent: agent)
        return ScrollView {
            VStack(alignment: .leading, spacing: sp(20)) {
                HStack(spacing: sp(14)) {
                    Picker("", selection: $span) { Text("Today").tag(1); Text("7 days").tag(7); Text("14 days").tag(14) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    Picker("", selection: $agent) {
                        Text("All").tag(AgentKind?.none)
                        ForEach([AgentKind.claude, .codex, .cursor], id: \.self) { Text(verbatim: $0.short).tag(AgentKind?.some($0)) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if journal.days.isEmpty, journal.progress != nil {
                    Text("Reading the sessions of the last \(Journal.span) days. The first time takes a while.").foregroundStyle(.secondary)
                }
                if !journal.days.isEmpty {
                    figures(r)
                    if span > 1 { chart(r) }
                    table("Agents", r.agents, r) { AgentKind(rawValue: $0.id)?.short ?? $0.id }
                }
                if !r.models.isEmpty { table("Models", r.models, r) { $0.id } }
                limits
                if !r.projects.isEmpty { table("Projects", Array(r.projects.prefix(12)), r) { ProjectNames.shown($0.id) } }
                if !r.sessions.isEmpty { sessions(r) }
                Text("“Read again” is what the model goes over in each answer because it was already in the conversation; its price is much lower than that of what is new. The figures come from the files of each agent on this Mac. Cursor doesn't say its own, so only its sessions are counted.")
                    .font(.system(size: fs(11))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: fs(12))).padding(sp(16)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func figures(_ r: UsageReport) -> some View {
        HStack(spacing: sp(26)) {
            figure(formatTokens(r.use.total), "tokens in all")
            figure(formatTokens(r.use.fresh), "new")
            figure(formatTokens(r.use.written), "written")
            figure("\(r.use.replies)", "answers")
            figure("\(r.agents.map(\.sessions).reduce(0, +))", "sessions")
        }
    }
    private func figure(_ n: String, _ what: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: n).font(.system(size: fs(20), weight: .semibold).monospacedDigit())
            Text(what).font(.system(size: fs(11))).foregroundStyle(.secondary)
        }
        .fixedSize()
    }

    /// A bar per day, with a part for each agent.
    private func chart(_ r: UsageReport) -> some View {
        let most = max(1, r.days.map(\.total).max() ?? 1), tall = 120 * CGFloat(store.panelScale)
        return VStack(alignment: .leading, spacing: sp(8)) {
            HStack(alignment: .bottom, spacing: sp(6)) {
                ForEach(r.days) { d in
                    VStack(spacing: sp(4)) {
                        Text(verbatim: d.total > 0 ? formatTokens(d.total) : "").font(.system(size: fs(10)).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
                        VStack(spacing: 2) {
                            ForEach([AgentKind.cursor, .codex, .claude], id: \.self) { k in
                                if let u = d.agents[k], u.total > 0 { RoundedRectangle(cornerRadius: 2).fill(k.color).frame(height: max(2, tall * CGFloat(u.total) / CGFloat(most))) }
                            }
                        }
                        .frame(maxWidth: 44, minHeight: 2, alignment: .bottom)
                        Text(verbatim: Self.short(d.id)).font(.system(size: fs(10))).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .bottom)
                    .help(Text(verbatim: ([Self.short(d.id)] + d.agents.filter { $0.value.total > 0 }.sorted { $0.value.total > $1.value.total }.map { "\($0.key.short): \(formatTokens($0.value.total))" }).joined(separator: "\n")))
                }
            }
            .frame(height: tall + 44 * CGFloat(store.panelScale), alignment: .bottom)
            let shown = r.agents.filter { $0.use.total > 0 }.compactMap(\.kind)
            if shown.count > 1 {
                HStack(spacing: sp(12)) { ForEach(shown, id: \.self) { k in HStack(spacing: sp(5)) { RoundedRectangle(cornerRadius: 2).fill(k.color).frame(width: 10, height: 10); Text(verbatim: k.short) } } }
                    .font(.system(size: fs(11))).foregroundStyle(.secondary)
            }
        }
    }

    static func short(_ day: String) -> String {
        let n = day.split(separator: "-").compactMap { Int($0) }
        guard n.count == 3, let d = Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2])) else { return day }
        return d.formatted(.dateTime.weekday(.abbreviated).day())
    }

    private func table(_ name: LocalizedStringKey, _ rows: [UsageReport.Row], _ r: UsageReport, text: @escaping (UsageReport.Row) -> String) -> some View {
        VStack(alignment: .leading, spacing: sp(6)) {
            head(name)
            ForEach(rows) { x in line(x, r) { Text(verbatim: text(x)).lineLimit(1).truncationMode(.middle).help(text(x)) } }
        }
    }

    private func sessions(_ r: UsageReport) -> some View {
        VStack(alignment: .leading, spacing: sp(6)) {
            head("Sessions that used the most")
            ForEach(r.sessions.prefix(more ? 60 : 12)) { x in
                Button { if let p = r.places[x.id] { FlowStore.shared.panel = nil; store.jump(to: x.id, cwd: p) } } label: {
                    line(x, r) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: journal.titles[x.id] ?? tr("Session \(String(x.id.prefix(8)))")).lineLimit(1)
                            Text(verbatim: ProjectNames.shown(r.places[x.id] ?? "")).font(.system(size: fs(10.5))).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Go to this session")
            }
            if r.sessions.count > 12 { Button(more ? "Show fewer" : "Show more") { more.toggle() }.buttonStyle(.link) }
        }
    }

    private static let columns: [LocalizedStringKey] = ["total", "read again", "new", "written", "sessions"]

    private func head(_ name: LocalizedStringKey) -> some View {
        HStack(spacing: sp(8)) {
            Text(name).font(.system(size: fs(12), weight: .semibold))
            Spacer(minLength: 0)
            ForEach(Array(Self.columns.enumerated()), id: \.offset) { _, c in Text(c).font(.system(size: fs(10.5))).lineLimit(1).frame(width: wide, alignment: .trailing) }
        }
        .foregroundStyle(.secondary)
    }
    private var wide: CGFloat { 62 * CGFloat(store.panelScale) }

    private func line<C: View>(_ x: UsageReport.Row, _ r: UsageReport, @ViewBuilder _ name: () -> C) -> some View {
        let u = x.use, silent = u.total == 0
        return HStack(spacing: sp(8)) {
            Circle().fill(x.kind?.color ?? .secondary).frame(width: 7, height: 7).opacity(x.kind == nil ? 0 : 1)
            name().frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
            GeometryReader { g in
                Capsule().fill(Color.primary.opacity(0.07)).overlay(alignment: .leading) {
                    Capsule().fill(x.kind?.color ?? .accentColor).frame(width: silent ? 0 : max(3, g.size.width * CGFloat(u.total) / CGFloat(max(1, r.use.total))))
                }
            }
            .frame(height: 5).frame(minWidth: 20, maxWidth: 160)
            ForEach(Array([u.total, u.total - u.fresh - u.written, u.fresh, u.written].enumerated()), id: \.offset) { i, n in
                Text(verbatim: silent ? "–" : formatTokens(n)).fontWeight(i == 0 ? .semibold : .regular).foregroundStyle(i == 0 ? .primary : .secondary).frame(width: wide, alignment: .trailing)
            }
            Text(verbatim: "\(x.sessions)").foregroundStyle(.secondary).frame(width: wide, alignment: .trailing)
        }
        .monospacedDigit()
    }

    @ViewBuilder private var limits: some View {
        let claude = store.planUsage.map { ($0.name, $0.percent, $0.resets.map { tr("resets \($0)") } ?? "") }
        let codex = (store.codexUsage?.limits ?? []).map { l in let c = l.current(); return (c.name, c.percent, c.reset.map { tr("resets in \(untilText($0))") } ?? "") }
        if agent != .cursor, !claude.isEmpty || !codex.isEmpty {
            VStack(alignment: .leading, spacing: sp(6)) {
                Text("Plan limits").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
                if agent != .codex { ForEach(Array(claude.enumerated()), id: \.offset) { _, l in limit(.claude, l) } }
                if agent != .claude { ForEach(Array(codex.enumerated()), id: \.offset) { _, l in limit(.codex, l) } }
            }
        }
    }

    private func limit(_ k: AgentKind, _ l: (String, Double, String)) -> some View {
        HStack(spacing: sp(8)) {
            Circle().fill(k.color).frame(width: 7, height: 7)
            Text(verbatim: "\(k.short) · \(l.0)").lineLimit(1).frame(width: 210 * CGFloat(store.panelScale), alignment: .leading)
            GeometryReader { g in
                Capsule().fill(Color.primary.opacity(0.07)).overlay(alignment: .leading) { Capsule().fill(l.1 >= 80 ? Color.red : k.color).frame(width: g.size.width * min(1, l.1 / 100)) }
            }
            .frame(height: 5).frame(maxWidth: 200)
            Text(verbatim: "\(Int(l.1.rounded())) %").monospacedDigit()
            Text(verbatim: l.2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

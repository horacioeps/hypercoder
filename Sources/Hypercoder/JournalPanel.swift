import SwiftUI

/// «Your days»: a day on the right, chosen in the list on the left.
struct JournalPanel: View {
    let space: CGSize
    @Environment(AppStore.self) private var store
    private var journal: Journal { .shared }

    private var days: [DaySummary] { journal.days.map { $0.only { !store.isHidden($0) } }.filter { !$0.isEmpty } }

    var body: some View {
        let days = days
        let day = days.first { $0.day == journal.chosen } ?? days.first
        VStack(spacing: 0) {
            HStack(spacing: sp(10)) {
                Text("Your days").font(.system(size: fs(15), weight: .semibold))
                if let p = journal.progress {
                    ProgressView(value: p).frame(width: 120).controlSize(.small)
                    if days.isEmpty { Text("Reading the sessions of the last \(Journal.span) days. The first time takes a while.").font(.system(size: fs(11.5))).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if let day {
                    Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(JournalText.write([day], name: ProjectNames.shown, title: title), forType: .string) }
                        .help("Copies this day as text")
                    Button("Ask Claude…") { ask(days) }.help("Starts a session that looks at these days with you and suggests what to change")
                }
                Button("Close") { journal.isShown = false }.keyboardShortcut(.cancelAction)
            }
            .controlSize(.small).padding(sp(12))
            Divider()
            if let day {
                HStack(spacing: 0) {
                    ScrollView { VStack(spacing: sp(1)) { list(days, chosen: day.day) }.padding(sp(6)) }.frame(width: sp(210))
                    Divider()
                    ScrollView { detail(day, before: Array(days.drop { $0.day >= day.day })).padding(sp(16)).frame(maxWidth: .infinity, alignment: .leading) }.id(day.day)
                }
            } else {
                Spacer()
                if journal.progress == nil { Text("Nothing in the last \(Journal.span) days.").foregroundStyle(.secondary) }
                Spacer()
            }
        }
        .frame(width: min(space.width - 40, 1080), height: min(space.height - 68, 760))
        .pickerCard()
        .explains("journal")
    }

    private func title(_ s: DaySummary.Session) -> String { journal.titles[s.id] ?? tr("Session \(String(s.id.prefix(8)))") }

    private func date(_ day: String) -> String {
        let n = day.split(separator: "-").compactMap { Int($0) }
        guard n.count == 3, let d = Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2])) else { return day }
        return Calendar.current.isDateInToday(d) ? tr("Today") : Calendar.current.isDateInYesterday(d) ? tr("Yesterday") : d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    @ViewBuilder private func list(_ days: [DaySummary], chosen: String) -> some View {
        let most = max(1, days.map(\.use.total).max() ?? 1)
        ForEach(days, id: \.day) { d in
            Button { journal.chosen = d.day } label: {
                VStack(alignment: .leading, spacing: sp(3)) {
                    HStack {
                        Text(verbatim: date(d.day)).font(.system(size: fs(12.5), weight: d.day == chosen ? .semibold : .regular))
                        Spacer(minLength: 0)
                        Text(verbatim: d.hasTime ? spell(d.seconds) : formatTokens(d.use.total)).font(.system(size: fs(11)).monospacedDigit()).foregroundStyle(.secondary)
                    }
                    bar(Double(d.use.total) / Double(most), .accentColor.opacity(0.6))
                }
                .padding(.horizontal, sp(8)).padding(.vertical, sp(5))
                .background(RoundedRectangle(cornerRadius: rad(6)).fill(d.day == chosen ? Color.accentColor.opacity(0.2) : .clear)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("\(d.projects.count) projects · \(d.sessions.count) sessions · \(formatTokens(d.use.total)) tokens"))
        }
    }

    private func bar(_ part: Double, _ color: Color) -> some View {
        GeometryReader { g in
            Capsule().fill(Color.primary.opacity(0.07)).overlay(alignment: .leading) { Capsule().fill(color).frame(width: part > 0 ? max(3, g.size.width * min(1, part)) : 0) }
        }
        .frame(height: 4)
    }

    @ViewBuilder private func detail(_ d: DaySummary, before: [DaySummary]) -> some View {
        VStack(alignment: .leading, spacing: sp(18)) {
            HStack(spacing: sp(26)) {
                if d.hasTime { figure(spell(d.seconds), tr("of work here")) }
                figure("\(d.projects.count)", tr("projects"))
                figure("\(d.sessions.count)", tr("sessions"))
                if d.hasTime || !d.went.isEmpty { figure("\(d.switches)", tr("changes of project")) }
                figure(formatTokens(d.use.total), tr("tokens · \(formatTokens(d.use.written)) written"))
            }
            if d.hasTime { strip(d) }
            let remarks = d.remarks(before: before, name: ProjectNames.shown)
            if !remarks.isEmpty {
                VStack(alignment: .leading, spacing: sp(4)) {
                    ForEach(remarks, id: \.self) { r in
                        Label { Text(verbatim: r).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "lightbulb").foregroundStyle(.orange) }.font(.system(size: fs(12.5)))
                    }
                }
            }
            part("Projects") {
                let most = d.hasTime ? d.projects.map(\.seconds).max() ?? 1 : Double(d.projects.map(\.use.total).max() ?? 1)
                ForEach(d.projects) { p in
                    line(ProjectNames.shown(p.id), color: color(p.id, d), part: (d.hasTime ? p.seconds : Double(p.use.total)) / max(1, most),
                         [d.hasTime ? (p.seconds > 0 ? spell(p.seconds) : "–") : nil, p.sessions == 1 ? tr("1 session") : tr("\(p.sessions) sessions"), formatTokens(p.use.total)])
                }
            }
            if !d.models.isEmpty {
                part("Models") {
                    ForEach(d.models.sorted { $0.value.total > $1.value.total }, id: \.key) { m, u in
                        line(m, color: .secondary, part: Double(u.total) / Double(max(1, d.use.total)), [tr("\(u.replies) replies"), tr("\(formatTokens(u.written)) written"), formatTokens(u.total)])
                    }
                }
            }
            part("Sessions") {
                ForEach(d.sessions.prefix(40)) { s in
                    Button { journal.isShown = false; store.jump(to: s.id, cwd: s.project) } label: {
                        HStack(spacing: sp(8)) {
                            Circle().fill(color(s.project, d)).frame(width: 8, height: 8)
                            Text(verbatim: title(s)).font(.system(size: fs(12.5))).lineLimit(1)
                            Text(verbatim: ProjectNames.shown(s.project)).font(.system(size: fs(11))).foregroundStyle(.tertiary).lineLimit(1)
                            Spacer(minLength: sp(8))
                            columns([d.hasTime ? (s.seconds > 0 ? spell(s.seconds) : "–") : nil, s.use.total > 0 ? formatTokens(s.use.total) : "–"])
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Go to this session")
                }
                if d.sessions.count > 40 { Text("and \(d.sessions.count - 40) more").font(.system(size: fs(11.5))).foregroundStyle(.secondary) }
            }
            Text(d.hasTime ? "The time counts only with Hypercoder in front and you using the Mac. Tokens include everything the model reads again in each answer, from any program on this Mac; Cursor doesn't say its own."
                 : "The time wasn't being counted yet that day. Tokens include everything the model reads again in each answer, from any program on this Mac; Cursor doesn't say its own.")
                .font(.system(size: fs(11))).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func figure(_ n: String, _ what: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: n).font(.system(size: fs(20), weight: .semibold).monospacedDigit())
            Text(verbatim: what).font(.system(size: fs(11))).foregroundStyle(.secondary)
        }
        .fixedSize()
    }

    /// The day from its first stretch to its last, each project in its color.
    private func strip(_ d: DaySummary) -> some View {
        let from = d.stretches.map(\.from).min() ?? Date(), to = d.stretches.map(\.to).max() ?? Date(), all = max(60, to.timeIntervalSince(from))
        return VStack(spacing: sp(3)) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05))
                    ForEach(Array(d.stretches.enumerated()), id: \.offset) { _, s in
                        Rectangle().fill(color(s.project, d)).frame(width: max(1, g.size.width * s.to.timeIntervalSince(s.from) / all))
                            .offset(x: g.size.width * s.from.timeIntervalSince(from) / all)
                            .help(Text(verbatim: "\(ProjectNames.shown(s.project)) · \(s.from.formatted(date: .omitted, time: .shortened)) · \(spell(s.to.timeIntervalSince(s.from)))"))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .frame(height: 22)
            HStack { Text(from.formatted(date: .omitted, time: .shortened)); Spacer(); Text(to.formatted(date: .omitted, time: .shortened)) }
                .font(.system(size: fs(10.5)).monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    /// The first ones of the day get a color of their own; the rest, grey.
    private func color(_ project: String, _ d: DaySummary) -> Color {
        let colors: [Color] = [.blue, .orange, .green, .purple, .pink, .teal, .yellow, .brown]
        return d.projects.firstIndex { $0.id == project }.flatMap { $0 < colors.count ? colors[$0] : nil } ?? .gray
    }

    private func part<C: View>(_ name: LocalizedStringKey, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: sp(6)) {
            Text(name).font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
            rows()
        }
    }

    private func line(_ name: String, color: Color, part: Double, _ values: [String?]) -> some View {
        HStack(spacing: sp(10)) {
            Text(verbatim: name).font(.system(size: fs(12.5))).lineLimit(1).frame(width: sp(230), alignment: .leading)
            bar(part, color)
            columns(values)
        }
    }

    private func columns(_ values: [String?]) -> some View {
        HStack(spacing: sp(6)) {
            ForEach(Array(values.compactMap { $0 }.enumerated()), id: \.offset) { _, v in
                Text(verbatim: v).font(.system(size: fs(11.5)).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).frame(width: sp(88), alignment: .trailing)
            }
        }
    }

    /// The last week, as text, to a new session of the current project.
    private func ask(_ days: [DaySummary]) {
        guard let project = store.currentPath else { return }
        let text = tr("These are my last days of work with coding agents, as Hypercoder counts them. Tell me what they show about how I share my time between projects, how often I change, and where the tokens go. Then suggest three concrete changes, the most useful first. Use only these data and say so when they aren't enough.")
            + "\n\n" + JournalText.write(Array(days.prefix(7)), name: ProjectNames.shown, title: title)
        journal.isShown = false
        store.launch(id: UUID().uuidString.lowercased(), project: project, cwd: project, resume: false, opening: ["--name", tr("My days"), "--", text])
    }
}

/// The days as plain Markdown.
enum JournalText {
    static func write(_ days: [DaySummary], name: (String) -> String, title: (DaySummary.Session) -> String) -> String {
        days.map { d in
            var l = ["## " + d.day, "", ([d.hasTime ? spell(d.seconds) : nil, tr("\(d.projects.count) projects"), tr("\(d.sessions.count) sessions"), d.hasTime || !d.went.isEmpty ? tr("\(d.switches) changes of project") : nil, tr("\(formatTokens(d.use.total)) tokens")].compactMap { $0 }).joined(separator: " · "), ""]
            l += d.projects.map { p in "- \(name(p.id)): " + [d.hasTime ? spell(p.seconds) : nil, tr("\(p.sessions) sessions"), tr("\(formatTokens(p.use.total)) tokens")].compactMap { $0 }.joined(separator: ", ") }
            l += ["", tr("Models") + ": " + d.models.sorted { $0.value.total > $1.value.total }.map { "\($0.key) \(formatTokens($0.value.total))" }.joined(separator: ", "), "", tr("Sessions") + ":"]
            l += d.sessions.prefix(15).map { s in "- \(title(s)) (\(name(s.project))): " + [s.seconds > 0 ? spell(s.seconds) : nil, tr("\(formatTokens(s.use.total)) tokens"), tr("\(s.use.replies) replies")].compactMap { $0 }.joined(separator: ", ") }
            return l.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

import SwiftUI
import AppKit

/// Version and build date, written into Info.plist by scripts/build-app.sh.
enum AppVersion {
    static let text: String? = {
        let info = Bundle.main.infoDictionary
        guard let v = info?["CFBundleShortVersionString"] as? String, let built = info?["HCBuildDate"] as? String,
              let date = ISO8601DateFormatter().date(from: built) else { return nil }
        let locale = Locale(identifier: AppLanguage.isSpanish ? "es_ES" : "en_GB")
        return "Hypercoder \(v) · " + tr("built \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)))")
    }()
}

/// Right panel: indicators (context, tokens, plan limits, git) and activity across all projects.
struct RightPanel: View {
    @Environment(AppStore.self) private var store
    let project: Project

    var body: some View {
        let _ = store.tick
        let id = store.selection[project.path]
        ScrollView {
            VStack(alignment: .leading, spacing: store.style.separadores ? sp(24) : sp(14)) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: sp(8)) {
                        FoldAllButton()
                        Spacer()
                        PanelFontButtons()
                    }
                    .frame(height: PanelRows.title)
                    activityCard
                }
                if let id, let r = store.remotes[id], !r.isCloud {
                    card("Access to this Mac", key: "acceso", icon: "laptopcomputer.and.arrow.down") { MacAccessContent(session: r).id(id) }
                }
                themeCard
                if let id, FaenaStore.shared.isOn, store.row(id, in: project.path) != nil, store.code(id) != nil {
                    card("Faena task", key: "faena", icon: "checklist") { FaenaContent(session: id, project: project).id(id) }
                }
                if let id { forkCard(id) }
                let agent = store.shownAgent(project.path)
                if agent != .local {
                    if let id { contextCard(id, agent) }
                    tokensCard(id, agent)
                }
                switch agent {
                case .claude: limitsCard
                case .codex: codexLimitsCard
                case .cursor: card("Plan limits", key: "limites", icon: "gauge.with.dots.needle.50percent") { noData(agent) }
                case .local: EmptyView()
                }
                gitCard
            }
            .padding(.horizontal, sp(14)).padding(.bottom, sp(14)).padding(.top, PanelRows.top)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let version = AppVersion.text {
                VersionButton(version: version).background(PanelBackground())
            }
        }
        .background(PanelBackground())
    }

    // MARK: Terminal theme

    private var themeCard: some View {
        let mismatched = store.terminals.values.filter { $0.needsTheme(light: store.terminalIsLight) }.count
        return card("Terminal theme", key: "tema", icon: "circle.lefthalf.filled") {
            Picker("", selection: Binding(get: { store.claudeTheme }, set: { store.claudeTheme = $0 })) {
                Text("Automatic (same as system)").tag("auto")
                Divider()
                Text("Dark").tag("dark")
                Text("Light").tag("light")
                Text("Dark, colorblind-friendly").tag("dark-daltonized")
                Text("Light, colorblind-friendly").tag("light-daltonized")
                Text("Dark, terminal colors").tag("dark-ansi")
                Text("Light, terminal colors").tag("light-ansi")
            }
            .labelsHidden()
            .controlSize(.small)
            if store.claudeTheme == "auto" {
                Text(store.systemIsDark ? "Now: dark" : "Now: light").font(.system(size: fs(10.5))).foregroundStyle(.tertiary)
            }
            if mismatched > 0 {
                Button { store.reopenForTheme() } label: {
                    Label(mismatched == 1 ? "Apply to the open session" : "Apply to the \(mismatched) open ones",
                          systemImage: "arrow.clockwise").font(.system(size: fs(11)))
                }
                .buttonStyle(.bordered).controlSize(.small)
                .help("Reopens them (nothing is lost) so they pick up the theme; the ones working are left alone")
            }
        }
    }

    // MARK: Fork

    private func forkCard(_ id: String) -> some View {
        let row = store.row(id, in: project.path)
        return card("Fork this session", key: "fork", icon: "arrow.triangle.branch", hint: "⌥⌘F") {
            if row?.kind == .claude, row?.file != nil {
                Button { store.fork(id, in: project.path) } label: {
                    Label("Fork from the end", systemImage: "plus.square.on.square").font(.system(size: fs(11.5)))
                }
                .buttonStyle(.bordered).controlSize(.small)
                Text("To start from a point: choose a message in the project's threads (⌥⌘T), or right-click a message of yours in the chat → “Fork from here”. The original session does not change.")
                    .font(.system(size: fs(10.5))).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Only for Claude sessions that already have messages.").font(.system(size: fs(11))).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Context

    private func contextCard(_ id: String, _ agent: AgentKind) -> some View {
        let st = agent == .claude ? statusContextPercent(id) : nil
        let use = store.sessionTokens[id], tokens = use?.context ?? 0, window = use?.window ?? 0
        // Codex writes the size of its context; without data from Claude's status line, out of 1 M.
        let pct = st?.pct ?? (tokens > 0 ? Double(tokens) * 100 / Double(window > 0 ? window : 1_000_000) : 0)
        return card("Session context", key: "contexto", icon: "text.alignleft") {
            if agent == .cursor || (agent == .codex && tokens == 0) { noData(agent) } else {
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int(pct.rounded())) %").font(.system(size: fs(20), weight: .semibold)).monospacedDigit()
                if tokens > 0 { Text(formatTokens(tokens) + " tokens").font(.system(size: fs(11.5))).foregroundStyle(.secondary) }
                Spacer()
            }
            bar(pct / 100, warn: pct >= 70)
            if pct >= 70 {
                Text(agent == .codex ? "Compact soon (/compact)." : "Time to compact soon (/compact).").font(.system(size: fs(11))).foregroundStyle(.orange)
            }
            if agent == .codex {
                Text("Out of the \(formatTokens(window)) the model takes.").font(.system(size: fs(10.5))).foregroundStyle(.tertiary)
            } else if st == nil {
                Text("No data from Claude's status line; calculated out of 1 M.").font(.system(size: fs(10.5))).foregroundStyle(.tertiary)
            }
            }
        }
    }

    @ViewBuilder private func noData(_ agent: AgentKind) -> some View {
        Text(agent == .cursor ? "Hypercoder doesn't have this for Cursor CLI." : "No data yet: it appears when Codex answers.")
            .font(.system(size: fs(11))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Tokens

    private func tokensCard(_ id: String?, _ agent: AgentKind) -> some View {
        card("Tokens", key: "tokens", icon: "number") {
            if agent == .cursor { noData(agent) } else {
            if let id, let u = store.sessionTokens[id], u.messages > 0 {
                row("This session", formatTokens(u.total), sub: tr("\(formatTokens(u.output)) written by \(agent.label) · \(u.messages) replies"))
            }
            let t = agent == .codex ? store.codexUsage?.today ?? TokenUsage() : store.todayTokens
            let known = agent == .codex ? store.codexUsage != nil : t.messages > 0
            row("Today, all \(agent.label) sessions", known ? formatTokens(t.total) : tr("calculating…"),
                sub: t.messages == 0 ? nil : tr("\(formatTokens(t.output)) written · \(t.messages) replies"))
            }
        }
    }

    // MARK: Plan limits

    private var codexLimitsCard: some View {
        card("Plan limits", key: "limites", icon: "gauge.with.dots.needle.50percent") {
            if let u = store.codexUsage, let at = u.at, !u.limits.isEmpty {
                ForEach(u.limits) { l in let c = l.current(); limitRow(c.name, c.percent, c.reset) }
                Text("As of Codex's last answer (\(at.formatted(date: .abbreviated, time: .shortened)))").font(.system(size: fs(10.5))).foregroundStyle(.tertiary)
            } else { noData(.codex) }
        }
    }

    private var limitsCard: some View {
        card("Plan limits", key: "limites", icon: "gauge.with.dots.needle.50percent") {
            if !store.planUsage.isEmpty {
                ForEach(store.planUsage) { u in
                    VStack(alignment: .leading, spacing: sp(4)) {
                        HStack {
                            Text(u.name).foregroundStyle(.secondary).lineLimit(store.wrapLines ? 2 : 1)
                            Spacer()
                            Text("\(Int(u.percent.rounded())) %").monospacedDigit()
                        }
                        .font(.system(size: fs(12)))
                        bar(u.percent / 100, warn: u.percent >= 80)
                        if let r = u.resets {
                            Text("resets \(r)").font(.system(size: fs(10.5))).foregroundStyle(.tertiary)
                        }
                    }
                }
                Text("From Claude Code's /usage, every 10 min").font(.system(size: fs(10.5))).foregroundStyle(.tertiary)
            } else if let l = store.limits {
                if let p = l.fivePct { limitRow(tr("5 hours"), p, l.fiveReset) }
                if let p = l.sevenPct { limitRow(tr("Week"), p, l.sevenReset) }
                Text("From Claude Code, last updated: \(compactAge(l.at))").font(.system(size: fs(10.5))).foregroundStyle(.tertiary)
            } else {
                Text("No data yet: it appears when a terminal session updates its status line.")
                    .font(.system(size: fs(11))).foregroundStyle(.secondary)
            }
        }
    }

    private func limitRow(_ name: String, _ pct: Double, _ reset: Date?) -> some View {
        VStack(alignment: .leading, spacing: sp(4)) {
            HStack {
                Text(verbatim: name).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(pct.rounded())) %").monospacedDigit()
            }
            .font(.system(size: fs(12)))
            bar(pct / 100, warn: pct >= 80)
            if let reset { Text("resets in \(untilText(reset))").font(.system(size: fs(10.5))).foregroundStyle(.tertiary) }
        }
    }

    // MARK: Git

    private var gitCard: some View {
        card("Project git", key: "git", icon: "arrow.triangle.branch") {
            if let g = store.git[project.path] {
                if !g.isRepo {
                    Text("This folder is not a git repository.").font(.system(size: fs(11.5))).foregroundStyle(.secondary)
                } else {
                    row("Branch", g.branch)
                    row("Uncommitted", g.changes == 0 ? tr("nothing") : tr("\(g.changes) files"))
                    if g.upstream != nil {
                        row("Remote", g.ahead == 0 && g.behind == 0 ? tr("up to date") :
                                [g.ahead > 0 ? tr("\(g.ahead) to push") : nil, g.behind > 0 ? tr("\(g.behind) to pull") : nil]
                                    .compactMap { $0 }.joined(separator: " · "))
                    } else {
                        row("Remote", tr("no remote"))
                    }
                    if !g.lastCommit.isEmpty { row("Last commit", g.lastCommit) }
                    if g.upstream != nil {
                        Button { store.syncGit(project.path) } label: {
                            Label("Sync", systemImage: "arrow.triangle.2.circlepath").font(.system(size: fs(11)))
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            } else {
                Text("Reading…").font(.system(size: fs(11.5))).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Activity across all projects

    private func needs(_ l: LiveInfo) -> String {
        guard let q = store.terminals[l.sessionId]?.openingPrompt?.question else { return tr("needs input") }
        return q.range(of: "trust", options: .caseInsensitive) != nil ? tr("trust its folder?") : tr("asks before starting")
    }

    private var activityCard: some View {
        let snoozed = DayStore.shared.plan.snoozed.filter { !store.isHidden($0.value.cwd) }.sorted { ($0.value.until, $0.key) < ($1.value.until, $1.key) }
        let all = store.live.filter { !$0.isAutomatic && !store.hiddenAsArchived($0.sessionId) && !store.isHidden($0.cwd) && !DayStore.shared.isSnoozed($0.sessionId) }.sorted { store.idleSince($0) > store.idleSince($1) }
        let now = Date().timeIntervalSince1970 * 1000
        // The ones cut go apart, on top, until you write in them.
        let back = store.shownReturned
        let cut = store.shownCut, cutIds = Set(cut.map(\.info.sessionId) + back.map(\.id))
        // Working · waiting for you (just finished, asking for permission or not looked at yet) · idle.
        let night = NightStore.shared
        let working = all.filter { $0.status == "busy" || night.isWorking($0.sessionId) }
        let waiting = all.filter { l in
            l.status != "busy" && !night.isWorking(l.sessionId) && !cutIds.contains(l.sessionId) && (store.attention.contains(l.sessionId) || l.status != "idle"
                                   || (l.promptedAt > 0 && now - l.statusUpdatedAt < 30 * 60 * 1000))
        }
        let waitingIds = Set(waiting.map(\.sessionId))
        let idle = all.filter { $0.status != "busy" && !night.isWorking($0.sessionId) && !waitingIds.contains($0.sessionId) && !cutIds.contains($0.sessionId) }
        let ended = store.recentlyEnded.filter { !store.isHidden($0.info.cwd) && !cutIds.contains($0.info.sessionId) && !DayStore.shared.isSnoozed($0.info.sessionId) }
        return card("Open sessions · \(all.count)", key: "sesiones", icon: "waveform.path.ecg", hint: "⌥⌘↑ ⌥⌘↓") {
            ReviewButton()
            if all.isEmpty && back.isEmpty && cut.isEmpty && ended.isEmpty && snoozed.isEmpty {
                Text("None right now.").font(.system(size: fs(11.5))).foregroundStyle(.secondary)
            }
            if !cut.isEmpty { cutGroup(cut) }
            group("Working", key: "working", working, color: .green) { _ in "" }
            if !back.isEmpty {
                heading(tr("Back today"), back.count, key: "returned")
                if !store.foldedGroups.contains("returned") { ForEach(back, id: \.id) { id, r in
                    activityRow(id: id, title: store.scannedTitle(id) ?? r.title, cwd: r.cwd, state: tr("what’s next?"), color: .backToday,
                                agent: store.scannedSession(id)?.kind ?? store.remotes[id]?.kind ?? .claude, place: nil, bell: true,
                                selected: store.selection[project.path] == id) { store.jump(to: id, cwd: r.cwd) }
                } }
            }
            group("Waiting for you", key: "waiting", waiting, color: .orange) { l in
                l.status == "idle" ? compactAge(Date(timeIntervalSince1970: store.idleSince(l) / 1000)) : needs(l)
            }
            group("Idle", key: "idle", idle, color: .gray) { l in
                compactAge(Date(timeIntervalSince1970: store.idleSince(l) / 1000))
            }
            let asleep = store.sleeping.values.filter { !store.isHidden($0.project) && !cutIds.contains($0.id) && !DayStore.shared.isSnoozed($0.id) }.sorted { $0.id < $1.id }
            if !asleep.isEmpty {
                heading(tr("Asleep"), asleep.count, key: "asleep")
                if !store.foldedGroups.contains("asleep") { ForEach(asleep, id: \.id) { z in
                    activityRow(id: z.id, title: store.title(forSession: z.id, liveName: nil), cwd: z.cwd,
                                state: z.label(lastMessage: store.scannedDate(z.id)), color: .secondary, symbol: "moon.fill",
                                place: nil, selected: store.selection[project.path] == z.id) {
                        store.jump(to: z.id, cwd: z.cwd)
                    }
                } }
            }
            if !snoozed.isEmpty {
                heading(tr("Snoozed"), snoozed.count, key: "snoozed")
                if !store.foldedGroups.contains("snoozed") { ForEach(snoozed, id: \.key) { id, z in
                    activityRow(id: id, title: store.scannedTitle(id) ?? z.title, cwd: z.cwd,
                                state: tr("back: \(snoozeText(z.until))"), color: .secondary,
                                place: nil, bell: true, selected: store.selection[project.path] == id) {
                        store.jump(to: id, cwd: z.cwd)
                    }
                } }
            }
            if !ended.isEmpty {
                heading(tr("Recently closed"), ended.count, key: "closed")
                if !store.foldedGroups.contains("closed") { ForEach(ended, id: \.info.sessionId) { e in
                    activityRow(id: e.info.sessionId, title: store.title(forSession: e.info.sessionId, liveName: e.info.name), cwd: e.info.cwd,
                                state: compactAge(e.at), color: .secondary.opacity(0.5), agent: e.info.agent,
                                place: nil, selected: store.selection[project.path] == e.info.sessionId) {
                        store.jump(to: e.info.sessionId, cwd: e.info.cwd)
                    }
                } }
            }
        }
    }

    /// Reminder after a power cut, a crash or quitting: what was halfway.
    @ViewBuilder
    private func cutGroup(_ cut: [CutSession]) -> some View {
        heading(tr("Left halfway"), cut.count, key: "cut")
        if !store.foldedGroups.contains("cut") {
            Text("They were working when Hypercoder closed or the Mac went off. Write in them to go on.")
                .font(.system(size: fs(10.5))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(cut, id: \.info.sessionId) { c in
                let id = c.info.sessionId
                HStack(spacing: 0) {
                    activityRow(id: id, title: store.scannedTitle(id) ?? c.title, cwd: c.info.cwd, state: compactAge(c.at),
                                color: .orange, symbol: "exclamationmark.triangle.fill", agent: c.info.agent, place: nil,
                                selected: store.selection[project.path] == id) { store.jump(to: id, cwd: c.info.cwd) }
                    Button { store.forgetCut(id) } label: {
                        Image(systemName: "xmark").font(.system(size: fs(9), weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Remove from this reminder; the session isn’t touched")
                    .accessibilityLabel(Text("Remove from this reminder; the session isn’t touched"))
                }
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String.LocalizationValue, key: String, _ items: [LiveInfo], color: Color, state: @escaping (LiveInfo) -> String) -> some View {
        if !items.isEmpty {
            heading(tr(title), items.count, key: key)
            if !store.foldedGroups.contains(key) { ForEach(items, id: \.pid) { l in
                activityRow(id: l.sessionId, title: store.title(of: l), cwd: l.cwd, state: state(l), color: color, agent: l.agent,
                            place: store.runsHere(l) ? nil : l.placeLabel, selected: store.selection[project.path] == l.sessionId) {
                    store.jump(to: l.sessionId, cwd: l.cwd)
                }
            } }
        }
    }

    /// Title of a group of sessions; a click folds it, and the title and the count stay.
    private func heading(_ t: String, _ count: Int, key: String) -> some View {
        let open = !store.foldedGroups.contains(key)
        return Button {
            withAnimation(store.style.movimiento ? .easeInOut(duration: 0.18) : nil) {
                if open { store.foldedGroups.insert(key) } else { store.foldedGroups.remove(key) }
            }
        } label: {
            HStack {
                Text(verbatim: "\(t) · \(count)").font(.system(size: fs(10.5), weight: .semibold))
                Spacer()
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: fs(8), weight: .semibold))
            }
            .foregroundStyle(.tertiary)
            .frame(height: PanelRows.group)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(open ? tr("Fold") : tr("Unfold"))
    }

    /// Under the name: project, code and state.
    private func under(_ id: String, _ cwd: String, _ state: String) -> String {
        let name: String? = projectName(of: cwd, projects: store.projects.map(\.path))
        return [name, store.code(id)?.replacingOccurrences(of: "-", with: "\u{2011}"), state.isEmpty ? nil : state].compactMap { $0 }.joined(separator: " · ")
    }

    /// `state`: only what the heading above doesn't say already.
    private func activityRow(id: String, title: String, cwd: String, state: String, color: Color, symbol: String? = nil, agent: AgentKind = .claude, place: String?, bell: Bool = false, selected: Bool, action: @escaping () -> Void) -> some View {
        RowButton(action: action, holdsButton: bell) {
            HStack(alignment: .top, spacing: sp(8)) {
                Group {
                    if let symbol { Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(color) } else { Circle().fill(color) }
                }
                .frame(width: 10, height: 10).padding(.top, sp(3.5))
                VStack(alignment: .leading, spacing: sp(1)) {
                    HStack(alignment: .firstTextBaseline, spacing: sp(6)) {
                        Text(title).font(.system(size: fs(12.5), weight: .medium)).lineLimit(store.titleLines)
                        if bell { SnoozeMark(id: id) }
                        OriginTag(id: id)
                        ContinuedMark(id: id)
                        if store.toReview.contains(id) { ReviewTag() }
                        if MacAccess.shared.count(id) > 0 { NoticeCount(n: MacAccess.shared.count(id)) }
                        if let place { PlaceTag(place: place) }
                        if agent != .claude { AgentTag(kind: agent) }
                        if let host = store.remotes[id]?.host { HostTag(host: host, lost: RemoteLinks.shared.isLost(id)) }
                    }
                    Text(verbatim: under(id, cwd, state))
                        .font(.system(size: fs(10.5))).foregroundStyle(.secondary).lineLimit(store.wrapLines ? 2 : 1)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, sp(4)).padding(.horizontal, sp(6))
            .background(RoundedRectangle(cornerRadius: rad(6)).fill(selected ? Color.accentColor.opacity(0.2) : Color.clear))
            .contentShape(Rectangle())
        }
        .help(whereText(agent, host: store.remotes[id]?.host) + "\n" + tr("Go to this session · right-click: archive or delete"))
        .contextMenu { SessionActions(id: id, title: title, cwd: cwd, deletable: agent != .cursor || store.remotes[id] != nil) }
    }

    // MARK: Building blocks

    /// Section of the manual about each card.
    private static let topics = ["sesiones": "open-sessions", "tema": "theme", "faena": "faena", "acceso": "mac-access", "fork": "fork",
                                 "contexto": "context", "tokens": "tokens", "limites": "limits", "git": "git"]

    private func card<C: View>(_ name: String.LocalizationValue, key: String, icon: String, hint: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        let open = !store.collapsedCards.contains(key)
        let plain = store.style.separadores
        let title = tr(name)
        return VStack(alignment: .leading, spacing: sp(8)) {
            HStack {
                if plain {
                    Text(title.uppercased()).font(.system(size: fs(10), weight: .semibold)).tracking(0.6).foregroundStyle(.secondary)
                } else {
                    Label(title, systemImage: icon).font(.system(size: fs(11), weight: .semibold)).foregroundStyle(.secondary)
                }
                Spacer()
                if let hint { Hint(hint) }
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: fs(9), weight: .semibold)).foregroundStyle(.tertiary)
            }
            .frame(height: key == "sesiones" ? PanelRows.header : nil)
            .contentShape(Rectangle())
            .explains(Self.topics[key] ?? "right-panel")
            .onTapGesture {
                withAnimation(store.style.movimiento ? .easeInOut(duration: 0.18) : nil) {
                    if store.collapsedCards.contains(key) { store.collapsedCards.remove(key) } else { store.collapsedCards.insert(key) }
                }
            }
            if open {
                // Its data are explained too, but not each session of the list.
                if key == "sesiones" { content() } else { VStack(alignment: .leading, spacing: sp(8)) { content() }.explains(Self.topics[key] ?? "right-panel") }
            }
        }
        .padding(plain ? 0 : sp(12))
        .padding(.vertical, plain && key != "sesiones" ? sp(4) : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: rad(10), style: .continuous).fill(Color.primary.opacity(plain ? 0 : 0.04)))
    }

    private func row(_ k: String.LocalizationValue, _ v: String, sub: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: sp(1)) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr(k)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(v).monospacedDigit().multilineTextAlignment(.trailing)
            }
            .font(.system(size: fs(12)))
            if let sub { Text(sub).font(.system(size: fs(10.5))).foregroundStyle(.tertiary) }
        }
    }

    private func bar(_ value: Double, warn: Bool) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                // "Single color": orange only when it's serious (90 % or more).
                Capsule().fill(warn && (!store.style.color || value >= 0.9) ? Color.orange : Color.accentColor)
                    .frame(width: max(4, g.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 6)
    }

}

/// Top of the right panel: folds every section, or unfolds them all (⌥⌘P).
struct FoldAllButton: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let folded = store.allCardsCollapsed
        HStack(spacing: sp(4)) {
            Button {
                withAnimation(store.style.movimiento ? .easeInOut(duration: 0.18) : nil) { store.toggleAllCards() }
            } label: {
                Label(folded ? "Unfold all" : "Fold all",
                      systemImage: folded ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                    .font(.system(size: fs(10.5)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            Hint("⌥⌘P")
        }
        .help(folded ? "Unfold every section of the panel" : "Fold every section of the panel").explains("fold")
    }
}

/// Right-click menu of a session (right panel and session list): archive or move to the Trash.
struct SessionActions: View {
    @Environment(AppStore.self) private var store
    let id: String
    let title: String
    let cwd: String?
    var deletable = true
    var body: some View {
        CodeItems(id: id)
        ReviewItems(id: id)
        ContinueWithItems(id: id)
        ContinueItems(id: id)
        DayItems(id: id, title: title, cwd: cwd ?? store.currentPath ?? "")
        if store.isArchived(id) {
            Button("Unarchive") { store.unarchive(id) }
        } else {
            Button("Archive") { store.archive(id) }
        }
        if !deletable {
            EmptyView()
        } else if let r = store.remotes[id] {
            Button(r.isCloud ? tr("Remove from the List…") : tr("End on \(r.host)…")) { store.deleteSession(id, title: title, cwd: cwd) }
        } else if store.isOpenElsewhere(id) {
            Button("Delete… (close it first where it is open)") {}.disabled(true)
        } else {
            Button("Delete…") { store.deleteSession(id, title: title, cwd: cwd) }
        }
    }
}

func untilText(_ d: Date) -> String {
    let s = max(0, d.timeIntervalSinceNow)
    let days = Int(s / 86_400), hours = Int(s.truncatingRemainder(dividingBy: 86_400) / 3600)
    if days > 0 { return "\(days) d \(hours) h" }
    let mins = Int(s.truncatingRemainder(dividingBy: 3600) / 60)
    return hours > 0 ? "\(hours) h \(mins) min" : "\(mins) min"
}

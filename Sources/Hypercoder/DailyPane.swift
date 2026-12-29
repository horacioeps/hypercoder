import AppKit
import SwiftUI

/// «Daily Summary»: what was done in a day in all the projects, as text. The days on the left.
struct DailyPane: View {
    @Environment(AppStore.self) private var store
    private var daily: DailyNotes { .shared }
    private var journal: Journal { .shared }

    var body: some View {
        let days = daily.days, day = days.contains(daily.chosen) ? daily.chosen : days.first
        VStack(spacing: 0) {
            CenterHeader(icon: "sun.horizon", title: "Daily Summary") {
                if let p = journal.progress { ProgressView(value: p).frame(width: 90).controlSize(.small) }
                share(day)
                Button { journal.load { if let day { daily.look(day) } } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).disabled(journal.progress != nil).help("Read again")
            }
            Divider()
            if let day {
                HStack(spacing: 0) {
                    side(days, day).frame(width: 190 * CGFloat(store.panelScale))
                    Divider()
                    text(day)
                }
            } else {
                Text(journal.progress == nil ? "Nothing in the last \(Journal.span) days." : "Reading the sessions of the last \(Journal.span) days. The first time takes a while.")
                    .font(.system(size: fs(12))).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(readingSurface)
        .onAppear { journal.load { if let d = daily.days.contains(daily.chosen) ? daily.chosen : daily.days.first { daily.look(d) } } }
    }

    static func date(_ day: String, long: Bool = false) -> String {
        let n = day.split(separator: "-").compactMap { Int($0) }
        guard n.count == 3, let d = Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2])) else { return day }
        if long { return d.formatted(.dateTime.weekday(.wide).day().month(.wide).year()) }
        return Calendar.current.isDateInToday(d) ? tr("Today") : Calendar.current.isDateInYesterday(d) ? tr("Yesterday") : d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    // MARK: Days

    private func side(_ days: [String], _ chosen: String) -> some View {
        @Bindable var d = daily
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(spacing: sp(1)) {
                    ForEach(days, id: \.self) { day in
                        Button { daily.chosen = day; daily.look(day) } label: {
                            HStack {
                                Text(verbatim: Self.date(day)).font(.system(size: fs(12.5), weight: day == chosen ? .semibold : .regular)).lineLimit(1)
                                Spacer(minLength: 0)
                                if daily.work?.day == day { ProgressView().controlSize(.mini) } else if daily.notes[day]?.isWhole == true {
                                    Image(systemName: "text.alignleft").font(.system(size: fs(10))).foregroundStyle(.secondary).help("Already written")
                                }
                            }
                            .padding(.horizontal, sp(8)).padding(.vertical, sp(6))
                            .background(RoundedRectangle(cornerRadius: rad(6)).fill(day == chosen ? Color.accentColor.opacity(0.2) : .clear)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(sp(6))
            }
            Divider()
            Toggle(isOn: $d.byItself) { Text("Write each day by itself").fixedSize(horizontal: false, vertical: true) }.toggleStyle(.checkbox).font(.system(size: fs(11.5))).padding(sp(10))
                .help("Once the day is over, Claude writes its summary, with Hypercoder open. It counts towards the limits of your plan.")
        }
    }

    // MARK: Text

    private func text(_ day: String) -> some View {
        let note = daily.notes[day].flatMap { $0.isWhole ? $0 : nil }, work = daily.shown(day)
        let told = (note?.projects ?? []).filter { !store.isHidden($0.path) }
        return ScrollView {
            VStack(alignment: .leading, spacing: sp(8)) {
                Text(verbatim: Self.date(day, long: true).capitalizedFirst).font(.system(size: fs(17), weight: .bold))
                status(day, note, work)
                // The day as a whole names them all.
                if let note, told.count == note.projects.count { say(note.line).font(.system(size: fc(15))).lineSpacing(3).padding(.bottom, sp(4)) }
                ForEach(told) { p in
                    heading(p.name, p.seconds, work?.first { $0.project == p.path })
                    say(p.text)
                    ForEach(p.done, id: \.self) { item(false, $0) }
                    if !p.left.isEmpty {
                        Text("Left to do").font(.system(size: fc(12), weight: .semibold)).foregroundStyle(.secondary).padding(.top, sp(2))
                        ForEach(p.left, id: \.self) { item(true, $0) }
                    }
                }
                ForEach((work ?? []).filter { w in !told.contains { $0.path == w.project } }) { w in
                    heading(ProjectNames.shown(w.project), w.seconds, w)
                    ForEach(w.sessions) { s in item(false, [s.title, s.place, requests(s.turns.count)].compactMap { $0 }.joined(separator: " · ")) }
                    ForEach(w.unread, id: \.self) { item(false, $0 + " · " + tr("its messages can't be read by day")) }
                }
            }
            .font(.system(size: fc(13))).textSelection(.enabled)
            .padding(sp(20)).frame(maxWidth: ChatLayout.maxWidth ?? .infinity, alignment: .leading).frame(maxWidth: .infinity)
        }
        .id(day)
    }

    private func requests(_ n: Int) -> String { n == 1 ? tr("1 request") : tr("\(n) requests") }
    private func say(_ t: String) -> some View { Text(inlineMarkdown(t, folder: "")).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }

    private func heading(_ name: String, _ seconds: Double, _ w: DailyWork?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: sp(10)) {
            Text(verbatim: name).font(.system(size: fc(15), weight: .bold))
            Text(verbatim: [seconds >= 60 ? spell(seconds) : nil, w.flatMap { $0.turns.isEmpty ? nil : requests($0.turns.count) }].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: fc(11)).monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.top, sp(14))
    }

    private func item(_ left: Bool, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
            Group {
                if left { Image(systemName: "circle").font(.system(size: fc(10))).foregroundStyle(.orange) } else { Text(verbatim: "•").foregroundStyle(.secondary) }
            }
            .frame(width: sp(12))
            say(t)
        }
    }

    private func status(_ day: String, _ note: DailyNote?, _ work: [DailyWork]?) -> some View {
        let new = daily.new(day), all = work?.flatMap(\.turns).count ?? 0
        return VStack(alignment: .leading, spacing: sp(6)) {
            HStack(spacing: sp(10)) {
                if let w = daily.work, w.day == day {
                    ProgressView().controlSize(.small)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(verbatim: tr("Summing up…") + (w.total > 1 ? " \(w.done)/\(w.total)" : "") + " · " + FlowPane.time(w.since, nil)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Button("Cancel") { daily.stop() }
                } else {
                    if note == nil {
                        Button { daily.write(day) } label: { Label("Write the Summary", systemImage: "sparkles") }.buttonStyle(.borderedProminent).disabled(all == 0 || daily.work != nil)
                            .help("Claude reads what was asked and done that day in every project and sums it up. It counts towards the limits of your plan.")
                    } else if new > 0 { Button { daily.write(day) } label: { Label("Bring It Up to Date", systemImage: "arrow.clockwise") }.disabled(daily.work != nil).help("It only reads what is new") }
                    if let note {
                        Text(verbatim: [tr("Written on \(note.updated.formatted(date: .abbreviated, time: .shortened))"), new > 0 ? (new == 1 ? tr("1 request since then") : tr("\(new) requests since then")) : nil].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                    } else if let work { Text(verbatim: requests(all) + " · " + (work.count == 1 ? tr("1 project") : tr("\(work.count) projects"))).foregroundStyle(.secondary) }
                    else { ProgressView().controlSize(.small); Text("Reading what was done that day…").foregroundStyle(.secondary) }
                }
            }
            if daily.reading[day] != nil, work != nil, daily.work?.day != day {
                HStack(spacing: sp(6)) { ProgressView().controlSize(.mini); Text("Looking at your servers and the cloud…").foregroundStyle(.secondary) }
            } else if let s = daily.silent[day], !s.isEmpty {
                Text("No answer from \(s.joined(separator: ", ")): what was done there that day may be missing.").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let p = daily.problems[day] { Text(verbatim: p).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
        .font(.system(size: fs(12))).padding(.bottom, sp(6))
    }

    // MARK: Out of here

    private func share(_ day: String?) -> some View {
        let note = day.flatMap { daily.notes[$0] }.flatMap { $0.isWhole ? $0 : nil }
        func written(_ n: DailyNote) -> String { DailyWriter.markdown(n, title: Self.date(n.day, long: true).capitalizedFirst, hidden: store.isHidden) }
        return Menu {
            Button("Copy") { if let note { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(written(note), forType: .string) } }
            Button("Save as a Note…") { if let note { SummaryPane.save(written(note), tr("Daily Summary") + " " + note.day) } }
        } label: { Label("Take It Out", systemImage: "square.and.arrow.up") }
            .menuStyle(.button).buttonStyle(.borderless).fixedSize().disabled(note == nil)
            .help("Copies or saves the summary of this day, in Markdown")
    }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

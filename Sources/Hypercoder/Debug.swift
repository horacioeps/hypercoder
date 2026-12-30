import SwiftUI
import AppKit

/// Testing only: `--snapshot <path.png>` periodically saves an image of the window.
enum DebugSnapshot {
    /// A real click on this app's window, in points from its top left corner.
    @MainActor private static func click(_ x: Double, _ y: Double) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
        let p = NSPoint(x: x, y: w.frame.height - y)
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return }
        let hit = w.contentView?.superview?.hitTest(p)
        FileHandle.standardError.write(Data("click on \(hit.map { String(describing: type(of: $0)) } ?? "nothing") key=\(w.isKeyWindow)\n".utf8))
        if let b = hit as? NSButton { b.performClick(nil); return } // its mouseDown would wait for a real mouse
        // A window in the background swallows clicks, so this one goes straight to the view under the point.
        // Text follows the mouse inside mouseDown until the button goes up: that event must be waiting already.
        let waits = hit is NSTextField || hit is NSTextView
        if waits { NSApp.postEvent(up, atStart: false) }
        hit?.mouseDown(with: down)
        if !waits { hit?.mouseUp(with: up) }
    }

    /// Presses, moves in steps and lets go, straight on the view under the first point.
    @MainActor private static func drag(_ n: [Double]) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
        func event(_ t: Double, _ type: NSEvent.EventType) -> NSEvent {
            let p = NSPoint(x: n[0] + (n[2] - n[0]) * t, y: w.frame.height - (n[1] + (n[3] - n[1]) * t))
            return NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let down = event(0, .leftMouseDown)
        guard let hit = w.contentView?.superview?.hitTest(down.locationInWindow) else { return }
        hit.mouseDown(with: down)
        for i in 1...10 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.03) { MainActor.assumeIsolated { hit.mouseDragged(with: event(Double(i) / 10, .leftMouseDragged)) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { hit.mouseUp(with: event(1, .leftMouseUp)) } }
    }

    /// Moves the mouse, only for this app, over a terminal.
    @MainActor private static func hover(_ x: Double, _ y: Double) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
        let p = NSPoint(x: x, y: w.frame.height - y)
        guard let e = NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
        (w.contentView?.superview?.hitTest(p) as? HCTerminalView)?.linkHover?.mouseMoved(with: e)
    }

    nonisolated static let isOn = CommandLine.arguments.contains("--snapshot")

    /// A copy under test works without being seen: no Dock icon, transparent windows that let clicks through, and never in front.
    @MainActor static func stayOutOfSight() {
        NSApp.setActivationPolicy(.accessory)
        func hide() {
            for w in NSApp.windows where w.alphaValue != 0 || !w.ignoresMouseEvents {
                w.alphaValue = 0; w.ignoresMouseEvents = true; w.hasShadow = false; w.animationBehavior = .none
            }
        }
        hide()
        for n in [NSWindow.didUpdateNotification, NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification, NSApplication.didUpdateNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: nil) { _ in MainActor.assumeIsolated { hide() } }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { NSApp.deactivate() }
        }
    }

    static func startIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let path = args[i + 1]
        MainActor.assumeIsolated {
            LinkTarget.intercept = { FileHandle.standardError.write(Data("open \($0)\n".utf8)); try? "\($0)".write(toFile: path + ".opened.txt", atomically: true, encoding: .utf8) }
        }
        if args.contains("--atajos") {
            MainActor.assumeIsolated {
                let r = ImageRenderer(content: ShortcutsContent().frame(width: 760).background(Color(white: 0.16)).environment(\.colorScheme, .dark))
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-atajos.png")))
                }
            }
        }
        if args.contains("--dark") { MainActor.assumeIsolated { NSApp.appearance = NSAppearance(named: .darkAqua) } }
        if args.contains("--picker") { MainActor.assumeIsolated { AppStore.shared.showPicker = true } }
        // `--type <text>`: after 8 s, types it into the selected session (to test without a keyboard).
        if let j = args.firstIndex(of: "--type"), j + 1 < args.count {
            let text = args[j + 1].replacingOccurrences(of: "\\r", with: "\r")
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    if let p = s.currentPath, let id = s.selection[p] {
                        if text.hasPrefix("RAW:") { s.terminals[id]?.view.send(txt: String(text.dropFirst(4))) }
                        else { s.send(text, to: id) }
                    }
                }
            }
        }
        // `--commands <file>`: runs the lines written there (select <id> · open <id> · click <x> <y> · hover <x> <y> · new [agent] · new-remote <agent> · stop <id> · reopen <id> · left · in-bar · projects-height <n> · flow <workflows|swarms> · flow-pick <n> · flow-run <text> · flow-from <id> · flow-stop · flow-insert <id> · mouse <x y x y> · place <mac|cloud|ssh:machine> · agent <agent> · wrap · threads · mac-access <off|read|full|example> · work-mode · cloud <agent> <task> · bring · to-host <id> · to-mac <id> · link <mark> · woke · settings · memory · type <id> <text> · sleep <id> · restart · restart-when-done), once each.
        if let j = args.firstIndex(of: "--commands"), j + 1 < args.count {
            let file = URL(fileURLWithPath: args[j + 1])
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                guard let text = try? String(contentsOf: file, encoding: .utf8), !text.isEmpty else { return }
                try? Data().write(to: file)
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    for line in text.split(separator: "\n") {
                        let w = line.split(separator: " ").map(String.init)
                        switch w.first {
                        case "select": if w.count > 1, let p = s.currentPath { s.select(session: w[1], in: p) }
                        case "home": s.goHome()
                        case "collapse": if w.count > 1 { s.collapsedCards.insert(w[1]) }
                        case "sleep": if w.count > 1 { s.sleepNow(w[1]) }
                        case "click": if w.count > 2, let x = Double(w[1]), let y = Double(w[2]) { click(x, y) }
                        case "mac-access": // level, or «example»
                            if w.count > 1, let p = s.currentPath, let id = s.selection[p], let r = s.remotes[id] {
                                s.showRightPanel = true; s.collapsedCards.remove("acceso")
                                if let l = MacAccessLevel(rawValue: w[1]) { MacAccess.shared.choose(l, for: id, host: r.host, ask: false) } else { MacAccess.shared.example(id) }
                            }
                        case "new": s.newSession(w.count > 1 ? AgentKind(rawValue: w[1]) : nil)
                        case "new-remote": if w.count > 1, let k = AgentKind(rawValue: w[1]), let h = s.remoteHosts.first { s.newSession(k, on: h) }
                        case "left": s.showLeftPanel.toggle()
                        case "drag-left": if w.count > 1, let x = Double(w[1]) { s.freePanels(left: x, right: s.rightWidth) }
                        case "in-bar": s.projectsInBar.toggle()
                        case "projects-height": if w.count > 1 { s.projectsHeight = Double(w[1]) ?? 0 }
                        case "open": if w.count > 1, let p = s.currentPath, let r = s.row(w[1], in: p) { s.open(r, project: p) }
                        case "flow": FlowStore.shared.panel = w.count > 1 ? FlowPanel(rawValue: w[1]) : nil
                        case "flow-pick": if w.count > 1, let i = Int(w[1]) { FlowStore.shared.currentId = FlowStore.shared.workflows[i].id }
                        case "flow-run":
                            let f = FlowStore.shared, text = w.dropFirst().joined(separator: " ")
                            if let p = s.currentPath, let panel = f.panel { if panel == .swarms { f.goal = text } else { f.prompt = text }; f.start(panel, project: p) }
                        case "flow-from": if w.count > 1, let p = s.currentPath { FlowStore.shared.open(.workflows, from: w[1], title: s.scannedTitle(w[1]) ?? "", kind: s.row(w[1], in: p)?.kind ?? .claude, project: p) }
                        case "helper": // opens the panel; «new» name|about saves one in this project; «ask» and a text asks the first; «form» leaves it being made
                            let h = HelperStore.shared, rest = w.dropFirst(2).joined(separator: " ").components(separatedBy: "|")
                            FlowStore.shared.panel = .helpers
                            if w.count > 2, w[1] == "new", let p = s.currentPath { h.new(project: p); h.draft?.name = rest[0]; h.draft?.about = rest.last!; h.save() }
                            if w.last == "form", let p = s.currentPath { h.new(project: p); h.writeAbout() }
                            if w.count > 2, w[1] == "ask", let x = h.list.first { h.question = rest[0]; h.ask(x) }
                            if w.last == "show" { h.shownCall = h.calls.first?.id }
                            try? "\(h.list)\n\(h.note ?? "-") \(h.draft.map { "\($0)" } ?? "-")\n\(h.calls)".write(toFile: path + ".helper.txt", atomically: true, encoding: .utf8)
                        case "goal": // estimates a goal; «choose» and a number picks an option; «on» goes on from the last one
                            let g = GoalStore.shared
                            FlowStore.shared.panel = .goals
                            if w.count == 1 {}
                            else if w.count > 2, w[1] == "choose", let i = Int(w[2]), let p = g.plan { g.choose(p.options[i]) }
                            else if w.count > 2, w[1] == "leave", let i = Int(w[2]), let p = g.plan { g.leave(p.options[i]); break }
                            else if w.last == "on", let r = NightStore.shared.goals.first { g.goOn(r) }
                            else if w.last == "stop", let r = NightStore.shared.goals.first { NightStore.shared.stopGoal(r) }
                            else if w.count > 1, let p = s.currentPath { FlowStore.shared.shownGoalRun = nil; g.text = w.dropFirst().joined(separator: " "); g.estimate(project: p) }
                            let r = FlowStore.shared.runs.first, list = NightStore.shared.goals.map { "GOAL \($0.state) \($0.name) cuts=\($0.cuts) \($0.session ?? "-") \($0.session.flatMap(NightStore.shared.origin)?.rawValue ?? "-") \($0.result.prefix(200))" }.joined(separator: "\n")
                            try? "\(list)\n\(g.isThinking) \(g.failure ?? "-") \(g.plan.map { "\($0)" } ?? "-")\nRUN \(r?.isRunning == true) \(r?.data.steps.map { "\($0.agent) \($0.name): \(r!.result($0.id).state) \(r!.result($0.id).tokens ?? 0)" } ?? [])\n\(r?.final ?? "")".write(toFile: path + ".goal.txt", atomically: true, encoding: .utf8)
                        case "tree": // «note» and its path, «ask», «calendar», «dates», «accept», «wait» and two pieces of titles; writes its state
                            let p = PlanStore.shared, f = FaenaStore.shared, note = s.currentPath.flatMap { p.note(for: $0) } ?? ""
                            FlowStore.shared.panel = .plan
                            let mine = PlanRules.tasks(f.tasks, of: note), items = TaskTree.gather(mine.map(PlanRules.item), among: f.tasks.map(PlanRules.item)), tree = TaskTree(items)
                            let byID = Dictionary(f.tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                            switch w.count > 1 ? w[1] : "" {
                            case "note": p.choose(w.dropFirst(2).joined(separator: " "), for: s.currentPath!)
                            case "ask": p.ask(note, name: TaskMatch.noteName(note), tasks: mine, tree: tree)
                            case "calendar": p.asCalendar.toggle()
                            case "dates": p.proposal?.writesDates.toggle()
                            case "accept": p.accept(items, tasks: byID)
                            case "wait": if let a = mine.first(where: { $0.title.hasPrefix(w[2]) }), let b = mine.first(where: { $0.title.hasPrefix(w[3]) }) { p.wait(a, for: b) }
                            default: break
                            }
                            try? "\(p.asking != nil) \(p.message ?? "-") \(f.problem ?? "-")\nPROPOSAL \(p.proposal.map { q in q.idea.links.map { "\(byID[$0.task]!.title) < \(byID[$0.before]!.title): \($0.why)" }.joined(separator: "\n") + " \(q.idea.days.values.sorted())" } ?? "-")\nTREE\n\(tree.rows.map { String(repeating: "  ", count: $0.depth) + (byID[$0.id]?.title ?? "?") + " \($0.kind) also \($0.also.count)" }.joined(separator: "\n"))\nLOOSE \(tree.loose.count)".write(toFile: path + ".tree.txt", atomically: true, encoding: .utf8)
                        case "summary": // «write», «level» and a number, «project», «flip» and a row; writes its state
                            let n = SessionNotes.shared
                            FlowStore.shared.panel = .summary
                            switch w.count > 1 ? w[1] : "" {
                            case "write": n.write(s.currentPath.flatMap { s.selection[$0] }.map { [$0] } ?? [])
                            case "all": n.write((s.scanned[s.currentPath ?? ""] ?? []).map(\.id))
                            case "level": n.level = NoteLevel(rawValue: Int(w[2])!)!
                            case "project": n.ofProject.toggle()
                            default: break
                            }
                            try? ("WORK \(n.work.map { "\($0.done)/\($0.total)" } ?? "-") \(n.queue.count) \(n.problems)\n" + n.notes.values.map { NoteText.markdown($0, title: s.title(forSession: $0.id, liveName: nil), turns: n.turns[$0.id] ?? [], level: n.level) }.joined(separator: "\n---\n")).write(toFile: path + ".summary.txt", atomically: true, encoding: .utf8)
                        case "daily": // «write», or a day; writes its state
                            let n = DailyNotes.shared
                            FlowStore.shared.panel = .daily
                            if w.count > 1, w[1] == "write" { n.write(n.days.contains(n.chosen) ? n.chosen : n.days.first ?? "") } else if w.count > 1 { n.chosen = w[1]; n.look(w[1]) }
                            let day = n.days.contains(n.chosen) ? n.chosen : n.days.first ?? ""
                            try? ("WORK \(n.work.map { "\($0.done)/\($0.total)" } ?? "-") \(n.problems) \(n.days)\nTRIED \(n.tried) \(s.tick) \(Journal.shared.progress ?? -1)\nNEW \(n.new(day)) READING \(n.reading) SILENT \(n.silent)\n" + (n.shown(day) ?? []).map { "\($0.sessions.count) \($0.turns.count) \($0.unread.count) \(ProjectNames.shown($0.project)) \($0.sessions.filter { $0.place != nil || $0.turns[0].kind == .cursor }.map { "\($0.title) @\($0.place ?? "Cursor") \($0.turns.count)" }) \($0.unread)" }.joined(separator: "\n") + "\n" + (n.notes[day].map { DailyWriter.markdown($0, title: day) } ?? "")).write(toFile: path + ".daily.txt", atomically: true, encoding: .utf8)
                        case "night": // «search», «add» all that was found, «start», «stop», «last», «most» and a %, «on»; always writes its state
                            let n = NightStore.shared
                            FlowStore.shared.panel = .night
                            switch w.count > 1 ? w[1] : "" {
                            case "search": n.search()
                            case "add": for i in n.ideas { n.add(i) }
                            case "task": n.add(GoalStore.Asked(goal: w.dropFirst(2).joined(separator: " "), done: "", project: s.currentPath ?? "", canEdit: false), GoalOption(name: "Watering", delivers: "a word", agents: 1, rounds: 1))
                            case "way": n.settings.way = NightWay(agent: AgentKind(rawValue: w[2]) ?? .claude, host: w.count > 3 ? w[3] : "")
                            case "start": n.startNow()
                            case "stop": n.stopNow()
                            case "last": n.stopAfterThis()
                            case "most": n.settings.most = Int(w[2]) ?? 80
                            case "on": n.settings.isOn.toggle(); n.settings.from = 0; n.settings.to = 0
                            default: break
                            }
                            try? "\(n.work.map { "\($0)" } ?? "-") | \(n.note ?? "-") | \(NightStore.used()) | \(n.searching != nil) \(n.searchNote ?? "-")\n\(n.tasks.map { "\($0.state) \($0.option.name) \($0.tokens ?? 0) short=\($0.shortened) cuts=\($0.cuts) way=\(n.way($0).label) session=\($0.session ?? "-") \($0.result.prefix(300))" }.joined(separator: "\n"))\nIDEAS \(n.ideas.count)".write(toFile: path + ".night.txt", atomically: true, encoding: .utf8)
                        case "flow-stop": FlowStore.shared.stopAll()
                        case "flow-insert": if w.count > 1, let r = FlowStore.shared.runs.first { FlowStore.shared.insert(r.final, into: w[1]) }
                        case "mouse": // from and to, in points from the top left of the window
                            let n = w.dropFirst().compactMap { Double($0) }
                            if n.count == 4 { drag(n) }
                        case "menu": // writes the entries of the File submenu «New session with…»; with a number, chooses that one
                            guard let file = NSApp.mainMenu?.items.dropFirst().first?.submenu else { break }
                            file.delegate?.menuNeedsUpdate?(file); file.update()
                            guard let m = file.items.first(where: { $0.submenu != nil })?.submenu else { break }
                            m.delegate?.menuNeedsUpdate?(m); m.update()
                            try? (file.items.map(\.title) + ["--"] + m.items.flatMap { i -> [String] in
                                if let sub = i.submenu { sub.delegate?.menuNeedsUpdate?(sub); sub.update() }
                                return [(i.state == .on ? "✓ " : "  ") + (i.isSeparatorItem ? "---" : i.title)] + (i.submenu?.items ?? []).map { "      " + ($0.isSeparatorItem ? "---" : $0.title) }
                            }).joined(separator: "\n")
                                .write(toFile: path + ".menu.txt", atomically: true, encoding: .utf8)
                            if w.count > 1, let i = Int(w[1]), m.items.indices.contains(i) { m.performActionForItem(at: i) }
                        case "new-at": if w.count > 2, let k = AgentKind(rawValue: w[1]), let p = RunPlace(rawValue: w[2]) { s.newSession(k, at: p) }
                        case "place": if w.count > 1, let p = s.currentPath { s.places[p] = w[1] }
                        case "work-mode": s.toggleHidingPersonal()
                        case "snooze": if w.count > 2, let sec = Double(w[2]), let p = s.currentPath { DayStore.shared.snooze(w[1], until: Date().addingTimeInterval(sec), title: s.title(forSession: w[1], liveName: nil), cwd: p) }
                        case "snooze-panel": if w.count > 1, let p = s.currentPath { s.snoozeTarget = SnoozeTarget(id: w[1], title: s.title(forSession: w[1], liveName: nil), cwd: p) }
                        case "recap": if w.count > 1 { s.askRecap(w[1]) }
                        case "archived-too": s.showSnoozed.toggle()
                        case "key": // a key press, by its code, to the window
                            if w.count > 1, let c = UInt16(w[1]), let win = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) {
                                let ch = [36: "\r", 53: "\u{1b}", 125: "\u{F701}", 126: "\u{F700}", 0: "a"][c] ?? ""
                                for type in [NSEvent.EventType.keyDown, .keyUp] {
                                    if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber,
                                                                context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: c) { win.sendEvent(e) }
                                }
                            }
                        case "insert": // a text in the box that has the keyboard
                            (NSApp.windows.first { $0.isVisible && $0.contentView != nil }?.firstResponder as? NSTextView)?.insertText(w.dropFirst().joined(separator: " "), replacementRange: NSRange(location: NSNotFound, length: 0))
                        case "system": // as if the Mac changed
                            s.systemIsDark = w.last == "dark"
                            try? (["\(s.claudeTheme) \(s.terminalIsLight)"] + s.terminals.values.map { "\($0.kind) light=\($0.isLight) reopen=\($0.needsTheme(light: s.terminalIsLight)) background=\($0.view.layer?.backgroundColor?.components ?? [])" }).joined(separator: "\n").write(toFile: path + ".system.txt", atomically: true, encoding: .utf8)
                        case "answers": // how each answer of the session on screen begins, and how the last jump ended
                            let m = s.visibleSession.flatMap { s.conversations[$0] } ?? []
                            try? (AnswerStart.answers(m).map { AnswerStart.key($0.text) } + ["RESULT " + AnswerJump.shared.result]).joined(separator: "\n").write(toFile: path + ".answers.txt", atomically: true, encoding: .utf8)
                        case "arrow": // ⌘↑ or ⌘↓, through the app's queue
                            if let win = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
                               let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil,
                                                        characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: w.last == "up" ? 126 : 125) { NSApp.postEvent(e, atStart: false) }
                        case "press": // a shortcut (command|control and a letter), as if typed: it goes through the app's queue
                            if w.count > 2, let win = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
                               let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: w[1] == "control" ? .control : .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: win.windowNumber, context: nil, characters: w[2], charactersIgnoringModifiers: w[2], isARepeat: false, keyCode: 9) { NSApp.postEvent(e, atStart: false) }
                        case "new-project": // opens it; with a file, fills it in; «create» and «anyway» press its buttons
                            let c = ProjectCreator.shared
                            if w.count == 1 { c.open() } else if w[1] == "create" { c.create() } else if w[1] == "anyway" { c.openAnyway() }
                            else if let d = try? Data(contentsOf: URL(fileURLWithPath: w[1])), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: String] {
                                c.new.name = o["name"] ?? ""; c.new.idea = o["idea"] ?? ""; c.new.base = o["base"] ?? c.new.base; c.new.repo = o["repo"].flatMap(NewProject.Repo.init) ?? c.new.repo
                            }
                            try? "\(c.isShown) \(String(describing: c.working)) \(c.done.map(\.rawValue).sorted()) \(c.failure ?? "-") \(c.accounts.map(\.name)) \(c.new)".write(toFile: path + ".new.txt", atomically: true, encoding: .utf8)
                        case "quick-chat": s.openQuickChat()
                        case "consensus": // turns it on or off in the session on screen; «ask» and a text sends it as from the chat; «state»
                            if w.count == 1 { s.perform(.consensus) } else if w[1] == "ask", let t = s.promptSession {
                                let x = w.dropFirst(2).joined(separator: " ")
                                if !Consensus.shared.takes(x, session: t, inTerminal: false) { s.send(x, to: t.sessionId) }
                            } else if w[1] == "cancel", let t = s.promptSession { Consensus.shared.cancel(t.sessionId) }
                            try? "\(Consensus.shared.on.count) \(Consensus.shared.runs.values.map { "\($0.text) | \($0.states) | \($0.delivering) | \($0.error ?? "-")" })".write(toFile: path + ".consensus.txt", atomically: true, encoding: .utf8)
                        case "changelog": // opens it from the Help menu; with a number, changes its text size
                            if w.count > 1, let n = Int(w[1]) { s.zoomChangelog(n) } else if let m = NSApp.mainMenu?.items.last?.submenu, let i = m.items.firstIndex(where: { $0.title == tr("What’s new") }) { m.performActionForItem(at: i) }
                        case "plan": try? (String(decoding: (try? JSONEncoder().encode(DayStore.shared.plan)) ?? Data(), as: UTF8.self) + "\n" + String(describing: s.snoozeTarget)).write(toFile: path + ".plan.txt", atomically: true, encoding: .utf8)
                        case "limit": if w.count > 2 { DayStore.shared.setLimit(Int(w[2]), for: w[1]) }
                        case "count-time": DayStore.shared.assumeFront = true
                        case "url": // as when a link is clicked in another app
                            if w.count > 1 {
                                let e = NSAppleEventDescriptor(eventClass: AEEventClass(kInternetEventClass), eventID: AEEventID(kAEGetURL), targetDescriptor: .currentProcess(), returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
                                e.setParam(NSAppleEventDescriptor(string: w[1]), forKeyword: AEKeyword(keyDirectObject))
                                _ = try? e.sendEvent(options: .noReply, timeout: 5)
                            }
                        case "code": // finds what a code stands for
                            if w.count > 1, let c = ShortCode.parse(w[1]) { Task { let l = await s.find(code: c.code); try? "\(l)".write(toFile: path + ".code.txt", atomically: true, encoding: .utf8) } }
                        case "faena-code": if w.count > 1 { FaenaStore.shared.giveCode(w[1]) }
                        case "faena": FaenaStore.shared.refresh()
                        case "faena-link": if w.count > 2, let p = s.currentPath, let t = FaenaRules.search(w.dropFirst(2).joined(separator: " "), in: FaenaStore.shared.tasks).first { FaenaStore.shared.link(w[1], to: t, project: ProjectNames.shown(p)) }
                        case "faena-unlink": if w.count > 1 { FaenaStore.shared.unlink(w[1]) }
                        case "wake": if w.count > 1 { DayStore.shared.wake(w[1]) }
                        case "tasks": s.openTasks()
                        case "tasks-time": let a = Date(), c = s.projects.map { TaskMatch.Candidate(path: $0.path, names: [$0.name]) }, k = TaskMatch.know(FaenaStore.shared.tasks, among: c), b = Date(); _ = TaskMatch.list("a", tasks: FaenaStore.shared.tasks, known: k, current: nil); try? "\(FaenaStore.shared.tasks.count) \(b.timeIntervalSince(a)) \(Date().timeIntervalSince(b))".write(toFile: path + ".time.txt", atomically: true, encoding: .utf8)
                        case "task-start": if let p = s.currentPath, let x = TaskMatch.list(w.dropFirst().joined(separator: " "), tasks: FaenaStore.shared.tasks, known: TaskMatch.know(FaenaStore.shared.tasks, among: []), current: nil).last { s.start(from: x, in: p) }
                        case "picker": s.showPicker.toggle()
                        case "tasks-close": s.showTasks = false
                        case "focus": // who gets what you type
                            let r = NSApp.windows.first { $0.isVisible && $0.contentView != nil }?.firstResponder
                            try? "\(r.map { String(describing: type(of: $0)) } ?? "nobody") «\((r as? NSTextView)?.string ?? "")»".write(toFile: path + ".focus.txt", atomically: true, encoding: .utf8)
                        case "history": // what the ⌘O lists would show, and how long reading it takes
                            let a = Date(), h = ProjectHistory.load(open: s.projects.map(\.path), lastUse: s.lastUse, cursorRecents: true)
                            func text(_ k: KnownProject) -> String { "\(k.created?.description.prefix(10) ?? "-") \(k.opened?.description.prefix(16) ?? "-") \(k.inside) \(k.path)" }
                            try? (["\(Date().timeIntervalSince(a)) s", "RECENT"] + h.recent.map(text) + ["UNUSED"] + h.unused.map(text)).joined(separator: "\n")
                                .write(toFile: path + ".history.txt", atomically: true, encoding: .utf8)
                        case "threads": s.toggleThreads()
                        case "only-results": s.onlyResults.toggle()
                        case "screen": if w.count > 1, let t = s.terminals[w[1]]?.view.getTerminal() {
                            try? ("mouse \(t.mouseMode)\n" + (0..<t.rows).map { t.getLine(row: $0)?.translateToString(trimRight: true) ?? "" }.joined(separator: "\n")).write(toFile: path + ".screen.txt", atomically: true, encoding: .utf8) }
                        case "colors": if w.count > 1, let t = s.terminals[w[1]]?.view.getTerminal() { // of the text on screen, most used first
                            var n: [String: Int] = [:]
                            for r in 0..<t.rows { for c in 0..<t.cols { if let d = t.getCharData(col: c, row: r), d.getCharacter() != " ", d.getCharacter() != "\0" { n["\(d.attribute.fg) on \(d.attribute.bg)", default: 0] += 1 } } }
                            try? n.sorted { $0.value > $1.value }.prefix(6).map { "\($0.value) \($0.key)" }.joined(separator: "\n").write(toFile: path + ".colors.txt", atomically: true, encoding: .utf8) }
                        case "memory-dump": // what the list shows for each session, and the process it measures
                            try? s.live.map { "\($0.sessionId) \($0.agent) \($0.pid) \(s.memory.perSession[$0.sessionId] ?? 0)" }.joined(separator: "\n").write(toFile: path + ".memory.txt", atomically: true, encoding: .utf8)
                        case "wrap": s.wrapLines.toggle()
                        case "agent": if w.count > 1, let p = s.currentPath { s.agents[p] = w[1] }
                        case "cloud": if w.count > 2, let k = AgentKind(rawValue: w[1]), let p = s.currentPath { s.startInCloud(k, task: w.dropFirst(2).joined(separator: " "), project: p) }
                        case "bring": if let r = s.remotes.values.first(where: { $0.url != nil }) { s.bringHere(r) }
                        case "to-host": if w.count > 1, let x = s.scannedSession(w[1]), let h = s.remoteHosts.first { s.continueOnHost(x, host: h, ask: false) }
                        case "link": if let id = s.visibleSession, let t = s.terminals[id] { RemoteLinks.shared.take(w.dropFirst().joined(separator: " "), t, working: true) }
                        case "woke": RemoteLinks.shared.retry(all: true)
                        case "to-mac": if w.count > 1, let r = s.remotes[w[1]] { s.continueHere(r, ask: false) }
                        case "note": // its state; with text, as if you chose that note
                            if let p = s.currentPath {
                                let n = ProjectNotes.shared, text = w.dropFirst().joined(separator: " ")
                                if text == "open" { if case .note(let x, _, _) = n.state(p) { n.open(x) } } else if !text.isEmpty { n.set(text, for: p) }
                                try? "\(n.vault ?? "-") \(n.notes.count) \(s.projects.map { "\($0.name): \(n.state($0.path).map { "\($0)" } ?? "-")" }.joined(separator: "\n"))".write(toFile: path + ".note.txt", atomically: true, encoding: .utf8)
                            }
                        case "to-review": if w.count > 1 { s.setToReview(!s.toReview.contains(w[1]), w[1]) }
                        case "prompt": // an action of the bar, or the number of a phrase
                            let all: [String: PromptAction] = ["dictate": .dictate, "attach": .attach, "stop": .stop, "mode": .mode, "compact": .compact, "model": .model, "suggest": .suggest, "answer-start": .answerStart, "answer-end": .answerEnd]
                            if w.count > 1, let a = all[w[1]] ?? Int(w[1]).map(PromptAction.phrase) { s.perform(a) }
                        case "suggestions": // what they are; with a number, chooses it; «no» closes them
                            let g = Suggestions.shared
                            try? "\(g.phase)\n\(g.session ?? "-")".write(toFile: path + ".suggest.txt", atomically: true, encoding: .utf8)
                            if w.count > 1 { if let n = Int(w[1]) { g.choose(n - 1) } else { g.dismiss() } }
                        case "chat": s.setChatMode(w.last != "off")
                        case "review": // opens it; with ids, reviews those; «open» or «hand» and an id, its result
                            let r = ReviewStore.shared
                            if w.count == 1 { r.open() } else if w[1] == "hand" { if let i = r.items.first(where: { $0.id == w[2] }), let x = r.run(i.id) { r.handOver(i, x) } }
                            else if w[1] != "state" { r.load(); r.chosen = Set(w.dropFirst()); r.start() }
                            try? (["working \(r.isWorking)"] + r.items.map { i in "\(i.id) \(i.waiting) \(i.kind) \(i.title) \(r.run(i.id).map { "\($0.isRunning) \($0.failed) \(CrossReview.read($0.final))" } ?? "-")" }).joined(separator: "\n").write(toFile: path + ".review.txt", atomically: true, encoding: .utf8)
                        case "journal": // opens it, or chooses a day; writes what it has
                            let j = Journal.shared
                            if FlowStore.shared.panel != .usage || !j.showsDays { j.open() } else if w.count > 1 { j.chosen = w[1] }
                            try? (["progress \(j.progress ?? 1)"] + j.days.map { d in "\(d.day) \(Int(d.seconds)) s, \(d.projects.count) projects, \(d.sessions.count) sessions, \(d.switches) changes, \(d.use.total) tokens \(d.models.mapValues(\.total))" }).joined(separator: "\n").write(toFile: path + ".journal.txt", atomically: true, encoding: .utf8)
                        case "continue-with": if w.count > 2, let k = AgentKind(rawValue: w[1]), let x = s.scannedSession(w[2]) { s.continueWith(k, x) }
                        case "reopen": if w.count > 1 { s.reopen(w[1]) }
                        case "stop": if w.count > 1 { s.stop(w[1]) }
                        case "type": if w.count > 1, let t = s.terminals[w[1]] { // Return apart, as when you press it
                            t.view.send(txt: w.dropFirst(2).joined(separator: " "))
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { t.view.send(txt: "\r") }
                        }
                        case "board": // image|file and its path: what «paste» and «control-v» will find
                            guard w.count > 2 else { break }
                            let b = NSPasteboard(name: .init("hypercoder-test")), f = URL(fileURLWithPath: w.dropFirst(2).joined(separator: " "))
                            b.clearContents(); HCTerminalView.board = b
                            if w[1] == "image" { b.setData(try? Data(contentsOf: f), forType: .png) } else { b.writeObjects([f as NSURL]); b.setString(f.lastPathComponent, forType: .string) }
                        case "paste": if w.count > 1 { s.terminals[w[1]]?.view.paste(w) } // the clipboard, like ⌘V
                        case "control-v": if w.count > 1 { s.terminals[w[1]]?.view.send([0x16]) }
                        case "states": try? s.terminals.keys.map { "\($0) \(s.state(of: $0)) \(s.title(forSession: $0, liveName: nil))" }.joined(separator: "\n").write(toFile: path + ".states.txt", atomically: true, encoding: .utf8)
                        case "find": // hovers and clicks, with a real press, on the first cell of a text on screen
                            if w.count > 2, let v = s.terminals[w[1]]?.view, let win = v.window {
                                let t = v.getTerminal(), what = w.dropFirst(2).joined(separator: " ")
                                for r in 0..<t.rows {
                                    guard let l = t.getLine(row: r)?.translateToString(trimRight: true), let x = l.range(of: what) else { continue }
                                    let p = v.convert(NSPoint(x: v.rect(row: r, col: l.distance(from: l.startIndex, to: x.lowerBound) + 1).midX, y: v.rect(row: r, col: 0).midY), to: nil)
                                    click(p.x, win.frame.height - p.y)
                                    break
                                }
                            }
                        case "disk": if w.count > 1, let p = s.currentPath { RemoteDisk.open("~/" + (s.selection[p].flatMap { s.remotes[$0]?.dir } ?? ""), on: w[1]) {} }
                        case "hover": if w.count > 2, let x = Double(w[1]), let y = Double(w[2]) { hover(x, y) }
                        case "cut": try? (s.shownCut.map { "\($0.info.sessionId) \($0.title) \($0.at)" } + ["ORDER"] + s.activityOrder().map(\.sessionId)).joined(separator: "\n").write(toFile: path + ".cut.txt", atomically: true, encoding: .utf8)
                        case "memory": s.showMemoryList.toggle()
                        case "theme": if w.count > 1 { s.claudeTheme = w[1]; s.reopenForTheme() }
                        case "rest": // leaves the mouse still there, only for the cards that explain buttons
                            if w.count > 2, let x = Double(w[1]), let y = Double(w[2]), let win = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) {
                                Explainer.shared.testMouse = win.convertPoint(toScreen: NSPoint(x: x, y: win.frame.height - y))
                            }
                        case "card": try? (Explainer.shared.shown ?? "-").write(toFile: path + ".card.txt", atomically: true, encoding: .utf8)
                        case "card-click": Explainer.shared.openManual()
                        case "manual": if w.count > 1 { s.openManual(w[1]) } else { s.closeManual() }
                        case "manual-zoom": if w.count > 1, let n = Int(w[1]) { s.zoomShown(n) }
                        case "settings":
                            if let m = NSApp.mainMenu?.items.first?.submenu, let i = m.items.firstIndex(where: { $0.keyEquivalent == "," }) { m.performActionForItem(at: i) }
                        case "phone": // writes the pairing code
                            PhoneServer.shared.pair()
                            try? (PhoneServer.shared.pairing?.code ?? "").write(toFile: path + ".phone.txt", atomically: true, encoding: .utf8)
                        case "restart": s.requestRestart()
                        case "restart-when-done": s.restartPending = true
                        default: break
                        }
                    }
                }
            }
        }
        var shot = 0
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            shot += 1
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
                  let v = w.contentView?.superview ?? w.contentView,
                  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-\(shot)s.png")))
            MainActor.assumeIsolated {
                let dump = AppStore.shared.prompts.map { "\($0.key): \($0.value.question) | " + $0.value.options.map { "\($0.key)=\($0.label)" }.joined(separator: " ; ") }.joined(separator: "\n")
                try? dump.write(toFile: path + ".prompts.txt", atomically: true, encoding: .utf8)
            }
            // The other window (Settings, shortcuts), if any.
            if let o = NSApp.windows.first(where: { $0 !== w && $0.isVisible && $0.frame.height > 60 }), let ov = o.contentView?.superview ?? o.contentView,
               let r = ov.bitmapImageRepForCachingDisplay(in: ov.bounds) {
                ov.cacheDisplay(in: ov.bounds, to: r)
                try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-otra.png")))
                try? "\(o.title) \(o.frame) opaque=\(o.isOpaque) screen=\(o.screen?.visibleFrame ?? .zero)".write(toFile: path + ".otra.txt", atomically: true, encoding: .utf8)
            }
            // Second image rendering the layers (backgrounds, corners, borders), which cacheDisplay leaves out.
            if let layer = v.layer, let ctx = CGContext(data: nil, width: Int(v.bounds.width * 2), height: Int(v.bounds.height * 2),
                                                        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.scaleBy(x: 2, y: 2)
                if !v.isFlipped { } else { ctx.translateBy(x: 0, y: v.bounds.height); ctx.scaleBy(x: 1, y: -1) }
                layer.render(in: ctx)
                if let img = ctx.makeImage() {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-capas.png")))
                }
            }
        }
    }
}

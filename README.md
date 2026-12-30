# Hypercoder

**One light, native Mac app for all your coding agents: Claude Code, Codex and Cursor CLI.** Every project and every session in one window, on this Mac, on your own server or in the cloud, without an editor behind it.

![Hypercoder: projects and sessions on the left, a Claude Code session in the center, and every open session on the right](docs/screenshot.png)

<sub>Projects and conversations in the picture are made up.</sub>

## Why Hypercoder

- **Several agents, one place.** Claude Code, Codex and Cursor CLI side by side, with the same list, the same chat and the same notifications. It runs the programs you already have, with your own accounts and plans.
- **Light on memory.** Written in Swift, with no Electron and no editor: the app takes under 10 MB of disk and about 100 to 300 MB of memory, depending on how many sessions are open. Each agent adds its own, shown next to its name, and idle Claude sessions go to sleep to give theirs back.
- **Move the work off your Mac.** Start a session on your own server over SSH, or in Claude's or Cursor's cloud. It uses none of your Mac's memory and goes on when you close the app.
- **Nothing gets lost.** A dot says which sessions are working and which wait for you, in every project at once, and a notification tells you when one finishes.
- **Agents that work together.** Draw a workflow where one answers and the others review, or let a swarm divide a goal.
- **No lock-in.** Sessions stay in each agent's own files: open them here, in a terminal or in Cursor.

## Compared with commercial apps

| | **Hypercoder** | Cursor | Claude Desktop | Codex app | Conductor | Paradev |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| **Where Hypercoder stands out** | | | | | | |
| Workflows drawn with boxes, mixing Claude, Codex and Cursor | **✅** | – | – | – | – | – |
| Idle local sessions go to sleep to free memory | **✅** | – | – | – | – | – |
| Native Mac app | **✅ Swift** | Electron | Electron | Electron | Electron | Electron |
| Size on disk | **8.5 MB** | 1.4 GB | 750 MB | 1.4 GB | not measured | not measured |
| Claude Code, Codex and Cursor CLI in one list | **✅** | its own agent | only Claude | only Codex | ✅ ¹ | ✅ |
| Sessions on your own server | **✅** | ✅ | ✅ | ✅ | – | paid plan |
| Mobile app | **✅ iPhone, iPad** ² | ✅ | ✅ | ✅ | ✅ iOS | paid plan |
| **What the others have and Hypercoder doesn't** | | | | | | |
| Reviewing code changes in the app | ❌ | ✅ | ✅ | ✅ | ✅ | ✅ |
| A separate copy of the code (worktree) per session | ❌ | ✅ | ✅ | ✅ | ✅ | ✅ |

<sub>“–” means we didn't find it in their documentation. ¹ Cursor through its API key, not its CLI. ² Not in the App Store: you build it with Xcode. Checked on 24 December 2026 in each product's documentation and release notes; sizes are those of the installed apps (Cursor 3.33.38, Claude 19.46022.0, Codex 26.1201). Paradev is open source with paid plans. These products change often: if something is out of date, open an issue. Names belong to their owners.</sub>

## What works with each agent

| | Claude Code | Codex | Cursor CLI |
|---|:---:|:---:|:---:|
| New sessions, and resuming old ones | ✓ | ✓ | ✓ |
| Chat and terminal views | ✓ | ✓ | ✓ |
| Status and notifications | ✓ | ✓ | ✓ |
| Goals, workflows and swarms | ✓ | ✓ | ✓ |
| New sessions on your server (SSH) | ✓ | ✓ | ✓ |
| New sessions in its cloud | ✓ | – | ✓ |
| Sleep when idle | ✓ | – | – |
| Fork from any message | ✓ | – | – |
| Context, tokens and plan limits | ✓ | ✓ | – |

## Features

### Projects and sessions

- **Projects in the left panel, above their sessions,** each with its status, how many sessions wait for you and its memory. The last one opened or worked on comes first. Drag the line below the list to give it more or less room (double-click: just enough).
- **Or as tabs in the top bar:** choose it in Settings; they also come back while the left panel is hidden. When they don't fit, the longest names are shortened, except the selected one.
- **Add projects with ⌘O,** from the same recent projects Cursor uses.
- **After a power cut or a crash,** the right panel lists on top, under “Left halfway”, the sessions that were working, including those in Cursor or another terminal. Those that were open in Hypercoder go on by themselves, with a mark, unless you turn that off in Settings. The rest stay there until you write in them or remove them.
- **Project history in ⌘O.** Beside the search, the projects opened in the last 30 days and the ones left alone for longer, oldest folder first, counting Hypercoder, Cursor, Claude and Codex. The bin moves an unused project's folder to the Mac's Trash without asking, and Undo puts it back. On the other side, the ones you open most and how many times.
- **Status dots:** green = working, orange = waiting for you, gray = idle. One click opens a session; with the arrow keys you only preview it (Return opens it).
- **Agent and place always in sight:** a tag over each session, such as “Claude · This Mac”, “Codex · labserver” or “Cursor CLI · Cursor Cloud”. The “New in <project>” button and its menu say in which project and where before you start one.
- **Activity log:** `~/Library/Logs/Hypercoder/activity.log` records each project you go to (and how you got there) and each session that starts, with its folder. It stays on this Mac and holds no conversations. Above 1 MB it is set aside as `activity.log.1`.
- **Many sessions in parallel:** switch with a click or ⌃Tab; the others keep working. A notification and a dock badge tell you when one finishes or needs you.
- **Sessions running elsewhere** (another terminal, `claude agents`, Cursor) are listed too, with an orange tag.
- **Archive or delete** with a right click. Only you archive a session; writing to an archived one takes it back to the list. Deleting moves the conversation to the Trash after asking.
- **Your open sessions come back** when you start the app again.

### Chat and terminal

- **Two views of the same session (⌘T):** a clean **chat** (Markdown, tables, bubbles, smooth scrolling) or the agent's **real terminal**. Claude's permission prompts and menus show up as buttons in the chat.
- **A bar under the prompt**, in both views, with what you do most and its shortcut: dictate, attach files, send one of your own phrases, change the agent's mode or model, compact and stop.
- **Suggestions (⌥⌘G):** four ways to go on with the prompt you are writing, from the session, the project and your other projects. You choose one with a number and send it yourself. It learns from your choices, in a text file you can edit.
- **One-click links** to web addresses and files that exist (full paths, with spaces, cut across lines, or relative to the project, like `Sources/App.swift:12`). Programs and scripts are never run: they are shown in the Finder.
- **When each answer ended** is shown under it in the chat and, for Claude, also in the terminal.

### Where sessions run

- **This Mac, your server or the cloud:** the arrow of “New” lists every agent in every place, such as “Cursor CLI · labserver”. One click starts it, and ⌘N repeats that choice in the project.
- **Threads (⌥⌘T):** the Claude sessions of a project drawn as lines, one dot per message of yours. Pick a dot to read it and start a child session from there; it leaves its parent's line at that point.
- **Your day:** with the clock of each session (or right-click → “Snooze…”) you choose when it comes back: what you use most, the usual moments or a day in the calendar. Until then it leaves the lists and sends no notifications. On the day it comes back first, with the last thing you asked and the last thing it did, and you decide: have it recap and ask you, snooze it again or archive it. It also counts the minutes you have had it in front of you today and tells you when you reach the maximum you set.
- **Short codes:** each session has one of its own (SH-k7m2pq) and each linked Faena task another (TF-ab12cd). They are over the session; type one in “Open project” to go there. `hypercoder://session/<id>` opens a session from any note.
- **Faena:** with your server's address in Settings, each Claude session can be linked to a task (the “Faena task” card in the right panel). Snoozing one until another day postpones the other. With ⇧⌘N, or “From a task…” in the “New” menu, you pick a task or a note and a Claude session opens in its project, with the text written but not sent. A task sent from Faena starts working at once, and its session carries a purple “To review” label until you say you have looked at it.
- **Shown name:** right-click a project to give it another name in Hypercoder; the folder does not change.
- **Obsidian note per project:** over the sessions, a click opens the project's note in your vault and you see how many tasks are open in it. Hypercoder proposes the most similar one and you confirm it; projects without a note, or with hardly any task, are marked in red.
- **Work view (⌃⌘H):** one button hides your personal projects, with their sessions and notifications, and only the work ones stay in sight. Right-click a project to say what it is. Hidden sessions go on working.
- **New session screen:** pick the agent (Claude, Codex or Cursor CLI) and the place (this Mac, your servers or the cloud). A table shows what is installed in each one, its version and whether you are signed in. ⌘N starts what you last picked in that project.
- **Your own server over SSH:** add one or several from the new session screen or in Settings. Sessions run there inside `tmux`, each in its own folder (`~/Hypercoder-remote-mac/<project>/<session>`), go on when you quit the app and reconnect by themselves. Images and files you paste or drop are copied there; a click on the path of a file there downloads it to Downloads, and the folder button opens the project in the Finder if you mount that disk (rclone, sshfs…; set in Settings). The server (Linux) needs `tmux` and the agents installed and signed in.
- **Ready from the start:** a new session on your server clones the project from its repository and, for Claude, takes your rules, skills and memory of the project. What it learns there comes back.
- **Access to this Mac:** a session on your server can use the files of this Mac without copying them. For each one you choose nothing (as it starts), reading your home folder without its keys, or the same permissions as a local session. The right panel compares both and shows what the session asked for and was not given, to allow it with one click.
- **Claude's or Cursor's cloud:** those sessions are read on their web page; Claude's can also be messaged from here and brought to the Mac.
- **“Continue With…”** (right click) goes on with a session in another agent, for example from Claude to Codex: a new session that knows what you asked for and what the last answer was.
- **“Continue On…”** (right click) takes a session of this Mac somewhere else: Claude to your server or its cloud, Codex to your server, Cursor to your server or its cloud. From your server they also come back.

### iPhone and iPad

- **Follow and answer from the sofa or away:** the open sessions of every project, with the ones waiting for you first. Read the conversation, write (with photos), answer permission prompts with a button, stop the agent, see its terminal and start new sessions.
- **Encrypted all the way to your Mac:** you pair each device by scanning a code in Settings. The connection is encrypted with a key of its own for that device, and you can remove it at any time. It works on your local network. From anywhere else, through a server of yours (the Mac keeps an SSH connection to it, and what passes stays encrypted for it) or with [Tailscale](https://tailscale.com). The Mac has to be awake.
- It is off until you turn it on. For now it has no notifications and is only in English.

### Agents working together

- **Goals (⌥⌘L):** say what you want to achieve. An agent looks at the project and proposes three ways, short, medium and long, with what each delivers, its time and its most runs. You choose one and Claude, Codex or Cursor does it in a new session of the project, with a **Goals** label.
- **Helpers (⌥⌘A):** give a name to a project that does something well. From any other project tell the agent “ask that name to do it”: it is done there and the result comes back. Works from Claude, Codex and Cursor.
- **Workflows:** draw with boxes and arrows which agents a prompt goes through, one after another or in parallel, and run it. “Chain Review”, “Consensus of Three”, “Review an Answer” and “Plan, Build and Review” come ready. From any session, the “Workflow” button hands over its last answer, and you can then take the result back.
- **Review with another model (⌥⌘R):** a different agent checks the last work of the sessions waiting for you, in every project, and says how many faults it found in each; one click takes the review back to the session.
- **Quick Chat (⌥⌘C):** chats for questions of no project, all in one place, with an agent that knows where your projects are and can read them.
- **Consensus (⌥⌘E):** a switch in the bar under the prompt. Claude, Codex and Cursor answer each message on their own, and the session tells you where they agree and where they differ.
- **Projects from nothing (⌥⌘N):** write a name and an idea, and it creates the folder, git and, if you want, a repository on GitHub, and opens the first session with the idea.
- **Night (⌥⌘B):** a queue of long tasks, estimated and approved by you, that Claude, Codex or Cursor do one at a time while you sleep, each in a session of its project you can go on with, on your Mac or a server, within the plan limits you allow; it can also look for them in your projects' to-do lists.
- **Plan (⌥⌘K):** with Faena, the open tasks of a project as a tree or a calendar, in the order they can be done; an agent can propose the order, and it is written in your notes with the signs of Obsidian's Tasks plugin.
- **Session Summary (⌥⌘Y):** the note of a session, at four depths: one line, its main points, each request with its result, or the whole conversation. Those of a project can be read together and saved as one Markdown note.
- **Daily Summary (⇧⌘Y):** what was done in a day in all your projects, as text: the day in a few sentences, then each project with its results and what is left to do. It also reads the sessions on your servers and in Cursor’s cloud. Written when you ask, or by itself once the day is over.
- **Usage (⌥⌘U):** the tokens of each agent by day, model, project and session, telling apart what is new from what is read again, with the limits of your plans together.
- **Your days (⌥⌘J):** inside Usage, for each of the last 14 days, the projects and sessions you worked in, the time in each, how often you changed project and the tokens of each model, with a few remarks on what stands out. Everything stays on your Mac.
- **Agentic Swarms:** a coordinator divides a goal among several agents, gathers what they deliver and decides whether another round is needed, with a maximum of agents and rounds.
- Both run on this Mac. Agents only read unless you let them change files.

### Memory

- **See it:** the total, each project's, and each running session's next to its name.
- **Free it:** after 30 minutes unused (adjustable, or never) a Claude session goes to sleep. It stays in the lists with a moon and how long it has been asleep, and resumes when you go back to it. Sessions that are working, waiting for you, hold unsent text, or left a command or a timer running stay awake.
- **Closed ones:** they stay under “Recently closed” in the right panel for 24 hours, also after a restart.

### Right panel and looks

- **Right panel (⌥⌘I):** the open sessions of every project on top; below them, the context, tokens and plan limits of the selected Claude or Codex session, its fork, and the project's git status with a sync button. Every section folds, and so does each group of sessions (“Idle”, “Recently closed”…).
- **What's new:** click the version number at the foot of the right panel (or use the Help menu) to see what each version brought.
- **Only the result:** a switch in Settings makes Claude sessions show your last message and the answer, without the steps in between.
- **Light and dark** follow the system, Claude Code's theme in the terminal included. Style presets, Classic or Apple, with eleven parts you can toggle one by one.
- **Help on every button:** leave the mouse still on one for 4 seconds and a card explains it; a click on the card opens the built-in manual at that section. The manual (the “Manual” button in the top bar) has contents, search and its own text size.
- **Every shortcut** is listed in a window (⌘/) and can be shown next to its button (⌃⌘K).
- **English and Spanish** interface (Settings → Language).
- **Restart notice:** when a newer build is installed over the running app, a strip offers to restart, and your sessions reopen.

## Shortcuts (main ones)

| Action | Keys |
|---|---|
| Open project | ⌘O |
| Open the project's folder in the Finder | ⌥⌘O |
| Next / previous project | ⌘W / ⇧⌘W, or ⌘1…⌘9 |
| New session | ⌘N |
| Next / previous session | ⌃Tab / ⌃⇧Tab |
| Next open session in any project | ⌥⌘↓ / ⌥⌘↑ |
| Chat ↔ terminal | ⌘T |
| Fork session | ⌥⌘F |
| Show / hide side panels | ⌃⌘S / ⌥⌘I |
| Fold / unfold right panel sections | ⌥⌘P |
| Text size (chat & terminal / panels) | ⌘± / ⌥⌘± |
| Style Classic ↔ Apple | ⌃⌘E |
| All shortcuts | ⌘/ |

## How it works

- Sessions are read from `~/.claude/projects/*/<id>.jsonl` (Claude Code), `~/.codex/sessions` (Codex) and `~/.cursor/chats` or `~/.grok` (Cursor CLI). Claude's live status comes from `~/.claude/sessions/<pid>.json`; that of the others, from their terminal.
- Each open session is a real `claude --resume <id>` (or `codex resume`, `cursor-agent --resume`) in a [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) terminal, with the same environment as your login shell.
- The chat view renders the session file live and types your messages into that terminal.
- Renaming a Claude session writes the same record as `/rename`, so the new name also shows in `claude -r` and in Cursor.

## Build

Requires macOS 14+ and the Command Line Tools (Xcode is not needed).

```bash
./scripts/build-app.sh            # builds build/Hypercoder.app
./scripts/build-app.sh --install  # and copies it to ~/Applications
./scripts/test.sh                 # runs the tests and checks the translation
```

The iPhone and iPad app (iOS 18+) needs Xcode and [xcodegen](https://github.com/yonaskolb/XcodeGen). Put your `DEVELOPMENT_TEAM` and an app id of yours, `HYPERCODER_MOBILE_ID`, in `Mobile/Config/Local.xcconfig`:

```bash
./scripts/build-mobile.sh                         # for the simulator
xcrun devicectl list devices                      # the id of your devices
./scripts/build-mobile.sh --install <device id>   # builds, signs and installs it
```

If you have an "Apple Development" certificate the app is signed with it, so macOS remembers its permissions between builds; otherwise it gets an ad hoc signature (`HYPERCODER_SIGN_ID=-` forces it). Interface texts are written in English in the code; Spanish lives in `Resources/es.lproj/Localizable.strings`.

## License

[PolyForm Noncommercial 1.0.0](LICENSE): free to use, copy and modify for **noncommercial** purposes (personal use, research, education, nonprofits).

**Commercial use** requires a separate license. Contact horacio@validabits.com.

Required Notice: Copyright (c) 2026 Horacio Pérez Sánchez (horacio@validabits.com)


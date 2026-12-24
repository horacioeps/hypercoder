# Hypercoder

A lightweight native macOS app to manage your **Claude Code** sessions (plus **Codex CLI** and **Cursor CLI**) by project, the way the Claude panel works in Cursor, without an editor behind it.

![Hypercoder: projects and sessions on the left, a Claude Code session in the center, and every open session on the right](docs/screenshot.png)

<sub>Projects and conversations in the picture are made up.</sub>

- **Projects in the left panel, above their sessions.** Each with its status, how many sessions wait for you and its memory. Drag the line below the list to give it more or less room (double-click: just enough). The last one opened or worked on comes first.
- **Or as tabs in the top bar:** choose it in Settings; they also come back while the left panel is hidden. Add projects with ⌘O, from the same "recent projects" list Cursor uses. Only the selected tab is colored, with its own color kept across launches; the others range from white to grey, or black to grey in dark mode (can be turned off in Settings).
- **Sessions on the left,** sorted by last message, with the same titles and archive as Cursor's Claude panel. Status dots: green = working, orange = waiting for you, gray = idle.
- **When each answer ended** is shown under it in the chat, and on the blank line after it in the terminal.
- **One click opens a session;** with the arrow keys you only preview it (Return opens it). A session running elsewhere is just previewed.
- **The open session on the right,** either as a **chat** that looks like the Claude panel in Cursor (Markdown, tables, bubbles, smooth scrolling) or as the **real terminal** running Claude Code (⌘T switches). Permission prompts and menus from the terminal show up as buttons in the chat.
- **One-click links** in the chat and the terminal: web addresses and files that exist (full paths, with spaces, cut across lines, or relative to the project, like `Sources/App.swift:12`). Programs and scripts are never run: they are shown in the Finder.
- **Full-width terminal**, up to the panels with a margin; you can limit it in Settings.
- **New Claude, Cursor CLI or Codex sessions:** “New” starts a Claude one and its arrow lets you choose. For Codex it runs the newest version found (PATH, the ChatGPT app, or the Cursor / VS Code extension).
- **Sessions on another machine over SSH:** type its name in Settings and the arrow of “New” offers Claude, Cursor CLI and Codex there. They run inside `tmux`, in `~/hypercoder/<project>`: they use none of your Mac's memory, go on when you quit the app and reconnect by themselves. That machine (Linux) needs `tmux` and the programs installed and signed in.
- **Runs on:** the arrow of “New” lets you choose, for each project, this Mac, your other machine, or Claude's or Cursor's cloud. Right click, “Continue On…” takes a session of this Mac somewhere else. Cloud sessions are read on their web page; Claude's can be messaged from here and brought to the Mac.
- **Workflows:** draw with boxes and arrows which agents a prompt goes through, one after another or in parallel, and run it. “Chain Review”, “Consensus of Three”, “Review an Answer” and “Plan, Build and Review” come ready. From any session, the “Workflow” button hands over its last answer, and you can then take the result back.
- **Agentic Swarms:** a coordinator divides a goal among several agents, gathers what they deliver and decides whether another round is needed, with a maximum of agents and rounds.
- **Agent and place always in sight:** a tag over each session, such as “Claude · This Mac”, “Codex · labserver” or “Cursor CLI · Cursor Cloud”. The “New” button and its menu say it before you start one.
- **Every project in sight:** when the tabs don’t fit, the longest names are shortened, except the selected one.
- **Title bar above the session:** project › session name, in large type and in the color of the project tab, with the Chat / Terminal switch on the right.
- **Many sessions in parallel:** switch with a click or ⌃Tab; the others keep working. A notification and a dock badge tell you when one finishes or needs you.
- **Right panel (⌥⌘I):** the open sessions of every project always on top; below them, context used, tokens (session and today), plan limits (weekly and per model, from `claude /usage`), git status with a sync button, and **fork** (from the end, or from any of your messages). Only the sessions section starts unfolded; click a title to fold it, or fold / unfold everything with ⌥⌘P.
- **Archive or delete sessions** with a right click, in the session list or the right panel. Only you archive a session; writing to an archived one takes it back to the list. Deleting moves the conversation to the Trash after asking; a session open in Cursor or another terminal must be closed there first.
- **Light and dark** follow the system, including the Claude Code theme inside the terminal (or pick any of its themes).
- **Style presets:** Classic or Apple, with eleven parts you can toggle one by one (type scale, 8-pt grid, golden-ratio columns, materials, motion…) to see what each one does.
- Restores the sessions that were open when you quit. Memory use per project in its list, and per running session next to its name. Sessions running elsewhere (another terminal, `claude agents`, Cursor) carry an orange tag. Every shortcut is listed in a window under the Help menu (⌘/) and can be shown next to each button (⌃⌘K).
- **Idle sessions go to sleep:** after 30 minutes unused (adjustable, or never) a Claude session's process is closed to free its memory; it stays in the lists with a moon and resumes when you go back to it. Sessions that are working, waiting for you, hold unsent text, or left a command or a timer running stay awake.
- **Restart notice:** when a newer build is installed over the running app, a strip under the top bar offers to restart. Your sessions reopen, and if any would lose something you can wait for it to finish.
- **English and Spanish** interface (Settings → Language).

The app itself uses about 100 MB; each open Claude session adds whatever Claude Code uses.

## Shortcuts (main ones)

| Action | Keys |
|---|---|
| Open project | ⌘O |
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

- Sessions are read from `~/.claude/projects/*/<id>.jsonl` (Claude Code), `~/.codex/sessions` (Codex) and `~/.cursor/chats` (Cursor CLI). Live status comes from `~/.claude/sessions/<pid>.json`.
- Each open session is a real `claude --resume <id>` (or `codex resume`, `cursor-agent --resume`) in a [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) terminal, with the same environment as your login shell.
- The chat view renders the session file live and types your messages into that terminal.
- Renaming writes the same record as `/rename`, so the new name also shows in `claude -r` and in Cursor.

## Build

Requires macOS 14+ and the Command Line Tools (Xcode is not needed).

```bash
./scripts/build-app.sh            # builds build/Hypercoder.app
./scripts/build-app.sh --install  # and copies it to ~/Applications
./scripts/test.sh                 # runs the tests and checks the translation
```

If you have an "Apple Development" certificate the app is signed with it, so macOS remembers its permissions between builds; otherwise it gets an ad hoc signature (`HYPERCODER_SIGN_ID=-` forces it). Interface texts are written in Spanish in the code; English lives in `Resources/en.lproj/Localizable.strings`.

## License

[PolyForm Noncommercial 1.0.0](LICENSE): free to use, copy and modify for **noncommercial** purposes (personal use, research, education, nonprofits).

**Commercial use** requires a separate license. Contact horacio@validabits.com.

Required Notice: Copyright (c) 2026 Horacio Pérez Sánchez (horacio@validabits.com)

# What’s new in Hypercoder

## 0.51.3 · 2026-12-30

- Away from home, the server for iPhone and iPad now uses the port 8443, which many firewalls already let through. Update the app on the device too. {#phone}

## 0.51.2 · 2026-12-30

- A local model no longer asks to look through this Mac when it joins several orders in one, or filters what comes out. {#local-models}
- With a local model, `/auto` is remembered: that server's new sessions don't ask either, until you write it again. You can also answer it when it asks. What it may do on this Mac is still what “Access to this Mac” says. {#local-models}

## 0.51.1 · 2026-12-30

- The sessions that were under “Waiting for you” are still there after restarting Hypercoder, or when they are reopened for a new theme. They went to “Idle” before. {#restart}
- The right panel no longer shows the code under each name. It is over the session, and in the menu of a right click. {#codes}

## 0.51.0 · 2026-12-30

- Each session has a short code of its own, such as SH-k7m2pq, over the session and in the right panel. A click copies it. Old sessions have theirs too. {#codes}
- The code of the Faena task, such as TF-ab12cd, is beside the one of its session, and a click shows the task in Faena. {#codes}
- In “Open project” you can type a code to go to that session, or to the sessions of that task. {#codes}
- The link that a task keeps now opens the session in Hypercoder. The older links still count. {#faena}
- Sessions of Codex and Cursor, and those on a server, can be linked to a task as well. {#faena}
- In a narrow window the buttons over the session go below its name, so the name can always be read. {#session-bar}

## 0.50.1 · 2026-12-30

- The list of local models says when each one was published, how many of the server's graphics cards it uses and whether it runs well there. The newest go first. {#local-models}

## 0.50.0 · 2026-12-30

- Hypercoder for iPhone and iPad: see the sessions of this Mac, read them, write, answer what they ask, stop them and start new ones. You add each device in Settings by scanning a code. {#phone}
- What travels is encrypted from the device to this Mac. It works on your network and, through a server of yours or with Tailscale, away from home. It is off until you turn it on. {#phone}
- A switch keeps this Mac awake while it is plugged in, so you can reach it. {#phone}

## 0.48.0 · 2026-12-30

- Sessions with a local model: it runs on your server, in Ollama, llama.cpp, vLLM or similar, without Claude Code, Codex or any account. It reads and changes files, runs commands and can look at this Mac with the permission you give it. {#local-models}
- When you start one you choose among the models installed on that server. The label over the session says which one it is. {#local-models}

## 0.47.1 · 2026-12-30

- A session of Goals or Night, once finished, works again as any other: it can change files, and asks you when it has to. It kept the limits it had while it worked alone. {#goals}
- On a server, Cursor receives its task as soon as it starts. Sometimes it was left written in the box, without being sent. {#goals}
- Claude and Cursor can open web pages when they work by themselves without changing files. Cursor stopped to ask in each one, and in Agentic Swarms and Workflows they were refused. {#goals}

## 0.47.0 · 2026-12-30

- A goal is now a new session of its project. You see it work, it stays in the project and you can go on with it. You also choose which agent does it and where. {#goals}
- The sessions started from Goals and from Night have a label of their own colour beside the name, and keep it. {#goals}
- “Your goals”, in Goals, lists the last ones, with a button to open the session of each. {#goals}

## 0.46.1 · 2026-12-30

- Night tasks that ended in the last two days, done by an earlier version, open now as sessions of their projects, under “Waiting for you”. {#night}

## 0.46.0 · 2026-12-30

- Each task of Night is now a new session of its project. You see it under “Working” in the right panel, with a moon, and in the morning you can go on with it. {#night}
- You choose who does the tasks: Claude, Codex or Cursor, on this Mac or on a server. There is one choice for all of them, and each task can have its own. “Add All to the Queue” takes in everything found. {#night}

## 0.45.3 · 2026-12-29

- Writing in a snoozed session brings it back to normal: it goes to “Working”, in green. Until now it stayed under “Snoozed” even while it worked. {#snooze}
- A snoozed session has a clock beside its name; click it and it is back to normal. “Back to Normal” is also in its menu and in the strip over the session. {#snooze}

## 0.45.2 · 2026-12-29

- “Trust the folder of each session there, without asking”, in Settings → Terminal, now covers Codex too, which then works in that folder without asking for approval. {#servers}

## 0.45.1 · 2026-12-29

- In Settings → Terminal you can choose to trust the folder of each session on a server: Claude and Cursor no longer ask when it starts. It comes switched off. {#servers}

## 0.45.0 · 2026-12-29

- The daily summary also counts the sessions on your servers, in Cursor’s cloud and every one of Cursor on this Mac, each message on its day. If a server does not answer, it says so. {#daily}
- “Home” (⇧⌘H), the first button of the top bar, takes you back to your sessions from any other screen. {#home}
- The bell of a session that came back today is to the right of its name. Click it, and the session is one more again. {#snooze}
- Access to this Mac is read better: larger text and buttons, with the main one in color. {#mac-access}

## 0.44.0 · 2026-12-29

- “Daily Summary” (⇧⌘Y, or its button in the top bar): what was done each day in all your projects, as text. The day in a few sentences, and then each project with its results and what is left to do. {#daily}
- It is written when you ask for it. If you prefer, switch on “Write each day by itself”, and Claude writes it once the day is over. {#daily}
- The text of a day can be copied, or saved as a Markdown note. {#daily}

## 0.43.3 · 2026-12-29

- What a session on your server needs from this Mac is shown over the conversation, with the permission that is enough for it. Before, the notice was only in the right panel, and for a command it offered to let it read, which was not enough. {#mac-access}
- “Allow once” lets a session run that command and no other, one time. {#mac-access}
- “Continue on This Mac”, in the same notice, takes the conversation to a session here. {#mac-access}

## 0.43.2 · 2026-12-29

- The chat shows more of the questions Claude asks, such as the permissions for computer use, and if it can't show one, it says so. Before, the session seemed stuck. {#chat-terminal}
- What you send while the agent works stays in sight in the chat, and says so until it is read. If the agent is asking something, it waits until you answer. {#chat-terminal}
- “Used 16 tools” opens with a click: what each one was for, what it was asked and what it gave. {#chat}

## 0.43.1 · 2026-12-29

- “Summary” is now called “Session Summary”, so that its button says what it is. {#summary}
- The chat, and with it Quick Chat, is read with the font, size and line spacing of the terminal, and with air between paragraphs. If you prefer the one before, take it off in Settings → Terminal. {#text-size}

## 0.43.0 · 2026-12-29

- Summary (⌥⌘Y, or the button over the session): what you asked for and what was done, at four depths. One line, the main points, each request with its result, or the whole conversation. Click any line to go one level further only there. {#summary}
- The summaries of all the sessions of a project can be read together, copied or saved as one Markdown note. {#summary}
- Claude writes a summary when you ask for it, and next time it only reads what is new. {#summary}

## 0.42.0 · 2026-12-29

- Plan (⌥⌘K): the open tasks of a project as a tree or a calendar, with what can be done now and what waits for something else. It is the same plan in Faena and in Obsidian. {#plan}
- An agent can propose the order and how long each task takes; you take off what you don't agree with before it is written. {#plan}
- “Back today” goes under “Working” in the right panel, in a paler orange, so as not to be taken for “Waiting for you”. {#open-sessions}

## 0.41.3 · 2026-12-29

- A new Quick Chat starts at once: Claude no longer asks each time whether to trust its folder. {#quick-chat}
- When Claude asks something before starting, such as whether to trust a folder, the chat shows the question with its options, and the list of open sessions says so. {#chat-terminal}

## 0.41.2 · 2026-12-29

- “Your days” is now a part of “Usage”, in the center of the window, and no longer a card apart with half of the same figures. Its columns, too narrow with the Apple style, have their right width. {#journal}

## 0.41.1 · 2026-12-29

- “Night” is now beside “Goals”, which shows what is waiting in its queue and reads it before estimating, so as not to propose the same work twice. {#goals}

## 0.41.0 · 2026-12-29

- “Night” (⌥⌘B, or its button in the top bar): a queue of long tasks, already estimated and approved by you, that are done one at a time while you sleep or when you say, with a brake on your plans' limits and the results waiting in the morning. {#night}
- It can look for long tasks in the lists of things to do of your projects, and remind you in the evening. {#night}
- In Goals, each option can be left for the night. {#goals}

## 0.40.0 · 2026-12-29

- The changelog opens inside the window, like the manual, and no longer in one of its own. {#version}
- What you write in the chat while a session is still starting is no longer lost: it waits in sight and is sent as soon as the agent is ready. It happened above all with the first question of a Quick Chat. {#chat-terminal}
- “Usage” (⌥⌘U, or its button in the top bar): the tokens of each agent by day, model, project and session, telling apart what is new from what is read again, and the limits of your plans together. {#usage}

## 0.39.0 · 2026-12-29

- “Helpers” (⌥⌘A, or its button in the top bar): give a name to a project, and from any other one tell the agent “ask that name to do it”. Claude, Codex and Cursor all know them. {#helpers}
- With little room, the buttons of the top bar show only their icons. {#panels}

## 0.38.0 · 2026-12-29

- ⌘↑ goes to the start of the agent's answer, in the chat and in the terminal; again, to the one before. ⌘↓ comes back to the end. {#answer-start}
- “Goals” (⌥⌘L, or its button in the top bar): you say what you want to achieve, choose one of three estimated ways of doing it, and the agents carry it out by themselves. {#goals}

## 0.37.0 · 2026-12-29

- After a restart, the sessions that were working go on by themselves from where they were, and carry a round arrow until you write in them. You can turn it off, or change what they are told, in Settings → After a restart. {#cut}

## 0.36.0 · 2026-12-29

- “Quick Chat” (⌥⌘C, or its button in the top bar): chats for questions of no project, all together, with an agent that knows where your projects are and can read them. {#quick-chat}
- “Consensus” (⌥⌘E), in the bar under the prompt: several agents answer each message on their own, and you see where they agree and where they differ. {#consensus}

## 0.35.0 · 2026-12-29

- Sessions on a server connect again at once when the Mac wakes or the network returns, and a strip over the terminal says how each one was found: it went on, it had stopped, or there is still no connection and why. {#reconnection}
- If the session had stopped, you choose: ask it to go on, start from scratch or leave it. {#reconnection}
- If the server restarts while you are connected, the session opens again by itself. {#reconnection}

## 0.34.0 · 2026-12-29

- The changelog has a search box and, on the left, a list to go straight to a version or to a topic, with the same sections as the manual. {#version}
- “Manual” button in the top bar, next to “Changelog”. It takes the place of the question mark. {#help}

## 0.33.0 · 2026-12-29

- “New Project…” (⌥⌘N, or at the foot of the ⌘O search): creates the folder, git and, if you want, a private or public repository on GitHub, and opens the first session with your idea. {#new-project}

## 0.32.0 · 2026-12-29

- “Continue On…” also takes Cursor sessions to your server and back, with their whole conversation. {#continue-on}

## 0.31.1 · 2026-12-29

- The cards that explain a button have their right size again: with the “Typography” rule of Appearance on, they came out very narrow and very tall. {#help}
- The list of changes has bigger text, and its size can be changed with the A buttons at the top or with ⌘+ and ⌘−. {#version}

## 0.31.0 · 2026-12-29

- “Continue On…” → “This Mac” brings a Claude or Codex session from your server, with its whole conversation. {#continue-on}
- Before a session changes place, a warning says what is without commit or push. {#continue-on}

## 0.30.0 · 2026-12-29

- “Suggest” (⌥⌘G), in the bar under the prompt: four ways to go on with what you are writing, from the session, the project and your other projects. Choose one with 1 to 4 and it is written, not sent. {#suggest}
- It learns from what you choose, and keeps it in a text file you can read and correct. {#suggest}
- “Changelog” button in the top bar, next to “Agentic Swarms”, to see what each version brought. {#version}

## 0.29.0 · 2026-12-29

- New sessions on a server start prepared: the project cloned from its repository and, for Claude, your rules, your skills and what it remembers of the project. What it learns there comes back to this Mac. Both can be turned off in Settings → Terminal. {#servers}

## 0.27.0 · 2026-12-29

- Access to this Mac: a session on a server can read the files of this Mac, if you let it. A new section of the right panel compares what it can do with a session here, and warns you of what it asked for and was not given, to allow it with one click. It starts turned off. {#mac-access}
- “Same as local” gives it the same permissions as a session on this Mac, until you turn it off or close it. {#mac-access}
- Each new session on a server has its own folder, `~/Hypercoder-remote-mac/<project>/<session>`. {#servers}

## 0.26.0 · 2026-12-29

- “Your days” (⌥⌘J, or the bars in the top bar): for each of the last 14 days, the projects and sessions you worked in, the time in each, how often you changed project, and the tokens of each model. {#journal}
- It says what stands out, such as the sessions that use most of the tokens, and “Ask Claude…” starts a session that suggests what to change. {#journal}
- The time in each project and session is now kept, on this Mac only. It counts with Hypercoder in front and you using the Mac. {#journal}

## 0.25.0 · 2026-12-29

- “Review with another model” (⌥⌘R, or the button over the open sessions) has a different agent check the last work of the sessions waiting for you, or of the ones you choose, and says how many faults it found in each. You can then take the review to the session with one click. {#review-sessions}

## 0.24.0 · 2026-12-29

- A bar under the prompt, in the chat and in the terminal, with what you do most and its shortcut: dictate (⌃⌘V), attach (⇧⌘A), your phrases (⌥⌘1 to ⌥⌘9), the mode and the model of the agent, compact and stop. {#prompt-bar}
- Phrases are texts you send often. Write yours in Settings → Prompt; one that ends in “…” is only written, for you to finish it. {#phrases}

## 0.23.0 · 2026-12-29

- Sessions sent from Faena carry a purple “To review” label in every list, until you press “Reviewed” over the session. With a right click you can put it on any session. {#to-review}

## 0.22.1 · 2026-12-29

- The lists of projects in ⌘O also say how many open tasks each one has, from its Obsidian note and from Faena, so you see which ones are alive. {#project-lists}

## 0.22.0 · 2026-12-29

- Each project has its Obsidian note: under “Project”, over the sessions, a click opens it and you see how many tasks are open. Hypercoder proposes the note that looks most like the project, and you confirm it, choose another or create it. {#project-note}
- A project without a note, or with fewer than 2 open tasks in it, is marked in red. You can turn it off in Settings → Obsidian. {#project-note}

## 0.21.0 · 2026-12-29

- Go on with a session in another agent: right-click it → “Continue With…” and choose Claude, Codex or Cursor. The new session gets the last things you asked for, the last answer and where the whole conversation is, tells you what is left, and waits. The first one stays as it was. {#continue-with}

## 0.20.0 · 2026-12-28

- Leave the mouse still on a button for 4 seconds and a card explains what it is. Click the card to read more in the manual. You can change the time or turn it off in Settings → Help. {#help}
- The app has a manual: the question mark in the top bar, or the Help menu. It has contents, a search box and its own text size (A− and A+, or ⌘+ and ⌘− while it is open). {#help}

## 0.19.6 · 2026-12-28

- Adding a project (⌘O) also shows, on the left, the ones you open most, with how many times you have opened each since Hypercoder keeps count. {#project-lists}

## 0.19.5 · 2026-12-28

- Open Claude and Cursor sessions change with the Mac between light and dark at once, even while they work. Before, they kept the colors they were opened with. {#theme}
- Codex can't change while open: it is reopened by itself when it is idle, with nothing half-written. {#theme}

## 0.19.4 · 2026-12-28

- Images can be pasted in the chat view again, with ⌘V or ⌃V, and dragged from a web page or another app. They are shown above what you write, each with its ✕, and go with the message. {#attach}
- On opening the chat view, the cursor is already in the box. {#chat}
- Codex messages that carry an image are shown in the chat. {#attach}

## 0.19.3 · 2026-12-28

- The texts inside the code are now written in English too, and Spanish is the translation. Nothing changes on screen, except that «New» in Workflows now says «New workflow». {#settings}

## 0.19.2 · 2026-12-27

- Hypercoder is now in English from the first launch, whatever language the Mac is in. Spanish is still in Settings → Language. {#settings}

## 0.19.1 · 2026-12-27

- When you add a project (⌘O or «Add»), the cursor is already in the search box: just type. The same goes for choosing a task. On closing, the keyboard goes back to the session. {#add-project}

## 0.19.0 · 2026-12-27

- From Faena, the «Abrir en Hypercoder» button opens a new Claude session here, in the chosen project, with the task and its note already sent. The session is linked to the task. {#faena}

## 0.18.0 · 2026-12-27

- Right-click a session → «Snooze…»: a panel with what you use most, the usual moments and a three-month calendar. One click and it's done; the arrows, Return and Esc work too. {#snooze}
- Snoozed sessions leave the project's list and wait folded at the end of it, under «Snoozed». {#snooze}
- On the day, the session comes back first in its list and in «Back today», with a notification. When you open it you see the last thing you asked and the last thing it did, and you choose: have it recap and ask you, snooze it again or archive it. {#snooze}

## 0.17.2 · 2026-12-26

- Long session names, whichever the agent, are no longer cut at the second line: they use the whole width and continue below. The agent, the server and the memory go under them. {#open-sessions}
- When a name comes from your first message and is too long, it ends after a whole word. {#open-sessions}

## 0.17.1 · 2026-12-26

- Cursor sessions follow the light or dark theme, also on a server. They were always dark. If you chose a theme in Cursor's own settings, that one is kept. {#theme}
- «Apply to open sessions», in the terminal theme, now includes the ones on a server. {#theme}

## 0.17.0 · 2026-12-26

- In a session on your server, a click on the path of a file the agent writes downloads it to Downloads and shows it in the Finder. {#server-files}
- Folder button in those sessions: it opens the project's folder on the server in the Finder, mounting the disk if needed. Set it up in Settings → Terminal. {#server-files}

## 0.16.1 · 2026-12-26

- Fixed: a Claude session on your server showed as idle while it was working. Now you see whether it works or waits for you. {#states}
- Pasting an image or a file into a session on your server works with ⌘V and Ctrl+V: it is copied there and Claude gets the image attached. {#server-files}
- Pasting a file copied in Finder writes its path, not just its name. {#attach}

## 0.16.0 · 2026-12-25

- After a power cut, a crash or a quit, the right panel reminds you on top which sessions were left halfway, until you write in them or remove them. {#cut}
- A click on the version number shows what each version brought; also in the Help menu. {#version}
- Fixed: after restarting the Mac, a session already closed could show as open. {#states}

## 0.15.2 · 2026-12-25

- The New menu lists every agent in every place, such as Cursor on your server, one click each. {#new-session}

## 0.15.1 · 2026-12-25

- Context, tokens and plan limits of Codex when the selected session is a Codex one. {#tokens}

## 0.15.0 · 2026-12-25

- Opening a project (⌘O) shows the ones used lately and the ones not opened for more than 30 days. {#project-lists}
- A button moves the unused ones to the Trash, and it can be undone. {#project-lists}

## 0.14.0 · 2026-12-25

- A setting to see only Claude’s result, without the steps in between. {#only-results}
- Fixed: some new sessions never went to sleep. {#sleep}

## 0.13.0 · 2026-12-25

- Start a session from a Faena task or note (⇧⌘N). {#faena}
- Idle time counts from the last message, also after a restart. {#time}

## 0.12.4 · 2026-12-25

- Each group of open sessions folds, keeping its title and count. {#fold}

## 0.12.3 · 2026-12-25

- Closed sessions stay listed for 24 hours, also after a restart. {#open-sessions}

## 0.12.2 · 2026-12-25

- Long names take two lines in the panels. {#panel-text}

## 0.12.1 · 2026-12-25

- Sessions stuck on an opening question show under “Waiting for you”. {#states}

## 0.12.0 · 2026-12-25

- The new-session button says which project it opens in. {#new-session}
- Activity log on this Mac: projects visited and sessions opened. {#data}

## 0.11.0 · 2026-12-25

- Link a session to a Faena task. {#faena}
- Give a project another shown name. {#project-options}

## 0.10.0 · 2026-12-25

- Snooze sessions and set them a maximum time for today. {#snooze}

## 0.9.0 · 2026-12-25

- Project threads (⌥⌘T) and child sessions from any message. {#threads}
- See how long each session has been asleep. {#sleep}

## 0.8.0 · 2026-12-25

- One button (⌃⌘H) hides the personal projects. {#work-view}

## 0.7.1 · 2026-12-25

- Open the project folder in the Finder (⌥⌘O). {#project-finder}
- Long session texts on two lines. {#panel-text}

## 0.7.0 · 2026-12-25

- Choose agent and place for each new session, with a table of what is installed and its version. {#installed}

## 0.6.0 · 2026-12-24

- Workflows drawn with boxes and arrows, and Agentic Swarms. {#workflows}

## 0.5.5 · 2026-12-24

- Writing in an archived session takes it out of the archive. {#session-actions}

## 0.5.4 · 2026-12-24

- Projects are ordered by last use. {#project-lists}

## 0.5.3 · 2026-12-24

- Archived sessions show in the right panel while they are open. {#open-sessions}

## 0.5.2 · 2026-12-24

- Total memory over the project list. {#memory}

## 0.5.1 · 2026-12-24

- Which agent each session uses and where it runs, always in sight. {#agent-place}

## 0.5.0 · 2026-12-24

- Projects above their sessions in the left panel. {#window}

## 0.4.0 · 2026-12-23

- Choose where sessions run: this Mac, another machine or the cloud. {#places}

## 0.3.0 · 2026-12-23

- Sessions on another machine over SSH, with Claude, Codex and Cursor CLI. {#servers}

## 0.2.0 · 2026-12-23

- Golden ratio in the panels and version in the right panel. {#panels}
- Notices when Codex or Cursor ask for permission. {#notifications}

## 0.1.0 · 2026-12-22

- First version: projects as tabs, their sessions and the Claude Code terminal. {#start}

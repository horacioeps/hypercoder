# Hypercoder Manual

## Getting started {#start}

Hypercoder keeps your Claude Code, Codex and Cursor CLI sessions in one window, project by project. You see which ones work, which ones wait for you, and you move between them without losing any.

There is no need to read this in order. Use the contents on the left or the search box above it. **A−** and **A+**, at the top, change the size of this text; so do ⌘+ and ⌘− while the manual is open. Esc closes it and takes you back to the session.

### Your first session {#first-session}

Add a project, start a session in it and write what you want. That is all you need to begin.

1. Press ⌘O and choose the folder of a project. See [Adding a project](#add-project).
2. Press ⌘N. A Claude session opens in that folder, on this Mac.
3. Write what you want and press Return.
4. Open another session with ⌘N, or another project with ⌘O. The first one goes on working.
5. When a session finishes or needs you, you get a notification and its dot turns orange.

Claude Code, Codex or Cursor CLI must be installed and signed in. The new session screen tells you: see [What is installed](#installed).

### The parts of the window {#window}

The window has a top bar, a left panel with projects and sessions, the session in the center, and a right panel with information.

| Part | What it has |
|---|---|
| Top bar | Workflows and Agentic Swarms, work view, style, shortcuts, this manual, text size, and the buttons that hide the panels |
| Left panel | Your projects and, below them, the sessions of the selected one |
| Center | The session you are in, with its own bar on top |
| Right panel | The open sessions of every project, then data about the selected one |

You can hide both panels and change their width: see [Showing and hiding the panels](#panels).

### Home {#home}

The first button of the top bar. It takes you back to the session you were in from any other screen, such as Usage, Daily Summary or this manual. Its shortcut is ⇧⌘H.

### Words used here {#words}

A few words come up in every section. These are the ones worth knowing.

| Word | What it means |
|---|---|
| Agent | The program you talk to: Claude Code, Codex or Cursor CLI |
| Session | One conversation with an agent |
| Project | A folder of yours; its sessions work inside it |
| Context | Everything the agent remembers of a conversation |
| Tokens | The pieces of text in which an agent's use is measured |
| Fork | A new session that starts from a point of another one |

## Projects {#projects}

A project is a folder with its sessions. The list shows the ones you have open: click one to go to it. Its dot is orange if a session there waits for you, and green if one is working.

The project you opened or worked on last comes first. Next to each name you see how many of its sessions wait for you, and the memory they use. With the mouse on a row, a folder and a cross take their place: they open its folder in the Finder and close the project.

- ⌘W goes to the next project and ⇧⌘W to the previous one.
- ⌘1 to ⌘9 go straight to one, by its position.
- Drag the line below the list to give it more or less room. Double-click it for just enough.

Closing a project does not delete anything. Its sessions here are closed, and Hypercoder asks first if there are any.

### Adding a project {#add-project}

Opens a search box to find a folder and add it to your projects. Its shortcut is ⌘O.

Type part of the name, move with ↑ and ↓, and press Return. The list comes from Cursor's recent projects; you can turn that off in Settings. If the folder is not there, choose “Choose another folder…”.

### A project from nothing {#new-project}

Creates a project that does not exist yet: its folder, git, a repository on GitHub if you want one, and a first session that already knows your idea. Its shortcut is ⌥⌘N.

Write the name and the idea, check the folder, and press “Create and Start”. The next time it suggests the same place, account and kind of repository.

- **Folder:** the first time, it goes where most of your projects are.
- **Repository:** none, private or public. It uses GitHub's program (`gh`) with the account you choose.
- **First session:** it gets your idea, asks what it needs to know and proposes a plan before writing code. Without an idea, it opens empty.

The idea is not written in any file, because the repository may be public. The project starts with a `README.md` that only has the name, and a `.gitignore` that leaves out files with keys.

If something fails, what is done stays. “Try Again” goes on from there, and “Open Without a Repository” skips GitHub.

### Quick Chat {#quick-chat}

A chat for questions that belong to no project, like the ones you would ask in a browser. The “Quick Chat” button in the top bar, or ⌥⌘C, starts a new one, and all of them stay together in a project of their own.

It opens in the chat view, whatever view you use in the other sessions. To ask several agents at once, turn on [Consensus](#consensus).

The agent gets a list of your projects, with the place and the latest sessions of each, so you can ask about any of them. Claude reads those folders and your Obsidian notes without asking; for the rest of the Mac, it asks. Files with keys are left out.

The project is a folder called Quick Chat, beside most of your projects. The rules for the agent are in its `CLAUDE.md` and `AGENTS.md`: change them as you like. It has no git repository.

### The lists beside the search {#project-lists}

These lists help you find a project again: the ones you open most, the ones you opened lately, and the ones you have not opened for more than 30 days. Click any of them to open it.

- **Most opened** counts how many times you have gone to each one in Hypercoder.
- **Recently opened** counts Hypercoder, Cursor, Claude and Codex.
- **Not opened in the last 30 days** says when each folder was created and last opened. The bin moves the folder to the Mac's Trash without asking; “Undo” puts it back. A project with open sessions is not moved.

Each project also says how many open tasks it has, from [its note](#project-note) and from [Faena](#faena), so you can see which ones are alive.

What you type in the search box also filters these lists.

### The folder of a project {#project-finder}

Opens the project's folder in the Finder, to see or drag its files. Its shortcut is ⌥⌘O.

If you want it in a tab instead of a new window, that is up to the Finder: “Open folders in tabs” in its settings.

### The Obsidian note of a project {#project-note}

Each project can have a note in your Obsidian vault, with its tasks. It is at the top of the sessions, under “Project”: a click opens it in Obsidian, and next to its name you see how many tasks are open.

- Hypercoder proposes the note whose name looks most like the project's. Say yes, choose another one or create it.
- A project without a note, or with fewer than 2 open tasks in it, is marked in red in the list too.
- Right-click the note to open the notes it links to, change it or unlink it.

The vault is the one you have open in Obsidian. If it is in Documents, on the Desktop or in iCloud, write its folder in Settings → Obsidian. The red marks can be turned off there. Without Obsidian none of this appears.

### Name and type of a project {#project-options}

Right-click a project to change the name you see, say whether it is personal or for work, open its folder or close it.

The name you give it is only for Hypercoder: the folder does not change. The type is used by the [work view](#work-view).

### Work view {#work-view}

Hides your personal projects, with their sessions and their notifications, and leaves only the work ones. Useful when you share the screen. Press it again to bring them back; its shortcut is ⌃⌘H.

Hidden sessions go on working. Say first which projects are for work: right-click a project → “Project type”. The ones without a type are hidden too.

### Projects in the top bar {#project-tabs}

If you prefer tabs, choose Settings → Appearance → Projects → “In the top bar”. The left panel is then only for sessions.

When the names do not fit, the longest ones are shortened, except the selected one. The tabs also appear while the left panel is hidden.

## Sessions {#sessions}

These are the conversations of the selected project, the latest on top. A click opens one and resumes it where it was. With the arrow keys you only read it; Return opens it.

Each row has a dot with its state, its name, and how long ago it was used. If it is not a Claude session on this Mac, small tags say which agent it is and where it runs.

- ⌃Tab and ⌃⇧Tab go to the next and the previous session.
- Snoozed and archived sessions are at the end, in groups you can open.
- Right-click a session for everything else: see [What you can do with a session](#session-actions).

### What the colors mean {#states}

The dot tells you how a session is without opening it: green is working, orange waits for you, gray is idle, and a moon is asleep.

| Mark | State |
|---|---|
| Green | The agent is working |
| Orange | It has finished and you have not looked yet, or it is asking you something |
| Gray | Idle: nothing to do and nothing to say |
| Moon | [Asleep](#sleep): it uses no memory and resumes when you go back to it |
| Bell | It was snoozed and comes back today |
| Clock | Snoozed until another moment |

### Starting a session {#new-session}

Starts a session in the selected project. The button says in which project and, unless it is Claude on this Mac, which agent and where. Its shortcut is ⌘N.

The arrow next to it lists every agent in every place, such as “Codex · labserver”. What you choose there is remembered for that project, and ⌘N repeats it.

### The new session screen {#new-screen}

Choose here the agent and the place where it will run: this Mac, one of your servers or the cloud. Then press the blue button. Hypercoder remembers the choice for this project.

You see this screen when no session is selected. Codex cannot be started in the cloud from here.

### What is installed {#installed}

This table shows, for each machine, which agents are installed, their version and whether you are signed in. Click a cell to choose that agent there. The round arrow checks again.

An orange arrow next to a version means that you have a newer one on another machine. Hypercoder does not install or update agents: do that in a terminal, as each one says.

### What you can do with a session {#session-actions}

Right-click a session to rename it, close it, put it to sleep, snooze it, continue it on another machine, archive it or delete it.

- **Rename** works with Claude sessions. The new name also shows in `claude -r` and in Cursor.
- **Archive** takes it out of the list. Only you archive sessions, and writing in an archived one brings it back.
- **Delete** moves the conversation to the Trash, after asking. You can recover it until you empty the Trash.
- **Close Session** ends its process. The conversation is not lost.

Sessions of Cursor CLI on this Mac cannot be deleted from here.

### Sessions to review {#to-review}

A purple label marks the sessions that start and work on their own from a task you sent from Faena. It reminds you to look at what they did, and stays until you say you have.

- When you have looked at one, press “Reviewed” over the session.
- Right-click any other session to give it the label yourself, or to take it off.

### Sessions open somewhere else {#outside}

An orange tag means that the session runs outside Hypercoder: in Cursor, in another terminal or in the Claude app. You can read it here, but it is safer not to open it twice.

Two copies of the same conversation can overwrite each other and lose messages. Close it there first; if you open it here anyway, Hypercoder warns you.

## The bar over the session {#session-bar}

This bar says which project and which session you are looking at, and its dot, how the session is. On the right are the buttons for this session only.

From left to right you may find: the [agent and place](#agent-place), the [folder on the server](#remote-folder), the [time](#time), [Workflow](#workflow-button) and [Chat or Terminal](#chat-terminal). Some only appear when they make sense: there is no chat view for sessions on a server, for example.

### Codes: SH and TF {#codes}

Each session has a short code that is only its own, such as SH-k7m2pq. It is in the bar over the session. Click it to copy it, and use it to say which session you mean.

If the session is linked to a [Faena task](#faena), the code of the task, such as `TF-ab12cd`, is beside it. Click it to see the task in Faena. It stays there when the task is finished.

- Press ⌘O and type a code to go to that session, even if its project is not open. With the code of a task you get its sessions.
- Right-click the code of a session to copy its link. A link opens this window at that session. It never starts a session or writes in one.
- The code of a session comes from its own id, so it is the same on every computer and also in old sessions. A fork, or `/clear`, is another session with another code.
- The code of a task is the 🆔 of Obsidian's Tasks plugin. It is written in the task when you link it, or with “Give It a Code”, and it does not change when you change the text.

### Agent and place {#agent-place}

Says which agent this session uses and where it runs. It is only information: it cannot be changed while the session is open.

- **This Mac**: the session stops if you quit Hypercoder or turn off the Mac.
- The name of a **server**: it goes on even if you quit Hypercoder or close the Mac.
- **Cloud**: it goes on even if you turn off the Mac.

To take a session somewhere else, right-click it → “Continue On…”. See [Continuing somewhere else](#continue-on).

### Today's time {#time}

Counts the minutes you have had this session in front of you today. Click it to snooze the session until another moment or to set a maximum time for today.

With a maximum, the button shows both numbers, such as “12 / 30 min”. When you reach it, the button turns red and Hypercoder tells you. Nothing is stopped. The count starts again each day.

### Snoozing a session {#snooze}

Takes a session out of sight until the moment you choose. Until then it leaves the lists and sends no notifications; that day it comes back first, with a bell.

The panel has three columns: the options you use most, the usual moments, and a calendar. Move with ↑ and ↓, press Return to accept and Esc to cancel.

When it comes back, a strip over the session shows the last thing you asked and the last thing it did. You can:

- **Back to Normal**: it is one more session again.
- **Recap and ask me**: the session reminds you where you were and asks what to do, without doing anything else.
- **Snooze again…**
- **Archive**

To the right of its name, in both panels, there is a clock while it is snoozed and a bell when it comes back. Click either one and the session is back to normal at once.

Writing in a snoozed session also brings it back to normal: it goes to “Working”, in green, while the agent works.

Snoozing does not stop a session that is working.

### The Workflow button {#workflow-button}

Hands the last answer of this session to other agents: to review it, to criticize it or to go on with it. You choose the workflow, and then you can bring the result back to this session.

It opens the [workflows](#workflows) panel with the answer already there. Nothing runs until you press “Run”.

### Session Summary {#summary}

The note of a session: what you asked for and what was done, from one line to the whole conversation. You choose how deep to go, and you can open any line only where you want more. Its shortcut is ⌥⌘Y.

- **One line** says what the session was for and where it got to.
- **Main points** adds its subjects, with the result of each, and what is left to do.
- **Each request** adds what you asked for, one by one, with its result and its date.
- **Everything** adds the conversation itself, as it was.

Claude writes the note when you press “Write the Summary”. It reads your messages and the end of each answer, also in Codex and Cursor sessions, and it counts towards the limits of your plan. A very long session needs several questions. Later, “Bring It Up to Date” only reads what is new.

“Project” shows together the notes of all the sessions of the project. Choose some to write the ones that are missing, or to take out only those. “Take It Out” copies what you see, or saves it as a Markdown note, for example in Obsidian.

Sessions on a server or in the cloud have no summary, because their conversation is not on this Mac.

### Daily Summary {#daily}

What was done in a day in all your projects, together and as text, to see the day in perspective. First the day as a whole, then each project with its results and what is left to do. Its shortcut is ⇧⌘Y.

Choose a day on the left: the last 14 with work, and any other that has a summary. Before it is written you already see the projects and sessions of that day, with how many requests each had.

Claude writes the summary when you press “Write the Summary”. It reads what you asked for that day and the end of each answer, and it counts towards the limits of your plan. If you go on working, “Bring It Up to Date” only reads what is new.

- **Write each day by itself:** once a day is over, Claude writes its summary without being asked. Hypercoder has to be open. If something was missing, such as a server without connection, it looks again every few hours. It comes switched off.
- **Take It Out** copies the text, or saves it as a Markdown note, for example in Obsidian.
- **The time** next to each project is the one in “Your days”: with Hypercoder in front and you using the Mac.

The sessions on your servers and in Cursor’s cloud count too. Hypercoder reads their conversations there, without changing anything. If a server does not answer, for example without the VPN, a notice says so, and the day can be brought up to date later.

Claude’s cloud can only be read on its page: from there you only see the name of the session. In Cursor’s cloud, messages have no date, so an agent that took several messages over more than one day shows only its name.

### Chat or terminal {#chat-terminal}

Two views of the same session. Chat is easy to read, with tables and formatted text. Terminal is the agent's real program, with all its commands. Switch when you like with ⌘T: nothing is interrupted.

What you write in the chat is typed in the terminal behind it. If something looks odd in the chat, or a command asks something the chat does not show, look at the terminal.

The view you choose is used for every session. Sessions on a server are always shown as a terminal.

### Folder on the server {#remote-folder}

Opens in the Finder the folder of this session on the server where the session runs, to copy files in both directions.

It needs that server's disk mounted on your Mac, with rclone, sshfs or similar. In Settings → Terminal you say in which folder it is and, if you like, the command that mounts it. To copy only one file you do not need any of this: see [Files on a server](#server-files).

## Writing and reading {#chat}

Write in the box at the bottom and press Return to send. ⇧Return starts a new line, and Esc stops the agent.

When Claude asks for permission or offers several options, they appear as buttons over the box. Under each answer you see when it ended. Right-click one of your messages to copy it or to start a [fork](#fork) from it.

### The bar under the prompt {#prompt-bar}

Under the box where you write, in the chat and in the terminal, a row of buttons has what you do most while writing. Next to each one is its shortcut.

- [Dictate](#dictate), [Attach](#attach) and your [phrases](#phrases).
- [Mode and Model](#agent-mode) of the agent, and Compact, which summarizes the conversation.
- [Answer Start](#answer-start), to read a long answer from the top.
- Stop, only while the agent is working.

With little room the names go first and then the shortcuts; the mouse over a button says both. You can hide the bar in Settings → Prompt: the shortcuts and the Prompt menu go on working.

### Dictating {#dictate}

Writes what you say. Press it, or ⌃⌘V, and speak; press it again to finish. Nothing is sent until you read it and press Return, except with Claude's own dictation.

- In a Claude session, in the terminal view, it uses Claude's dictation if you have it on with a tap of the space bar. That one sends your message by itself when it ends, if it has three words or more.
- Everywhere else it uses the Mac's dictation, which must be on in System Settings → Keyboard → Dictation.

### Your phrases {#phrases}

Texts you send often, one click away: ask how things are, tell it to go on, ask for a check. The first nine also have a shortcut, from ⌥⌘1 to ⌥⌘9.

Write your own in Settings → Prompt, one per line. A phrase is sent at once, unless it ends in “…”: then it is only written, for you to finish it.

### Suggestions {#suggest}

Four ways to go on with what you are writing, or to start if you have written nothing. Press ⌥⌘G, choose one with 1 to 4, and it is written after your text. You send it.

They take about 5 seconds. ↑, ↓ and Return also choose, and Esc closes them. If you go on writing, they go away. Press ⌥⌘G again for four others.

To think of them, Claude Sonnet reads your text, the end of the conversation, the last commits, the open tasks in the project's note, and the names of your other projects and their latest sessions. Projects hidden by the work view stay out. This also happens in Codex and Cursor sessions, and it uses tokens of your Claude plan.

**It learns from you.** It remembers what you chose, and writes what it notices about how you ask for things in a text file. Open it with “What it has learned” to read it, correct it or delete it. The file stays on this Mac; its lines are part of each request.

### Consensus {#consensus}

While it is on, each message you send goes first to several agents, each one on its own. Then the agent of the session compares their answers and tells you where they agree and where they differ. Its shortcut is ⌥⌘E.

- It works in any session on this Mac, in the chat and in the terminal, and each session has its own switch.
- A card shows who has answered. “Compare Now” does not wait for the rest, and “Send Without Comparing” sends only your message.
- In the chat, the names under your message open what each agent said.
- Right-click the button to choose who answers.

The agents that answer can read files and search the web, but not change anything. They get your last messages too, so you can ask about what was said before. Each message costs an answer of every agent and one more to compare: turn it off for simple questions.

### Mode and model of the agent {#agent-mode}

Mode goes to the next way of working of the agent: ask before each change, accept the edits, only plan. Model opens the list of models to choose from.

Mode is the same as ⇧Tab and appears in the terminal view, where the agent says which mode it is in. Which ones there are depends on the agent.

### Images and files {#attach}

Attaches files to your message. Images are shown over the text, and the agent sees them; of any other file, its path is sent.

There are three ways: the “Attach” button (⇧⌘A), dragging them to the box, or pasting an image with ⌘V. The cross on an image removes it. In the terminal view, ⌘V and ⌃V paste images too.

### Start of the answer {#answer-start}

When an answer is long, ⌘↑ goes to where it starts, in the chat and in the terminal, so you can read it from the top. Press it again to go to the answer before.

⌘↓ comes back to the end. The Answer Start button of the bar under the prompt does the same as ⌘↑. If you have something written in the box of the chat, both keys move through your text, as in any other app.

In sessions on a server, whose conversation is not on this Mac, it goes to your last message instead.

### Links {#links}

Web addresses and the paths of files that exist can be opened with one click, in the chat and in the terminal.

It works with full paths, with spaces, cut across lines or relative to the project, such as `Sources/App.swift:12`. Programs and scripts are never run: they are shown in the Finder. In a session on a server, a click on a path downloads that file.

### Only the result {#only-results}

Makes Claude sessions show your last message and the answer, without the steps in between. You find it in Settings → Appearance and in the View menu.

Idle sessions change at once; the busy ones, the next time they open. Inside a session, `/focus` shows the steps again.

## Where sessions run {#places}

A session can run on this Mac, on a server of yours or in the agent's cloud. You choose when you start it.

| | This Mac | Your server | Cloud |
|---|---|---|---|
| Goes on if you quit Hypercoder | No | Yes | Yes |
| Goes on if the Mac is off | No | Yes | Yes |
| Works with your files | Yes | Its own copy of the folder | Its copy on GitHub |
| Chat view | Yes | No, terminal | On its web page |
| Agents | All three | All three, and [local models](#local-models) | Claude and Cursor |

### Servers {#servers}

Adds another machine where sessions can run. You must be able to enter it over SSH without a password. Right-click its name to remove it from the list.

Write it as you would after `ssh`: `user@machine`, or its name in `~/.ssh/config`. It must run Linux and have `tmux` and the agents installed and signed in.

Each session has its own folder there, `~/Hypercoder-remote-mac/<project>/<session>`. If the project already had a folder in `~/hypercoder`, its new sessions work in that one. If your server needs a VPN, turn it on first.

A new session starts prepared, and its terminal shows how it goes:

- **The project** is cloned from its repository, in the branch you are on. Changes without commit or push on this Mac are not there; the section [Access to this Mac](#mac-access) says how many. The server must be able to download the repository.
- **Claude** also gets your rules (`~/.claude/CLAUDE.md` and the files it names), your skills and what it remembers of the project. Only what changed travels.
- What Claude learns there comes back to this Mac every few minutes. A note changed in both places is kept twice.
- What was edited on the server is not replaced, and files that seem to hold keys are not taken.

Each part can be turned off in Settings → Terminal.

Claude, Codex and Cursor may ask, the first time, whether you trust the folder of the session. With “Trust the folder of each session there, without asking”, in Settings → Terminal, Hypercoder notes that folder as trusted, and no other. It comes switched off, because what is in the folder, such as a cloned repository, can then run code as soon as the session opens. For Codex it is the same as choosing that it can work in that folder without asking for approval.

### Local models {#local-models}

A session where the model runs on your own server. Neither Claude Code nor Codex or Cursor take part, and it needs no account. On the new session screen choose “Local”, the server and the model; the menu of new sessions has them too.

The server needs Python 3 and a program with models: Ollama, or any with the OpenAI API, such as llama.cpp, vLLM or LM Studio. Hypercoder looks for them in their usual ports, only on the server itself. Ollama's cloud models are not listed, because they run outside.

- It can read and search files, change them and run commands. It asks before changing or running anything, and before reading a file that seems to hold keys. “a” allows the same for the rest of the session.
- To look at the files of this Mac it uses the same permission as the others: [Access to this Mac](#mac-access).
- Models that can't use tools only talk. They are apart in the list.

Each model in the list says when its authors published it, the newest first; one remade by others has the date of the original. Then come its size and how it runs on that server:

| Mark | What it means |
|---|---|
| ✓ uses 1 of 4 GPUs | It fits in one graphics card. Using more would not make it faster |
| ✓ uses 4 of 4 GPUs | It is too big for one, and is shared among all |
| ⚠︎ and the processor | It does not fit in the cards, and part of it runs in the processor: slow |
| ✗ doesn't fit there | The server has not enough memory |

It is measured each time the model is used there alone, with the context it has then. Before that it is worked out from its size, and has the sign ≈.

- Esc stops it. What you write while it works is sent afterwards.

| Write | To |
|---|---|
| `/model` | Choose another model |
| `/context 32768` | Change the size of the context; 65536 at first. A larger one takes more memory of the graphics card |
| `/compact` | Summarize the conversation to free context. It also happens by itself |
| `/think` | Turn on or off that it thinks before answering |
| `/auto` | Stop asking before it runs or writes on that server, in this session and the new ones. Again, it asks. What it may do on this Mac is what “Access to this Mac” says |
| `/clear`, `/help`, `/exit` | Start from scratch, see the list, close |

The model leaves the graphics card after ten minutes without use. The conversation is kept on the server and opens again where it was. It does not leave it: these sessions are not in Daily Summary and have no Suggest, which ask Claude. The commands it runs can use the internet, as any other.

### If the connection is lost {#reconnection}

The session goes on there if the connection drops, the Mac sleeps or you quit Hypercoder. Hypercoder tries again every few seconds, and at once when the Mac wakes or the network returns. A strip over the terminal says how it is:

| Strip | What it means | What you can do |
|---|---|---|
| Orange, connection lost | Since when, and why if known. The session's tag also turns orange | “Try Now” or “Stop Trying” |
| Green, connected again | It went on without problems, and whether it is working or waiting for you | Nothing: it goes away in a minute |
| Orange, the session had stopped | The server restarted or its program ended. The conversation is open again | “Ask It to Go On”, “Start from Scratch” or “OK” |

You also get a notification after two minutes without connection, and when a session had stopped.

### Files on a server {#server-files}

In a session on a server you can paste or drag images and files: Hypercoder copies them there and writes their path. To bring a file back, click its path in the terminal and it goes to Downloads.

Large files ask first. To move many files, use the [folder button](#remote-folder).

### Access to this Mac {#mac-access}

Lets a session on a server use the files of this Mac without copying them there first. It is in the button with a laptop over the session, and in the right panel; it starts turned off and is chosen for each session:

| | What the session can do on this Mac |
|---|---|
| Off | Nothing |
| Read | See your home folder, without keys, accounts or the data of your apps |
| Same as local | Everything a session here can: read it all, write, delete and run commands |

The table compares it with a session on this Mac. Below it come the **notices**: what the session asked for and was not given. “Allow” gives it only that file; the arrow beside it, its whole folder. Their number is also over the session and in the lists.

The latest one is also shown over the conversation. If it is a command, “Allow once” lets it run that one, to the letter and one time; a command that is very long or has several lines can't be allowed this way. What you allow there is written in the prompt of the session: press Return to send it. “Continue on This Mac” brings the conversation to a session here, which doesn't need the permission.

“Same as local” asks first, and ends when you turn it off, close the session or quit Hypercoder. While it lasts, any program running as you on that server, or whoever administers it, could use it too.

- The agent uses a command called `mac`, which Hypercoder puts on the server. It needs Python 3 there. Sessions that were already open do not know it: “Tell the session” writes it in the prompt.
- The Mac must be awake and Hypercoder open. If not, the session goes on, but without your files.
- When a file is replaced, the version before is kept in `~/Library/Application Support/Hypercoder/Replaced`.
- Every request is noted in `~/Library/Logs/Hypercoder-mac-access.log`.
- What macOS itself blocks, such as Mail or Messages, stays blocked. What the session reads stays in its conversation, on the server.

### The cloud {#cloud}

Cloud sessions run on Claude's or Cursor's machines, even with your Mac off. You read them on their web page. Claude's can also be messaged from here and brought to this Mac.

They work on the GitHub copy of your project. For Claude, push your changes before you start; Cursor sends the unpushed ones to a temporary branch. They do not have your personal settings, and they count towards your plan.

“Bring to This Mac” opens a copy of the conversation and its branch here. The project cannot have uncommitted changes.

### iPhone and iPad {#phone}

The Hypercoder app for iPhone and iPad shows the sessions of this Mac and lets you go on with them. The sessions keep running here: the Mac has to be on, awake and with Hypercoder open.

To add a device, open Settings (⌘,) → iPhone and iPad → “Add an iPhone or iPad…” and scan the code with the app. The code works once, for 10 minutes. Whoever has it can use your sessions, so don't share it.

- **What you can do:** read the conversations, write, send photos, answer what the agent asks, stop it, see its terminal and start sessions, here or on a server. Writing to a session that was closed or asleep opens it.
- **What stays the same:** nothing you do there changes what is on the screen of this Mac. Hidden personal projects are not shown there either.
- **Sessions on a server** are shown as a terminal. The ones in the cloud, and those open in another program, can't be written to from there.
- **At home** it works on the same network as the Mac.
- **Away from home** it goes through a server of yours. Write it in Settings as you would after `ssh` and press Return, add the line that “Copy the line for the server” gives you to `~/.ssh/authorized_keys` there, and open the port 8443 in its firewall. The server needs Python 3. Its key only allows this, and the server can't read what passes. Then connect once at home, so that the device learns the address. Instead of a server you can use Tailscale on both.
- **Keep this Mac awake while it is plugged in**, in Settings, stops it from sleeping by itself. With the lid closed and no display connected it sleeps anyway.
- **Safety:** what travels is encrypted from the device to this Mac, with a key for each device. If you lose one, remove it in Settings and it can no longer connect.

It gives no notifications: open the app to see who waits for you.

### Continuing with another agent {#continue-with}

Goes on with a conversation in a different agent, for example from Claude to Codex when Claude is near its limit. Right-click the session → “Continue With…”.

- A new session opens in the same folder. Its first message has the last things you asked for, the last answer and where the whole conversation is.
- It tells you what is done and what is left, and then waits for you.
- The first session stays as it was. Don't let both change the same files at once.

It works from any agent to any other, with sessions of this Mac. The message counts towards the limits of the new agent, and its company gets what the message says.

### Continuing somewhere else {#continue-on}

Takes a session of this Mac to a server or to the cloud, so that it goes on when you close the Mac, or brings one from the server to this Mac. Right-click the session → “Continue On…”. It must not be working.

- Claude can go to your server and come back, or go to its cloud.
- Codex can go to your server and come back.
- Cursor can go to your server and come back, or go to its cloud. Sessions from before December 2026 can't.

The conversation is copied whole. The one left behind is closed, not deleted.

The files of the project go through its repository: on the server it is cloned, and here you do a `git pull`. Before continuing, a warning says what is without commit or push, because it would stay behind.

## Several agents together {#several-agents}

Some work comes out better with more than one agent: one writes, another reviews. Hypercoder has four ways: goals, where you only say what you want; workflows, where you decide the steps; swarms, where a coordinator decides them; and helpers, which are projects with a name.

They all run on this Mac and count towards the limits of your plans. The agents only read your files, unless you let them change them.

### Goals {#goals}

You write what you want to achieve. An agent looks at the project and proposes three ways of doing it: a short one, a medium one and a long one. You choose, and an agent does it in a new session of the project. Its shortcut is ⌥⌘L.

Each option says what you will have at the end, what is left out, about how long it takes and how many runs it can use at most. One of them is recommended, with the reason. Nothing starts until you press “Start This One”.

- You can go on with something else: a notification tells you when the options are ready, and another when the goal is finished.
- **Who does it** chooses the agent and the place: Claude, Codex or Cursor, on this Mac or on one of your servers.
- It only reads and searches the web, unless you let it change the files of the project.
- Its session is under “Working” in the right panel while it works, and then under “Waiting for you”. It stays in the list of its project, with a green-blue **Goals** label beside its name; the ones of Night have a violet **Night** label.
- “Your goals”, under the box, lists the last ones, with a button to open the session of each.
- “Go On With It”, once finished, estimates three more ways from that result.
- Under the goal you see what is waiting in **Night**. The estimate reads the tasks of that project, so as not to propose the same work twice.

The estimate is one more run of the agent you choose. The time and the tokens come from what your last steps took; with fewer than five, the time is a rough figure and the tokens are not shown. If you quit Hypercoder while a goal is at work, it goes on in the same session when you open it again, within twelve hours.

### Night {#night}

A queue of long tasks that the agents do one after another while you sleep, or whenever you say. You approve each one before it enters, with its time and its use already estimated. Its shortcut is ⌥⌘B.

There are two ways to fill the queue. In **Goals**, press “Leave It for the Night” in the option you like. Or press “Look for Long Tasks in My Projects”: an agent reads the lists of things to do of your projects (files such as TODO or ROADMAP, and the history) and proposes the long ones; you add those you want.

Each task is a new session of its own project. While it works, it is under “Working” in the right panel, with a violet **Night** label beside its name: click it to watch it. The label stays there afterwards. When it ends, it goes to “Waiting for you”, and you can go on with it as with any other session.

- **Done by** says which agent does the tasks and where: Claude, Codex or Cursor, on this Mac or on one of your servers. Each task in the queue has its own menu, to change it only there before it begins.
- **Every night** makes it begin by itself at the time you choose. “Start Now” begins at any moment, and “Run Only This One” does a single task.
- When the night ends, or a plan goes over the limit you allow, no other task begins. The one in progress is told to end with what it has. Cursor doesn't say how much of its plan is used, so it has no such brake.
- Only a task marked “Changes files” may change them; the others only read and search the web. None can use your mail or other connectors on this Mac. If one stops to ask you something, the next one begins and its session waits for you.
- On a server, a task works on the last version pushed to the repository, and it goes on there even if the Mac sleeps.
- A task that changes files waits while one of your sessions is working in the same project. The changes are left without commit, for you to review.
- The Mac doesn't go to sleep while it works. It has to be open, and plugged in to begin by itself.
- If Hypercoder closes halfway, the task goes back to the queue and goes on in its same session when you open it again.

In the morning, a notification and an orange dot on the button tell you that there are results. Each one shows what was done, what is left and what you have to decide.

### Plan {#plan}

The open tasks of a project in the order they can be done: what you can begin now and what waits for something else. It appears if you use Faena, and both show the same plan. Its shortcut is ⌥⌘K.

At the top you choose the note with the tasks; at first it is the project's own note. **Tree** hangs each task from the last one it waits for. **Calendar** draws one after another on a line of days.

- “Suggest the Order” asks an agent which tasks wait for others and how long each takes. You take off what you don't agree with, and nothing is written until you press “Write It in the Notes”.
- The dates are written only if you ask for them, and never over one you had put.
- With the “…” button of a task you say by hand what it waits for, or start a session with it. “Session with the Whole Plan” gives all the steps to Claude.
- When a task is done, those that waited for it are free.

The order is written in the notes, with the signs of Obsidian's Tasks plugin: 🆔 names a task and ⛔ says which one it waits for. That is why Hypercoder, Faena and Obsidian always agree. The Faena server has to be version 0.34 or later.

### Workflows {#workflows}

Runs a prompt through several agents, one after another or at the same time, following a drawing of boxes and arrows. Use it when you know which steps you want. Its shortcut is ⌥⌘W.

These come ready:

- **Chain Review**: one answers and the others review it in turn.
- **Consensus of Three**: three answer separately, and one writes the best single answer.
- **Review an Answer**: two criticize a text, and one corrects it.
- **Plan, Build and Review**: one plans, another does it and another reviews it.

To make your own: “New workflow”, then click a box to change its agent, its model or its instructions. Drag from the dot on its right to another box to pass it the answer. Write the prompt and press “Run” or ⌘Return.

Past results are kept in “Results”.

### Reviewing the last sessions {#review-sessions}

Has a different agent check the last work of several sessions at once and list its faults: what Codex did is read by Claude, and what Claude did, by Codex. Its shortcut is ⌥⌘R.

- The list has the sessions of this Mac that answered in the last 24 hours, in every project. The ones waiting for you, or [to review](#to-review), come chosen.
- The reviewer reads what you asked, the last answer and the files of the project. It changes nothing.
- Each session says how many faults were found. Click there to read them.
- “Take it to the session” opens it with the review written, for you to send it.

Two reviews run at once and the rest wait. Each one counts towards the limits of the plan of its agent. The results are also in the workflows, under “Results”.

### Agentic Swarms {#swarms}

You write a goal, and a coordinator divides it among several agents. It gathers what they deliver and decides whether another round is needed. Use it when you do not know the steps. Its shortcut is ⌥⌘S.

You set how many agents work at the same time and how many rounds there are at most. That is also the most it can spend. “Examples” has some goals to start from.

### Helpers {#helpers}

A helper is one of your projects with a name. From any other project you tell the agent “ask Alma to resize these pictures”, and the agent asks Alma, who does it in its own project and gives back the result. The shortcut is ⌥⌘A.

To make one, press New Helper, or right-click a project and choose “Make It a Helper…”. Give it a short name and say what it can do; “Write It for Me” has an agent look at the project and write it. Choose also which agent does the work.

- Hypercoder writes a skill with its name for Claude, Codex and Cursor, so all of them know it. The agent may also ask it on its own when the work needs exactly that.
- “It can run things and change files in its project” lets it do things, not just answer. It does not touch other projects, and does one thing at a time.
- “Last requests” shows who asked each one, what it was asked and what it answered. You can also ask it yourself with “Ask It…”.

Each request starts from nothing and counts towards the limits of your plans. It works with Hypercoder closed too, but only on this Mac: sessions on a server do not have it.

## Threads and forks {#forks}

A conversation can branch: you go back to one of your messages and start another session from there. The original does not change.

It is useful to try another way without losing what you have, or to ask something aside without filling the context.

### Threads {#threads}

Draws the Claude sessions of the project as lines, with one dot for each message of yours. You see which sessions come out of others, and from which point. Its shortcut is ⌥⌘T.

Click a dot to read that message. From there, “New child session from here” starts another session that remembers everything up to the answer to that message. “Only those with children” hides the sessions that never branched.

### Fork {#fork}

Starts another session that remembers everything this one knows. The original does not change. It works with Claude sessions that already have messages. Its shortcut is ⌥⌘F.

This button forks from the end. To start from an earlier point, use the [threads](#threads), or right-click a message of yours in the chat → “Fork from Here”.

## The right panel {#right-panel}

Shows the open sessions of every project and, below them, data about the selected one. Click the title of a section to fold it.

It can be hidden with ⌥⌘I. Its width is changed by dragging its edge.

### Open sessions {#open-sessions}

Lists the open sessions of all your projects, grouped by how they are. Click one to go to it, wherever it is. ⌥⌘↓ and ⌥⌘↑ go through them one by one.

| Group | What is in it |
|---|---|
| Left halfway | They were working when Hypercoder closed or the Mac went off |
| Working | The agent is busy |
| Back today | You had snoozed them, and their day has come |
| Waiting for you | They have finished or need an answer |
| Idle | Open, with nothing to do |
| Asleep | Closed to free memory; they resume when you go back |
| Snoozed | Until the moment you chose |
| Recently closed | The ones closed in the last 24 hours |

Click the title of a group to fold it. Right-click a session to archive it, snooze it or delete it.

### Left halfway {#cut}

After a power cut, a crash or a restart, the sessions that were working go on by themselves. The rest wait in this group until you write in them.

- The ones that went on carry a round arrow beside their name until you write in them. A click on it also takes it off.
- Only the sessions that were open in Hypercoder go on, if they stopped less than 24 hours ago. One that is cut again within 10 minutes waits for you.
- If a session asks something on opening, it waits for your answer first.

In Settings → After a restart you can turn this off or change what they are told.

Each session stays there until you write in it or remove it with its cross. Removing it from the reminder does not touch the session.

### Folding the sections {#fold}

Folds or unfolds all the sections of the right panel at once. Its shortcut is ⌥⌘P. To fold only one, click its title.

### Terminal theme {#theme}

Chooses the colors of the terminals: light, dark, or the same as the Mac. There are versions for color blindness and others that use the colors of the terminal.

With “Automatic”, open Claude and Cursor sessions change with the Mac at once. Codex cannot change while it is open, so Hypercoder reopens it when it is idle. For sessions on a server a button appears, “Apply to the open session”; nothing is lost.

### Faena tasks {#faena}

Links this session, of any agent and on any machine, to a task in Faena, a task manager on a server of your own. If you do not use it, leave its address empty in Settings and it does not appear.

Type to search for a task, or type its [code](#codes), and click it. Once linked, snoozing the session until another day postpones the task, and the other way round.

With ⇧⌘N, or “From a task…”, you go the other way: you pick a task, and a Claude session opens in its project with the text written but not sent.

### Session context {#context}

How full the memory of this conversation is. When it gets near the end, the agent forgets details and costs more. From 70 % the bar turns orange: it is a good moment to write /compact.

`/compact` summarizes the conversation and goes on with the summary. Another way is to start a new session for the next subject. Cursor CLI does not give this figure.

### Tokens {#tokens}

How much this session has used, and how much all the sessions of the same agent have used today. It helps you see which conversations are expensive.

It counts what the agent reads as well as what it writes. In a long conversation the agent reads all of it again at each step, which is why long sessions use much more. Cursor CLI does not give this figure.

### Usage {#usage}

The tokens of Claude, Codex and Cursor in one place: how many each one has used today, in the last 7 days or in the last 14, by day, model, project and session. Its shortcut is ⌥⌘U.

At the top you choose the days and the agent. The chart has a bar per day, with a color for each agent. Click a session to go to it.

- **Total** is everything the model has processed. **Read again** is the part that was already in the conversation, usually the largest and the cheapest. **New** is what it read for the first time, and **written** what it answered.
- The plan limits of Claude and Codex are together here, whatever session is open.
- Work without a terminal counts too: goals, workflows, swarms and helpers.

Cursor does not say its figures, so only its sessions are counted. Sessions on a server are not here either: their files are on the server.

### Plan limits {#limits}

How much of your plan you have used, and when it starts again. Claude and Codex have one limit for a few hours and another for the week. At 100 % the agent stops until the time shown.

Claude's figures are read every 10 minutes. Codex's are the ones it gave in its last answer. Cursor CLI does not give them.

### Git {#git}

The state of the project's repository: the branch, the files not committed yet, and what is left to push or pull.

“Sync” brings the changes from the remote (`git pull --rebase`) and pushes yours (`git push`), after asking. Uncommitted changes are not touched. The button only appears if the branch has a remote.

### Version {#version}

The version of Hypercoder you are using and when it was built. Click it to see what each version brought. The “Changelog” button in the top bar opens the same list, in the center of the window. On the left, choose a version or a topic, or search for a word. Change its text size with the A buttons, or with ⌘+ and ⌘−.

## Memory {#memory}

The memory that Hypercoder and the sessions of your open projects use. Click it to see each project and each session, the largest first.

Each open session is a program of its own, and many of them add up. If the Mac gets slow, close the ones you do not need, or let them [sleep](#sleep). You can hide these figures in Settings → Appearance.

### Sleeping sessions {#sleep}

A Claude session that you do not use for 30 minutes goes to sleep: its program is closed to free memory. It stays in the lists with a moon, and it resumes when you go back to it.

You lose nothing. These sessions never go to sleep on their own:

- The ones working or waiting for you.
- The ones with text that you have not sent.
- The ones with a command or a timer running.

You choose the time in Settings → Memory, or “Never”. To do it now, right-click a session → “Sleep Now”.

## How it looks {#looks}

You can change the size of the text, the style and what is in sight. Everything is remembered.

Light and dark follow the Mac.

### Size of the chat and terminal text {#text-size}

Makes the text of the chat and the terminal larger or smaller. The shortcuts are ⌘+ and ⌘−; ⌘0, or a double click on the percentage, goes back to the normal size.

The panels have [their own size](#panel-text), and this manual another one. In Settings → Terminal you can also change the terminal's font size, line spacing and maximum width.

The chat uses the terminal's font, size and line spacing. To read it with the font of the [style](#style), turn that off in Settings → Terminal.

### Size of the panel text {#panel-text}

Makes the text of the side panels larger or smaller, without changing the chat. The shortcuts are ⌥⌘+ and ⌥⌘−. A double click on the percentage goes back to the normal size.

### Showing and hiding the panels {#panels}

These two buttons hide or show the left panel, with your projects and sessions, and the right one, with the information. Hiding them leaves more room for the session.

The shortcuts are ⌃⌘S for the left and ⌥⌘I for the right. Drag the edge of a panel to change its width.

### Style {#style}

Changes the look of the whole app. There are two ready-made styles, Classic and Apple, and eleven details that you can turn on one by one. ⌃⌘E switches between the two.

The details are such as the reading size of the chat, a serif font for the answers, or the space between boxes. Settings → Style says what each one does.

### Shortcuts on the buttons {#hints}

Shows or hides the keyboard shortcut next to each button. It is a good way to learn them. Its own shortcut is ⌃⌘K.

All of them are in Help → Keyboard Shortcuts (⌘/).

## Good to know {#good-to-know}

How Hypercoder behaves when it is updated, when it tells you something, and where it keeps its data.

### Restarting for a new version {#restart}

There is a new version of Hypercoder on this Mac, and it starts to work when you restart. The button closes the app and opens it again with your sessions.

If a session would lose something, because it is working or has unsent text, Hypercoder asks first. “Restart When They Finish” waits for all of them; press “Cancel” on the strip if you change your mind. The conversations are never lost. Scheduled tasks inside a session are. The sessions that were waiting for you are still under “Waiting for you” afterwards.

### Notifications {#notifications}

You get a notification when a session finishes or needs you, unless it is the one you are looking at. The number on the Dock icon says how many wait for you.

If they do not appear, look at System Settings → Notifications → Hypercoder. Snoozed sessions and hidden projects do not notify.

### Settings {#settings}

Settings opens with ⌘, and has what does not fit in the window: language, memory, appearance, terminal, servers, Cursor, Faena and help.

A change of language applies when you restart. Everything is kept in `~/Library/Preferences/com.horacio.hypercoder.plist`.

### Your days {#journal}

What you did each day: the projects and sessions you worked in, how long, how often you changed and the tokens. The detail of the tokens is in the first part of the panel. It keeps the last 14 days in view.

It is the second part of **Usage**: open it with ⌥⌘J, or with “Your days” at the top of that panel. Choose a day on the left. The colored strip shows the day in order, each project in its color.

- **Time** counts only with Hypercoder in front and you using the Mac. It starts with this version: earlier days show only tokens and sessions.
- **Tokens** are read from the files of Claude and Codex, whichever program you used. Cursor CLI does not give them.
- **What stands out** is written above the lists: long stretches, sessions that use most of the tokens, very short ones.
- **Sessions:** click one to go to it.

“Copy” copies the day as text. “Ask Claude…” starts a session with the last 7 days and asks what to change. That session uses tokens of your plan.

### Help on the buttons {#help}

Leave the mouse still on a button for 4 seconds and a card explains what it is. Click the card to open this manual at that section. The “Manual” button in the top bar also opens it.

The card goes away when you move the mouse off the button, click or press a key. In Settings → Help you can change the time or turn it off.

### Where things are kept {#data}

Your conversations stay where each agent keeps them. Hypercoder reads those files and does not make its own copy.

| What | Where |
|---|---|
| Claude conversations | `~/.claude/projects` |
| Codex conversations | `~/.codex/sessions` |
| Cursor CLI conversations | `~/.cursor/chats` |
| Your time in each project and session, by day | `~/Library/Application Support/Hypercoder/days` |
| What the suggestions have learned about you | `~/Library/Application Support/Hypercoder/suggest` |
| Log of the projects and sessions you open | `~/Library/Logs/Hypercoder/activity.log` |

The log stays on this Mac and holds no conversations.

### If something goes wrong {#problems}

The most usual problems, and what to do.

| What happens | What to do |
|---|---|
| “claude was not found” | Install it and sign in from a terminal. If it is in an unusual place, write its path in Settings → Terminal |
| A session on a server does not connect | Check the connection, and whether the server needs a VPN. Hypercoder tries again every few seconds and [says why](#reconnection) |
| The chat shows nothing new | Look at the terminal with ⌘T: the agent may be asking something |
| A project is missing | It may be hidden: press the [work view](#work-view) button |
| A session is missing | Look in “Snoozed” and “Archived”, at the end of the list |
| “This session is open somewhere else” | Close it there first |

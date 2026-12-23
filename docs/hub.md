# The hub

One Claude session in the owner's work folder, the folder above every project, is the owner's entry point:

- **Set up once.** Run `hh-hub init` in the work folder (it refuses inside a repository). An agent installing hivehouse
  does this for you; `/hivehouse:hub` in a session there offers it too, then asks you to start `claude` again, since a
  session started before the folder was the hub has no screen and no guard. From then on every session started in
  that folder, and only there, is the hub: a new, unnamed one names itself `hub` (`hub-2` beside another, since
  orchestrators reply to the hub by name) and opens the hub by itself, which takes one model turn. The `hub_auto_start`
  setting turns that off; then start it with `<installPath>/bin/hh-hub start`.
  The name belongs to the hub's folder: `hh-hub name <name>` keeps it in `.hivehouse-hub/name`, and the hub starts from it
  (`<name>-2` beside another). `ListAgents` shows sessions on other machines only while Remote Control is connected, and without it
  the check finds nothing; a hub that finds its name taken there says so once and never renames itself.
- **Projects span folders.** A project is its home, the repository its team works from, and any other folders it
  covers (`hh-hub add <project> --home <folder> --repo <folder>...`). The hub proposes the groups from `hh-hub discover`
  and adds only what the owner confirms. `hh-hub add <project> --repo <folder>...` adds folders to a project that exists,
  and `hh-hub drop <project> <folder>` takes one out (never the home); tasks and memory stay.
- **Renaming a project.** `hh-hub rename <project> <new name>` changes the project's name in `projects.json` and on every
  ledger line of its tasks, and moves its notes, hold, saved MCP file and recovery counts. Task ids and task files keep their
  names (an old id still resolves), and a new task takes the number after the highest `<name>-N` in the ledger or the task files,
  so a freed name never reissues an id. It is refused while the owner is away, while the project's orchestrator or any team
  session runs, while a pane the hub started for it is still coming up, and when the new name is taken or has ledger lines.
- **Teams in worktrees.** A project's team roots are its home, then each worktree of the home's repository that has a
  `.hivehouse/team.json`. `hh-hub status`, `wake`, `dialog`, `run` and `recover` look in every one (an orchestrator
  registered in two counts once; each agent is listed with its worktree), the away hook lets the marked hub message a
  worktree's orchestrator, and bypass is granted in a worktree team root exactly as in the home: the root and the home
  must both be the caller's, not links, and not writable by group or others. Every team root takes its settings from the
  home (a worktree's own `.hivehouse/settings.json` is not read). The worktrees are found without running git: from
  `<home>/.git/worktrees/<name>/gitdir` and the worktree's own `.git` file, which must point at each other (relative
  paths, as git 2.48 can write them, are resolved against the file they are in). git comes from `PATH`, which an away
  session's own Bash command sets, so it is never run on the grant path.
- **An orchestrator that ended unregistered** is found too. A live session named exactly like the project, running in its
  home, counts as its orchestrator. When nothing is recorded of its conversation, `hh-hub wake` looks in Claude Code's
  transcripts under the folder key of each team root (`<config dir>/projects/<key>/*.jsonl`, the 20 newest per root) for
  the newest one whose last `custom-title` is `<project>-orchestrator` and whose records' `cwd` is that root exactly (the
  key alone is not trusted: `/ . _ & space` all become `-`). It resumes that session by id, never by name, and
  `hh-hub status` shows it as `stopped, not registered (resumable)`. The transcript format is Claude Code's and
  undocumented: reading it is one function, `hh_resume_candidate` in `bin/hh-lib.sh`.
- **Handing work over.** The owner's words go to the ledger and a task file (`hh-hub task`), then to the project's
  orchestrator: a message when it runs; `hh-hub wake` when a restart stopped it, which resumes its own conversation (its
  own model) and tells it to register with the hub and bring its agents back; `hh-hub start` when there is none. An
  orchestrator already running outside hivehouse is found in Claude Code's own session records and never doubled. Each
  start asks the owner first, and runs in the owner's local permission mode (`permission_mode_local`, the one hivehouse's
  agents run in), made stricter where the project's own `.hivehouse/settings.json` says so. Start the hub in that mode
  too: sessions in different modes hold each other's messages for an approval nobody sees.
  Both launch the orchestrator with the same measuring statusLine a spawned agent has, so its context window is read from
  Claude Code and not guessed; one that then registers under another name than the one the start or wake line gives measures
  into the other name's folder, which does no harm.
- **Starting it: `<installPath>/bin/hh-hub start`.** Run in the work folder (`hh-hub` is not on your PATH in a terminal; the plugin's
  `installPath` is the one `claude plugin list --json` shows), it opens the hub in a tmux session named after it, running
  `claude` for the hub, and attaches; when that session already runs the hub it only attaches, and it never starts a
  second one. Inside tmux it starts nothing and prints the lines to start the hub beside your session. At every start the
  hub records its own pane (`hh-hub self`), as an orchestrator does with `hh-spawn --self`.
- **The hub types a line into a pane.** `hh-hub type <project> [<agent>[@<team root>]]` reads one line from stdin (a slash command such as `/goal ship it` or `/doctor prompt-audit`, or plain text; at most 1000 bytes, valid UTF-8, no control character of any kind, no line or paragraph separator, never empty; the away hook reads a quoted argument as a command, so the hub passes the line on stdin, for example in a quoted here-document) and types it, literally, into the recorded pane of the project's orchestrator (the default) or of a recorded team agent of that project. It types only when the session is running as hivehouse recorded it (the pane id, the pane's pid and start time, and the Claude's pid and start time are the recorded ones, the check rotation and `hh-hub run` make) and the pane is idle: still for two seconds within ten, an empty prompt, no dialog, no working line. After the keys it looks at the screen again and presses Enter only when the prompt holds exactly the line; otherwise it refuses and says the text may be left in the prompt box. A busy pane, a question on the screen, a stale record or an orchestrator running outside hivehouse gets a refusal and no keys. Only the hub runs it, in relay mode and in away mode: while the owner is away every marked session but the hub's is refused (by the hook, and by the script, which reads the marker from the launch environment of its own Claude, so `env -u HH_AWAY_BYPASS` and `HH_AWAY_BYPASS=0` change nothing), and a process with no Claude above it (a detached `( hh-hub type ... ) &`) is refused too. A team session can type into no pane, its own included.
- **The hub closes an orchestrator.** `hh-hub close <project>` ends the session of the project's recorded orchestrator by typing `/exit` once, when its pane is idle with an empty prompt, and checks that the process ended. It refuses while an agent of the team runs or cannot be told, a task of the project is neither done nor cancelled (one waiting on the owner counts), a rotation is pending, the orchestrator has a background command running (a heartbeat included: stop it first; `/exit` would only open a question), its session record does not say idle, or the handoff was not saved in that session; everything is asked again after the wait. How it ended is in the team's `.hivehouse/close.log`. The orchestrator's own form is `hh-self-close <agent name>`. It finds the hub's tasks through the hub at or above the project, or else the running session of the recorded hub's name; a named hub it cannot find is a refusal, and with no hub it says that no task was checked. After `/exit` nothing more is typed, since the pane is then the owner's shell. Neither command is pre-approved, so auto mode may refuse it: then the hub or the owner closes.
- **A window that reads wrong is set by the hub.** `hh-hub window <project> <agent>[@<team root>] <tokens>` records the agent's real
  context window in its team.json entry (a name used in two team roots of the project needs the root, as `hh-hub dialog` does) and
  prints it. Only the hub runs it: while the owner is away every marked session but the hub's is refused; with the owner here any
  session may, as with `hh-hub self`.
- **The hub's away start as items.** `hh-hub away-args` prints what the start line of `hh-hub away` runs, one item per line: `env NAME=value` for each launch variable, then `arg <item>` for each claude argument. It needs a valid delegate file for this user and this hub folder and exits 4 otherwise (format and example in [Away mode](away-mode.md)).
- **The hub rotates like an orchestrator.** At `rotate_at_percent` (the same level every session uses) the hub updates
  its handoff, `.hivehouse-hub/memory/hub-handoff.md`, and runs `hh-hub rotate`: it waits until its pane is idle, checks
  it is still the recorded pane and process, types `/clear`, waits until Claude Code's session record shows a new session,
  types its pickup line and checks that the new session holds it. Its `rotate.log` says `rotated`, or `FAILED` with the
  reason (the clear did not take effect; the pickup line was not received); without a readable session record it says
  `(unconfirmed)`. A session cleared while the rotation waited is not cleared again. A clear that lands late, or by hand
  during the wait, gets the pickup line from the session hook, once, logged as `given`: it is in context, and nothing says a
  turn started. `hh-hub context` shows its level. The
  handoff template and the pickup line are `rules/hub-handoff.md` and `rules/hub-pickup.md`; a file of the same name
  under `custom/` overrides them (see [Customise](customise.md)). The template is copied once, when the hub has no
  handoff: an existing handoff file is not rewritten by an update. At each start `hh-hub self` says when the handoff is
  older than the last message of the owner or of another session in the conversation before, or that it cannot tell
  (the first start after an update from a version that did not record that conversation says once that the handoff was not checked; two `/clear`s with nothing said between read as that), and `hh-hub heard` prints that conversation's last 4 messages of the owner (answers to the hub's own questions included; cut at 4000 characters) and last 8 of other sessions (at 1000), each cut one marked; a `custom/` pickup line or an older handoff keeps its own words. A hub started outside tmux cannot rotate. One
  rotation is pending at a time: a second `hh-hub rotate` exits 4 and says so. The record follows the hub through its own
  `/clear` and through `claude --resume` in the same pane: the session hook rewrites it only when the recorded Claude is
  gone and the resumed one has the recorded session, tmux server, pane and pane process, runs inside that pane with no
  other Claude above it, and passes the away marker's rule. A resume in a new pane or as a background job still needs
  `hh-hub self`. A hub that is a background job (its command line says `claude bg-spare`; tried with a stand-in only) has
  no pane to type into: `hh-hub context` says so and reads its own transcript, `hh-hub rotate` refuses, and it rotates by
  updating the handoff and asking the owner to type `/clear`. The away
  beat is recreated at every start (and after `/clear`) when the owner is still away.
- **Through the hub.** The orchestrator registers with `hh-spawn --self --hub <hub>`, so every pickup line, after each
  rotation too, says the owner talks through the hub. It sends its questions, plan, blockers and results there; the hub
  shows them word for word and carries the answer back. The ledger records each task's state; a plan, a question and a
  blocker wait on the owner.
- **Nothing stuck, nothing unseen.** A start that stops at a question on its screen is kept: once the owner answers it,
  `hh-hub continue` (or the screen's Continue) sends the line, and never while the start's own line is still on its way.
  A dialog waiting on any orchestrator's or agent's screen is shown to the owner.
- **Claude Code's session records.** Naming itself and finding orchestrators outside hivehouse read
  `~/.claude/sessions/<pid>.json`, which Claude Code keeps and does not document. Without them the hub names nothing
  (the person types `/rename hub`) and finds only orchestrators hivehouse registered; nothing else changes.
- **The screen.** `/hub-screen` (or a wide terminal, at start) opens a pane: what waits on the owner, then each
  project's orchestrator, agents, tasks and folders, with Resume and Continue buttons, and a button for each option of a dialog waiting on a session (a click carries the dialog's `Seen` fingerprint, so an answer to a screen that has changed is refused). It reads `hh-hub` only while shown.
- **Hands off the code.** The hub never reviews, builds, tests, commits or pushes. In the hub's session the module
  refuses an edit inside the work folder (apart from `.hivehouse-hub/`) or inside a project's folder, and a git command
  that changes a repository; quoted text and heredocs are the owner's words, never a command (best effort for shell).

## Overnight and cleanup through the hub

`/hivehouse:overnight` and `/hivehouse:cleanup` can only be started by a person typing them. The hub types them for the owner: `hh-hub run <project> overnight <task id>` and `hh-hub run <project> cleanup <task id> [--disk]`. Only these two skills, only a line `hh-hub` builds, only into the project's running, registered orchestrator, and only after the owner's yes for that one run. It refuses a task that waits on the owner, a task already in an overnight run, and a second run while one is being typed. The task then shows as `overnight` or `cleanup`, open and not waiting on the owner.

## Dialogs through the hub

A permission prompt or another dialog on an orchestrator's or agent's screen is shown to the owner with its options (`hh-hub dialog <project> [<agent>]`). The owner can answer it from the hub: `hh-hub answer <project> [<agent>] --choice <1-9|esc> --seen <fingerprint>`, which presses the one key (or, for a menu with no numbers, moves the cursor and presses Enter as the last key of that choice) after checking that the dialog is still the one the owner saw. The hub never offers the options that need the owner's own words, "Type something" and "Chat about this": those are answered in the pane. An option that saves a permission rule ("always allow…") or switches the session's mode is marked as such when it is shown. Every answer is logged to `.hivehouse-hub/answers.jsonl`, not to the task ledger, because a dialog belongs to no task. Limits: two identical dialogs in a row share a fingerprint, and the screen's one-press-at-a-time lock is what stops a repeat; a picker with several questions is answered one page at a time (the reply says `dialog_changed` when the next page is up); a question that takes several answers is not answered from the hub, only declined with Escape; Claude Code's autocompact prompt is at most seen as a dialog and has not been tried on a real screen. `hivehouse` starts agents, and orchestrators under a hub, with `AskUserQuestion` switched off, so they ask by message.

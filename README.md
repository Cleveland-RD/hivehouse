# hivehouse

**One agent hub for all your Claude Code projects.** You give the hub a task, it hands it to that project's own team of Claude sessions, and they plan it, build it, review it and test it. Pushes, deploys and spending stay with you.

It is for people who run several Claude Code sessions across several projects and lose track of which one is stuck waiting for an answer. Free, open source, and it runs on your own machine in tmux.

[Install](#install) · [Any bubbles?](#any-bubbles) · [Your first task](#your-first-task) · [What it runs and sends](#what-hivehouse-runs-and-sends) · [Docs](#docs) · [hivehouse.dev](https://hivehouse.dev)

https://github.com/user-attachments/assets/4d7cd596-8090-4e91-b258-3f470838e277

## What you get

- **One hub above every project.** It shows which teams are running and what is waiting on you. Plans, questions and permission prompts from any team come to the hub, and you answer them there.
- **A team for each project.** An orchestrator plans the task, waits for your OK and starts the agents it needs. By default that is one that builds and one that reviews.
- **Work that is checked before you see it.** The reviewer did not write the code, and it says PASS or FAIL. Your project's own tests have to pass too, with a log to prove it.
- **Sessions that do not run out of room.** When a session's context is half full it writes a handoff note, gets cleared and carries on from the note.
- **No mess afterwards.** On your word it removes the panes, processes and temporary files it recorded as its own, and nothing else.
- **Overnight runs, if you want them.** You agree a queue in the evening and read a report in the morning.

Every agent is a Claude Code session in its own tmux window, so you can attach to any of them, watch it work and type to it yourself. There is no server and no account to make.

## Any bubbles?

A bubble is anything in a change that does one of these nine things:

1. **Breaks existing functionality**, a new bug or a regression
2. **Architecturally incorrect**, the wrong layer or against the design
3. **Code duplication**, logic that already exists somewhere else
4. **Unnecessary overhead**, such as a query per row
5. **Security or auth gaps**, such as a missing permission check
6. **Silent failure or data corruption**, such as a swallowed exception
7. **API contract drift**, a changed response without checking what reads it
8. **Convention drift**, solved differently from the rest of the codebase
9. **Stale or misleading names, comments or labels**

In a team, the reviewer looks for them in every change. You can also use it on its own, with no hub, no team and no tmux. After the [install](#install), open Claude Code in a git repository and ask:

```
any bubbles in my last commit?
```

This is a real answer, trimmed but not reworded. It comes from a test repository where we planted a flawed commit:

> **FAIL** (standard depth, `38506c2`): yes, there are bubbles, all in `export_orders`. I confirmed the first three by running it on sample data in a scratch copy.
>
> **REQUIRED**
>
> 1. **Exports everyone's orders** (`orders.py:26`, security, kind: `unscoped query`): `user_id` is accepted but never used. Exporting user 1 also returned user 2's order.
> 2. **Deleted orders come back** (`orders.py:21`, data corruption, kind: `missing soft-delete filter`): it reads the JSON directly instead of using `load_orders`, which filters out deleted orders. A deleted order appeared in the export.
> 3. **Failures look like "no orders"** (`orders.py:22`, silent failure, kind: `swallowed error`): `except Exception: return []` hides real problems. A missing file and a corrupt file both returned `[]`, while `load_orders` lets those errors surface.
>
> **Not run:** the existing tests (the commit doesn't change them, and they don't cover `export_orders`), and the gate log and commit-rule checks.

<details>
<summary>The commit it was looking at</summary>

```diff
+def export_orders(path, user_id):
+    """Return the user's orders with their totals."""
+    try:
+        with open(path) as f:
+            orders = json.load(f)
+    except Exception:
+        return []
+    rows = []
+    for o in orders:
+        total = sum(i["price"] * i["qty"] for i in o["items"])
+        rows.append({"id": o.get("id"), "total": total})
+    return rows
```

</details>

The list alone would fit in a prompt. The skill adds a way of working: it reviews in a scratch copy and leaves your code alone, breaks new checks on purpose to see that their tests fail, sorts what it finds into what blocks and what can wait, and says what it did not run. `/hivehouse:bubble-review` starts it by name, with a depth if you like (glance, delta, standard or full bubble). The full wording is in [the nine categories](skills/bubble-review/categories.md).

## Delegate mode

Normally you are in relay mode, where every start, wake and answer waits for you. When you go away you can switch delegate mode on. The hub then answers the teams' internal questions, keeps them running, and writes down each decision for you to read when you are back. It keeps pushes, deploys and spending for you, and also merges, publishing, deleting data and changes to settings. You can [allow a few things ahead of time](docs/away-mode.md#customising-what-away-mode-allows), such as pushes to branches under a name you choose, never main.

It is on only while a file only you can write says so, for at most 7 days. Its sessions run without permission prompts, behind a hook that refuses what it recognises. That is a guard against mistakes, not a sandbox, so read [what it guards and what it does not](docs/away-mode.md#what-away-mode-guards-and-what-it-does-not) first.

## Install

The bubble review needs only Claude Code 2.1.291 or later and git. The hub and the teams also need tmux 3.2 or later, jq and, for now, a dark theme in Claude Code ([all requirements](#requirements)).

```
claude plugin marketplace add Cleveland-RD/hivehouse
claude plugin install hivehouse@hivehouse
```

**What this changes in your other sessions.** hivehouse's hooks then run in every Claude Code session where the plugin is enabled. Outside its own sessions they do one thing: they put a guard in front of `rm`, `find` and `rsync` in Claude's Bash commands, which refuses to delete [protected folders](docs/rm-guard.md) such as the root of a git repository. No setting turns that guard off while the plugin is enabled. None of the hooks makes a network call. The details are in [what hivehouse runs and sends](docs/what-it-runs.md).

Or give Claude the link to this repository and say "install this". It will follow [the steps written for it](#for-an-agent-installing-this).

## Your first task

**Start small.** In a repository you already have, ask Claude Code `any bubbles in my last commit?` ([what that checks](#any-bubbles)).

**Run a team in one project.** Start Claude Code inside tmux:

```
cd ~/code/my-app
tmux new-session -s my-app claude
```

Then type `/hivehouse:start` and the task, for example `/hivehouse:start add a search box to the orders page`. It asks about anything unclear, shows you the plan and the team, and waits for your OK.

**Then put the hub above all your projects.** Start Claude Code in the folder that holds them, not in a project:

```
cd ~/code
tmux new-session -s hub claude
```

The first time, type `/hivehouse:hub` and say yes when it asks if this folder should be the hub. Then exit and run the same command again. From then on Claude opens as the hub in that folder by itself. It offers to group your folders into projects, you tell it what you want done, and it asks before it starts any session.

A team is several Claude sessions, so a task uses more tokens than one session would. The model and effort of each role are [options](docs/customise.md).

## How a task runs

```
you
└─ hub
   ├─ shop: orchestrator
   │  ├─ implementer
   │  └─ reviewer
   └─ blog: orchestrator
      └─ ...
```

1. You tell the hub what you want. It passes your words to that project's orchestrator.
2. The orchestrator reads the project, asks what is unclear and sends you a plan. Nothing is built until you say yes.
3. An implementer builds it in its own git worktree. A new test has to be seen failing before it counts.
4. The reviewer checks it from a separate copy. A FAIL goes back to be fixed.
5. The project's own checks run into a log, and the orchestrator reads the log before it calls anything green.
6. The result comes back to you. Landing and pushing wait for your word.

The steps are instructions the sessions follow. The mechanical parts, such as starting sessions, clearing them, checking the log and pushing, are bash scripts in `bin/` with tests.

Ask Claude to customise anything: roles, rules, skills' behaviour, options. The one exception is loosening delegate (away) mode, which takes one sudo paste from you. See [Customise hivehouse](docs/customise.md#customise-hivehouse).

## What hivehouse runs and sends

The short version. Every hook, program, file and network use is listed in [What hivehouse runs and sends](docs/what-it-runs.md).

- **On your machine.** Bash scripts start Claude sessions in tmux, type into the panes hivehouse started or recorded, make git worktrees, and read Claude Code's session records, transcripts and settings. State is kept in `.hivehouse/` in the project, `.hivehouse-hub/` in the hub's folder and `~/.hivehouse`.
- **Hooks.** Two run when a session starts, one at the end of a turn and one before tool calls. In sessions that are not part of hivehouse they do one thing: they put [the delete guard](docs/rm-guard.md) in front of `rm`, `find` and `rsync`, so those refuse to delete protected folders. The one before tool calls acts only in delegate mode.
- **The hub's screen.** `hooks/hub.tsx` draws it. A plain `claude` started in the hub's folder names itself hub and opens the hub, which takes one model turn. The `hub_auto_start` option turns that off.
- **What leaves your machine.** Nothing is sent to us. The Claude sessions talk to Anthropic like any other. Beyond that: a push you ask for, a card or comment on a project board you name, a copy over ssh to a remote host you listed (branches, files you list, your Claude memory files and one secret file you name), what you allowed for delegate mode and the network reads its hook lets through, and a diff to OpenAI if you ask for a second opinion from Codex.
- **Permission prompts.** Agents start in Claude Code's auto mode unless you set a stricter one. hivehouse starts sessions with prompts off (bypass) only in delegate mode.

## Requirements

- Claude Code 2.1.291 or later. The `remote_control` option needs the `--remote-control` flag (2.1.352 has it, older ones are not checked).
- tmux 3.2 or later
- git 2.31 or later. From 2.38, `hh-gate-verify commits` counts a merge's own files exactly; before that the count is near, not exact.
- bash (the macOS 3.2 is enough), jq, perl and shasum. perl and shasum ship with macOS.
- ssh and rsync, only for remote runs
- A dark theme, `dark` or `dark-ansi`. In a light theme hivehouse reads a fresh prompt as busy, so a new agent does not get its first line. You can set a theme for one project in its `.claude/settings.local.json` with `{"theme":"dark"}`.

The idle check reads the Claude Code terminal UI (the prompt box and the dialog wording), checked against 2.1.x. When a release changes the screen, it is updated in one place: `hh_pane_dialog_up`, `HH_DIALOG_FOOTER` and `hh_pane_idle_text` in `bin/hh-lib.sh`.

The `hh-*` commands are on the PATH only inside Claude sessions where the plugin is enabled. To run one by hand, call it by its install path (`claude plugin list --json` shows it), for example `<installPath>/bin/hh-slot status`.

## Skills

| You type | What it does |
|---|---|
| `/hivehouse:hub` | the hub: hands tasks to each project's team, wakes them, reports back (opens by itself in the hub's folder) |
| `/hivehouse:bubble-review` | review a change for [bubbles](#any-bubbles), on its own or in a team |
| `/hivehouse:start` | plan, approve and run a team on a task |
| `/hivehouse:overnight` | queue work and run it unattended, here or on a remote host |
| `/hivehouse:cleanup` | remove what hivehouse recorded as its own |
| `/hivehouse:tidy` | tidy old notes, replaced rulings and long handoffs; shows everything first, archives, deletes nothing |
| `/hivehouse:docs-health-check` | check a project's documentation, report only by default (see below) |

The team has its own: [gate](skills/gate/SKILL.md), [handoff](skills/handoff/SKILL.md), [review-plan](skills/review-plan/SKILL.md) and [doc-updater](skills/doc-updater/SKILL.md).

`docs-health-check` is a Claude Code workflow (`workflows/docs-health-check.workflow.js`), not a skill. **Unverified here:** it has been run only through a stand-in for the workflow runtime (`tests/test_docs_health.sh`), not in a live Claude Code session. Its report goes to `.hivehouse/reports/`, which git ignores, or to `$TMPDIR` when `.hivehouse/` is tracked or cannot be written, and the returned path says so. `apply` mode edits the working tree and never commits.

## Docs

- [The hub](docs/hub.md): projects, handing tasks over, overnight runs and permission prompts.
- [Delegate mode (away)](docs/away-mode.md): what the hub does while you are away, what it guards and [what you can allow](docs/away-mode.md#customising-what-away-mode-allows).
- [Customise hivehouse](docs/customise.md): roles, rules, options, and the optional i-have-adhd plugin.
- [What hivehouse runs and sends](docs/what-it-runs.md): every hook, program, file and network use.
- [The watcher](docs/watch.md): an optional script that lists teams that may have stalled.
- [State and restarts](docs/state-and-restarts.md): where hivehouse keeps its files and what to do after a restart.
- [The delete guard](docs/rm-guard.md): what the `rm`, `find` and `rsync` guards refuse, and what they do not stop.
- [Development](docs/development.md): running the tests and the evals.
- [Changelog](CHANGELOG.md), and [Security](SECURITY.md) for reporting a vulnerability privately.

hivehouse is still rough in places and built around how its author works, so parts of it may not suit you. If something breaks or gets in your way, [open an issue](https://github.com/Cleveland-RD/hivehouse/issues). If it turns out to be useful, a star helps other people find it.

[MIT licence](LICENSE)

## For an agent installing this

A person may hand you this repository's link and say "install this". Do these steps in order; each says how to check it.
Where a step says **ask**, ask the person and wait: never decide it for them.

1. **Check what it needs.** Run each and compare with Requirements above:
   `tmux -V`, `git --version`, `jq --version`, `perl -v`, `shasum --version`, `claude --version`.
   If one is missing or too old, tell the person which, and how they would add it (on macOS: `brew install tmux jq`).
   **Ask** before installing anything yourself.
2. **Install the plugin** with the two commands under Install. Check it is there and enabled:
   `claude plugin list --json | jq '.[] | select(.id == "hivehouse@hivehouse") | {version, enabled, installPath}'`.
   It must print the version in `.claude-plugin/plugin.json` and `"enabled": true`.
3. **Settings.** Every option (`userConfig` in `.claude-plugin/plugin.json`) has a default, so nothing must be set. **Ask**
   whether the person wants any changed; Claude Code's `/plugin` menu changes them. Claude Code may say "N userConfig
   options not yet set" after the install: that needs no action, the defaults are in use. If their Claude Code uses a light
   theme, tell them hivehouse needs a dark one for now.
4. **The hub (optional).** **Ask** whether they want one, and which folder is their work folder: the one that holds
   their projects, never a project itself. On their yes, set it up there: `cd <folder> && <installPath>/bin/hh-hub init`,
   with the `installPath` step 2 printed (it refuses inside a repository). Then tell them to run
   `<installPath>/bin/hh-hub start` in that folder: it opens the hub in a tmux session named `hub` and offers to group
   their folders into projects. You cannot start that session for them: it is theirs.
5. **Tell the person what they got:** `/hivehouse:start <task>`, typed in a Claude session running inside tmux, runs a team
   on a task in that project; `<installPath>/bin/hh-hub start` in the work folder opens the hub. No team runs until they ask.

Never: start agents or sessions the person did not ask for, start a session in `bypassPermissions` (hivehouse does it only while the owner is away, through the owner's delegate file), install the
optional i-have-adhd plugin unasked, or push anything.

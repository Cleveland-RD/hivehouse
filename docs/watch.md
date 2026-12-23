# The watcher (`hh-watch`)

`hh-watch` looks for teams that may have stalled and lists what it saw. It uses no model, is not installed anywhere and
is off until you run it. It **stops nothing**, and unless you switch on the one line below it types nothing: a line typed
into a pane is recorded by Claude Code as yours, and a script never speaks as you. It writes only its own files:
`watch.json`, and `watch.lock` while a pass runs (with the line on, also `team/<agent>/continued.json`, and that agent's
`rotate.lock` while it types). Somebody reads the list and decides.

## Running it

```
hh-watch --line     # prints the command to run; starts nothing
hh-watch --loop     # a pass now, then every 15 minutes, until you stop it
hh-watch --once     # one pass
hh-watch --list     # what the last pass saw; --list --json for the same as data
```

Run from the hub's folder it covers every project the hub knows, and keeps `watch.json` in `.hivehouse-hub/`. Run from
inside a project it covers that project's teams and keeps it in `.hivehouse/`. No skill starts it. One watcher at a time:
a second pass beside a running loop says so and ends; `--list` always works.

While the owner is away, `--once` and `--loop` run only for the hub's own session, or from a terminal with no Claude above it: your own loop needs a terminal, or start it before you leave. `--list` and `--line` only read.

The head of the list says when the last pass was (`NOT RUNNING` after 30 minutes without one, `never ran` without any).

## What is listed

Every line is what was seen, to check, not a proven debt. No message text is quoted.

- **Worked, then went quiet without reporting.** An agent idle for 20 minutes that used a tool since its orchestrator's
  last message and has sent it nothing whose first line holds DONE, PASS, FAIL, BLOCKED, READY or LOCKED.
- **A turn that ended on an API error**, idle for 20 minutes.
- **An open hub task and nobody working**: the orchestrator idle for 20 minutes, the task not waiting on you, no agent
  busy (hub form only).
- **A verdict not passed on**: the orchestrator received a first line with one of those words, has sent nothing since and
  is idle for 10 minutes.
- **Rotated, no GO**: 10 minutes after a rotation an agent has nothing from its orchestrator, or has it and did nothing.
- **Cleared, nothing started**: the same for an orchestrator or the hub, which nobody owes a GO.
- **Busy or in a background command and nothing written for 30 minutes.**
- **A usage limit**, with its reset time. It may run earlier if the login was changed.
- **Unknown**: something that should be readable is missing or not understood (no session record or transcript, another
  process than the recorded one, a background job, a sender that matches no running session, as after the orchestrator
  restarted). Always listed.

## The continue line (off by default)

With the plugin option `watch_continue_line` on, a pass may type one fixed line into a session stopped by a usage limit:
`from the watcher, information: the usage limit's reset time has passed. Carry on with the task you were on.`

- Only an agent or an orchestrator. It is never typed into the hub's pane.
- Only when the session's last entry is the limit, its reset time is more than a minute past, its record says it is idle,
  the pane is the recorded one and has been still for 15 seconds at an empty prompt, and no rotation or close is pending.
- A limited session with a background task running is listed but never continued.
- Not when the reset was more than 6 hours ago, and not in a project you put on hold (`hh-hub hold`): the list says so.
  A watcher started inside a project does not know the hub's holds.
- Once per session and reset time (`team/<name>/continued.json`), one session a pass. Enter is pressed only if the prompt
  holds the line and nothing changed while it was typed; otherwise the list says it was not sent, and nothing is cleared.

## What it misses

- An unrelated message from the orchestrator hides a verdict it received earlier.
- A debt from before a `/clear` is not carried over.
- An agent that got an order and did nothing at all is not listed.
- Work reported without one of the six words is listed although it was reported.
- A session on another machine is not looked at.

It reads Claude Code's session records and transcripts, whose shape is not documented (read from 2.1.354 and 2.1.355).
A change there shows as unknown lines, or as a missed case.

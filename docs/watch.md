# The watcher (`hh-watch`)

`hh-watch` looks for teams that may have stalled and lists what it saw. It uses no model, is not installed anywhere and
is off until you run it. It **types nothing, stops nothing and edits no file but its own `watch.json`**: a line typed into
a pane is recorded by Claude Code as yours, and a script never speaks as you. Somebody reads the list and decides.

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

## What it misses

- An unrelated message from the orchestrator hides a verdict it received earlier.
- A debt from before a `/clear` is not carried over.
- An agent that got an order and did nothing at all is not listed.
- Work reported without one of the six words is listed although it was reported.
- A session on another machine is not looked at.

It reads Claude Code's session records and transcripts, whose shape is not documented (read from 2.1.354 and 2.1.355).
A change there shows as unknown lines, or as a missed case.

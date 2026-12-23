---
name: tidy
description: Tidy the written state of the hub or a team: stale notes, plans and lists, rulings a newer one replaced, handoffs over their cap. Shows everything first. Not cleanup (disk and worktrees) or doc-updater (docs against code). Use when the owner asks to tidy.
allowed-tools: Bash(hh-tidy *) Bash(hh-manifest list) Bash(hh-manifest list *) Read SendMessage AskUserQuestion
---

# hivehouse: tidy

Written state goes stale, two rulings stay live side by side, and handoffs grow until a fresh session spends its start reading
them. Tidy them, only after the owner has seen the whole list and said yes. Never delete anything: what is outdated is
moved to an archive.

## 1. Look, change nothing

Stay inside this team's state: `.hivehouse/` of this project, or `.hivehouse-hub/` for the hub, and the notes, plans and
lists this team wrote. Find:

- **Stale** notes, plans and lists: finished, replaced, or about work that is gone. Before you propose a file, search for
  what names it (rules, skills, handoffs, CLAUDE.md, other docs): a file that a START HERE block names, or that a session
  reads at its start, is not stale. The list gives the reason for each file, not only its age.
- **Rulings** that a newer ruling replaced: they get the mark "superseded by <id>", where <id> names the newer one.
- **Handoffs**: `hh-tidy handoff <file>...` measures each. The caps are 12 KB (12288 bytes) for the START HERE block and
  65536 bytes for the file. It exits 1 when something is over and 2 when something could not be measured.
- **The start-up read**: `hh-tidy budget <file>...` over what a session reads at its start: the user's and the project's
  CLAUDE.md files with what they import, the memory index, RULES.md, role.md and its handoff. The budget is 80000 tokens,
  an estimate (bytes / 4, rounded up): name the largest.

## 2. Show it, and wait

One list: every file, what would happen to it (moved, marked, shortened, only listed) and why. Ask with `AskUserQuestion`.
Under the owner's hub you have no one at this screen: send the list with `SendMessage` to the hub and wait for the owner's
words. No answer is no yes. While the owner is away there is nobody to say it: hand the list to the hub and change nothing.

## 3. After the yes

- A moved file goes to `.hivehouse/archive/<YYYY-MM-DD>/` (the hub: `.hivehouse-hub/archive/<YYYY-MM-DD>/`) under the same
  relative path, the date from `date`. Move with `mv -n`, then check that the source is gone and the target is there:
  `mv -n` never writes over a file, and can exit 0 when it moved nothing. When it did not move, say so and stop. No link
  is moved or followed.
- A handoff over its cap: trim only the handoff of the session this runs in. For another live agent, list the file and ask
  that agent to do it, since it may be writing it. The order is: write the older log lines to the archive file, read it
  back and compare, and only then rewrite the handoff. No line leaves the handoff that is not proven to be in the archive.
  The archive file is added to, never overwritten: a second tidy on the same day puts its lines after the first ones.
- The mark is added beside the ruling: its own words are never altered or cut.
- A file that git tracks is only listed: moving it out would be a deletion in a commit, and a mark in it an edit, which
  are the project's own changes to make.
- Never touch: session transcripts and chats, team.json, hivehouse's records and registry, the logs of an open task,
  another project's folder.

Say what was moved, marked and shortened, what was only listed, and where the archive is.

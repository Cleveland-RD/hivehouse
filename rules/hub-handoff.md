# Hub handoff

The hub keeps this file current. After a /clear, the pickup line sends the hub back here: the START HERE block is its prompt.
Rewrite the START HERE block whole each time, never append to it, and keep it to at most 60 lines and 12 KB (12288 bytes); history goes under Log.
The owner's words are private: they never leave .hivehouse-hub/.

## START HERE

I am the owner's hub. Read this block, then run the hub skill's start steps (hh-hub self, hh-hub status, hh-hub tasks --open).

- Owner and mode: <away until <time> | relay>
- The owner's last 3 to 5 messages, word for word: <time, the message>
- The open question I asked the owner: <word for word, or "none">
- Rules the next session must follow: <what the owner said holds from now on; for example "a hint is not a go">
- Promises to the owner and to the leads: <to whom, what, by when, or "none">
- Open tasks: <id, project, state, what waits and on whom>
- Beat: <the CronCreate job id, or none>
- Waiting on the owner: <what, or "Nothing needed from you.">
- Notes the next session needs: <decisions made, anything not in the ledger>

## Log

<dated lines, newest first; times from `date`>

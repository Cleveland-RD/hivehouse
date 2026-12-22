#!/usr/bin/env bash
# hh-watch reads what sessions recorded, writes watch.json in the hub's folder and lists what to check. It types nothing, stops
# nothing and edits nothing else. The session records and transcripts here are hand-made; the sessions are stand-ins in tmux.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
CFG=$CLAUDE_CONFIG_DIR; TR="$CFG/projects/p"; mkdir -p "$CFG/sessions" "$TR" "$T_TMP/cl"
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P); HD="$H/$T_HUB"
hub() { (cd "$H" && hh-hub "$@"); }
hub init >/dev/null
r=$(t_repo work/proj); r=$(cd "$r" && pwd -P); ST="$r/$T_STATE"; mkdir -p "$ST/team"
echo '{"projects":[{"name":"proj","home":"proj","folders":["proj"]}]}' > "$HD/projects.json"
: > "$HD/tasks.jsonl"
printf 'sleep 600\n' > "$T_TMP/cl/claude"   # a stand-in that is Claude by its argv
echo '{"agents":[]}' > "$ST/team.json"

NOW=$(date +%s)
iso() { date -u -r "$1" '+%Y-%m-%dT%H:%M:%S.000Z' 2>/dev/null || date -u -d "@$1" '+%Y-%m-%dT%H:%M:%S.000Z'; }
ago() { iso $((NOW - $1 * 60)); }   # ago <minutes>
pid_of() { jq -r --arg a "$1" '.agents[] | select(.name == $a) | .pane_pid' "$ST/team.json"; }
sock_of() { echo "/tmp/cc-socks/$(pid_of "$1").sock"; }
rec() {  # rec <agent> <status> [jq filter over the record]
  local p; p=$(pid_of "$1")
  jq -nc --argjson p "$p" --arg s "s-$1" --arg st "$2" --arg m "$(sock_of "$1")" --arg n "proj-$1" --argjson u "$((NOW * 1000))" \
    "{pid:\$p, sessionId:\$s, name:\$n, kind:\"interactive\", status:\$st, statusUpdatedAt:\$u, messagingSocketPath:\$m} | ${3:-.}" > "$CFG/sessions/$p.json"
}
member() {  # member <agent> [orchestrator]: a stand-in in its own tmux session, recorded as the team would
  local p pane ident
  hh_tmux new-session -d -s "s-$1" "bash '$T_TMP/cl/claude'"
  pane=$(hh_tmux list-panes -t "=s-$1" -F '#{pane_id}'); ident=$(hh_pane_identity "$HH_TMUX_SOCKET" "$pane")
  jq --arg n "$1" --arg k "$HH_TMUX_SOCKET" --arg p "$pane" --arg pp "${ident%%$'\t'*}" --arg ps "${ident#*$'\t'}" --arg o "${2:-}" \
    '.agents += [{name:$n, socket:$k, pane:$p, pane_pid:$pp, pane_started:$ps} + (if $o != "" then {claude_pid:$pp, claude_started:$ps} else {} end)]' \
    "$ST/team.json" > "$ST/team.json.n" && mv "$ST/team.json.n" "$ST/team.json"
  mkdir -p "$ST/team/$1"; session "$1" startup 90
}
session() {  # session <agent> <source> <minutes ago>: what the SessionStart hook records
  jq -nc --arg s "s-$1" --arg t "$TR/s-$1.jsonl" --arg src "$2" --arg at "$(ago "$3")" '{session_id:$s, transcript_path:$t, source:$src, at:$at}' > "$ST/team/$1/session.json"
}
# transcript entries, in Claude Code's shapes
add() { local a=$1; shift; jq -nc "$@" >> "$TR/s-$a.jsonl"; }
got() {  # got <agent> <minutes ago> <msg id> <from agent> <text> [attachment]: as Claude Code stores a received message
  local f="uds:$(sock_of "$4")" tag w
  tag=$(printf '<cross-session-message from="%s" from-name="proj-%s" from-mode="prompting">\n%s\n</cross-session-message>' "$f" "$4" "$5")
  w=$(printf 'Another Claude session sent a message:\n%s\n\nThis came from another Claude session.' "$tag")
  if [ "${6:-}" = attachment ]; then
    add "$1" --arg t "$(ago "$2")" --arg i "$3" --arg f "$f" --arg n "proj-$4" --arg x "$5" --arg w "$tag" \
      '{type:"attachment", timestamp:$t, attachment:{type:"queued_command", prompt:$w, origin:{kind:"peer", msg_id:$i, from:$f, name:$n, body:$x}}}'
  else
    add "$1" --arg t "$(ago "$2")" --arg i "$3" --arg f "$f" --arg n "proj-$4" --arg x "$5" --arg w "$w" \
      '{type:"user", timestamp:$t, isMeta:true, origin:{kind:"peer", msg_id:$i, from:$f, name:$n, body:$x}, message:{role:"user", content:$w}}'
  fi
}
sent() {  # sent <agent> <minutes ago> <msg id> <to agent> <text> [name|uds|ref]: the forms SendMessage's "to" takes
  local to="proj-$4"
  case "${6:-name}" in uds) to="uds:$(sock_of "$4")" ;; ref) to="proj-$4 [3fa9c1]" ;; esac
  add "$1" --arg t "$(ago "$2")" --arg i "$3" --arg to "$to" --arg x "$5" \
    '{type:"assistant", timestamp:$t, message:{role:"assistant", stop_reason:"tool_use", content:[{type:"tool_use", id:("u" + $i), name:"SendMessage", input:{to:$to, message:$x}}]}}'
  add "$1" --arg t "$(ago "$2")" --arg i "$3" \
    '{type:"user", timestamp:$t, message:{role:"user", content:[{type:"tool_result", tool_use_id:("u" + $i), content:"sent"}]}, toolUseResult:{success:true, msg_id:$i}}'
}
worked() {  # worked <agent> <minutes ago>: a tool call that is not a message
  add "$1" --arg t "$(ago "$2")" '{type:"assistant", timestamp:$t, message:{role:"assistant", stop_reason:"tool_use", content:[{type:"tool_use", id:"w1", name:"Bash", input:{command:"true"}}]}}'
  add "$1" --arg t "$(ago "$2")" '{type:"user", timestamp:$t, message:{role:"user", content:[{type:"tool_result", tool_use_id:"w1", content:"ok"}]}}'
}
ended() { add "$1" --arg t "$(ago "$2")" '{type:"assistant", timestamp:$t, message:{role:"assistant", stop_reason:"end_turn", content:[{type:"text", text:"ok"}]}}'; }
apierr() {  # apierr <agent> <minutes ago> <error> [resetsAt]
  add "$1" --arg t "$(ago "$2")" --arg e "$3" --arg r "${4:-}" '{type:"assistant", timestamp:$t, isApiErrorMessage:true, error:$e,
    message:{role:"assistant", model:"<synthetic>", content:[{type:"text", text:"API Error"}]}} + (if $r != "" then {quotaLimits:{status:"rejected", resetsAt:($r | tonumber)}} else {} end)'
}
bookkeeping() {  # entries that follow the work and say nothing of it
  add "$1" --arg t "$(ago 0)" '{type:"system", subtype:"turn_duration", timestamp:$t}'
  add "$1" '{type:"cost-state"}'
}
clear_all() { local a; NOW=$(date +%s); for a in $(jq -r '.agents[].name' "$ST/team.json"); do : > "$TR/s-$a.jsonl"; rec "$a" idle; session "$a" startup 90; done; : > "$HD/tasks.jsonl"; }

watch() { (cd "$H" && hh-watch "$@"); }
pass() { out=$(watch --once 2>&1); assert_status "a pass runs" $? 0; }
items() { jq -r --arg a "$1" '.items[]? | select(.agent == $a) | .kind' "$HD/watch.json" 2>/dev/null | sort | tr '\n' ' '; }
listed() { assert_eq "$1" "$(items "$2")" "$3"; }   # listed <what> <agent> <kinds, each followed by a space>

for a in quiet replied; do member "$a"; done
member orchestrator orchestrator
for a in orchestrator quiet replied; do : > "$TR/s-$a.jsonl"; rec "$a" idle; done

echo "-- the head of the list"
assert_contains "with no state it never reads as all well" "$(watch --list 2>&1)" "never ran"
pass
assert_contains "after a pass" "$(watch --list 2>&1)" "last pass 0 min ago"
assert_contains "...nothing found is said with what was looked at" "$(watch --list 2>&1)" "nothing found in 3 sessions, 0 unknown"
jq '.last_pass -= 840' "$HD/watch.json" > "$T_TMP/w" && cp "$T_TMP/w" "$HD/watch.json"
case "$(watch --list 2>&1)" in *"NOT RUNNING"*) bad "a pass 14 minutes old reads as not running" ;; *"last pass 14 min ago"*) ok "a pass 14 minutes old is a running watcher's" ;; *) bad "no age in the head for a 14 minute old pass" ;; esac
jq '.last_pass -= 3600' "$HD/watch.json" > "$T_TMP/w" && cp "$T_TMP/w" "$HD/watch.json"
assert_contains "an old pass is a watcher that is not running" "$(watch --list 2>&1)" "NOT RUNNING"

echo "-- idle"
clear_all
got quiet 24 m1 orchestrator "do the thing SECRETWORD"; worked quiet 23; ended quiet 22
got replied 30 m2 orchestrator "do the thing"; worked replied 27; sent replied 25 r2 orchestrator "DONE: my answer"; ended replied 25
sent orchestrator 30 m1 quiet "do the thing SECRETWORD"; sent orchestrator 30 m2 replied "do the thing"
got orchestrator 25 r2 replied "DONE: my answer"; sent orchestrator 24 r3 replied "thanks"
got replied 24 r3 orchestrator "thanks"; ended replied 23
pass
listed "an agent that worked and never reported" quiet "idle "
assert_contains "...said as what was seen" "$(watch --list 2>&1)" "worked, then went quiet without reporting"
listed "...and one that answered is not listed" replied ""
assert_contains "the list names the agent" "$(watch --list 2>&1)" "quiet"
case "$(watch --list 2>&1)$(cat "$HD/watch.json")" in *SECRETWORD*) bad "message text is quoted" ;; *) ok "...and quotes no message text" ;; esac
clear_all
got quiet 19 m1 orchestrator "do the thing"; worked quiet 18; ended quiet 18; sent orchestrator 19 m1 quiet "do the thing"
pass; listed "quiet for eighteen minutes is not idle, whatever statusUpdatedAt says" quiet ""
clear_all
got quiet 30 m1 orchestrator "do the thing"; worked quiet 26; ended quiet 25; bookkeeping quiet; sent orchestrator 30 m1 quiet "do the thing"
pass; listed "bookkeeping entries do not count as work" quiet "idle "
clear_all
got quiet 30 m1 orchestrator "do the thing" attachment; worked quiet 26; ended quiet 25; sent orchestrator 30 m1 quiet "do the thing"
pass; listed "a message that arrived mid-turn counts" quiet "idle "
clear_all
ended quiet 40; apierr quiet 25 server_error
pass; listed "a turn that ended on an API error" quiet "idle "

echo "-- worked, then quiet"
clear_all; got quiet 30 m1 orchestrator "do"; sent quiet 29 r1 orchestrator "on it"; worked quiet 26; ended quiet 25; sent orchestrator 30 m1 quiet "do"
pass; listed "'on it', work and then silence" quiet "idle "
clear_all; got quiet 30 m1 orchestrator "do"; worked quiet 29; sent quiet 28 r1 orchestrator "DONE abc"; worked quiet 26; ended quiet 25
pass; listed "a DONE followed by tidying up" quiet ""
clear_all; got quiet 30 m1 orchestrator "for your information"; ended quiet 25
pass; listed "an FYI with no work after it" quiet ""
clear_all; got quiet 30 m1 orchestrator "do"; worked quiet 27; sent quiet 26 r1 orchestrator $'here it is\nDONE'; ended quiet 25
pass; listed "a report word only on a later line is no report" quiet "idle "
clear_all; got quiet 30 m1 orchestrator "do"; worked quiet 27; sent quiet 26 r1 replied "DONE abc"; ended quiet 25
pass; listed "a DONE sent to somebody else is no report to the orchestrator" quiet "idle "

clear_all; got quiet 30 m0 orchestrator "earlier"; worked quiet 29; got quiet 27 m1 orchestrator "wait"; ended quiet 25
pass; listed "work only before the orchestrator's last message" quiet ""
clear_all; got quiet 30 m1 orchestrator "do"; sent quiet 29 r1 orchestrator "on it"; ended quiet 25
pass; listed "a message sent is no work" quiet ""
clear_all; got quiet 30 x1 replied "look at this"; worked quiet 27; ended quiet 25
pass; listed "another agent's message makes nothing owed to the orchestrator" quiet ""

echo "-- an order from an address no running session has, as after the orchestrator restarted"
old_order() {  # old_order <agent> <minutes ago>
  add "$1" --arg t "$(ago "$2")" '{type:"user", timestamp:$t, isMeta:true, origin:{kind:"peer", msg_id:"g8", from:"uds:/tmp/cc-socks/1.sock", name:"proj-orchestrator", body:"do"}, message:{role:"user", content:"Another Claude session sent a message:"}}'
}
clear_all; old_order quiet 30; worked quiet 26; ended quiet 25
pass; listed "work and then silence: what is owed cannot be told" quiet "unknown "
clear_all; old_order quiet 20; worked quiet 19; ended quiet 18
pass; listed "not after eighteen quiet minutes" quiet ""
clear_all; old_order quiet 30; worked quiet 27; sent quiet 26 r1 orchestrator "DONE abc"; ended quiet 25
pass; listed "a report sent to the orchestrator by name ends it" quiet ""
clear_all; old_order quiet 30; ended quiet 25
pass; listed "no work after it, nothing owed" quiet ""

echo "-- a limit or an error the session has worked past"
clear_all; apierr quiet 40 rate_limit "$((NOW - 600))"; worked quiet 26; ended quiet 25
pass; listed "a limit that was worked past" quiet ""
clear_all; apierr quiet 40 server_error; worked quiet 26; ended quiet 25
pass; listed "an API error that was worked past" quiet ""

echo "-- the process id now belongs to another process"
clear_all; cp "$ST/team.json" "$T_TMP/team.saved"
jq '(.agents[] | select(.name == "quiet") | .pane_started) = "Mon Jan  1 00:00:00 2001"' "$ST/team.json" > "$ST/team.json.n" && mv "$ST/team.json.n" "$ST/team.json"
pass; listed "a live process with another start time is unknown" quiet "unknown "
cp "$T_TMP/team.saved" "$ST/team.json"

for form in uds ref; do
  clear_all; got quiet 24 m1 orchestrator "do"; worked quiet 23; sent quiet 23 r1 orchestrator "DONE here" "$form"; ended quiet 22; sent orchestrator 24 m1 quiet "do"; got orchestrator 23 r1 quiet "DONE here"; sent orchestrator 22 o2 replied "noted"
  pass; listed "a report sent by $form is a report" quiet ""
done

echo "-- quiet while busy, limited, unknown"
clear_all; ended quiet 33; rec quiet busy
pass; listed "busy and nothing written for 33 minutes" quiet "busy_quiet "
clear_all; ended quiet 33; rec quiet shell
pass; listed "a background job that has run that long is listed as quiet, never as idle" quiet "busy_quiet "
clear_all; ended quiet 27; rec quiet busy
pass; listed "busy and quiet for 27 minutes is not listed" quiet ""
clear_all; reset=$((NOW + 1800)); apierr quiet 25 rate_limit "$reset"; bookkeeping quiet
pass; listed "a usage limit" quiet "limited "
assert_eq "...with its reset time" "$(jq -r '.items[] | select(.kind == "limited") | .resets_at' "$HD/watch.json")" "$reset"
assert_contains "...and that it may run earlier" "$(watch --list 2>&1)" "may run earlier"
clear_all; rm -f "$CFG/sessions/$(pid_of quiet).json"
pass; listed "a session with no record is unknown, never dropped" quiet "unknown "
assert_contains "...and counted" "$(watch --list 2>&1)" "1 unknown"
clear_all; rec quiet idle '.kind = "background-thing"'
pass; listed "a kind that is not understood is unknown" quiet "unknown "
clear_all; rec quiet idle 'del(.status)'
pass; listed "a missing field is unknown" quiet "unknown "

clear_all; rm -f "$TR/s-quiet.jsonl"
pass; listed "a session with no transcript is unknown" quiet "unknown "

echo "-- a verdict that was not passed on"
for line in "DONE abc123" "REVIEW: PASS" "TESTS LOCKED abc123" "BLOCKED: needs a word" "TESTS READY abc123"; do
  clear_all; sent quiet 20 v1 orchestrator "$line"; got orchestrator 13 v1 quiet "$line"; ended orchestrator 12
  pass; listed "received '$line' and sent nothing since" orchestrator "unrelayed "
done
clear_all; sent quiet 20 v1 orchestrator "DONE abc"; got orchestrator 20 v1 quiet "DONE abc" attachment; ended orchestrator 15
pass; listed "...also when it arrived mid-turn" orchestrator "unrelayed "
clear_all; sent quiet 20 v1 orchestrator "DONE abc"; got orchestrator 20 v1 quiet "DONE abc"; sent orchestrator 15 o1 replied "next"
pass; listed "something was sent since: not listed" orchestrator ""
clear_all; sent quiet 20 v1 orchestrator "DONEGAL is a county"; got orchestrator 20 v1 quiet "DONEGAL is a county"; ended orchestrator 15
pass; listed "the word has to be whole" orchestrator ""
clear_all; line=$'all is well\nDONE abc'; sent quiet 13 v1 orchestrator "$line"; got orchestrator 13 v1 quiet "$line"; ended orchestrator 12
pass; listed "a verdict word only on a later line" orchestrator ""
clear_all; sent quiet 13 v1 orchestrator "DONE SECRETWORD"; got orchestrator 13 v1 quiet "DONE SECRETWORD"; ended orchestrator 12
pass
case "$(watch --list 2>&1)$(cat "$HD/watch.json" 2>/dev/null)" in *SECRETWORD*) bad "a verdict's text is quoted" ;; *) ok "a verdict's text is not quoted" ;; esac
assert_contains "what is listed is worded as something to check" "$(watch --list 2>&1)" "to check"
clear_all; sent quiet 8 v1 orchestrator "DONE abc"; got orchestrator 9 v1 quiet "DONE abc"; ended orchestrator 8
pass; listed "not before ten quiet minutes" orchestrator ""

cleared() {  # cleared <agent> <minutes ago>: the entry a typed /clear leaves at the head of the new transcript
  add "$1" --arg t "$(ago "$2")" '{type:"user", timestamp:$t, message:{role:"user", content:"<command-name>/clear</command-name>"}}'
  add "$1" --arg t "$(ago "$2")" '{type:"attachment", timestamp:$t, attachment:{type:"hook_success"}}'
}
echo "-- rotated and no GO"
clear_all; session quiet clear 12
pass; listed "a rotated agent with no message from its orchestrator" quiet "no_go "
typed() { add "$1" --arg t "$(ago "$2")" '{type:"user", timestamp:$t, origin:{kind:"human"}, message:{role:"user", content:"You are proj-quiet. Read the handoff."}}'; }
clear_all; session quiet clear 15; cleared quiet 14; typed quiet 14; ended quiet 13
pass; listed "the pickup line, its own turn that ends waiting, and no GO" quiet "no_go "
clear_all; session quiet clear 15; typed quiet 14; got quiet 12 x1 replied "for you"; ended quiet 11; sent replied 12 x1 quiet "for you"
pass; listed "a message from another agent is no GO" quiet "no_go "
clear_all; session quiet clear 8; typed quiet 8; ended quiet 7
pass; listed "a rotation eight minutes ago is not waited on yet" quiet ""
clear_all; session quiet startup 15
pass; listed "a session that was not rotated is not waited on" quiet ""
clear_all; session quiet clear 15; got quiet 12 g1 orchestrator "wait for the other one"; ended quiet 11; sent orchestrator 12 g1 quiet "wait for the other one"
pass; listed "a GO it ended a turn after, without a reply, is fine" quiet ""
clear_all; session quiet clear 15; got quiet 12 g1 orchestrator "go"; sent orchestrator 12 g1 quiet "go"
pass; listed "a GO with nothing of its own after it" quiet "no_go "

clear_all; session quiet clear 15
add quiet --arg t "$(ago 12)" '{type:"user", timestamp:$t, isMeta:true, origin:{kind:"peer", msg_id:"g9", from:"uds:/tmp/cc-socks/1.sock", name:"proj-orchestrator"}, message:{role:"user", content:"go"}}'
ended quiet 11
pass; listed "a message whose sender matches no live session is sender unknown, never no GO" quiet "unknown "
assert_contains "...and says so" "$(watch --list 2>&1)" "sender unknown"

echo "-- cleared and nothing started: nobody owes an orchestrator or the hub a GO"
clear_all; session orchestrator clear 8; cleared orchestrator 8
pass; listed "an orchestrator cleared eight minutes ago is not listed yet" orchestrator ""
clear_all; session orchestrator clear 12; cleared orchestrator 12
pass; listed "an orchestrator cleared, with the hook's line as context only" orchestrator "idle "
assert_contains "...said as what was seen" "$(watch --list 2>&1)" "cleared, nothing started since"
clear_all; session orchestrator clear 15; cleared orchestrator 15; ended orchestrator 14
pass; listed "one that started work is not listed" orchestrator ""
clear_all; session quiet clear 15; cleared quiet 15
pass; listed "for an agent the same is no GO" quiet "no_go "
member hub; : > "$TR/s-hub.jsonl"; rec hub idle '.name = "hub"'
jq -nc --arg p "$(pid_of hub)" --arg s "$(hh_lstart "$(pid_of hub)")" '{name:"hub", claude_pid:$p, claude_started:$s, session_id:"s-hub"}' > "$HD/hub.json"
jq 'del(.agents[] | select(.name == "hub"))' "$ST/team.json" > "$ST/team.json.n" && mv "$ST/team.json.n" "$ST/team.json"
clear_all; : > "$TR/s-hub.jsonl"; cleared hub 8
pass; listed "the hub, cleared eight minutes ago, not yet" hub ""
clear_all; : > "$TR/s-hub.jsonl"; cleared hub 12
pass; listed "the hub, cleared with nothing started since" hub "idle "
ended hub 14
pass; listed "...and working again, not listed" hub ""
rm -f "$HD/hub.json"

echo "-- the orchestrator and the hub's tasks"
task() { jq -nc --arg e "$1" '{id:"t1", project:"proj", event:$e, at:"2026-01-01T00:00:00Z"}' >> "$HD/tasks.jsonl"; }
clear_all; ended orchestrator 25; task asked; task handed
pass; listed "an open task, nobody working, the orchestrator idle" orchestrator "idle "
clear_all; ended orchestrator 25; jq -nc '{id:"t9", project:"elsewhere", event:"asked", at:"2026-01-01T00:00:00Z"}' >> "$HD/tasks.jsonl"
pass; listed "another project's open task is not this orchestrator's" orchestrator ""
clear_all; ended orchestrator 25; task asked; task question
pass; listed "a task that waits on the owner is not the orchestrator's" orchestrator ""
clear_all; ended orchestrator 25; task asked; task plan
pass; listed "...nor is a plan that waits on the owner" orchestrator ""
clear_all; ended orchestrator 25; task asked; task handed; rec quiet busy; ended quiet 1
pass; listed "somebody of the team is working" orchestrator ""

echo "-- it reads, and writes one file"
clear_all; got quiet 30 m1 orchestrator "do"; worked quiet 26; ended quiet 25; sent orchestrator 30 m1 quiet "do"
rm -f "$HD/watch.json"
sums() { find "$H" "$CFG" -type f ! -name watch.json -print | sort | xargs shasum; }
screens() { local a; for a in orchestrator quiet replied hub; do hh_tmux capture-pane -p -J -S - -t "=s-$a:"; done; }
before=$(sums); was=$(screens)
pass
assert_eq "nothing but watch.json changes" "$(sums)" "$before"
assert_eq "...and nothing is typed into any pane" "$(screens)" "$was"
assert_contains "--list --json gives the same state" "$(watch --list --json | jq -r '.items[].kind')" "idle"
hh_lock_try "$HD/watch.lock" "$(hh_holder_json $$)"
out=$(watch --once 2>&1); rc=$?
[ "$rc" -ne 0 ] && ok "a second watcher ends" || bad "a second watcher ran beside the first"
assert_contains "...saying so" "$out" "already"
hh_lock_release "$HD/watch.lock" $$

echo "-- what cannot be read is unknown, and the rest is still listed"
member gone; : > "$TR/s-gone.jsonl"; rec gone idle
clear_all; got gone 24 m1 orchestrator "do"; worked gone 23; ended gone 22; sent orchestrator 24 m1 gone "do"
hh_tmux kill-session -t =s-gone; sleep 0.5
pass; listed "the process is gone and its record stays" gone "unknown "
jq 'del(.agents[] | select(.name == "gone"))' "$ST/team.json" > "$ST/team.json.n" && mv "$ST/team.json.n" "$ST/team.json"
clear_all; got quiet 24 m1 orchestrator "do"; worked quiet 23; ended quiet 22; sent orchestrator 24 m1 quiet "do"; printf '{"type":"assist' >> "$TR/s-quiet.jsonl"
echo 'not json at all' > "$TR/s-replied.jsonl"
pass; listed "a half-written last line does not hide what is readable" quiet "idle "
listed "a transcript that is not JSON is unknown" replied "unknown "

echo "-- two projects, the same agent name"
r2=$(t_repo work/other); r2=$(cd "$r2" && pwd -P); ST2="$r2/$T_STATE"; mkdir -p "$ST2/team/quiet"
jq '{agents: [.agents[] | select(.name == "quiet")]}' "$ST/team.json" > "$ST2/team.json"
jq -nc --arg s s-quiet --arg t "$TR/s-quiet.jsonl" --arg at "$(ago 90)" '{session_id:$s, transcript_path:$t, source:"startup", at:$at}' > "$ST2/team/quiet/session.json"
jq '.projects += [{name:"other", home:"other", folders:["other"]}]' "$HD/projects.json" > "$HD/p.n" && mv "$HD/p.n" "$HD/projects.json"
clear_all; rec quiet idle 'del(.status)'
pass
assert_eq "each item carries its own project" "$(jq -r '[.items[] | select(.agent == "quiet") | .project] | sort | join(" ")' "$HD/watch.json" 2>/dev/null)" "other proj"

echo "-- a project with no hub above it"
r3=$(t_repo lone); r3=$(cd "$r3" && pwd -P); mkdir -p "$r3/$T_STATE"; echo '{"agents":[]}' > "$r3/$T_STATE/team.json"
(cd "$r3" && hh-watch --once >/dev/null 2>&1); assert_status "a pass runs there" $? 0
assert_contains "...and its list covers this project" "$(cd "$r3" && hh-watch --list 2>&1)" "this project"

echo "-- the line the owner runs, and the loop"
rm -f "$HD/watch.json"
assert_contains "--line prints the command to run" "$(watch --line)" "hh-watch --loop"
[ ! -e "$HD/watch.json" ] && ok "...and starts nothing" || bad "--line ran a pass"
(cd "$H" && exec hh-watch --loop >/dev/null 2>&1) & loop=$!; t_track "$loop"
i=0; while [ ! -e "$HD/watch.json" ] && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
[ -e "$HD/watch.json" ] && ok "--loop makes its first pass at once" || bad "no pass from --loop"
watch --list >/dev/null 2>&1; assert_status "--list is not refused beside a running loop" $? 0
watch --list --json 2>/dev/null | jq -e .items >/dev/null 2>&1; assert_status "...nor --list --json" $? 0
out=$(watch --once 2>&1); [ $? -ne 0 ] && ok "a pass beside a running loop is refused" || bad "a second watcher ran beside the loop"
assert_contains "...saying so" "$out" "already"
kill "$loop" 2>/dev/null; wait "$loop" 2>/dev/null
watch --once >/dev/null 2>&1; assert_status "once the loop has ended the next pass runs" $? 0

echo "-- from inside a project: that project's teams, its own state"
assert_contains "from the hub's folder the head says so" "$(watch --list 2>&1)" "every project of the hub"
rm -f "$HD/watch.json"
clear_all; got quiet 30 m1 orchestrator "do"; worked quiet 26; ended quiet 25; sent orchestrator 30 m1 quiet "do"; task asked; task handed
proj() { (cd "$r" && hh-watch "$@"); }
assert_contains "with no state there it never ran" "$(proj --list 2>&1)" "never ran"
proj --once >/dev/null 2>&1; assert_status "a pass runs there" $? 0
assert_contains "the state is in the project's folder" "$(jq -r '.items[] | .agent + " " + .kind' "$ST/watch.json" 2>/dev/null)" "quiet idle"
[ ! -e "$HD/watch.json" ] && ok "...and the hub's folder is left alone" || bad "it wrote the hub's state too"
assert_contains "the head says it covers this project" "$(proj --list 2>&1)" "this project"
assert_eq "the hub's tasks are not judged there" "$(jq -r '[.items[] | select(.agent == "orchestrator")] | length' "$ST/watch.json")" "0"
echo "-- a rotation says who is waited for"
echo role > "$T_TMP/impl.md"; echo rules > "$T_TMP/RULES.md"
(cd "$r" && hh-spawn --agent turned --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 8 >/dev/null 2>&1)
out=$(cd "$r" && hh-rotate turned --still 2 --settle 1 --max 20 2>/dev/null); assert_status "the agent is rotated" $? 0
assert_contains "...and hh-rotate says it waits for its GO" "$out" "waits for its GO"
r4=$(t_repo self); r4=$(cd "$r4" && pwd -P)
(cd "$r4" && hh-spawn --agent lead --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 8 >/dev/null 2>&1)
jq '.agents[0] |= . + {claude_pid: .pane_pid, claude_started: .pane_started}' "$r4/$T_STATE/team.json" > "$r4/$T_STATE/t.n" && mv "$r4/$T_STATE/t.n" "$r4/$T_STATE/team.json"
out=$(cd "$r4" && hh-rotate lead --still 2 --settle 1 --max 20 2>/dev/null); assert_status "the orchestrator is rotated" $? 0
case "$out" in *"waits for its GO"*) bad "...and is said to wait for a GO nobody owes it" ;; *) ok "...and nobody is said to owe it a GO" ;; esac
t_done

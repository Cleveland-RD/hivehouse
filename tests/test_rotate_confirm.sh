#!/usr/bin/env bash
# A rotation of an agent either really happened, and the fresh session has its pickup line, or it is reported as failed with the reason.
# The fake claude's session modes (tests/bin/claude) keep Claude Code's session record and transcript, so that a /clear that
# ran late, never ran, or left a pickup line nobody received can be told from one that worked.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
r=$(t_repo proj); cd "$r" || exit 2; echo role > "$T_TMP/impl.md"; echo rules > "$T_TMP/RULES.md"
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
CFG=$CLAUDE_CONFIG_DIR
spawn() {  # spawn <agent> <fake mode>
  hh_tmux set-environment -g HH_FAKE_CLAUDE "$2"
  hh-spawn --agent "$1" --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 8 >/dev/null 2>&1
  hh_tmux set-environment -g -u HH_FAKE_CLAUDE
  sleep 1; screen "$1" | grep -c 'GOT: ' > "$T_TMP/base.$1"; said "$(sid "$1" 2>/dev/null)" > "$T_TMP/said.$1"
}
member() { jq -r --arg a "$1" --arg k "$2" '.agents[] | select(.name == $a) | .[$k] // empty' $T_STATE/team.json; }
paneof() { member "$1" pane; }
screen() { hh_tmux capture-pane -p -J -S - -t "$(paneof "$1")"; }
log() { cat $T_STATE/rotate.log 2>/dev/null; }
cpid() { local p; p=$(member "$1" claude_pid); [ -n "$p" ] || p=$(member "$1" pane_pid); echo "$p"; }
sid() { jq -r .sessionId "$CFG/sessions/$(cpid "$1").json"; }
said() { jq -r 'select(.type == "user") | .message.content' "$CFG/projects/p/$1.jsonl" 2>/dev/null; }
typed() { echo $(( $(screen "$1" | grep -c 'GOT: ') - $(cat "$T_TMP/base.$1") )); }
given() { cat "$CFG/hook-$(cpid "$1").out" 2>/dev/null | grep -o "You are proj-$1\. Read" | grep -c .; }   # pickup lines the session hook gave
rot() { hh-rotate "$@" --still 2 --settle 1 2>"$T_TMP/rot.err"; }
err() { cat "$T_TMP/rot.err"; }
not_rotated() {  # not_rotated <agent>: logged as failed, never as rotated
  assert_contains "...logged as failed" "$(log | tail -1)" "FAILED $1 "
  assert_eq "...and never as rotated" "$(log | grep -c "rotated $1")" "0"
}

echo "-- confirmed"
spawn ok session; first=$(sid ok)
rot ok --max 20; assert_status "a clear that takes effect and a pickup that arrives" $? 0
assert_contains "...the fresh session has the pickup line" "$(said "$(sid ok)")" "You are proj-ok. Read"
[ "$(sid ok)" != "$first" ] && ok "...in a new session" || bad "the session id did not change"
assert_contains "...logged as rotated" "$(log | tail -1)" "rotated ok "
case "$(log | tail -1)$(err)" in *unconfirmed*) bad "a confirmed rotation reads as unconfirmed" ;; *) ok "...and nothing says unconfirmed" ;; esac
assert_eq "...and the session hook gives no second copy of the line" "$(given ok)" "0"
spawn chat chatty; rot chat --max 20; assert_status "a pickup line that is not the first entry is found" $? 0

echo "-- the clear runs late"
spawn late1 clearlate; echo 6 > "$CFG/clear-after"; first=$(sid late1)
rot late1 --max 30; assert_status "a clear that runs seconds later is waited for" $? 0
assert_eq "...nothing was typed into the old session" "$(said "$first")" "$(cat "$T_TMP/said.late1")"
assert_contains "...the new one has the pickup line" "$(said "$(sid late1)")" "You are proj-late1. Read"
assert_eq "...typed, not given by the session hook as well" "$(given late1)" "0"

echo "-- the clear never runs"
spawn lost clearlost; mkdir -p $T_STATE/team/lost; echo '{"session_id":"x","level":55}' > $T_STATE/team/lost/rotate-asked.json
rot lost --max 8; assert_status "a /clear that never takes effect exits 8" $? 8
assert_contains "...saying so" "$(err)" "did not take effect"
assert_eq "...and no pickup line was typed" "$(typed lost)" "0"
not_rotated lost
[ ! -e $T_STATE/team/lost/rotate-asked.json ] && ok "...and the Stop hook may ask again" || bad "the Stop hook's marker is still there"

echo "-- a rotation that works after one that failed"
spawn heal clearlost
rot heal --max 8; assert_status "it fails first" $? 8
touch "$CFG/heal"; rot heal --max 20; assert_status "the next one works" $? 0
assert_eq "...with one pickup line in all: typed" "$(typed heal)" "1"
assert_eq "...and none from the session hook for the failure before it" "$(given heal)" "0"

echo "-- a session cleared after the rotation was asked for is not cleared again"
spawn byhand session
( hh-rotate byhand --still 6 --settle 1 --max 30 >/dev/null 2>"$T_TMP/byhand.err"; echo $? > "$T_TMP/byhand.rc" ) & a=$!; sleep 2
# a /clear typed by hand while the rotation waits: the same process, a new session id
jq '.sessionId = "byhand2"' "$CFG/sessions/$(cpid byhand).json" > "$T_TMP/rec.n" && cp "$T_TMP/rec.n" "$CFG/sessions/$(cpid byhand).json"
wait $a
assert_contains "...to its caller" "$(cat "$T_TMP/byhand.err")" "cleared since"
assert_eq "the waiting rotation says so (exit 10)" "$(cat "$T_TMP/byhand.rc")" "10"
assert_eq "...types nothing" "$(screen byhand | grep -c CLEARED):$(typed byhand)" "0:0"
assert_contains "...and logs why" "$(log | grep ' byhand ' | grep -v pending | tail -1)" "cleared since"

echo "-- a clear by hand, hook and all, before the waiting rotation typed its own"
spawn xhand session
( hh-rotate xhand --still 6 --settle 1 --max 40 >/dev/null 2>"$T_TMP/xhand.err"; echo $? > "$T_TMP/xhand.rc" ) & a=$!; sleep 2
hh_tmux send-keys -t "$(paneof xhand)" -l /clear; hh_tmux send-keys -t "$(paneof xhand)" Enter
wait $a
assert_eq "the rotation does not clear it again" "$(cat "$T_TMP/xhand.rc")" "10"
assert_eq "the cleared session gets its pickup line, once in all (typed:hook)" "$(( $(typed xhand) + $(given xhand) ))" "1"

echo "-- the team's own orchestrator is told of no GO"
spawn own session
jq --arg t "$(hh_lstart "$(member own pane_pid)")" '(.agents[] | select(.name == "own")) |= (.claude_pid = .pane_pid | .claude_started = $t)' $T_STATE/team.json > $T_STATE/team.json.n && mv $T_STATE/team.json.n $T_STATE/team.json
( hh-rotate own --still 6 --settle 1 --max 30 >"$T_TMP/own.out" 2>&1; echo $? > "$T_TMP/own.rc" ) & a=$!; sleep 2
jq '.sessionId = "own2"' "$CFG/sessions/$(cpid own).json" > "$T_TMP/rec.n" && cp "$T_TMP/rec.n" "$CFG/sessions/$(cpid own).json"
wait $a
assert_eq "its rotation also ends with exit 10" "$(cat "$T_TMP/own.rc")" "10"
case "$(cat "$T_TMP/own.out")" in *"waits for its GO"*) bad "the orchestrator is said to wait for a GO" ;; *) ok "...and no GO is spoken of" ;; esac
jq '(.agents[] | select(.name == "own")) |= del(.claude_pid, .claude_started)' $T_STATE/team.json > $T_STATE/team.json.n && mv $T_STATE/team.json.n $T_STATE/team.json

echo "-- the first /clear lands while the second rotation still waits"
spawn xlate clearlate; echo 14 > "$CFG/clear-after"
rot xlate --max 6; assert_status "the first fails" $? 8
e=$(hh-rotate xlate --still 12 --settle 1 --max 40 2>&1); assert_status "the second does not clear again" $? 10
assert_contains "...and says the agent waits for its GO" "$e" "waits for its GO"
assert_eq "one pickup line in all" "$(( $(typed xlate) + $(given xlate) ))" "1"

echo "-- the pickup line is not received"
spawn deaf nopickup
rot deaf --max 8; assert_status "a pickup line that the new session never shows exits 9" $? 9
assert_contains "...saying so" "$(err)" "pickup not received"
sleep 2; assert_eq "...and it was typed once, not again" "$(typed deaf)" "1"
not_rotated deaf

echo "-- no session record to judge by"
spawn plain idle
rot plain --max 20; assert_status "without a session record it rotates as before" $? 0
assert_contains "...the log says it is unconfirmed" "$(log | tail -1)" "(unconfirmed)"
assert_contains "...and so does the caller's output" "$(err)" "unconfirmed"

echo "-- a clear that lands after the rotation gave up"
spawn slow clearlate; echo 20 > "$CFG/clear-after"
rot slow --max 8; assert_status "it fails when the wait ends" $? 8
i=0; while [ "$(given slow)" = 0 ] && [ $i -lt 30 ]; do sleep 1; i=$((i + 1)); done
assert_eq "the session then gets its pickup line from the session hook, once" "$(given slow)" "1"
assert_contains "...the log says it was given" "$(log | tail -1)" " given slow ("
assert_eq "...and never as rotated" "$(log | grep -c ' rotated slow')" "0"
echo 0 > "$CFG/clear-after"; hh_tmux send-keys -t "$(paneof slow)" -l /clear; hh_tmux send-keys -t "$(paneof slow)" Enter; sleep 3
assert_eq "a clear typed by hand afterwards gets nothing new" "$(given slow)" "1"
spawn hand session; hh_tmux send-keys -t "$(paneof hand)" -l /clear; hh_tmux send-keys -t "$(paneof hand)" Enter; sleep 3
assert_eq "...nor does one on an agent no rotation was asked for" "$(given hand)" "0"

echo "-- one rotation per agent"
spawn busy busy
( rot busy --max 12 >/dev/null ) & a=$!; sleep 2
e=$(hh-rotate busy --still 2 --settle 1 --max 12 2>&1 >/dev/null); assert_status "a second while one is pending is refused" $? 4
assert_contains "...saying so" "$e" "already pending"
assert_contains "...and logged" "$(log | tail -1)" "pending busy"
e=$(hh-self-rotate busy --still 2 --settle 1 --max 12 2>&1 >/dev/null); assert_status "hh-self-rotate tells its caller too" $? 4
assert_contains "...saying so" "$e" "already pending"
wait $a
hh-rotate busy --still 2 --settle 1 --max 3 >/dev/null 2>&1; assert_status "after it has ended the next is accepted" $? 1
spawn twice session
rot twice --max 20 >/dev/null & a=$!; hh-rotate twice --still 2 --settle 1 --max 20 >/dev/null 2>&1 & b=$!
wait $a; ra=$?; wait $b; rb=$?
assert_eq "two at the same moment: one runs, one is refused" "$(printf '%s\n' "$ra" "$rb" | sort | tr '\n' ' ')" "0 4 "
assert_eq "...and one pickup line is typed" "$(typed twice)" "1"

echo "-- a refusal is told to the caller"
spawn moved session; jq '(.agents[] | select(.name == "moved") | .pane_pid) = "1"' $T_STATE/team.json > $T_STATE/team.json.n && mv $T_STATE/team.json.n $T_STATE/team.json
e=$(hh-self-rotate moved --still 2 --settle 1 2>&1 >/dev/null); assert_status "hh-self-rotate on a pane that is not the recorded one" $? 6
assert_contains "...says why" "$e" "not the one recorded"
assert_contains "...and logs it" "$(log | tail -1)" "identity moved"

t_done

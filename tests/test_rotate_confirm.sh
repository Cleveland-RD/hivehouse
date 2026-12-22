#!/usr/bin/env bash
# A rotation either really happened, and the fresh session has its pickup line, or it is reported as failed with the reason.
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
}
member() { jq -r --arg a "$1" --arg k "$2" '.agents[] | select(.name == $a) | .[$k] // empty' $T_STATE/team.json; }
paneof() { member "$1" pane; }
screen() { hh_tmux capture-pane -p -J -S - -t "$(paneof "$1")"; }
log() { cat $T_STATE/rotate.log 2>/dev/null; }
cpid() { local p; p=$(member "$1" claude_pid); [ -n "$p" ] || p=$(member "$1" pane_pid); echo "$p"; }
sid() { jq -r .sessionId "$CFG/sessions/$(cpid "$1").json"; }
said() { jq -r 'select(.type == "user") | .message.content' "$CFG/projects/p/$1.jsonl" 2>/dev/null; }
typed() { screen "$1" | grep -c 'GOT: '; }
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
spawn chat chatty; rot chat --max 20; assert_status "a pickup line that is not the first entry is found" $? 0

echo "-- the clear runs late"
spawn late1 clearlate; echo 6 > "$CFG/clear-after"; first=$(sid late1)
rot late1 --max 30; assert_status "a clear that runs seconds later is waited for" $? 0
assert_eq "...nothing was typed into the old session" "$(said "$first")" ""
assert_contains "...the new one has the pickup line" "$(said "$(sid late1)")" "You are proj-late1. Read"

echo "-- the clear never runs"
spawn lost clearlost; mkdir -p $T_STATE/team/lost; echo '{"session_id":"x","level":55}' > $T_STATE/team/lost/rotate-asked.json
rot lost --max 8; assert_status "a /clear that never takes effect exits 8" $? 8
assert_contains "...saying so" "$(err)" "did not take effect"
assert_eq "...and no pickup line was typed" "$(typed lost)" "0"
not_rotated lost
[ ! -e $T_STATE/team/lost/rotate-asked.json ] && ok "...and the Stop hook may ask again" || bad "the Stop hook's marker is still there"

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

echo "-- the hub"
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P); P="$H/$T_HUB"
hub() { (cd "$H" && hh-hub "$@"); }
hub init >/dev/null
printf '# hub handoff\n\n## START HERE\nx\n' > "$P/memory/hub-handoff.md"
starthub() {  # starthub <fake mode>
  hh_tmux kill-session -t =hub 2>/dev/null; rm -f "$P/hub.json" "$P/rotate.log"
  hh_tmux set-environment -g HH_FAKE_CLAUDE "$1"; hh_tmux set-environment -g HH_FAKE_HUBSELF 1; hub start >/dev/null 2>&1
  hh_tmux set-environment -g -u HH_FAKE_CLAUDE; hh_tmux set-environment -g -u HH_FAKE_HUBSELF
  local i=0; while [ -z "$(jq -r '.pane // empty' "$P/hub.json" 2>/dev/null)" ] && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
}
hublog() { cat "$P/rotate.log" 2>/dev/null; }
await() { local i=0; while ! hublog | grep -q "$1" && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done; }
starthub session
hub rotate --still 2 --settle 1 --max 20 >/dev/null 2>&1; assert_status "the hub rotates" $? 0
await 'rotated hub'; assert_contains "...confirmed" "$(hublog | tail -1)" "rotated hub"
case "$(hublog | tail -1)" in *unconfirmed*) bad "a confirmed hub rotation reads as unconfirmed" ;; *) ok "...not unconfirmed" ;; esac
starthub clearlost
hub rotate --still 2 --settle 1 --max 8 >/dev/null 2>&1; await FAILED
assert_contains "a hub whose clear never runs is logged as failed" "$(hublog | tail -1)" "FAILED hub "
assert_contains "...and hh-hub context tells it" "$(hub context 2>&1)" "did not take effect"
starthub clearlate; echo 20 > "$CFG/clear-after"; hp=$(jq -r .claude_pid "$P/hub.json")
hub rotate --still 2 --settle 1 --max 8 >/dev/null 2>&1; await FAILED
i=0; while ! grep -q "You are hub\. Read" "$CFG/hook-$hp.out" 2>/dev/null && [ $i -lt 30 ]; do sleep 1; i=$((i + 1)); done
assert_eq "a hub whose clear lands late gets its pickup line from the session hook, once" "$(grep -c 'You are hub\. Read' "$CFG/hook-$hp.out" 2>/dev/null)" "1"
starthub session; jq '.pane_pid = "1"' "$P/hub.json" > "$P/hub.json.n" && mv "$P/hub.json.n" "$P/hub.json"
e=$(hub rotate --still 2 --settle 1 --max 8 2>&1 >/dev/null); assert_status "a hub pane that is not the recorded one is told to the caller" $? 6
assert_contains "...saying why" "$e" "not the one recorded"
assert_contains "...and logged" "$(hublog | tail -1)" "identity hub"
t_done

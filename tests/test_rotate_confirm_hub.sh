#!/usr/bin/env bash
# The hub's side of tests/test_rotate_confirm.sh: hh-hub rotate is confirmed, fails with the reason, or tells its caller.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
CFG=$CLAUDE_CONFIG_DIR
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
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
echo "-- cleared by hand while the hub's rotation waits"
starthub session; hp=$(jq -r .claude_pid "$P/hub.json")
hub rotate --still 6 --settle 1 --max 30 >/dev/null 2>&1; sleep 2
jq '.sessionId = "byhand2"' "$CFG/sessions/$hp.json" > "$T_TMP/rec.n" && cp "$T_TMP/rec.n" "$CFG/sessions/$hp.json"
await 'cleared since'
assert_contains "it is not cleared again, and the log says why" "$(hublog | tail -1)" "cleared since"
assert_eq "...nothing was typed" "$(hh_tmux capture-pane -p -J -S - -t "$(jq -r .pane "$P/hub.json")" | grep -cE 'CLEARED|GOT: ')" "0"
echo "-- a clear by hand, hook and all, before the hub's waiting rotation typed its own"
starthub session; hp=$(jq -r .claude_pid "$P/hub.json"); hpane=$(jq -r .pane "$P/hub.json")
got() { hh_tmux capture-pane -p -J -S - -t "$hpane" | grep -c 'GOT: '; }
sleep 1; base=$(got)
hub rotate --still 6 --settle 1 --max 40 >/dev/null 2>&1; sleep 2
hh_tmux send-keys -t "$hpane" -l /clear; hh_tmux send-keys -t "$hpane" Enter
await 'cleared since'
assert_contains "it is not cleared again" "$(hublog | tail -1)" "cleared since"
sleep 3; assert_eq "...and the hub gets its pickup line, once in all (typed + hook)" "$(( $(got) - base + $(grep -o 'You are hub\. Read' "$CFG/hook-$hp.out" 2>/dev/null | grep -c .) ))" "1"
starthub session; jq '.pane_pid = "1"' "$P/hub.json" > "$P/hub.json.n" && mv "$P/hub.json.n" "$P/hub.json"
e=$(hub rotate --still 2 --settle 1 --max 8 2>&1 >/dev/null); assert_status "a hub pane that is not the recorded one is told to the caller" $? 6
assert_contains "...saying why" "$e" "not the one recorded"
assert_contains "...and logged" "$(hublog | tail -1)" "identity hub"
t_done

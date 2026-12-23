#!/usr/bin/env bash
# What is left after a rotation that did not end well, and what counts as a pickup line received.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
CFG=$CLAUDE_CONFIG_DIR; mkdir -p "$CFG/projects/p" "$CFG/sessions" "$T_TMP/cl"
LINE="You are proj-a. Read /x/handoffs/a.md from the top: its START HERE block is your prompt."

echo "-- a line typed while a turn was starting is stored as a queued command"
jq -nc --arg l "$LINE" '{type:"attachment", attachment:{type:"queued_command", prompt:$l, origin:{kind:"human"}}}' > "$CFG/projects/p/q1.jsonl"
hh_pickup_seen q1 "$LINE"; assert_status "it counts as received" $? 0
jq -nc --arg l "$LINE" '{type:"attachment", attachment:{type:"queued_command", prompt:$l, origin:{kind:"peer"}}}' > "$CFG/projects/p/q2.jsonl"
hh_pickup_seen q2 "$LINE" && bad "another session's message counted" || ok "...but not when another session sent it"

echo "-- what the session hook still owes after each ending"
note="$T_TMP/note"
ending() {  # ending <what happens>: the rotation function over stubs; prints "<exit>:<note left or not>"
  rm -f "$note" "$T_TMP/sid" "$T_TMP/n"
  ( echo s1 > "$T_TMP/sid"; how=$1
    wait_idle() { echo x >> "$T_TMP/n"
      # the session hook takes the note during the wait, and the wait then ends busy or on a dialog
      case "$how" in given-busy) hh_rotate_claim "$note"; return 1 ;; given-dialog) hh_rotate_claim "$note"; return 3 ;; busy) return 1 ;; esac
      [ "$how" != cleared-before ] || echo s2 > "$T_TMP/sid"; [ "$how" != busy-after ] || [ "$(grep -c . "$T_TMP/n")" -lt 2 ]; }
    hh_session_record() { cat "$T_TMP/sid"; }
    hh_tmux_on() { case "$*" in *' /clear') [ "$how" = no-clear ] || echo s2 > "$T_TMP/sid" ;; esac; }
    hh_pane_text() { :; }; hh_pane_there() { true; }; sleep() { :; }
    hh_pickup_seen() { [ "$how" != unseen ]; }
    v() { true; }; p() { echo line; }
    hh_rotate_pane %1 "" 0 2 0 v p 123 "$note"; printf '%s:' $? )
  [ -f "$note" ] && echo owed || echo nothing
}
assert_eq "rotated: nothing" "$(ending fine)" "0:nothing"
assert_eq "cleared, never idle again, no line typed: still owed" "$(ending busy-after)" "7:owed"
assert_eq "typed and not seen: still owed" "$(ending unseen)" "9:owed"
assert_eq "cleared since: left for the hook, which may not have run yet" "$(ending cleared-before)" "10:owed"

assert_eq "never idle, nothing typed: still owed" "$(ending busy)" "1:owed"
assert_eq "the /clear did not take effect: still owed" "$(ending no-clear)" "8:owed"
assert_eq "the hook gave it and the wait then ends busy: nothing more is owed" "$(ending given-busy)" "1:nothing"
assert_eq "the hook gave it and the wait then ends on a dialog: nothing more is owed" "$(ending given-dialog)" "5:nothing"

echo "-- the hub's hook: the line a rotation would type, and the log says it was given, not that a rotation was confirmed"
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P); P="$H/$T_HUB"
(cd "$H" && hh-hub init >/dev/null)
mkdir -p "$H/$T_STATE/$T_CUSTOM/rules"; chmod 755 "$H/$T_STATE" "$H/$T_STATE/$T_CUSTOM" "$H/$T_STATE/$T_CUSTOM/rules"
printf 'CUSTOM-PICKUP {name}\n' > "$H/$T_STATE/$T_CUSTOM/rules/hub-pickup.md"; chmod 644 "$H/$T_STATE/$T_CUSTOM/rules/hub-pickup.md"
printf '2026-01-01T00:00:00Z FAILED hub the /clear did not take effect\n' > "$P/rotate.log"
cat > "$T_TMP/cl/claude" <<'CL'
echo $$ > "$2/rotate-owed"
printf '{"cwd":"%s","source":"clear","session_id":"s9"}' "$1" | hh-session-hook
CL
jq -nc '{name:"hub"}' > "$P/hub.json"
out=$(cd "$H" && env -u HH_PROJECT bash "$T_TMP/cl/claude" "$H" "$P" 2>/dev/null)
assert_contains "the owner's own pickup line" "$out" "CUSTOM-PICKUP hub"
assert_contains "the failed rotation is no longer the last word" "$(tail -1 "$P/rotate.log")" " given hub ("
assert_contains "...which says what is not known" "$(tail -1 "$P/rotate.log")" "nothing says a turn started"
assert_eq "...and never the word of a confirmed rotation" "$(grep -c ' rotated hub' "$P/rotate.log")" "0"
assert_contains "hh-hub context shows it" "$(cd "$H" && env -u HH_PROJECT hh-hub context 2>&1)" "last rotate: "
assert_contains "...with its word" "$(cd "$H" && env -u HH_PROJECT hh-hub context 2>&1)" " given hub ("

echo "-- options before the agent's name"
r=$(t_repo proj); cd "$r" || exit 2; echo role > "$T_TMP/impl.md"; echo rules > "$T_TMP/RULES.md"
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
hh-spawn --agent a --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 8 >/dev/null 2>&1
hh-self-rotate --still 8 --settle 1 --max 3 a >/dev/null 2>&1; assert_status "accepted" $? 0
[ -d "$T_STATE/team/a/rotate.lock" ] && ok "...the agent is the one locked" || bad "the lock is not the agent's"
hh-rotate a --still 2 --settle 1 --max 3 >/dev/null 2>&1; assert_status "...so a second rotation of it is refused" $? 4
i=0; while [ -d "$T_STATE/team/a/rotate.lock" ] && [ $i -lt 30 ]; do sleep 1; i=$((i + 1)); done
cd "$HH_REPO_ROOT" || exit 2
t_done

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
    wait_idle() { echo x >> "$T_TMP/n"; [ "$how" != cleared-before ] || echo s2 > "$T_TMP/sid"; [ "$how" != busy-after ] || [ "$(grep -c . "$T_TMP/n")" -lt 2 ]; }
    hh_session_record() { cat "$T_TMP/sid"; }
    hh_tmux_on() { case "$*" in *' /clear') echo s2 > "$T_TMP/sid" ;; esac; }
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

echo "-- the hub's hook: the line a rotation would type, and the log says it was given"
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
assert_contains "the failed rotation is no longer the last word" "$(tail -1 "$P/rotate.log")" "rotated hub"

cd "$HH_REPO_ROOT" || exit 2
t_done

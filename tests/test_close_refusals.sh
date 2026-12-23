#!/usr/bin/env bash
# What refuses to close an orchestrator's session (hh-self-close and hh-hub close): anything still owed, or that cannot be told.
. "$(dirname "$0")/close_lib.sh"

for FORM in self hub; do
  echo "-- $FORM: an agent of the team runs"
  reset; member "$r" impl a stays 0
  refused "an agent of the team runs" 4 "impl is running"
  reset; member "$WT" side s stays 0
  refused "an agent of a worktree's team runs" 4 "side is running"
  reset; edit '.agents += [{name:"impl", pane:"%999"}]'
  refused "an agent nothing proves stopped" 4 "impl"
  reset; member "$r" impl a stays 0; edit "(.agents[] | select(.name == \"impl\") | .socket) = \"$T_TMP/nowhere.sock\""
  refused "an agent whose process is alive while no tmux answers for its pane" 4 "cannot tell whether impl"
  reset; member "$r" impl a stays 0; hh_tmux kill-session -t =a; sleep 1
  close; assert_status "$FORM: an agent that has ended does not hold it" $? 0
  finished; assert_eq "...typed" "$(exits)" "1"

  echo "-- $FORM: a hub task of the project is open"
  reset; task proj-2 proj asked
  refused "a task asked and not done" 4 "proj-2"
  for ev in plan question blocked; do
    reset; task proj-2 proj "$ev"
    refused "a task that waits on the owner ($ev) is open too" 4 "proj-2"
  done
  reset; task proj-2 proj asked; task proj-2 proj note
  refused "a note after an open event does not close it" 4 "proj-2"
  reset; printf 'not json\n' >> "$HD/tasks.jsonl"
  refused "a ledger that cannot be read" 4 "tasks.jsonl"

  echo "-- $FORM: background work"
  reset; record "$(cpid)" s1 proj-orchestrator shell
  refused "a session with a background command is not typed into" 4 "background"

  for f in 'del(.status)' '.status = "resting"'; do
    reset; jq "$f" "$CLAUDE_CONFIG_DIR/sessions/$(cpid).json" > "$T_TMP/rec" && cp "$T_TMP/rec" "$CLAUDE_CONFIG_DIR/sessions/$(cpid).json"
    MAX=8 close; finished
    assert_contains "$FORM: a record with $f: nothing says it is idle" "$(log)" "does not say it is idle"
    assert_eq "...nothing typed" "$(typed)" ""
  done
  reset gated-exits; record "$(cpid)" s1 proj-orchestrator busy; close; assert_status "$FORM: a turn still running at the call is accepted" $? 0
  sleep 2; record "$(cpid)" s1 proj-orchestrator shell; : > "$FLAG"
  stopped "...and a background command left when it ends stops the close" "background"

  echo "-- $FORM: a rotation is pending"
  reset; hh_lock_try "$ST/team/orchestrator/rotate.lock" "$(hh_holder_json $$)"
  refused "its own rotation is pending" 4 "rotation"
  hh_lock_release "$ST/team/orchestrator/rotate.lock" $$
  reset; hh_lock_try "$ST/team/impl/rotate.lock" "$(hh_holder_json $$)"
  refused "an agent's rotation is pending" 4 "rotation"
  hh_lock_release "$ST/team/impl/rotate.lock" $$
  reset; sleep 0 & gone=$!; j=$(hh_holder_json "$gone"); wait "$gone"; hh_lock_try "$ST/team/impl/rotate.lock" "$j"
  close; assert_status "$FORM: a lock whose process is gone is no pending rotation" $? 0
  finished; assert_eq "...typed" "$(exits)" "1"

  echo "-- $FORM: the handoff was not saved in this session"
  reset; touch -t 202001010000 "$HANDOFF"
  refused "a handoff older than the session" 4 "handoff"
  reset; rm -f "$HANDOFF"
  refused "no handoff at all" 4 "handoff"
  reset; rm -f "$ST/team/orchestrator/session.json"
  refused "no record of when the session started" 4 "handoff"
  reset; record "$(cpid)" s2 proj-orchestrator
  refused "the session record is of another session than the one that started" 4 "handoff"
  reset; printf '## START HERE\n' > "$r/docs/h.md"; edit '(.agents[] | select(.name == "orchestrator") | .handoff) = "docs/h.md"'; touch -t 202001010000 "$HANDOFF"
  close; assert_status "$FORM: the recorded handoff path is the one read, saved in this session" $? 0
  finished; assert_eq "...typed" "$(exits)" "1"
  reset; printf '## START HERE\n' > "$r/docs/h.md"; edit '(.agents[] | select(.name == "orchestrator") | .handoff) = "docs/h.md"'; touch -t 202001010000 "$r/docs/h.md"
  refused "the recorded handoff is old though the default one is new" 4 "handoff"

  echo "-- $FORM: the pane is not the recorded one"
  reset; edit '(.agents[] | select(.name == "orchestrator") | .pane_started) = "Thu Jan  1 00:00:00 1970"'
  if [ "$FORM" = self ]; then refused "another process in the pane" 6 "not the one recorded"
  else refused "another process in the pane" 4 "not recorded"; fi
done

FORM=self
echo "-- the detached copy is the close's own"
reset
(cd "$r" && hh-self-close --detached "$r" orchestrator 1 5 >"$T_TMP/out" 2>&1); [ $? -ne 0 ] && ok "called directly it ends non-zero" || bad "a direct --detached call succeeded"
assert_eq "...and types nothing" "$(typed)" ""
assert_eq "...nor ends the session" "$(exits)" "0"
(cd "$r" && hh-self-close --detached "$r" orchestrator 1 5 >/dev/null 2>&1); assert_status "there is no --detached to call: a usage error" $? 64
# a caller that takes the orchestrator's lock for itself through the library, and brings its own empty ledger, while a task is open
mkdir -p "$T_TMP/fake/$T_HUB"; : > "$T_TMP/fake/$T_HUB/tasks.jsonl"
cat > "$T_TMP/forge.sh" <<'EOF'
. "$1/bin/hh-lib.sh"
hh_lock_try "$2/$3/team/orchestrator/rotate.lock" "$(hh_holder_json $$)" || exit 9
exec "$1/bin/hh-self-close" --detached "$2" orchestrator 1 20 "$4" x
EOF
for how in "a script file" inline; do
  reset; task proj-2 proj asked
  if [ "$how" = inline ]; then bash -c "$(cat "$T_TMP/forge.sh")" forge "$HH_REPO_ROOT" "$r" "$T_STATE" "$T_TMP/fake" >"$T_TMP/out" 2>&1
  else bash "$T_TMP/forge.sh" "$HH_REPO_ROOT" "$r" "$T_STATE" "$T_TMP/fake" >"$T_TMP/out" 2>&1; fi
  [ $? -ne 0 ] && ok "a forged --detached call from $how ends non-zero" || bad "a forged --detached call from $how succeeded"
  sleep 4; assert_eq "...types nothing" "$(typed)" ""
  case "$(log)" in *" closed orchestrator"*) bad "...and it closed the orchestrator" ;; *) ok "...and closes nothing" ;; esac
done

echo "-- a team record that cannot be read"
reset; printf 'not json\n' > "$WT/$T_STATE/team.json"
refused "another root's team.json is not readable: whether an agent runs cannot be told" 4 "cannot be read"

echo "-- a session cleared during the wait, its new start recorded and a handoff saved in it"
reset gated-exits; close; assert_status "accepted" $? 0
sleep 2; record "$(cpid)" s2 proj-orchestrator; jq -nc --arg at "$(iso_ago 0)" '{session_id:"s2", transcript_path:"/nowhere", source:"clear", at:$at}' > "$ST/team/orchestrator/session.json"
sleep 1; touch "$HANDOFF"; : > "$FLAG"
stopped "the new session is not the one the close was asked for" "cleared since"

echo "-- closing is pre-approved nowhere"
n=$(grep -rhE 'allowed-tools:|^ALLOWED=' "$HH_REPO_ROOT/skills" "$HH_REPO_ROOT/bin/hh-spawn" | grep -cE 'hh-self-close|hh-hub close|hh-hub c?\*|Bash\(hh-hub \*\)')
assert_eq "no skill and no agent setting lists a close command" "$n" "0"

t_done

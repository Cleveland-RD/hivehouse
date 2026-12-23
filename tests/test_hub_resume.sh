#!/usr/bin/env bash
# The hub after `claude --resume` in the same pane: a new process, the same conversation. The session hook records the new
# process, so that hh-hub rotate and the Stop hook's ask work again without a hand-run hh-hub self; only a Claude proven to
# be the recorded hub (the recorded one gone, the same pane, pane process and server, the same session) takes the record.
# And hh-hub rotate is refused while one is pending.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
H="$T_TMP/work"; mkdir -p "$H/$T_HUB/memory" "$T_TMP/cl" "$CLAUDE_CONFIG_DIR/projects/p" "$CLAUDE_CONFIG_DIR/sessions"; H=$(cd "$H" && pwd -P)
HJ="$H/$T_HUB/hub.json"; LOGF="$H/$T_HUB/rotate.log"; ROOT=$HH_REPO_ROOT
echo '{"projects":[]}' > "$H/$T_HUB/projects.json"
printf '# hub handoff\n\n## START HERE\nx\n' > "$H/$T_HUB/memory/hub-handoff.md"
FIX="$HH_REPO_ROOT/tests/fixtures/transcript.jsonl"   # reads 50 percent of a 200000 window
for s in s1 s2 s3; do cp "$FIX" "$CLAUDE_CONFIG_DIR/projects/p/$s.jsonl"; done
export H T_TMP ROOT

# A stand-in for one run of Claude Code: a bash script named claude. It writes Claude Code's record of the session, does what
# <do> says (self: hh-hub self; resume, clear: the SessionStart hook with that source; then the Stop hook), and then becomes
# tests/bin/claude in the same process: a prompt box that understands /clear.
cat > "$T_TMP/cl/claude" <<'CL'
#!/usr/bin/env bash
sid=$1; do=$2; tag=$3; mode=${4:-idle}
cd "$H" || exit 9
jq -nc --argjson p "$$" --arg s "$sid" '{pid:$p, sessionId:$s, name:"hub"}' > "$CLAUDE_CONFIG_DIR/sessions/$$.json"
hook() { jq -nc --arg c "$H" --arg s "$1" --arg src "$2" '{cwd:$c, session_id:$s, source:$src, hook_event_name:"SessionStart"}' | hh-session-hook; }
case "$do" in
  resume-clear) hook "$sid" resume >/dev/null 2>&1
    jq -nc --argjson p "$$" '{pid:$p, sessionId:"s3", name:"hub"}' > "$CLAUDE_CONFIG_DIR/sessions/$$.json"
    hook s3 clear >/dev/null 2>&1 ;;
  nest) bash "$T_TMP/cl/claude" s1 resume "$tag.in" bare </dev/null >/dev/null 2>&1 ;;   # a second Claude, started by this one
  self) hh-hub self --name hub --window 200000 >/dev/null 2>"$T_TMP/$tag.err" ;;
  none) ;;
  *) hook "$sid" "$do" > "$T_TMP/$tag.hook" 2>&1
     printf '{"session_id":"%s","hook_event_name":"Stop","stop_hook_active":false}' "$sid" | CLAUDE_PLUGIN_OPTION_ROTATE_AT_PERCENT=50 hh-stop-hook > "$T_TMP/$tag.stop" 2>&1 ;;
esac
# the idle fake's /clear gives no new session id, so it keeps no session record: a rotation of it is not judged by one
rm -f "$CLAUDE_CONFIG_DIR/sessions/$$.json"
echo $$ > "$T_TMP/$tag.pid"
HH_FAKE_CLAUDE=$mode exec bash "$ROOT/tests/bin/claude"
CL
# the pane's own process, the owner's shell: it runs what is asked of it, one Claude after another
cat > "$T_TMP/pane.sh" <<'PANE'
q=$1
while :; do
  if [ -f "$q" ]; then line=$(cat "$q"); rm -f "$q"; printf '\033[2J\033[H'; tmux clear-history; eval "$line"; fi
  sleep 0.1
done
PANE
hh_tmux new-session -d -x 200 -y 50 -s hubpane "bash '$T_TMP/pane.sh' '$T_TMP/q1'"
hh_tmux new-session -d -x 200 -y 50 -s other "bash '$T_TMP/pane.sh' '$T_TMP/q2'"
P1=$(hh_tmux list-panes -t =hubpane -F '#{pane_id}'); CUR1=""; CUR2=""; N=0
waitfile() { local i; for i in $(seq 100); do [ -s "$1" ] && return 0; sleep 0.1; done; return 1; }
gone() { local i; [ -n "$1" ] || return 0; kill "$1" 2>/dev/null; for i in $(seq 50); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.1; done; return 1; }
claude_in() {  # claude_in <queue 1|2> <session id> <do> [mode]: starts that Claude in that pane; sets CL (its pid) and TAG
  N=$((N + 1)); TAG="r$N"
  printf '%s\n' "${PREFIX:-}bash '$T_TMP/cl/claude' '$2' '$3' '$TAG' '${4:-idle}'" > "$T_TMP/q$1"
  waitfile "$T_TMP/$TAG.pid" || { bad "the stand-in $TAG did not start"; CL=""; return 1; }
  CL=$(cat "$T_TMP/$TAG.pid"); t_track "$CL"
  eval "CUR$1=$CL"
}
field() { jq -r --arg k "$1" '.[$k] // empty' "$HJ"; }
screen() { hh_tmux capture-pane -p -J -S - -t "$P1"; }
reason() { jq -r '.reason // empty' "$T_TMP/$TAG.stop" 2>/dev/null; }
hub() { (cd "$H" && hh-hub "$@"); }
rotations() { local n; n=$(grep -c 'rotated hub' "$LOGF" 2>/dev/null); echo "${n:-0}"; }
wait_rotations() { local i; for i in $(seq 120); do [ "$(rotations)" -ge "$1" ] && { sleep 1; return 0; }; sleep 0.25; done; return 1; }

claude_in 1 s1 self; FIRST=$CL
assert_eq "the hub records itself" "$(field claude_pid)" "$FIRST"
assert_eq "...in its pane" "$(field pane)" "$P1"
cp "$HJ" "$T_TMP/hub.first"
gone "$FIRST" || bad "the first Claude did not end"

echo "-- resumed in the same pane"
sleep 1; claude_in 1 s1 resume; SECOND=$CL
assert_eq "the record names the resumed Claude" "$(field claude_pid)" "$SECOND"
assert_eq "...with its start time" "$(field claude_started)" "$(hh_lstart "$SECOND")"
assert_eq "...and nothing else of it changed" "$(jq -S 'del(.claude_pid, .claude_started, .at)' "$HJ")" "$(jq -S 'del(.claude_pid, .claude_started, .at)' "$T_TMP/hub.first")"
assert_contains "...and it is told it is the hub" "$(cat "$T_TMP/$TAG.hook")" "This session is the owner's hivehouse hub"
assert_contains "the Stop hook asks it to rotate" "$(reason)" "hh-hub rotate"
hub rotate --still 2 --settle 1 --max 30 >"$T_TMP/rot.out" 2>&1; assert_status "it rotates" $? 0
wait_rotations 1 && ok "...the rotation is done" || bad "no rotation: $(tail -1 "$LOGF" 2>/dev/null) $(cat "$H/$T_HUB/rotate.out" 2>/dev/null)"
assert_contains "...its pane was cleared" "$(screen)" "CLEARED"

echo "-- after a /clear the conversation has a new id, which the record follows"
gone "$SECOND"; sleep 1
claude_in 1 s1 resume; THIRD=$CL; gone "$THIRD"; sleep 1
cp "$HJ" "$T_TMP/hub.third"
# the recorded, live Claude itself runs the hook after a /clear: one process that resumes, then clears to a new session id
claude_in 1 s1 resume-clear; CLEARED_PID=$CL
assert_eq "after its own /clear the record holds the new session id" "$(field session_id)" "s3"
assert_eq "...of the same Claude" "$(field claude_pid)" "$CLEARED_PID"
assert_contains "...and the start line hh-hub back prints resumes that conversation, not the one before the clear" "$(hub back 2>&1)" "--resume s3"
jq -nc --argjson p "$CLEARED_PID" '{pid:$p, sessionId:"s3", name:"hub"}' > "$CLAUDE_CONFIG_DIR/sessions/$CLEARED_PID.json"
jq '.session_id = "s1"' "$HJ" > "$HJ.n" && mv "$HJ.n" "$HJ"
assert_contains "...the live session's record wins over an id hub.json kept, were the hook not to run" "$(hub back 2>&1)" "--resume s3"
jq '.session_id = "s3"' "$HJ" > "$HJ.n" && mv "$HJ.n" "$HJ"
# the pid alone proves nothing: after a restart another process can hold it, and its conversation is not the hub's
cp "$HJ" "$HJ.kept"; jq '.claude_started = "Thu Jan  1 00:00:00 1970" | .session_id = "s1"' "$HJ.kept" > "$HJ"
assert_contains "a process with the recorded pid and another start time is not asked: hub.json's id" "$(hub back 2>&1)" "--resume s1"
cp "$HJ.kept" "$HJ"
rm -f "$CLAUDE_CONFIG_DIR/sessions/$CLEARED_PID.json"
assert_eq "...one reading for the three lines that name it (away, away-args, back)" "$(grep -c 'sid=$(hh_hub_session "$root")' "$HH_REPO_ROOT/bin/hh-hub")" "3"
claude_in 2 s2 clear; gone "$CUR2"
assert_eq "another Claude's /clear changes nothing while the hub lives" "$(field session_id):$(field claude_pid)" "s3:$CLEARED_PID"
gone "$CLEARED_PID"; sleep 1
claude_in 1 s3 resume; AGAIN=$CL
assert_eq "so a resume after a rotation is recorded too" "$(field claude_pid)" "$AGAIN"
gone "$AGAIN"

echo "-- a Claude that is not proven to be the recorded hub never takes the record"
# each case starts from the first record, whose Claude is gone
# (the Stop hook asks once a session, so each case starts unasked: else "not asked" proves nothing)
fresh() { rm -f "$H/$T_HUB/rotate-asked.json"; cp "$T_TMP/hub.first" "$HJ"; [ -z "${1:-}" ] || { jq "$1" "$HJ" > "$HJ.n" && cp "$HJ.n" "$HJ"; }; cp "$HJ" "$T_TMP/hub.before"; }
kept() { assert_eq "$1: the record is left alone" "$(jq -S . "$HJ")" "$(jq -S . "$T_TMP/hub.before")"; case "$(reason)" in *"hh-hub rotate"*) bad "...and the Stop hook asked it to rotate" ;; *) ok "...and it is not asked to rotate" ;; esac; }
fresh; claude_in 1 s2 resume; kept "another session in the hub's pane"; gone "$CUR1"
fresh 'del(.session_id)'; claude_in 1 s1 resume; kept "a record with no session id"; gone "$CUR1"
fresh; claude_in 2 s1 resume; kept "the same session in another pane"; gone "$CUR2"
fresh '.pane_pid = "1"'; claude_in 1 s1 resume; kept "a pane whose process is not the recorded one"; gone "$CUR1"
fresh '.pane_started = "Mon Jan  1 00:00:00 2001"'; claude_in 1 s1 resume; kept "a pane whose process started at another time"; gone "$CUR1"
fresh '.socket = "'"$T_TMP"'/elsewhere.sock"'; claude_in 1 s1 resume; kept "a pane of another server"; gone "$CUR1"
fresh 'del(.pane, .socket, .pane_pid, .pane_started)'; claude_in 1 s1 resume; kept "a record with no pane"; gone "$CUR1"
claude_in 2 s2 none; LIVE=$CL
fresh '.claude_pid = "'"$LIVE"'" | .claude_started = "'"$(hh_lstart "$LIVE")"'"'; claude_in 1 s1 resume; kept "while the recorded Claude lives"; gone "$CUR1"; gone "$LIVE"
# a process that carries the pane's variables and is not inside the pane (a background job): run from this shell
# It waits until it has no parent left, so that no Claude running this test is above it: the pane check alone has to refuse it.
printf 'i=0; while [ "$(ps -o ppid= -p $$ | tr -d " ")" != 1 ]; do i=$((i + 1)); [ $i -lt 100 ] || exit 1; sleep 0.1; done\nexec bash "$T_TMP/cl/claude" s1 resume "$1" bare\n' > "$T_TMP/detached.sh"
fresh; N=$((N + 1)); TAG="r$N"
( TMUX="$HH_TMUX_SOCKET,1,0" TMUX_PANE="$P1" bash "$T_TMP/detached.sh" "$TAG" </dev/null >/dev/null 2>&1 & )
waitfile "$T_TMP/$TAG.pid" || bad "the detached stand-in did not start"
kept "a Claude that is not inside the pane it names"
fresh; claude_in 1 s2 nest; TAG="$TAG.in"; kept "a Claude that another Claude in the pane started"; gone "$CUR1"
# a Claude started with the away marker but not as this hub's (no HH_PROJECT): as hh-hub self refuses it
NC=$(t_node_claude "$H"); NODEBIN=$(command -v node); probe=$(t_env_probe HH_PROBE=1) && t_track "$probe"
if [ -n "${probe:-}" ] && hh_env_has "$probe" HH_PROBE=1; then
  cp "$T_TMP/cl/claude" "$T_TMP/cl/step"   # the same steps under a name that is not claude
  marked() { N=$((N + 1)); TAG="r$N"; printf '%s\n' "HH_AWAY_BYPASS=1 $1 '$NODEBIN' '$NC' bash '$T_TMP/cl/step' s1 resume '$TAG' bare" > "$T_TMP/q1"; waitfile "$T_TMP/$TAG.pid" || bad "the marked stand-in did not start"; CL=$(cat "$T_TMP/$TAG.pid"); t_track "$CL"; }
  fresh; marked ""; kept "a marked Claude not launched for this hub"; gone "$CL"
  fresh; marked "HH_PROJECT='$H'"; assert_eq "a marked Claude launched for this hub is recorded" "$(field claude_pid)" "$(ps -o ppid= -p "$CL" | tr -d ' ')"
  assert_contains "...and asked to rotate" "$(reason)" "hh-hub rotate"; gone "$CL"
else
  echo "  SKIP no process here shows its launch environment: the marked case cannot be tried"
fi
hh_tmux respawn-pane -k -t "$P1" "bash '$T_TMP/pane.sh' '$T_TMP/q1'"; sleep 1

echo "-- one rotation at a time"
start_hub() { rm -f "$HJ" "$LOGF"; claude_in 1 s1 self "$1"; sleep 1; }   # start_hub <mode>
start_hub busy
hub rotate --still 2 --settle 1 --max 60 >/dev/null 2>&1; assert_status "a first rotate, on a busy hub, waits" $? 0
sleep 1
err=$(hub rotate --still 2 --settle 1 --max 60 2>&1 >/dev/null); assert_status "a second while it is pending is refused" $? 4
assert_contains "...and says so to its caller" "$err" "a rotation is already pending"
pending=$(printf '%s' "$err" | sed -n 's/.*(process \([0-9][0-9]*\)).*/\1/p')
[ -n "$pending" ] && hh_alive "$pending" && ok "...naming the process that waits" || bad "no live process named: $err"
if [ -n "$pending" ]; then
  t_track "$pending"; kill -9 "$pending"; gone "$pending"
  hub rotate --still 2 --settle 1 --max 3 >/dev/null 2>&1; assert_status "one whose process was killed holds nothing back" $? 0
  sleep 8
fi
gone "$CUR1"; sleep 1
start_hub idle
hub rotate --still 4 --settle 1 --max 30 >"$T_TMP/a.out" 2>&1 & a=$!
hub rotate --still 4 --settle 1 --max 30 >"$T_TMP/b.out" 2>&1 & b=$!
wait "$a"; ra=$?; wait "$b"; rb=$?
assert_eq "two at the same moment: one is started, one refused" "$(printf '%s\n' "$ra" "$rb" | sort | tr '\n' ' ')" "0 4 "
wait_rotations 1 || bad "the started rotation was not done"
sleep 8
assert_eq "...one rotation is done" "$(rotations)" "1"
assert_eq "...and one pickup line was typed" "$(screen | grep -c 'GOT: /')" "1"
hub rotate --still 2 --settle 1 --max 30 >/dev/null 2>&1; assert_status "when it has ended, the next is accepted" $? 0
wait_rotations 2 && ok "...and done" || bad "the next rotation was not done"
t_done

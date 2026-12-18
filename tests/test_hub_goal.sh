#!/usr/bin/env bash
# hh-hub goal <project>: the hub types one "/goal <text>" line (from stdin) into the project's RECORDED orchestrator pane, only when that
# pane is idle with an empty prompt and no dialog, and only as the hub. Anything else types nothing. A fake claude in a real tmux pane.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P)
hub() { (cd "$H" && hh-hub "$@"); }
mkdir -p "$H/app"; git -C "$H/app" init -q -b main; git -C "$H/app" config user.email t@t; git -C "$H/app" config user.name t
echo x > "$H/app/README"; git -C "$H/app" add README; git -C "$H/app" commit -qm init; APP=$(cd "$H/app" && pwd -P)
hub init >/dev/null; hub add app --home app >/dev/null
SB="$T_TMP/g.sock"; PANE=""; WRC=""
setorch() {  # setorch <fake claude mode>: a fresh orchestrator pane in that mode, recorded in team.json as hh-spawn --self records it
  [ -z "$PANE" ] || tmux -S "$SB" kill-session -t gb 2>/dev/null
  PANE=$(env -u HIVEHOUSE_HOME tmux -S "$SB" new-session -d -x 200 -y 56 -P -F '#{pane_id}' -s gb -c "$APP" -e "HH_FAKE_CLAUDE=$1" 'exec claude --name app-orchestrator') || PANE=""
  [ -n "$WRC" ] || { ( exec -a claude sleep 600 ) >/dev/null 2>&1 & WRC=$!; disown "$WRC"; t_track "$WRC"; }
  t_track "$(tmux -S "$SB" display -p '#{pid}')"; sleep 0.8
  local wi; wi=$(hh_pane_identity "$SB" "$PANE")
  mkdir -p "$APP/$T_STATE/team/orchestrator"
  jq -nc --arg k "$SB" --arg p "$PANE" --arg pp "${wi%%$'\t'*}" --arg ps "${wi#*$'\t'}" --arg c "$WRC" --arg cs "$(hh_lstart "$WRC")" \
    '{agents:[{name:"orchestrator", pane:$p, socket:$k, pane_pid:$pp, pane_started:$ps, claude_pid:$c, claude_started:$cs, name_full:"app-orchestrator"}]}' > "$APP/$T_STATE/team.json"
  jq -nc --arg t "$HH_REPO_ROOT/tests/fixtures/transcript.jsonl" '{session_id:"sess-app", transcript_path:$t}' > "$APP/$T_STATE/team/orchestrator/session.json"
}
screen() { tmux -S "$SB" capture-pane -p -J -S - -t "$PANE"; }
typed() { screen | grep -c '^GOT: ' | tr -d ' '; }
goal() {  # goal <stdin text, printf-style> [project]: sets RC and ERR
  ERR=$(printf "$1" | (cd "$H" && hh-hub goal "${2:-app}") 2>&1 >/dev/null); RC=$?
}
refuses() {  # refuses <label> <exit> <stdin> [project]: exit code, a reason, and nothing typed
  local before; before=$(typed); goal "$3" "${4:-app}"; sleep 0.5
  [ "$RC" -eq "$2" ] && [ -n "$ERR" ] && ok "refused: $1" || bad "$1: exit $RC [$ERR]"
  assert_eq "...and nothing was typed" "$(typed)" "$before"
}

setorch idle
goal '/goal ship the holiday branches\n'; assert_status "an idle recorded orchestrator pane takes the line" "$RC" 0
sleep 1
assert_contains "...typed literally, then Enter (the fake reads one line)" "$(screen)" "GOT: /goal ship the holiday branches"
assert_eq "...exactly once" "$(typed)" "1"
goal '/goal no newline at the end'; assert_status "a line with no trailing newline is typed too" "$RC" 0; sleep 1
assert_contains "...as it is" "$(screen)" "GOT: /goal no newline at the end"
goal '/goal quotes "x" $HOME `id` ; & | <>\n'; assert_status "shell characters are typed as text, not run (send-keys -l)" "$RC" 0; sleep 1
assert_contains "...the line arrives unchanged" "$(screen)" 'GOT: /goal quotes "x" $HOME `id` ; & | <>'
long="/goal $(printf 'a%.0s' $(seq 994))"; assert_eq "(the long line is exactly 1000 characters)" "${#long}" "1000"
goal "$long"; assert_status "a line of exactly 1000 characters is typed" "$RC" 0; sleep 1

refuses "a line that does not start with /goal" 4 'hello there\n'
refuses "...a line that starts with /goalx" 4 '/goalx y\n'
refuses "...a leading space" 4 ' /goal x\n'
refuses "...a bare /goal" 4 '/goal\n'
refuses "...a /goal with nothing after the space" 4 '/goal \n'
refuses "...another slash command" 4 '/clear\n'
refuses "a second line" 4 '/goal a\nb\n'
refuses "...an empty second line" 4 '/goal a\n\n'
refuses "a tab in the line" 4 '/goal a\tb\n'
refuses "an escape in the line" 4 '/goal a\033[Ab\n'
refuses "a carriage return in the line" 4 '/goal a\rb\n'
refuses "a line of 1001 characters" 4 "${long}a"
refuses "empty stdin" 4 ''
(cd "$H" && hh-hub goal >/dev/null 2>&1 </dev/null); assert_status "no project is a usage error" $? 64
(cd "$H" && hh-hub goal app extra >/dev/null 2>&1 </dev/null); assert_status "an extra argument is a usage error" $? 64
refuses "a project the hub does not list" 2 '/goal x\n' nosuch

# the pane must be idle
setorch busy
refuses "a busy pane (never still, no empty prompt)" 5 '/goal x\n'
assert_contains "...saying it is busy" "$ERR" "busy"
setorch dialog
refuses "a dialog on the screen" 5 '/goal x\n'
assert_contains "...saying a question is up" "$ERR" "question"
setorch bare
refuses "a pane with no prompt box at all" 5 '/goal x\n'
setorch idle
goal '/goal x\n'; assert_status "(an idle pane again takes it)" "$RC" 0; sleep 1

# the pane must be the recorded one, with its Claude
tf="$APP/$T_STATE/team.json"; cp "$tf" "$T_TMP/team.good"
jq '.agents[0].pane_started = "Mon Jan  1 00:00:00 2001"' "$T_TMP/team.good" > "$tf"; refuses "a stale pane start time in the record" 4 '/goal x\n'
jq '.agents[0].pane_pid = "1"' "$T_TMP/team.good" > "$tf"; refuses "a pane pid that is not the pane's" 4 '/goal x\n'
jq '.agents[0].claude_started = "Mon Jan  1 00:00:00 2001"' "$T_TMP/team.good" > "$tf"; refuses "a Claude start time that is not the process's" 4 '/goal x\n'
jq '.agents[0].claude_pid = "1"' "$T_TMP/team.good" > "$tf"; refuses "a Claude pid that is not Claude" 4 '/goal x\n'
kp=$(hh_tmux list-panes -t keep -F '#{pane_id}' | head -1)
jq --arg p "$kp" --arg k "$HH_TMUX_SOCKET" '.agents[0].pane = $p | .agents[0].socket = $k' "$T_TMP/team.good" > "$tf"; refuses "a record that names another pane" 4 '/goal x\n'
jq '.agents[0].pane = "%999"' "$T_TMP/team.good" > "$tf"; refuses "a record that names a pane that is gone" 4 '/goal x\n'
rm -f "$tf"; refuses "no team record at all" 4 '/goal x\n'
cp "$T_TMP/team.good" "$tf"
goal '/goal x\n'; assert_status "(the good record again works)" "$RC" 0; sleep 1

# one send, one code path: hh-hub goal types with the same helper the other sends use, and never a literal /goal of its own
assert_eq "bin/hh-hub types through type_line only (one send-keys -l pair)" "$(grep -c 'send-keys -t "\$1" -l' "$HH_REPO_ROOT/bin/hh-hub")" "1"

# only the hub: a marked session whose HH_PROJECT is another folder, or none, is refused by the script itself
READABLE=0; ep=$(t_env_probe HH_PROBE=1) || ep=""
if [ -n "$ep" ]; then t_track "$ep"; sleep 0.5; hh_env_has "$ep" HH_PROBE=1 && READABLE=1; kill "$ep" 2>/dev/null; fi
if [ "$READABLE" = 1 ]; then
  NC=$(t_node_claude "$H"); NODEBIN=$(command -v node)
  run() { local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
    printf '/goal x\n' | env ${envs[@]+"${envs[@]}"} "$NODEBIN" "$NC" hh-hub "$@" 2>"$T_TMP/err"; RC=$?; }
  b=$(typed)
  run HH_AWAY_BYPASS=1 HH_PROJECT="$APP" -- goal app; assert_status "a marked project agent (HH_PROJECT is its project) is refused" "$RC" 4
  assert_contains "...saying why" "$(cat "$T_TMP/err")" "HH_PROJECT"
  run HH_AWAY_BYPASS=1 -- goal app; assert_status "a marked session with no HH_PROJECT is refused" "$RC" 4
  run HH_AWAY_BYPASS=1 HH_PROJECT="$H/" -- goal app; assert_status "...the hub's folder with a trailing slash is not the hub's folder" "$RC" 4
  assert_eq "...and nothing was typed by any of them" "$(typed)" "$b"
  # the marker is the Claude ancestor's launch environment, never the command's own: a project agent cannot unset or change it for the call
  printf '/goal x\n' | env HH_AWAY_BYPASS=1 HH_PROJECT="$APP" "$NODEBIN" "$NC" env -u HH_AWAY_BYPASS hh-hub goal app 2>"$T_TMP/err"; assert_status "a marked project agent that unsets HH_AWAY_BYPASS for the call is still refused" $? 4
  printf '/goal x\n' | env HH_AWAY_BYPASS=1 HH_PROJECT="$APP" "$NODEBIN" "$NC" env HH_AWAY_BYPASS=0 HH_PROJECT="$H" hh-hub goal app 2>"$T_TMP/err"; assert_status "...nor by setting HH_AWAY_BYPASS=0 and HH_PROJECT to the hub's folder" $? 4
  assert_eq "...and nothing was typed" "$(typed)" "$b"
  run HH_AWAY_BYPASS=1 HH_PROJECT="$H" -- goal app; assert_status "the marked hub (HH_PROJECT is its folder) types it" "$RC" 0; sleep 1
  assert_eq "...one more line" "$(typed)" "$((b + 1))"
  run HH_PROJECT="$APP" -- goal app; assert_status "an unmarked caller (relay mode) is not asked for a marker" "$RC" 0; sleep 1
else echo "  SKIP no process here shows its launch environment (a node script is needed): the marked-caller cases"; fi
t_done

#!/usr/bin/env bash
# Who may close which orchestrator, the default wait, and how hh-self-close finds the hub whose tasks it asks about.
. "$(dirname "$0")/close_lib.sh"

echo "-- who can be closed"
reset
(cd "$r" && hh-self-close orchestrator >"$T_TMP/out" 2>&1); assert_status "hh-self-close run by anybody but the orchestrator's own Claude is refused" $? 4
assert_contains "...saying so" "$(out)" "the orchestrator's own"
sleep 3; assert_eq "...and nothing is typed" "$(typed)" ""
reset; echo '{"agents":[]}' > "$ST/team.json"; rm -f "$CLAUDE_CONFIG_DIR"/sessions/*.json
(cd "$H" && hh-hub close proj >"$T_TMP/out" 2>&1); assert_status "hh-hub close of a project with no orchestrator" $? 2
assert_contains "...saying so" "$(out)" "no orchestrator"
read -r _ _ c <<< "$(start u stays "$TYPED.orchestrator")"; record "$c" s9 proj-orchestrator
(cd "$H" && hh-hub close proj >"$T_TMP/out" 2>&1); assert_status "hh-hub close of a session hivehouse did not record" $? 4
assert_contains "...saying so" "$(out)" "not recorded"
sleep 3; assert_eq "...and nothing is typed" "$(typed)" ""
hh_tmux kill-session -t =u
reset stays; member "$r" impl a stays 0; hh_tmux kill-session -t =a
e=$(by_orchestrator "hh-self-close impl"); assert_status "hh-self-close closes the orchestrator only: an agent's name is refused" $? 4
assert_contains "...saying so" "$e" "not the orchestrator"
by_orchestrator "hh-self-close nobody" >/dev/null; assert_status "a name not on the team" $? 2
by_orchestrator "hh-self-close" >/dev/null; assert_status "no name" $? 64
(cd "$H" && hh-hub close nothing >/dev/null 2>&1); assert_status "a project the hub does not have" $? 2
assert_eq "...none of which typed anything" "$(typed)" ""

echo "-- the default wait: a prompt is still for a while before anything is typed"
reset
by_orchestrator "hh-self-close orchestrator" >"$T_TMP/out"; CRC=$?; assert_status "accepted without --still" "$CRC" 0
sleep 6; assert_eq "...nothing is typed after six seconds" "$(typed)" ""
finished; assert_eq "...typed later" "$(typed)" "/exit"

echo "-- only the hub runs hh-hub close"
READABLE=0; ep=$(t_env_probe HH_PROBE=1) || ep=""
if [ -n "$ep" ]; then t_track "$ep"; sleep 0.5; hh_env_has "$ep" HH_PROBE=1 && READABLE=1; kill "$ep" 2>/dev/null; fi
if [ "$READABLE" = 1 ]; then
  NC=$(t_node_claude "$H"); NODEBIN=$(command -v node)
  run() { local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
    env ${envs[@]+"${envs[@]}"} "$NODEBIN" "$NC" "$@" >"$T_TMP/out" 2>&1; RC=$?; }
  reset
  run HH_AWAY_BYPASS=1 HH_PROJECT="$r" -- hh-hub close proj; assert_status "a marked project session is refused" "$RC" 4
  assert_contains "...saying why" "$(out)" "HH_PROJECT"
  run HH_AWAY_BYPASS=1 HH_PROJECT="$r" -- env -u HH_AWAY_BYPASS hh-hub close proj; assert_status "...also when it unsets HH_AWAY_BYPASS for the call" "$RC" 4
  sleep 3; assert_eq "...and nothing is typed" "$(typed)" ""
  run HH_AWAY_BYPASS=1 HH_PROJECT="$H" -- hh-hub close proj --still 2; assert_status "the marked hub closes it" "$RC" 0
  CRC=$RC; finished; assert_eq "...typed" "$(exits)" "1"
else echo "  SKIP no process here shows its launch environment (a node script is needed): the marked-caller cases"; fi
ME=$(id -u); DD="$T_TMP/dg/area"; DF="$DD/delegate"; mkdir -p "$DD"; chmod 755 "$DD" "$T_TMP/dg"
printf "$T_DELEGATE_LINE1"'\nhub=%s\nuntil=%s\nmcp=\n' "$H" "$(($(date +%s) + 3600))" > "$DF"; chmod 644 "$DF"
if hh_delegate_read "$DF" "$ME" "$(date +%s)" >/dev/null 2>&1; then
  DB=$(t_delegate_bin "$DF"); reset
  bash -c '( sleep 0.3; cd "$1" && "$2/hh-hub" close proj --still 2 > "$3" 2>&1; echo "rc=$?" >> "$3" ) >/dev/null 2>&1 &' _ "$H" "$DB" "$T_TMP/orphan.out"
  i=0; while ! grep -q 'rc=' "$T_TMP/orphan.out" 2>/dev/null && [ "$i" -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
  assert_contains "a detached call while the owner is away is refused" "$(cat "$T_TMP/orphan.out" 2>/dev/null)" "rc=4"
  assert_contains "...saying no Claude is above it" "$(cat "$T_TMP/orphan.out" 2>/dev/null)" "no Claude session is above this process"
  sleep 3; assert_eq "...and nothing is typed" "$(typed)" ""
else echo "  SKIP the fixture folder is not eligible here: the detached-call case"; fi

echo "-- a named hub found above the project, with no session of it running"
FORM=self
above() {  # above <name in hub.json>: the team reports to boss, and the hub above the project records that name
  reset; edit '(.agents[] | select(.name == "orchestrator") | .hub) = "boss"'; jq -nc --arg n "$1" '{name:$n}' > "$HD/hub.json"
}
above boss; close; assert_status "it is found, and with nothing open it closes" $? 0
finished; assert_eq "...typed" "$(exits)" "1"
above boss; task proj-9 proj asked; refused "its open task holds" 4 "proj-9"
above other; refused "a hub of another name above the project is not it" 4 "hh-hub close proj"
rm -f "$HD/hub.json"

echo "-- a project outside its hub's folder: how hh-self-close finds the hub's tasks"
# the hub is moved where no walk up from the project passes it
E="$T_TMP/elsewhere"; E2="$T_TMP/elsewhere2"; mkdir -p "$E/sub" "$E2"; mv "$HD" "$E/$T_HUB"; HD="$E/$T_HUB"
listing() { jq -nc --arg n "$1" --arg h "$r" '{projects:[{name:$n, home:$h, repos:[$h]}]}' > "$HD/projects.json"; }   # listing <name in the hub>: this project
hubrec() {  # hubrec <hub folder> <name> <pid>: what hh-hub self records of the hub's own Claude
  jq -nc --arg n "$2" --arg p "$3" --arg s "$(hh_lstart "$3")" '{name:$n, claude_pid:$p, claude_started:$s}' > "$1/$T_HUB/hub.json"
}
running() {  # running <tmux session> <folder> <name>: a running session of that name in that folder; its pid is in $SPID
  local x; read -r x x SPID <<< "$(start "$1" stays "$TYPED.$1")"
  jq -nc --argjson p "$SPID" --arg n "$3" --arg d "$2" '{pid:$p, sessionId:("h" + ($p|tostring)), name:$n, cwd:$d, kind:"interactive", status:"idle"}' > "$CLAUDE_CONFIG_DIR/sessions/$SPID.json"
}
hubs_gone() { hh_tmux kill-session -t =h1 2>/dev/null; hh_tmux kill-session -t =h2 2>/dev/null; }
named() { reset; hubs_gone; rm -f "$HD/hub.json"; listing proj; edit '(.agents[] | select(.name == "orchestrator") | .hub) = "boss"'; }
hub_up() { running h1 "${1:-$E}" boss; hubrec "$E" boss "$SPID"; }   # hub_up [folder its session sits in]: the hub boss, running and recorded
not_found() { refused "$1" 4 "hh-hub close proj"; assert_contains "...run from the hub's folder" "$(out)" "hub's folder"; }
closes() { close; assert_status "$1" $? 0; finished; assert_eq "...typed" "$(exits)" "1"; }
FORM=self
reset; hubs_gone; listing proj; task proj-9 proj asked
closes "no hub named and none found: it closes"
assert_contains "...saying no hub task was checked" "$(out)" "no hub task was checked"
named; hub_up; task proj-9 proj asked
refused "the hub it names is found by its running session, and its open task holds" 4 "proj-9"
named; hub_up "$E/sub"; task proj-9 proj plan
refused "...found too when that session sits below the hub's folder, a task waiting on the owner included" 4 "proj-9"
named; hub_up
closes "...and with nothing open it closes"
named; not_found "the hub it names cannot be found: cannot tell is a refusal"
named; running h1 "$E" someone; hubrec "$E" boss "$SPID"
not_found "a session of another name in the hub's folder is not it"
named; hub_up; hubrec "$E" other "$SPID"
not_found "the hub found carries another name"
named; running h2 "$E2" boss; other=$SPID; running h1 "$E" boss; hubrec "$E" boss "$other"
not_found "a session of that name that is not the Claude the folder's hub recorded"
named; hub_up; jq '.claude_started = "Mon Jan  1 00:00:00 2001"' "$HD/hub.json" > "$HD/hub.json.n" && mv "$HD/hub.json.n" "$HD/hub.json"
not_found "the recorded pid with another start time"
named; hub_up; hh_tmux kill-session -t =h1; sleep 1
not_found "a left-over record of a session that has ended"
named; hub_up; jq -nc '{projects:[]}' > "$HD/projects.json"
not_found "the hub found does not list this project"
named; hub_up; mkdir -p "$E2/$T_HUB"; cp "$HD/projects.json" "$HD/tasks.jsonl" "$E2/$T_HUB/"; running h2 "$E2" boss; hubrec "$E2" boss "$SPID"
not_found "two hubs of that name: which one cannot be told"

echo "-- hh-hub close of that project: a task opened while it waits still stops it, though no walk up finds the hub"
reset gated-exits; hubs_gone; listing proj; rm -f "$HD/hub.json"
(cd "$E" && hh-hub close proj --still 1 --max 20 >"$T_TMP/out" 2>&1); CRC=$?; assert_status "accepted" "$CRC" 0
sleep 2; task proj-9 proj asked; : > "$FLAG"
FORM=hub stopped "the task stops it" "proj-9"

echo "-- the hub's name for the project is not its folder's"
named; listing renamed; hub_up; task renamed-1 renamed asked
refused "its tasks are counted under the hub's name for it" 4 "renamed-1"
named; listing renamed; hub_up; task proj-1x proj asked
closes "...a task under the folder's name is another project's"

echo "-- the orchestrator's team is in a worktree: the repository's home is what the hub lists"
named; hub_up
mv "$ST/team.json" "$WT/$T_STATE/team.json"; echo '{"agents":[]}' > "$ST/team.json"
mkdir -p "$WT/$T_STATE/team/orchestrator" "$WT/$T_STATE/handoffs"; cp "$ST/team/orchestrator/session.json" "$WT/$T_STATE/team/orchestrator/"
printf '## START HERE\n' > "$WT/$T_STATE/handoffs/orchestrator.md"
task proj-9 proj asked
HH_PROJECT=$WT FROM=$WT refused "an open task of the repository holds a worktree's orchestrator" 4 "proj-9"

echo "-- no hub named, one found through HH_HUB"
reset; hubs_gone; listing proj; rm -f "$HD/hub.json"; task proj-9 proj asked
HH_HUB=$E refused "it lists this project: an open task holds" 4 "proj-9"
reset; jq -nc '{projects:[{name:"other", home:"/nowhere", repos:["/nowhere"]}]}' > "$HD/projects.json"; task other-9 other asked
HH_HUB=$E closes "it does not list this project: go on"
hubs_gone

t_done

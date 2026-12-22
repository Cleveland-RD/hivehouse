#!/usr/bin/env bash
# After a restart (the machine's, or tmux's): an agent whose recorded process is gone reads as not running, its last
# level kept, and comes back from its own record with hh-spawn --respawn, resuming from its handoff.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
r=$(t_repo proj); cd "$r" || exit 2; echo role > "$T_TMP/impl.md"; echo rules > "$T_TMP/RULES.md"
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
# the repository is trusted in this run's own Claude config, so hh-spawn's folder-trust warning (a worktree stops at the dialog until its main repository is trusted) is not on stderr here
jq -nc --arg p "$(cd "$r" && pwd -P)" '{projects:{($p):{hasTrustDialogAccepted:true}}}' > "$CLAUDE_CONFIG_DIR/.claude.json"
spawn() { hh-spawn --agent "$1" --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 15 "${@:2}"; }
S="$r/$T_STATE"
addteam() { jq --argjson a "$1" '.agents += [$a]' "$S/team.json" > "$S/team.json.t" && mv "$S/team.json.t" "$S/team.json"; }
me_started=$(hh_lstart $$)

pane=$(spawn impl --worktree "$T_TMP/proj-impl" --branch feat/x --base main --window 123456); assert_status "spawn impl" $? 0
pane2=$(spawn rev); assert_status "spawn rev, no worktree" $? 0
jq -nc --arg t "$HH_REPO_ROOT/tests/fixtures/transcript.jsonl" '{session_id:"s",transcript_path:$t}' > "$S/team/impl/session.json"

# ---- the one check: is the agent still running as recorded? ----
hh_team_agent_is "$r" impl; assert_status "a spawned agent runs as recorded" $? 0
hh_team_agent_is "$r" nobody; assert_status "an agent not on the team" $? 3
addteam '{"name":"old","pane":"%3"}'
hh_team_agent_is "$r" old; assert_status "a record without identity proves nothing" $? 3
# its process alive, but no tmux answers at the recorded socket: nothing can be told
addteam "$(jq -nc --arg p "$$" --arg s "$me_started" --arg k "$T_TMP/ghost.sock" '{name:"ghost", pane:"%9", socket:$k, pane_pid:$p, pane_started:$s}')"
hh_team_agent_is "$r" ghost; assert_status "a live process tmux cannot vouch for: cannot tell" $? 2
# the orchestrator's pane is the owner's shell, which outlives it: its own Claude is what counts
addteam "$(jq -nc --arg p "$$" --arg s "$me_started" --arg k "$HH_TMUX_SOCKET" '{name:"orchestrator", pane:"%0", socket:$k, pane_pid:$p, pane_started:$s, claude_pid:"99999", claude_started:"Mon Jan  1 00:00:00 2001"}')"
hh_team_agent_is "$r" orchestrator; assert_status "an orchestrator whose Claude is gone is not running" $? 1

before=$(hh-context impl)
case "$before" in *"not running"*) bad "a running agent is marked: $before" ;; *) ok "a running agent is not marked" ;; esac

# ---- the restart: the agents' processes are gone ----
hh_tmux kill-pane -t "$pane"; hh_tmux kill-pane -t "$pane2"; sleep 1
hh_team_agent_is "$r" impl; assert_status "its process gone: not running" $? 1
assert_eq "hh-context keeps the last level and marks it" "$(hh-context impl)" "$before (not running)"
all=$(hh-context --all)
assert_contains "--all marks it too" "$all" "impl $before (not running)"
assert_contains "...and an agent with no level" "$all" "rev ? (not running)"
assert_contains "...and the orchestrator whose Claude is gone" "$all" "orchestrator ? (not running)"
assert_contains "...and lists the one it cannot tell about" "$all" "ghost ?"
case "$all" in *"ghost ? (not running)"*) bad "ghost was marked although tmux could not answer" ;; *) ok "ghost unmarked" ;; esac

# ---- refusals ----
hh-spawn --respawn nobody >/dev/null 2>&1; assert_status "respawn of an agent not on the team" $? 2
hh-spawn --respawn impl --model opus >/dev/null 2>&1; assert_status "--respawn takes nothing but --still and --max-wait" $? 64
hh-spawn --respawn orchestrator >/dev/null 2>"$T_TMP/o.err"; assert_status "the orchestrator is never respawned" $? 4
assert_contains "...it is told to register again" "$(cat "$T_TMP/o.err")" "hh-spawn --self"
hh-spawn --respawn ghost >/dev/null 2>&1; assert_status "an agent that cannot be told about is not respawned" $? 4
hh-spawn --respawn old >/dev/null 2>&1; assert_status "an agent with no recorded identity is not respawned" $? 4

# ---- respawn: from its own record, into its worktree, back to its handoff ----
printf '# impl handoff\n\n## START HERE\n\nmid-task: keep going\n' > "$S/handoffs/impl.md"
np=$(hh-spawn --respawn impl --still 2 --max-wait 15 2>"$T_TMP/respawn.err"); assert_status "respawn of a stopped agent" $? 0
[ -n "$np" ] && [ "$np" != "$pane" ] && ok "it has a new pane" || bad "no new pane: '$np'"
[ ! -s "$T_TMP/respawn.err" ] && ok "nothing on stderr" || bad "stderr: $(cat "$T_TMP/respawn.err")"
assert_eq "team.json names the new pane" "$(jq -r '.agents[]|select(.name=="impl").pane' "$S/team.json")" "$np"
assert_eq "...one entry for it" "$(jq '[.agents[]|select(.name=="impl")] | length' "$S/team.json")" "1"
assert_eq "...its recorded settings" "$(jq -r '.agents[]|select(.name=="impl") | [.model,.effort,.mode,.window,.worktree,.branch] | map(tostring) | join("|")' "$S/team.json")" "sonnet|medium|auto|123456|$T_TMP/proj-impl|feat/x"
assert_eq "the handoff is kept" "$(tail -1 "$S/handoffs/impl.md")" "mid-task: keep going"
assert_eq "its role is kept" "$(cat "$S/team/impl/role.md")" "role"
assert_eq "it starts in its worktree" "$(hh_tmux display-message -p -t "$np" '#{pane_current_path}')" "$(cd "$T_TMP/proj-impl" && pwd -P)"
screen=$(hh_tmux capture-pane -p -J -S - -t "$np")
assert_contains "with its recorded model" "$screen" "ARGV: sonnet"
assert_contains "and is sent its pickup line" "$screen" "GOT: You are proj-impl. Read $r/$T_STATE/handoffs/impl.md"
hh_team_agent_is "$r" impl; assert_status "it runs as recorded again" $? 0
case "$(hh-context impl)" in *"not running"*) bad "still marked after the respawn" ;; *) ok "no longer marked" ;; esac
hh-spawn --respawn impl --still 2 --max-wait 15 >/dev/null 2>&1; assert_status "a running agent is not respawned" $? 4
np2=$(hh-spawn --respawn rev --still 2 --max-wait 15 2>/dev/null); assert_status "an agent without a worktree is respawned" $? 0
assert_eq "...in the project" "$(hh_tmux display-message -p -t "$np2" '#{pane_current_path}')" "$(cd "$r" && pwd -P)"
assert_eq "the worktree is still the one hivehouse made" "$(hh-manifest list --kind worktree | jq -r .path)" "$T_TMP/proj-impl"
# ---- a respawn goes to the tmux server the agent was recorded on, not the caller's ----
SOCK2="$T_TMP/second.sock"; env -u HIVEHOUSE_HOME tmux -S "$SOCK2" new-session -d -s keep2 'sleep 600'
p3=$(HH_TMUX_SOCKET="$SOCK2" spawn sec); assert_status "an agent spawned on a second tmux server" $? 0
assert_eq "...is recorded there" "$(jq -r '.agents[] | select(.name == "sec") | .socket' "$S/team.json")" "$SOCK2"
tmux -S "$SOCK2" kill-pane -t "$p3"; sleep 1
np3=$(hh-spawn --respawn sec --still 2 --max-wait 15 2>"$T_TMP/respawn3.err"); assert_status "respawned by a caller whose own server is another one" $? 0
assert_eq "...its window is on the recorded server" "$(tmux -S "$SOCK2" list-windows -a -F '#{window_name}' | grep -c '^sec$')" "1"
assert_eq "...and not on the caller's" "$(hh_tmux list-windows -a -F '#{window_name}' | grep -c '^sec$')" "0"
assert_eq "...the record still names the recorded server" "$(jq -r '.agents[] | select(.name == "sec") | .socket' "$S/team.json")" "$SOCK2"
assert_contains "...its pane is told that server" "$(tmux -S "$SOCK2" capture-pane -p -J -S - -t "$np3")" "HH_TMUX_SOCKET=$SOCK2"
tmux -S "$SOCK2" kill-server 2>/dev/null
# a recorded socket that is not there (its server is gone), or no absolute path (here a relative path that IS a live socket): the caller's server is used, and it is said
mkdir -p rel; env -u HIVEHOUSE_HOME tmux -S rel/tmux.sock new-session -d -s relkeep 'sleep 600'
for bad_sock in "$T_TMP/gone.sock" "rel/tmux.sock"; do
  jq --arg s "$bad_sock" '(.agents[] | select(.name == "rev") | .socket) = $s | (.agents[] | select(.name == "rev") | .pane_pid) = "999999"' "$S/team.json" > "$S/team.json.t" && mv "$S/team.json.t" "$S/team.json"
  hh-spawn --respawn rev --still 2 --max-wait 15 >/dev/null 2>"$T_TMP/respawn4.err"; assert_status "a recorded socket of $bad_sock: respawned on the caller's server" $? 0
  assert_contains "...and says so" "$(cat "$T_TMP/respawn4.err")" "respawning on the caller's tmux server"
  assert_eq "...the record names the caller's server again" "$(jq -r '.agents[] | select(.name == "rev") | .socket' "$S/team.json")" "$HH_TMUX_SOCKET"
done
assert_eq "...nothing was opened on the relative-path server" "$(tmux -S rel/tmux.sock list-windows -a -F '#{window_name}' | grep -c '^rev$')" "0"
tmux -S rel/tmux.sock kill-server 2>/dev/null
cd /; t_teardown; t_done

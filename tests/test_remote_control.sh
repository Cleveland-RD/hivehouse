#!/usr/bin/env bash
# Remote Control names (option remote_control, off by default). Every Claude hivehouse starts, and every line it prints to start
# one, is compared as a whole: with the option off it is the line without the flag, with it on the session's own name is passed
# as `--remote-control=<name>` after --name (on a resumed hub line, which has no --name, after --resume's id). Joined, because
# the flag's value is optional: as a word of its own, a name that starts with '-' is read by claude as a flag.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P); P="$H/$T_HUB"
mk() { local d="$H/$1"; mkdir -p "$d"; git -C "$d" init -q -b main; git -C "$d" config user.email t@t; git -C "$d" config user.name t
       echo x > "$d/README"; git -C "$d" add README; git -C "$d" commit -qm init; }
hub() { (cd "$H" && hh-hub "$@"); }
opt() {  # opt <unset | JSON value>: the saved value of remote_control, as Claude Code keeps it
  if [ "$1" = unset ]; then rm -f "$CLAUDE_CONFIG_DIR/settings.json"; return 0; fi
  jq -nc --arg p "$T_PLUGIN@x" --argjson v "$1" '{pluginConfigs:{($p):{options:{remote_control:$v}}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
}
argv() {  # argv <pane>: what the Claude in that pane was started with, joined by '|'; the two long values as placeholders
  local i=0 s
  while s=$(hh_tmux capture-pane -p -J -S - -t "$1" 2>/dev/null); ! printf '%s\n' "$s" | grep -q '^ENV: PATH0='; do
    [ "$i" -lt 50 ] || break; sleep 0.2; i=$((i + 1)); done
  printf '%s\n' "$s" | sed -n 's/^ARGV: //p' | awk 'p=="--settings"{p=$0; print "<settings>"; next} p=="--allowedTools"{p=$0; print "<allowed>"; next} {p=$0; print}' | tr '\n' '|'
}

assert_eq "the option is declared, off by default" "$(hh_option_default remote_control 2>&1)" "false"
row=$(grep -F '| `remote_control` |' "$HH_REPO_ROOT/docs/customise.md")
assert_contains "docs: on in away mode, the bypass session is reachable from claude.ai" "$row" "claude.ai"

mk back; mk solo
hub init >/dev/null; assert_status "init" $? 0
hub add app --home back >/dev/null; hub add two --home solo >/dev/null
hub name lead >/dev/null
mkdir -p "$T_TMP/cl"; printf '#!/usr/bin/env bash\ncd "%s" && hh-hub self "$@"\n' "$H" > "$T_TMP/cl/claude"
bash "$T_TMP/cl/claude" --name lead >/dev/null; assert_status "self" $? 0

# ---- the printed lines: away, away-args, back, and the hub's start from inside tmux ----
TM="tmux -S $(printf '%q' "$HH_TMUX_SOCKET")"
AWAY="$TM new-session -s lead -c $H -e HH_AWAY_BYPASS=1 -e HH_PROJECT=$H -e HH_AWAY_HUB=$H -e HH_AWAY_MCP_ALLOW='' claude"
BACK="$TM new-session -s lead -c $H -e HH_PROJECT=$H env -u HH_AWAY_BYPASS -u HH_AWAY_HUB -u HH_AWAY_MCP_ALLOW claude"
START="$TM new-session -d -s lead -c $H -e HH_PROJECT=$H env -u HH_AWAY_BYPASS -u HH_AWAY_HUB -u HH_AWAY_MCP_ALLOW claude"
resumed() { jq '.session_id = "sess-hub-1"' "$P/hub.json" > "$P/hub.json.n" && mv "$P/hub.json.n" "$P/hub.json"; }
fresh() { jq 'del(.session_id)' "$P/hub.json" > "$P/hub.json.n" && mv "$P/hub.json.n" "$P/hub.json"; }
printed() { hub "$@" 2>/dev/null | grep ' new-session '; }   # printed away|back|start
started() { (cd "$H" && TMUX=/tmp/x,1,0 hh-hub start 2>/dev/null) | grep ' new-session '; }

NOW=$(date +%s); DD="$T_TMP/dg/area"; DF="$DD/delegate"
mkdir -p "$DD"; chmod 755 "$DD" "$T_TMP/dg"
printf "$T_DELEGATE_LINE1"'\nhub=%s\nuntil=%s\nmcp=%s\n' "$H" "$((NOW + 3600))" "" > "$DF"; chmod 644 "$DF"
DB=""
if hh_delegate_read "$DF" "$(id -u)" "$NOW" >/dev/null 2>&1; then DB=$(t_delegate_bin "$DF") || bad "t_delegate_bin"
else echo "  SKIP away-args: the fixture folder is not eligible here"; fi
items() { (cd "$H" && "$DB/hh-hub" away-args 2>/dev/null) | sed -n 's/^arg //p' | tr '\n' '|'; }

printed_off() {  # printed_off <how the option was left>
  resumed
  assert_eq "off ($1): away, resumed" "$(printed away --until +1h)" "$AWAY --permission-mode bypassPermissions --no-chrome --resume sess-hub-1"
  assert_eq "off ($1): back, resumed" "$(printed back)" "$BACK --resume sess-hub-1"
  [ -z "$DB" ] || assert_eq "off ($1): away-args, resumed" "$(items)" "--permission-mode|bypassPermissions|--no-chrome|--resume|sess-hub-1|"
  fresh
  assert_eq "off ($1): away, new" "$(printed away --until +1h)" "$AWAY --name lead --permission-mode bypassPermissions --no-chrome /$T_PLUGIN:hub"
  assert_eq "off ($1): back, new" "$(printed back)" "$BACK --name lead /$T_PLUGIN:hub"
  [ -z "$DB" ] || assert_eq "off ($1): away-args, new" "$(items)" "--name|lead|--permission-mode|bypassPermissions|--no-chrome|/$T_PLUGIN:hub|"
  assert_eq "off ($1): the hub's start, printed" "$(started)" "$START --name lead /$T_PLUGIN:hub"
}
for v in unset '""' false '"false"' '"yes"' 1; do opt "$v"; printed_off "$v"; done

opt true
resumed
assert_eq "on: away, resumed" "$(printed away --until +1h)" "$AWAY --permission-mode bypassPermissions --no-chrome --resume sess-hub-1 --remote-control=lead"
assert_eq "on: back, resumed" "$(printed back)" "$BACK --resume sess-hub-1 --remote-control=lead"
[ -z "$DB" ] || assert_eq "on: away-args, resumed" "$(items)" "--permission-mode|bypassPermissions|--no-chrome|--resume|sess-hub-1|--remote-control=lead|"
fresh
assert_eq "on: away, new: the prompt stays the last word" "$(printed away --until +1h)" "$AWAY --name lead --remote-control=lead --permission-mode bypassPermissions --no-chrome /$T_PLUGIN:hub"
assert_eq "on: back, new: the prompt stays the last word" "$(printed back)" "$BACK --name lead --remote-control=lead /$T_PLUGIN:hub"
[ -z "$DB" ] || assert_eq "on: away-args, new" "$(items)" "--name|lead|--remote-control=lead|--permission-mode|bypassPermissions|--no-chrome|/$T_PLUGIN:hub|"
assert_eq "on: the hub's start, printed" "$(started)" "$START --name lead --remote-control=lead /$T_PLUGIN:hub"

# ---- the hub's own start, run ----
hubrun() { local p; hub start >/dev/null 2>&1; p=$(hh_tmux list-panes -s -t =lead -F '#{pane_id}' 2>/dev/null); argv "$p"; hh_tmux kill-session -t =lead 2>/dev/null; }
opt unset; assert_eq "off: the hub's start, run" "$(hubrun)" "--name|lead|/$T_PLUGIN:hub|"
opt true;  assert_eq "on: the hub's start, run" "$(hubrun)" "--name|lead|--remote-control=lead|/$T_PLUGIN:hub|"

# ---- an agent: spawned, respawned, respawned into its own conversation ----
S="$H/back/$T_STATE"; echo role > "$T_TMP/impl.md"; echo rules > "$T_TMP/RULES.md"
TAIL="--model|sonnet|--effort|medium|--permission-mode|auto|--allowedTools|<allowed>|--disallowedTools|AskUserQuestion|--settings|<settings>|"
RC="--remote-control=back-impl|"
spawn() { (cd "$H/back" && hh-spawn "$@" --still 2 --max-wait 15 2>/dev/null); }
new() { spawn --agent impl --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto; }
drop() { hh_tmux kill-pane -t "$1" 2>/dev/null; sleep 0.5; }
keep_session() { mkdir -p "$S/team/impl" "$CLAUDE_CONFIG_DIR/projects/p"; : > "$CLAUDE_CONFIG_DIR/projects/p/s-kept.jsonl"
  jq -nc '{session_id:"s-kept"}' > "$S/team/impl/session.json"; }

opt false; p=$(new); assert_eq "off: an agent, spawned" "$(argv "$p")" "--name|back-impl|$TAIL"; drop "$p"
p=$(spawn --respawn impl); assert_eq "off: an agent, respawned" "$(argv "$p")" "--name|back-impl|$TAIL"; drop "$p"
keep_session; p=$(spawn --respawn impl --resume); assert_eq "off: an agent, respawned into its conversation" "$(argv "$p")" "--resume|s-kept|--name|back-impl|$TAIL"; drop "$p"
rm -f "$S/team/impl/session.json"
opt true; p=$(spawn --respawn impl); assert_eq "on: an agent, respawned" "$(argv "$p")" "--name|back-impl|$RC$TAIL"; drop "$p"
keep_session; p=$(spawn --respawn impl --resume); assert_eq "on: an agent, respawned into its conversation" "$(argv "$p")" "--resume|s-kept|--name|back-impl|$RC$TAIL"; drop "$p"
p=$( (cd "$H/back" && hh-spawn --agent two --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 15 2>/dev/null) )
assert_eq "on: an agent, spawned" "$(argv "$p")" "--name|back-two|--remote-control=back-two|$TAIL"; drop "$p"

# ---- orchestrators: woken under the name they were recorded with, started under the project's ----
kp=$(hh_tmux list-panes -t keep -F '#{pane_id}' | head -1); ki=$(hh_pane_identity "$HH_TMUX_SOCKET" "$kp")
jq --arg k "$HH_TMUX_SOCKET" --arg kp "$kp" --arg p "${ki%%$'\t'*}" --arg s "${ki#*$'\t'}" '.agents += [{name:"orchestrator", pane:$kp, socket:$k, pane_pid:$p, pane_started:$s, claude_pid:"99999", claude_started:"Mon Jan  1 00:00:00 2001", name_full:"app lead"}]' \
  "$S/team.json" > "$S/team.json.t" && mv "$S/team.json.t" "$S/team.json"
mkdir -p "$S/team/orchestrator"; jq -nc --arg t "$HH_REPO_ROOT/tests/fixtures/transcript.jsonl" '{session_id:"sess-1", transcript_path:$t}' > "$S/team/orchestrator/session.json"
TAIL="--permission-mode|auto|--disallowedTools|AskUserQuestion|--settings|<settings>|"
woken() { local p; p=$(hub wake app --mode auto --still 2 --max-wait 15 2>/dev/null); argv "$p"; drop "$p"; }
opt unset; assert_eq "off: wake" "$(woken)" "--resume|sess-1|--name|app lead|$TAIL"
opt true;  assert_eq "on: wake, the recorded name" "$(woken)" "--resume|sess-1|--name|app lead|--remote-control=app lead|$TAIL"

# a recorded name can be written by any session of the project, and one that looks like a flag must stay a name
jq '(.agents[] | select(.name == "orchestrator")).name_full = "--dangerously-skip-permissions"' "$S/team.json" > "$S/team.json.t" && mv "$S/team.json.t" "$S/team.json"
opt unset; assert_eq "off: wake, a recorded name that looks like a flag" "$(woken)" "--resume|sess-1|--name|--dangerously-skip-permissions|$TAIL"
opt true;  assert_eq "on: wake, a recorded name that looks like a flag stays a name" "$(woken)" "--resume|sess-1|--name|--dangerously-skip-permissions|--remote-control=--dangerously-skip-permissions|$TAIL"

# the same for a folder's name, which names its agents
mk -p; opt true
p=$( (cd "$H/-p" && hh-spawn --agent impl --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 15 2>/dev/null) )
assert_eq "on: an agent in a folder whose name starts with '-'" "$(argv "$p")" "--name|-p-impl|--remote-control=-p-impl|--model|sonnet|--effort|medium|--permission-mode|auto|--allowedTools|<allowed>|--disallowedTools|AskUserQuestion|--settings|<settings>|"; drop "$p"

id=$(hub task two --text "Write the guide"); id=${id%%$'\t'*}
startd() { local p; p=$(hub start two "$id" --mode auto --still 2 --max-wait 15 2>/dev/null); argv "$p"; drop "$p"; }
opt unset; assert_eq "off: start" "$(startd)" "--name|two-orchestrator|$TAIL"
opt true;  assert_eq "on: start" "$(startd)" "--name|two-orchestrator|--remote-control=two-orchestrator|$TAIL"

t_done

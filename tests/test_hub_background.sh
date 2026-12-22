#!/usr/bin/env bash
# A hub that Claude Code runs as a background job (its process is `claude bg-spare`) has no pane hivehouse can type into, and
# the pane it recorded may hold another conversation. It is told so, reads its own transcript, and rotates by handoff and the
# owner's /clear. Only that positive sign changes anything. Tried with a stand-in only.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
H="$T_TMP/work"; mkdir -p "$H/$T_HUB/memory" "$T_TMP/cl" "$CLAUDE_CONFIG_DIR/projects/p" "$CLAUDE_CONFIG_DIR/sessions"; H=$(cd "$H" && pwd -P); HJ="$H/$T_HUB/hub.json"
echo '{"projects":[]}' > "$H/$T_HUB/projects.json"
printf '# hub handoff\n\n## START HERE\nx\n' > "$H/$T_HUB/memory/hub-handoff.md"
usage() { jq -nc --argjson n "$2" '{type:"assistant", isSidechain:false, message:{model:"claude-sonnet-5-5", usage:{input_tokens:$n, cache_read_input_tokens:0, cache_creation_input_tokens:0, output_tokens:0}}}' > "$CLAUDE_CONFIG_DIR/projects/p/$1.jsonl"; }
usage s1 100000; usage s9 160000   # 50 and 80 percent of 200000
# cl/claude <word> <session id> <kind> <command>...: a Claude (by its argv) that records its session and runs the command
cat > "$T_TMP/cl/claude" <<'CL'
#!/usr/bin/env bash
word=$1; sid=$2; kind=$3; shift 3
jq -nc --argjson p "$$" --arg s "$sid" --arg k "$kind" '{pid:$p, sessionId:$s, name:"hub"} + (if $k == "-" then {} else {kind:$k} end)' > "$CLAUDE_CONFIG_DIR/sessions/$$.json"
cd "$H" || exit 9
"$@"
CL
chmod +x "$T_TMP/cl/claude"; export H
bg() { bash "$T_TMP/cl/claude" bg-spare s9 - "$@"; }
fg() { local kind=$1; shift; bash "$T_TMP/cl/claude" --resume s9 "$kind" "$@"; }
hh_tmux new-session -d -s hubpane "sleep 600"; P1=$(hh_tmux list-panes -t =hubpane -F '#{pane_id}')
cat > "$T_TMP/pane-claude" <<'CL'
sleep 600
CL
mkdir -p "$T_TMP/rec"; cp "$T_TMP/pane-claude" "$T_TMP/rec/claude"
bash "$T_TMP/rec/claude" & REC=$!; t_track "$REC"; sleep 0.3
ident=$(hh_pane_identity "$HH_TMUX_SOCKET" "$P1")
record() {  # hub.json: a live recorded hub with session s1 in the pane
  jq -nc --arg c "$REC" --arg cs "$(hh_lstart "$REC")" --arg k "$HH_TMUX_SOCKET" --arg p "$P1" --arg pp "${ident%%$'\t'*}" --arg ps "${ident#*$'\t'}" \
    '{name:"hub", claude_pid:$c, claude_started:$cs, session_id:"s1", window:200000, socket:$k, pane:$p, pane_pid:$pp, pane_started:$ps}' > "$HJ"; }

echo "-- the background job beside the recorded pane"
record
out=$(bg hh-hub context 2>&1); assert_status "context from the background job" $? 0
assert_contains "...reads that job's own transcript" "$out" "80"
assert_contains "...and says it is a background job" "$out" "background job"
out=$(bg hh-hub self --name hub 2>&1); assert_status "self is still refused while the recorded hub lives" $? 4
assert_contains "...saying it is a background job" "$out" "background job"
out=$(bg hh-hub rotate 2>&1); assert_status "rotate from it is refused" $? 4
assert_contains "...with the way to do it: the handoff, then the owner's /clear" "$out" "/clear"
sleep 1; case "$(hh_tmux capture-pane -p -t "$P1")" in *clear*) bad "something was typed into the pane" ;; *) ok "...and nothing was typed into the recorded pane" ;; esac

echo "-- no positive sign, nothing changes"
assert_eq "another Claude in the folder reads the hub's own level" "$(fg interactive hh-hub context 2>&1)" "$(cd "$H" && hh-hub context 2>&1)"
assert_eq "a record with a kind nobody knows is read the same way" "$(fg something-new hh-hub context 2>&1)" "$(fg interactive hh-hub context 2>&1)"
assert_contains "...which is the recorded session's" "$(fg - hh-hub context 2>&1)" "50"

echo "-- a background job that is the recorded hub, with no pane"
rm -f "$HJ"
out=$(bg hh-hub self --name hub --window 200000 2>&1); assert_status "it records itself" $? 0
assert_contains "...and is told it is a background job" "$out" "background job"
# the Stop hook below the same stand-in, which first records itself as the hub
stopit() {  # stopit <word>: what the Stop hook says to a hub recorded by that Claude, outside tmux
  rm -f "$HJ" "$H/$T_HUB/rotate-asked.json"
  bash "$T_TMP/cl/claude" "$1" s9 - bash -c 'hh-hub self --name hub --window 200000 >/dev/null 2>&1; printf "{\"session_id\":\"s9\"}" | TMUX= TMUX_PANE= CLAUDE_PLUGIN_OPTION_ROTATE_AT_PERCENT=50 hh-stop-hook' | jq -r '.reason // empty' 2>/dev/null; }
said=$(stopit bg-spare)
assert_contains "the Stop hook asks a background hub at the level" "$said" "/clear"
assert_contains "...to update its handoff first" "$said" "hub-handoff.md"
case "$said" in *"run hh-hub rotate"*) bad "...but it told it to run hh-hub rotate" ;; *) ok "...not to run hh-hub rotate" ;; esac
assert_eq "a hub outside tmux that is no background job is told nothing, as before" "$(stopit --resume)" ""
t_done

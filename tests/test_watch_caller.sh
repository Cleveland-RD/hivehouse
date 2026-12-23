#!/usr/bin/env bash
# Who may run a watcher pass. --once and --loop type into panes (when the owner switched the continue line on) and write the watcher's
# records, so they follow the rule of `hh-hub type`: a marked session only when it is the hub; while the owner is away, a call with no
# Claude above it only from a terminal. --list and --line only read. The script and the away hook say the same.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P); HD="$H/$T_HUB"
(cd "$H" && hh-hub init) >/dev/null
r=$(t_repo work/proj); r=$(cd "$r" && pwd -P); mkdir -p "$r/$T_STATE"
(cd "$H" && hh-hub add proj --home proj) >/dev/null
D="$T_TMP/dg/area"; F="$D/delegate"; mkdir -p "$D"; chmod 755 "$D" "$T_TMP/dg"
away() { printf "$T_DELEGATE_LINE1"'\nhub=%s\nuntil=%s\nmcp=\n' "$H" "$(($(date +%s) + 3600))" > "$F"; chmod 644 "$F"; }
home() { : > "$F.gone"; [ ! -e "$F" ] || mv "$F" "$F.gone"; }
clean() { local f; for f in "$HD/watch.json" "$r/$T_STATE/watch.json"; do [ ! -e "$f" ] || mv "$f" "$f.kept"; done; }
wrote() { [ -e "$HD/watch.json" ] || [ -e "$r/$T_STATE/watch.json" ] || [ -e "$HD/watch.lock" ] || [ -e "$r/$T_STATE/watch.lock" ]; }
refused() { assert_status "$1" "$RC" 4; if grep -q 'already runs here' "$T_TMP/out" 2>/dev/null; then bad "...by the watcher's lock, not by the caller rule: $(cat "$T_TMP/out")"; else ok "...not by another watcher's lock"; fi; wrote && bad "...yet it wrote: $(ls "$HD" "$r/$T_STATE" | tr '\n' ' ')" || ok "...and nothing was written"; clean; }
ran() { assert_status "$1" "$RC" 0; [ -e "${2:-$HD}/watch.json" ] && ok "...and the pass wrote its list" || bad "no watch.json: $(cat "$T_TMP/out")"; clean; }

echo "-- the away hook: by the session's project, never by the folder the command stands in"
HOOK="$HH_REPO_ROOT/bin/hh-away-hook"
hook() {  # hook <session project> <command>
  ERR=$(jq -nc --arg c "$2" --arg d "$1" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}' | HH_AWAY_BYPASS=1 HH_PROJECT="$1" HH_AWAY_HUB="$H" HH_AWAY_MCP_ALLOW= "$HOOK" 2>&1 >/dev/null); RC=$?; }
printf 'cd %q && hh-watch --once\n' "$H" > "$r/pass.sh"
for c in "hh-watch --once" "hh-watch --loop" "cd $H && hh-watch --loop" "HH_HUB=$H hh-watch --once" 'a=--loop; hh-watch $a' 'hh-watch $(echo --once)' "$HH_REPO_ROOT/bin/hh-watch --once" "bash pass.sh" "nohup hh-watch --loop"; do
  hook "$r" "$c"; assert_status "another session is refused: ${c//$T_TMP/.}" "$RC" 2
done
for c in "hh-watch --list" "hh-watch --list --json" "hh-watch --line"; do hook "$r" "$c"; assert_status "...but may read: $c" "$RC" 0; done
hook "$r" "hh-watch --list --once"; assert_status "...and a pass hidden behind --list is refused" "$RC" 2
for c in "hh-watch --once" "hh-watch --loop"; do hook "$H" "$c"; assert_status "the hub's own session may: $c" "$RC" 0; done

echo "-- the script, asked by a Claude"
away; DB=$(t_delegate_bin "$F")
READABLE=0; ep=$(t_env_probe HH_PROBE=1) || ep=""
if [ -n "$ep" ]; then t_track "$ep"; sleep 0.5; hh_env_has "$ep" HH_PROBE=1 && READABLE=1; kill "$ep" 2>/dev/null; fi
if [ "$READABLE" = 1 ]; then
  CL=$(t_node_claude "$r"); NODE=$(command -v node)
  by() {  # by <VAR=value or nothing>... -- <command>...: run by a Claude launched with those variables
    local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
    env ${envs[@]+"${envs[@]}"} "$NODE" "$CL" "$@" >"$T_TMP/out" 2>&1; RC=$?; }
  marked=(HH_AWAY_BYPASS=1 HH_PROJECT="$r")
  by "${marked[@]}" -- env HH_HUB="$H" "$DB/hh-watch" --once; refused "a marked session of a project, HH_HUB naming the hub"
  assert_contains "...saying why" "$(cat "$T_TMP/out")" "away marker"
  by "${marked[@]}" -- bash -c 'cd "$1" && "$2/hh-watch" --once' _ "$H" "$DB"; refused "...standing in the hub's folder"
  by "${marked[@]}" -- "$DB/hh-watch" --once; refused "...on its own project's team"
  by "${marked[@]}" -- env -u HH_AWAY_BYPASS HH_HUB="$H" "$DB/hh-watch" --once; refused "...with the marker unset for the call"
  by "${marked[@]}" -- bash -c 'cd "$1" || exit 9; "$2/hh-watch" --loop & p=$!; i=0; while kill -0 $p 2>/dev/null && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done; if kill -0 $p 2>/dev/null; then kill $p; wait $p; exit 0; fi; wait $p' _ "$H" "$DB"
  refused "...and the loop"
  assert_eq "...and no watcher of this run is left" "$(ps -A -o command= | grep -F "$DB/hh-watch --loop" | grep -vc grep)" "0"
  by "${marked[@]}" -- env HH_HUB="$H" "$DB/hh-watch" --list; assert_status "...while --list reads" "$RC" 0
  by "${marked[@]}" -- env HH_HUB="$H" "$DB/hh-watch" --line; assert_status "...and --line" "$RC" 0
  by HH_AWAY_BYPASS=1 HH_PROJECT="$H" -- env HH_HUB="$H" "$DB/hh-watch" --once; ran "the marked hub runs a pass"
  by -- env HH_HUB="$H" "$DB/hh-watch" --once; ran "a session with no marker runs one, as in relay mode"
else echo "  SKIP no process here shows its launch environment (a node script is needed): the marked-caller cases"; fi
# a Claude whose launch environment cannot be read (a bash stand-in shows none), while the owner is away
mkdir -p "$T_TMP/bcl/p"; printf '#!/usr/bin/env bash\ncd "%s" && "$@"\n' "$H" > "$T_TMP/bcl/claude"
printf '#!/usr/bin/env bash\nsleep 30\n' > "$T_TMP/bcl/p/claude"
/bin/bash "$T_TMP/bcl/p/claude" & bp=$!; t_track "$bp"; sleep 0.4; hh_env_has "$bp" HH_AWAY_BYPASS=1; erc=$?; kill "$bp" 2>/dev/null
if [ "$erc" -eq 2 ] && [ -n "${DB:-}" ]; then
  /bin/bash "$T_TMP/bcl/claude" env HH_HUB="$H" "$DB/hh-watch" --once >"$T_TMP/out" 2>&1; RC=$?
  refused "a Claude whose launch environment cannot be read is refused while the owner is away"
  # a project no hub lists: there is no hub to judge the marker against, so the unreadable environment alone refuses
  lone=$(t_repo lone/proj); lone=$(cd "$lone" && pwd -P); mkdir -p "$lone/$T_STATE"
  /bin/bash "$T_TMP/bcl/claude" env -u HH_HUB bash -c 'cd "$1" && "$2/hh-watch" --once' _ "$lone" "$DB" >"$T_TMP/out" 2>&1; RC=$?
  refused "...also in a project that no hub is above"
  assert_contains "...saying why" "$(cat "$T_TMP/out")" "cannot be read"
  [ ! -e "$lone/$T_STATE/watch.json" ] && ok "...and that project got no list" || bad "a pass wrote in the project with no hub"
else echo "  SKIP this machine shows a bash stand-in's environment: the unreadable-environment case"; fi

echo "-- with no Claude above"
if hh_delegate_read "$F" "$(id -u)" "$(date +%s)" >/dev/null 2>&1; then
  detached() {  # detached [folder]: a process no Claude is above, with no terminal
    : > "$T_TMP/orphan.out"
    bash -c '( sleep 0.3; cd "$1" && "$2/hh-watch" --once </dev/null > "$3" 2>&1; echo "rc=$?" >> "$3" ) >/dev/null 2>&1 &' _ "${1:-$H}" "$DB" "$T_TMP/orphan.out"
    local i=0; while ! grep -q '^rc=' "$T_TMP/orphan.out" && [ "$i" -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
    RC=$(sed -n 's/^rc=//p' "$T_TMP/orphan.out"); cp "$T_TMP/orphan.out" "$T_TMP/out"; }
  terminal() {  # terminal [redirection of stdin]: the owner's own terminal, a pane of the test's tmux server, under no Claude
    : > "$T_TMP/term.out"
    hh_tmux new-session -d -c "$H" "'$DB/hh-watch' --once ${1:-} > '$T_TMP/term.out' 2>&1; echo rc=\$? >> '$T_TMP/term.out'"
    local i=0; while ! grep -q '^rc=' "$T_TMP/term.out" && [ "$i" -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
    RC=$(sed -n 's/^rc=//p' "$T_TMP/term.out"); cp "$T_TMP/term.out" "$T_TMP/out"; }
  env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
  detached; refused "while the owner is away, a detached call is refused"
  assert_contains "...saying why" "$(cat "$T_TMP/out")" "terminal"
  detached "$r"; refused "...standing in a project's folder too"
  terminal '</dev/null'; refused "...and in a pane whose input is no terminal"
  terminal; ran "while the owner is away, their own terminal runs a pass"
  home; detached; ran "with the owner home, a detached call runs as before"
else echo "  SKIP the fixture folder is not eligible here: $HH_DELEGATE_WHY"; fi

grep -qF "While the owner is away" "$HH_REPO_ROOT/docs/watch.md" && grep -q "needs a terminal" "$HH_REPO_ROOT/docs/watch.md" \
  && ok "the watcher's page says who may run it while the owner is away" || bad "docs/watch.md does not say who may run it while the owner is away"
t_done

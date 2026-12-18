#!/usr/bin/env bash
# hh-hub type <project> [<agent>]: the hub types one line (a slash command or text, from stdin) into the RECORDED pane of the project's orchestrator or of
# a recorded team agent, only when that pane is idle, only after the text has arrived in the prompt, and only as the hub. A fake claude in a real tmux pane.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P)
hub() { (cd "$H" && hh-hub "$@"); }
mkdir -p "$H/app"; git -C "$H/app" init -q -b main; git -C "$H/app" config user.email t@t; git -C "$H/app" config user.name t
echo x > "$H/app/README"; git -C "$H/app" add README; git -C "$H/app" commit -qm init; APP=$(cd "$H/app" && pwd -P)
hub init >/dev/null; hub add app --home app >/dev/null
SB="$T_TMP/g.sock"; PANE=""; WRC=""; APANE=""
setorch() {  # setorch <fake claude mode> [fixture]: a fresh orchestrator pane in that mode, recorded in team.json as hh-spawn --self records it
  [ -z "$PANE" ] || tmux -S "$SB" kill-session -t gb 2>/dev/null
  PANE=$(env -u HIVEHOUSE_HOME tmux -S "$SB" new-session -d -x 200 -y 56 -P -F '#{pane_id}' -s gb -c "$APP" -e "HH_FAKE_CLAUDE=$1" ${2:+-e "HH_FAKE_DIALOG=$2"} 'exec claude --name app-orchestrator') || PANE=""
  [ -n "$WRC" ] || { ( exec -a claude sleep 600 ) >/dev/null 2>&1 & WRC=$!; disown "$WRC"; t_track "$WRC"; }
  t_track "$(tmux -S "$SB" display -p '#{pid}')"; sleep 0.8
  local wi; wi=$(hh_pane_identity "$SB" "$PANE")
  mkdir -p "$APP/$T_STATE/team/orchestrator"
  jq -nc --arg k "$SB" --arg p "$PANE" --arg pp "${wi%%$'\t'*}" --arg ps "${wi#*$'\t'}" --arg c "$WRC" --arg cs "$(hh_lstart "$WRC")" \
    '{agents:[{name:"orchestrator", pane:$p, socket:$k, pane_pid:$pp, pane_started:$ps, claude_pid:$c, claude_started:$cs, name_full:"app-orchestrator"}]}' > "$APP/$T_STATE/team.json"
  jq -nc --arg t "$HH_REPO_ROOT/tests/fixtures/transcript.jsonl" '{session_id:"sess-app", transcript_path:$t}' > "$APP/$T_STATE/team/orchestrator/session.json"
}
addagent() {  # addagent <fake claude mode>: a team agent "impl" in its own pane, recorded as hh-spawn records an agent (its pane process is its Claude)
  tmux -S "$SB" kill-session -t ia 2>/dev/null
  APANE=$(env -u HIVEHOUSE_HOME tmux -S "$SB" new-session -d -x 200 -y 56 -P -F '#{pane_id}' -s ia -c "$APP" -e "HH_FAKE_CLAUDE=$1" 'exec claude --name app-impl') || APANE=""
  sleep 0.8
  local wi; wi=$(hh_pane_identity "$SB" "$APANE"); t_track "${wi%%$'\t'*}"
  jq --arg k "$SB" --arg p "$APANE" --arg pp "${wi%%$'\t'*}" --arg ps "${wi#*$'\t'}" '.agents |= (map(select(.name != "impl")) + [{name:"impl", pane:$p, socket:$k, pane_pid:$pp, pane_started:$ps}])' "$APP/$T_STATE/team.json" > "$T_TMP/team.new" && mv "$T_TMP/team.new" "$APP/$T_STATE/team.json"
}
screen() { tmux -S "$SB" capture-pane -p -J -S - -t "${1:-$PANE}"; }
typed() { screen "${1:-$PANE}" | grep -c '^GOT: ' | tr -d ' '; }
dotype() {  # dotype <stdin text, printf-style> [project] [agent]: sets RC and ERR
  ERR=$(printf -- "$1" | (cd "$H" && hh-hub type "${2:-app}" ${3:+"$3"}) 2>&1 >/dev/null); RC=$?
}
refuses() {  # refuses <label> <exit> <stdin> [project] [agent]: exit code, a reason, and nothing typed (in the orchestrator's pane)
  local before; before=$(typed); dotype "$3" "${4:-app}" "${5:-}"; sleep 0.5
  [ "$RC" -eq "$2" ] && [ -n "$ERR" ] && ok "refused: $1" || bad "$1: exit $RC [$ERR]"
  assert_eq "...and nothing was typed" "$(typed)" "$before"
}

setorch typebox
dotype '/goal ship the holiday branches\n'; assert_status "an idle recorded orchestrator pane takes a /goal line" "$RC" 0; sleep 1
assert_contains "...typed literally, then Enter (the fake logs the line it was given)" "$(screen)" "GOT: /goal ship the holiday branches"
assert_eq "...exactly once" "$(typed)" "1"
dotype '/doctor prompt-audit\n'; assert_status "any slash command is typed, not only /goal" "$RC" 0; sleep 1
assert_contains "...as it is" "$(screen)" "GOT: /doctor prompt-audit"
dotype 'please run the tests again\n'; assert_status "plain text is typed too" "$RC" 0; sleep 1
assert_contains "...as it is" "$(screen)" "GOT: please run the tests again"
dotype 'no newline at the end'; assert_status "a line with no trailing newline is typed too" "$RC" 0; sleep 1
assert_contains "...as it is" "$(screen)" "GOT: no newline at the end"
dotype 'caf\xc3\xa9 \xe2\x9c\x93 ok\n'; assert_status "valid UTF-8 beyond ASCII is typed" "$RC" 0; sleep 1
assert_contains "...unchanged" "$(screen)" "GOT: café ✓ ok"
dotype 'quotes "x" $HOME `id` ; & | <>\n'; assert_status "shell characters are typed as text, not run (send-keys -l)" "$RC" 0; sleep 1
assert_contains "...the line arrives unchanged" "$(screen)" 'GOT: quotes "x" $HOME `id` ; & | <>'
long="/goal $(printf 'a%.0s' $(seq 994))"; assert_eq "(the long line is exactly 1000 characters)" "${#long}" "1000"
dotype "$long"; assert_status "a line of exactly 1000 characters is typed" "$RC" 0; sleep 1
for dl in '- fix the failing test' '-> next' '-h' '--help me'; do
  dotype "$dl\n"; assert_status "a line that starts with a dash is typed as text: [$dl]" "$RC" 0; sleep 1
  assert_contains "...and arrives unchanged" "$(screen)" "GOT: $dl"
done
euro999=$(printf '\xe2\x82\xac%.0s' $(seq 333))   # 333 characters, 999 bytes
dotype "$euro999\n"; assert_status "333 characters of 3 bytes (999 bytes) are typed" "$RC" 0; sleep 1
assert_contains "...unchanged" "$(screen)" "GOT: $euro999"

echo "-- the line: one line, 1000 bytes, no control character, valid UTF-8, never empty (any locale)"
refuses "a second line" 4 'a\nb\n'
refuses "...an empty second line" 4 'a\n\n'
refuses "a tab in the line" 4 'a\tb\n'
refuses "an escape in the line" 4 'a\033[Ab\n'
refuses "a carriage return in the line" 4 'a\rb\n'
refuses "a DEL in the line" 4 'a\177b\n'
refuses "invalid UTF-8 (a lone 0xff)" 4 'a\xffb\n'
refuses "a raw C1 byte (0x85)" 4 'a\x85b\n'
refuses "a C1 control as UTF-8 (U+0085)" 4 'a\xc2\x85b\n'
refuses "...U+009B (a CSI)" 4 'a\xc2\x9bb\n'
refuses "...U+009F (the top of the C1 range)" 4 'a\xc2\x9fb\n'
refuses "...U+0080 (the bottom of the C1 range)" 4 'a\xc2\x80b\n'
refuses "U+2028 (line separator)" 4 'a\xe2\x80\xa8b\n'
refuses "U+2029 (paragraph separator)" 4 'a\xe2\x80\xa9b\n'
refuses "a truncated multibyte character" 4 'a\xe2\x80\n'
refuses "a line of 1001 characters" 4 "${long}a"
refuses "empty stdin" 4 ''
refuses "a line of spaces" 4 '   \n'
wide=$(printf '\xe2\x82\xac%.0s' $(seq 334))   # 334 characters, 1002 bytes: valid UTF-8 just over the limit (macOS iconv rejects valid multibyte input past about 1024 bytes, so the length is checked first)
wide4=$(printf '\xe2\x82\xac%.0s' $(seq 400))   # 1200 bytes: past the point where macOS iconv refuses valid multibyte input
for loc in C en_US.UTF-8 POSIX; do
  ERR=$(printf '%s\n' "$wide4" | (cd "$H" && LC_ALL=$loc hh-hub type app) 2>&1 >/dev/null); RC=$?; [ "$RC" -eq 4 ] && ok "1200 bytes of 400 characters are refused under LC_ALL=$loc" || bad "wide4 under $loc: exit $RC [$ERR]"
  assert_contains "...for their length, not as invalid UTF-8 (the length is checked before iconv)" "$ERR" "at most 1000"
  ERR=$(printf '%s\n' "$wide" | (cd "$H" && LC_ALL=$loc hh-hub type app) 2>&1 >/dev/null); RC=$?; [ "$RC" -eq 4 ] && ok "1002 bytes of 334 characters are over the 1000-byte limit under LC_ALL=$loc" || bad "wide line under $loc: exit $RC [$ERR]"
  assert_contains "...refused for its length, not as invalid UTF-8" "$ERR" "at most 1000"
  ERR=$(printf 'a\xc2\x85b\n' | (cd "$H" && LC_ALL=$loc hh-hub type app) 2>&1 >/dev/null); RC=$?; [ "$RC" -eq 4 ] && ok "the C1 refusal holds under LC_ALL=$loc" || bad "C1 under $loc: exit $RC [$ERR]"
  ERR=$(printf 'a\xffb\n' | (cd "$H" && LC_ALL=$loc hh-hub type app) 2>&1 >/dev/null); RC=$?; [ "$RC" -eq 4 ] && ok "...and the invalid UTF-8 refusal" || bad "bad UTF-8 under $loc: exit $RC [$ERR]"
done
(cd "$H" && hh-hub type >/dev/null 2>&1 </dev/null); assert_status "no project is a usage error" $? 64
(cd "$H" && hh-hub type app impl extra >/dev/null 2>&1 </dev/null); assert_status "an extra argument is a usage error" $? 64
refuses "a project the hub does not list" 2 'x\n' nosuch

echo "-- the pane must be idle, and the text must reach the prompt"
setorch busy
refuses "a busy pane (never still)" 5 'x\n'; assert_contains "...saying it is busy" "$ERR" "busy"
setorch dialog
refuses "a dialog on the screen" 5 'zq7dialogtext\n'; assert_contains "...saying a question is up" "$ERR" "question"
assert_eq "...and no key reached the dialog (nothing was typed into it)" "$(screen | grep -c zq7dialogtext)" "0"
setorch bare
refuses "a pane with no prompt box at all" 5 'x\n'
setorch frozenwork "$HH_REPO_ROOT/tests/fixtures/working/06-working-7s.ansi"
assert_eq "(the capture reads as idle by the prompt box alone, and as working by its working line)" "$(hh_pane_text "$PANE" "$SB" | { hh_pane_idle_text; echo $?; } | tail -1) $(hh_pane_text "$PANE" "$SB" | hh_pane_working_seconds)" "0 6"
refuses "a still pane whose empty prompt is a working session's (a real capture)" 5 'x\n'; assert_contains "...saying it shows a working line" "$ERR" "working line"
setorch dropbox
before=$(typed); dotype 'x\n'; sleep 0.5
[ "$RC" -eq 5 ] && ok "text that never reaches the prompt: refused" || bad "dropbox: exit $RC [$ERR]"
assert_contains "...saying no Enter was sent and the text may be left" "$ERR" "no Enter was sent"
assert_eq "...and no Enter reached the session" "$(typed)" "$before"
setorch wrapbox
g218="/goal Every ticket in the holiday queue is pushed to its grouped branch with a reviewer PASS, or marked blocked with its reason; then the next project starts. This line is padded to be long enough to wrap twice."
dotype "$g218\n"; assert_status "a /goal line of ${#g218} characters that Claude Code wraps inside its box is typed" "$RC" 0; sleep 1
assert_contains "...and Enter was sent" "$(screen)" "GOT: $g218"
l300=$(for i in $(seq 60); do printf 'wd%03d ' "$i"; done | cut -c1-300 | sed 's/ *$//')
dotype "$l300\n"; assert_status "a line of ${#l300} characters, wrapped over several lines, is typed" "$RC" 0; sleep 1
assert_contains "...and Enter was sent" "$(screen)" "GOT: $l300"
setorch dlgprompt
dotype 'x\n'; [ "$RC" -eq 5 ] && ok "a dialog drawn inside the box above the input line: refused" || bad "dlgprompt: exit $RC [$ERR]"
assert_contains "...saying a question may be on the screen" "$ERR" "question"
assert_eq "...and no Enter reached it" "$(screen | grep -c 'KEY: ENTER')" "0"
setorch dlgbox
dotype 'x\n'; [ "$RC" -eq 5 ] && ok "a dialog that opens as the text arrives: refused, no Enter" || bad "dlgbox: exit $RC [$ERR]"
setorch typebox
dotype '/goal x\n'; assert_status "(an idle pane takes it again)" "$RC" 0; sleep 1

echo "-- a recorded team agent"
addagent typebox
dotype '/doctor prompt-audit\n' app impl; assert_status "a recorded team agent's pane takes a line" "$RC" 0; sleep 1
assert_contains "...in the agent's pane" "$(screen "$APANE")" "GOT: /doctor prompt-audit"
assert_eq "...and not in the orchestrator's" "$(typed "$PANE")" "$(typed "$PANE")"
b=$(typed "$PANE"); dotype 'only for impl\n' app impl; sleep 1; assert_eq "...the orchestrator's pane is untouched" "$(typed "$PANE")" "$b"
dotype 'to the orchestrator by name\n' app orchestrator; assert_status "the orchestrator may be named" "$RC" 0; sleep 1
assert_contains "...and gets it" "$(screen "$PANE")" "GOT: to the orchestrator by name"
refuses "an agent the team does not have" 2 'x\n' app nosuch
refuses "an agent of another project" 2 'x\n' app other
tf="$APP/$T_STATE/team.json"; cp "$tf" "$T_TMP/team.good"
jq '(.agents[] | select(.name == "impl") | .pane_started) = "Mon Jan  1 00:00:00 2001"' "$T_TMP/team.good" > "$tf"; b=$(typed "$APANE"); dotype 'x\n' app impl
[ "$RC" -eq 4 ] && ok "refused: an agent whose recorded pane start time is stale" || bad "stale agent: exit $RC [$ERR]"; assert_eq "...and nothing was typed" "$(typed "$APANE")" "$b"
jq '(.agents[] | select(.name == "impl") | .pane_pid) = "1"' "$T_TMP/team.good" > "$tf"; dotype 'x\n' app impl; [ "$RC" -eq 4 ] && ok "refused: an agent whose recorded pane pid is not the pane's" || bad "pid agent: exit $RC [$ERR]"
jq '(.agents[] | select(.name == "impl") | .pane) = "%999"' "$T_TMP/team.good" > "$tf"; dotype 'x\n' app impl; [ "$RC" -eq 4 ] && ok "refused: an agent whose pane is gone" || bad "gone agent: exit $RC [$ERR]"
cp "$T_TMP/team.good" "$tf"

echo "-- the orchestrator must be the recorded one, with its Claude"
setorch typebox
cp "$APP/$T_STATE/team.json" "$T_TMP/team.good"; tf="$APP/$T_STATE/team.json"
jq '.agents[0].pane_started = "Mon Jan  1 00:00:00 2001"' "$T_TMP/team.good" > "$tf"; refuses "a stale pane start time in the record" 4 'x\n'
jq '.agents[0].pane_pid = "1"' "$T_TMP/team.good" > "$tf"; refuses "a pane pid that is not the pane's" 4 'x\n'
jq '.agents[0].claude_started = "Mon Jan  1 00:00:00 2001"' "$T_TMP/team.good" > "$tf"; refuses "a Claude start time that is not the process's" 4 'x\n'
jq '.agents[0].claude_pid = "1"' "$T_TMP/team.good" > "$tf"; refuses "a Claude pid that is not Claude" 4 'x\n'
kp=$(hh_tmux list-panes -t keep -F '#{pane_id}' | head -1)
jq --arg p "$kp" --arg k "$HH_TMUX_SOCKET" '.agents[0].pane = $p | .agents[0].socket = $k' "$T_TMP/team.good" > "$tf"; refuses "a record that names another pane" 4 'x\n'
jq '.agents[0].pane = "%999"' "$T_TMP/team.good" > "$tf"; refuses "a record that names a pane that is gone" 4 'x\n'
rm -f "$tf"; refuses "no team record at all" 4 'x\n'
assert_contains "...saying there is no running orchestrator as recorded" "$ERR" "no running orchestrator as hivehouse recorded"
cp "$T_TMP/team.good" "$tf"
# an orchestrator that runs outside hivehouse (a session record only, no team.json entry): its pane is no recorded one
mkdir -p "$CLAUDE_CONFIG_DIR/sessions"; rm -f "$tf"
( exec -a claude sleep 600 ) >/dev/null 2>&1 & UP=$!; disown "$UP"; t_track "$UP"; sleep 0.3
jq -nc --argjson p "$UP" --arg n "app-orchestrator" --arg c "$APP" --arg t "x:@1.$PANE" '{pid:$p, name:$n, cwd:$c, tmux:$t, kind:"interactive"}' > "$CLAUDE_CONFIG_DIR/sessions/$UP.json"
refuses "an orchestrator running outside hivehouse (not registered)" 4 'x\n'
assert_contains "...saying it is not registered, so its pane is not a recorded one" "$ERR" "not registered with hivehouse, so its pane is not a recorded one"
rm -f "$CLAUDE_CONFIG_DIR/sessions/$UP.json"; kill "$UP" 2>/dev/null; cp "$T_TMP/team.good" "$tf"
dotype '/goal x\n'; assert_status "(the good record again works)" "$RC" 0; sleep 1

echo "-- one send path: the text is sent once, literally, and Enter only after the check"
assert_eq "bin/hh-hub's type sends the text with one send-keys -l" "$(awk '/^type\)/{f=1} f&&/^window\)/{f=0} f&&/send-keys -t "\$tpane" -l/{c++} END{print c+0}' "$HH_REPO_ROOT/bin/hh-hub")" "1"

echo "-- only the hub: a marked team session, an orphan, env -u and HH_AWAY_BYPASS=0 type into no pane"
READABLE=0; ep=$(t_env_probe HH_PROBE=1) || ep=""
if [ -n "$ep" ]; then t_track "$ep"; sleep 0.5; hh_env_has "$ep" HH_PROBE=1 && READABLE=1; kill "$ep" 2>/dev/null; fi
if [ "$READABLE" = 1 ]; then
  NC=$(t_node_claude "$H"); NODEBIN=$(command -v node)
  run() { local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
    printf 'x\n' | env ${envs[@]+"${envs[@]}"} "$NODEBIN" "$NC" "$@" 2>"$T_TMP/err"; RC=$?; }
  b=$(typed); ba=$(typed "$APANE")
  run HH_AWAY_BYPASS=1 HH_PROJECT="$APP" -- hh-hub type app; assert_status "a marked project session (HH_PROJECT is its project) types into its own project's orchestrator: refused" "$RC" 4
  assert_contains "...saying why" "$(cat "$T_TMP/err")" "HH_PROJECT"
  run HH_AWAY_BYPASS=1 HH_PROJECT="$APP" -- hh-hub type app impl; assert_status "...and into an agent's pane (its own included)" "$RC" 4
  run HH_AWAY_BYPASS=1 -- hh-hub type app; assert_status "a marked session with no HH_PROJECT is refused" "$RC" 4
  run HH_AWAY_BYPASS=1 HH_PROJECT="$H/" -- hh-hub type app; assert_status "...the hub's folder with a trailing slash is not the hub's folder" "$RC" 4
  run HH_AWAY_BYPASS=1 HH_PROJECT="$APP" -- env -u HH_AWAY_BYPASS hh-hub type app; assert_status "a marked project session that unsets HH_AWAY_BYPASS for the call is still refused (the launch environment decides)" "$RC" 4
  run HH_AWAY_BYPASS=1 HH_PROJECT="$APP" -- env HH_AWAY_BYPASS=0 hh-hub type app; assert_status "...and one that sets HH_AWAY_BYPASS=0" "$RC" 4
  run HH_AWAY_BYPASS=1 HH_PROJECT="$APP" -- env HH_AWAY_BYPASS=0 HH_PROJECT="$H" hh-hub type app; assert_status "...and one that also sets HH_PROJECT to the hub's folder" "$RC" 4
  assert_eq "...and nothing was typed by any of them (orchestrator and agent panes)" "$(typed) $(typed "$APANE")" "$b $ba"
  run HH_AWAY_BYPASS=1 HH_PROJECT="$H" -- hh-hub type app; assert_status "the marked hub (HH_PROJECT is its folder) types it" "$RC" 0; sleep 1
  assert_eq "...one more line" "$(typed)" "$((b + 1))"
  run HH_PROJECT="$APP" -- hh-hub type app; assert_status "an unmarked caller (relay mode) is not asked for a marker" "$RC" 0; sleep 1
else echo "  SKIP no process here shows its launch environment (a node script is needed): the marked-caller cases"; fi
# a detached process has no Claude above it: while the owner is away it is refused, whatever its variables say
ME=$(id -u); NOW=$(date +%s); DD="$T_TMP/dg/area"; DF="$DD/delegate"; mkdir -p "$DD"; chmod 755 "$DD" "$T_TMP/dg"
printf "$T_DELEGATE_LINE1"'\nhub=%s\nuntil=%s\nmcp=\n' "$H" "$((NOW + 3600))" > "$DF"; chmod 644 "$DF"
if hh_delegate_read "$DF" "$ME" "$NOW" >/dev/null 2>&1; then
  DB=$(t_delegate_bin "$DF"); b=$(typed)
  orphan() {  # orphan <label> <env words...>: `( hh-hub type app ) &` from a shell that exits at once, so the call has no Claude above it
    local label=$1; shift
    rm -f "$T_TMP/orphan.out"; printf 'x\n' > "$T_TMP/orphan.in"
    bash -c '( sleep 0.3; env "$@" "'"$DB"'/hh-hub" type app < "'"$T_TMP"'/orphan.in" > "'"$T_TMP"'/orphan.out" 2>&1; echo "rc=$?" >> "'"$T_TMP"'/orphan.out" ) >/dev/null 2>&1 &' _ "$@"
    sleep 2; O=$(cat "$T_TMP/orphan.out" 2>/dev/null)
    case "$O" in *"rc=4"*) ok "refused: $label" ;; *) bad "$label: [$O]" ;; esac
  }
  mkdir -p "$H/$T_HUB"; cd "$H"
  orphan "a detached call while the owner is away" HH_X=1
  assert_contains "...saying no Claude is above it" "$O" "no Claude session is above this process"
  orphan "a detached call with HH_AWAY_BYPASS=0" HH_AWAY_BYPASS=0
  orphan "a detached call with HH_PROJECT set to the hub's folder" HH_AWAY_BYPASS=0 HH_PROJECT="$H"
  assert_eq "...nothing was typed by any of them" "$(typed)" "$b"
  rm -f "$DF"; rm -f "$T_TMP/orphan.out"
  bash -c '( sleep 0.3; env HH_X=1 "'"$DB"'/hh-hub" type app < "'"$T_TMP"'/orphan.in" > "'"$T_TMP"'/orphan.out" 2>&1; echo "rc=$?" >> "'"$T_TMP"'/orphan.out" ) >/dev/null 2>&1 &'
  for i in $(seq 30); do grep -q "rc=" "$T_TMP/orphan.out" 2>/dev/null && break; sleep 0.5; done; case "$(cat "$T_TMP/orphan.out" 2>/dev/null)" in *"rc=0"*) ok "not away (no file): the same detached call types (relay mode is unchanged)" ;; *) bad "relay orphan: [$(cat "$T_TMP/orphan.out" 2>/dev/null)]" ;; esac
else echo "  SKIP the fixture folder is not eligible here: the detached-call cases"; fi
t_done

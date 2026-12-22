#!/usr/bin/env bash
# Closing an orchestrator's session: hh-self-close <name> (the orchestrator, its last act) and hh-hub close <project> (the hub). Both
# refuse while anything is still owed, return at once, and from a detached copy type /exit once into the recorded pane, when it is idle,
# then see the Claude process end. The orchestrator here is a stand-in under a shell that records whatever reaches it afterwards.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
H="$T_TMP/work"; mkdir -p "$H" "$T_TMP/cl"; H=$(cd "$H" && pwd -P); HD="$H/$T_HUB"
(cd "$H" && hh-hub init >/dev/null)
r=$(t_repo work/proj); r=$(cd "$r" && pwd -P); ST="$r/$T_STATE"; mkdir -p "$ST/team/orchestrator" "$ST/team/impl" "$ST/handoffs"
git -C "$r" worktree add -q "$H/proj-wt" -b wt; WT="$H/proj-wt"; mkdir -p "$WT/$T_STATE/team/side"
echo '{"projects":[{"name":"proj","home":"proj","repos":["proj"]},{"name":"other","home":"other","repos":["other"]}]}' > "$HD/projects.json"
mkdir -p "$CLAUDE_CONFIG_DIR/sessions" "$r/docs"
TYPED="$T_TMP/typed"; FLAG="$T_TMP/flag"; HANDOFF="$ST/handoffs/orchestrator.md"

# The stand-in, Claude by its argv. It draws what is typed into its prompt box, records every key in <typed> (Enter as a newline), and
# runs a command file <typed>.cmd as its own child, as a Claude runs its Bash tool: that is how hh-self-close is called "by" it.
# stays: ignores /exit. exits: ends on it. asks: answers /exit with a question. dlgonkey: the first key opens a dialog. drop: keys never
# show in the box. half: the owner's text is already in the box. dialog: a question on screen. busy: never idle. gated-*: never idle until
# $FLAG exists; gated-gone then draws an idle prompt and ends, leaving that screen above the shell.
cat > "$T_TMP/cl/claude" <<'EOF'
mode=$1; typed=$2; flag=$3; buf=""
box() { printf '\n────────────────────────────── fake ──\n❯\xc2\xa0%s\n────────────────────────────── fake ──\n  footer line\n' "${1:-}"; }
ask() { printf '────────────────────────────── fake ──\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Enter to confirm · Esc to cancel\n'; }
poll() { [ ! -f "$typed.cmd" ] || { mv "$typed.cmd" "$typed.run"; bash "$typed.run" > "$typed.out" 2>&1; echo $? > "$typed.rc"; }; }
stty -icanon -echo
case "$mode" in gated-*) while [ ! -e "$flag" ]; do poll; date; sleep 0.3; done; printf '\033[2J\033[H'; mode=${mode#gated-} ;; esac
case "$mode" in
  gone) box; stty icanon echo; exit 0 ;;
  busy) while :; do poll; date; sleep 0.3; done ;;
  dialog) ask ;;
  half) buf="the owner's half" ; box "$buf" ;;
  *) box ;;
esac
while :; do
  poll
  IFS= read -rsn1 -t 1 k || continue
  if [ -n "$k" ]; then
    printf '%s' "$k" >> "$typed"; buf="$buf$k"
    case "$mode" in dlgonkey) ask; mode=dialog ;; drop|dialog) ;; *) box "$buf" ;; esac
  else
    printf '\n' >> "$typed"
    case "$mode:$buf" in
      exits:/exit) stty icanon echo; exit 0 ;;
      asks:/exit) ask; mode=dialog ;;
      dialog:*) ;;
      *) buf=""; box ;;
    esac
  fi
done
EOF
pane_of() { hh_tmux list-panes -t "=$1" -F '#{pane_id}' 2>/dev/null | head -1; }
child_of() { ps -A -o pid=,ppid= | awk -v pp="$1" '$2 == pp {print $1; exit}'; }
start() {  # start <tmux session> <mode> <typed file> [own [socket]]: prints "<pane> <pane pid> <claude pid>". The stand-in runs below a shell
  local p pp c="" i=0 s=${5:-$HH_TMUX_SOCKET} cmd    # that records what reaches it afterwards, or (own) as the pane's own process
  cmd="bash \"$T_TMP/cl/claude\" $2 \"$3\" \"$FLAG\""
  [ "${4:-}" = own ] || cmd="bash -c '$cmd; while IFS= read -r l; do printf \"SHELL %s\\n\" \"\$l\" >> \"$3\"; done'"
  tmux -S "$s" kill-session -t "=$1" 2>/dev/null
  env -u HIVEHOUSE_HOME tmux -S "$s" new-session -d -x 120 -y 40 -s "$1" "$cmd"
  p=$(tmux -S "$s" list-panes -t "=$1" -F '#{pane_id}' | head -1); pp=$(tmux -S "$s" display-message -p -t "$p" '#{pane_pid}')
  if [ "${4:-}" = own ]; then c=$pp; else
    while [ -z "$c" ] && [ "$i" -lt 50 ]; do c=$(child_of "$pp"); sleep 0.1; i=$((i + 1)); done
  fi
  echo "$p $pp $c"
}
record() { jq -nc --argjson p "$1" --arg s "$2" --arg n "$3" '{pid:$p, sessionId:$s, name:$n, kind:"interactive", status:"idle"}' > "$CLAUDE_CONFIG_DIR/sessions/$1.json"; }
member() {  # member <team root> <name> <tmux session> <mode> <orchestrator 0|1> [own [socket]]: adds a stand-in to that root's team
  local p pp c f="$1/$T_STATE/team.json" s=${7:-$HH_TMUX_SOCKET}
  read -r p pp c <<< "$(start "$3" "$4" "$TYPED.$2" "${6:-}" "$s")"
  [ -f "$f" ] || echo '{"agents":[]}' > "$f"
  jq --arg n "$2" --arg k "$s" --arg p "$p" --arg pp "$pp" --arg ps "$(hh_lstart "$pp")" --arg c "$c" --arg cs "$(hh_lstart "$c")" --arg o "$5" \
    '.agents += [{name:$n, socket:$k, pane:$p, pane_pid:$pp, pane_started:$ps} + (if $o == "1" then {claude_pid:$c, claude_started:$cs} else {} end)]' "$f" > "$f.n" && mv "$f.n" "$f"
  [ "$5" != 1 ] || record "$c" s1 proj-orchestrator
}
iso_ago() { local t=$(($(date +%s) - $1 * 60)); date -u -r "$t" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date -u -d "@$t" '+%Y-%m-%dT%H:%M:%SZ'; }
session() { jq -nc --arg at "$(iso_ago "$1")" '{session_id:"s1", transcript_path:"/nowhere", source:"startup", at:$at}' > "$ST/team/orchestrator/session.json"; }   # session <minutes ago it started>
task() { jq -nc --arg i "$1" --arg p "$2" --arg e "$3" '{id:$i, project:$p, event:$e, at:"2026-01-01T00:00:00Z"}' >> "$HD/tasks.jsonl"; }   # task <id> <project> <event>
typed() { cat "$TYPED.orchestrator" 2>/dev/null; }
exits() { typed | grep -c '^/exit$'; }
log() { cat "$ST/close.log" 2>/dev/null; }
cpid() { jq -r '.agents[] | select(.name == "orchestrator") | .claude_pid' "$ST/team.json"; }
edit() { jq "$1" "$ST/team.json" > "$ST/team.json.n" && mv "$ST/team.json.n" "$ST/team.json"; }
reset() {  # reset [mode [own [socket]]]: a team of one idle orchestrator that owes nothing, its handoff saved after its session started
  rm -f "$FLAG" "$TYPED".*.cmd "$TYPED".*.rc "$CLAUDE_CONFIG_DIR"/sessions/*.json; : > "$TYPED.orchestrator"; : > "$TYPED.impl"; : > "$TYPED.side"; : > "$ST/close.log"; : > "$HD/tasks.jsonl"
  hh_tmux kill-session -t =a 2>/dev/null; hh_tmux kill-session -t =s 2>/dev/null
  echo '{"agents":[]}' > "$ST/team.json"; echo '{"agents":[]}' > "$WT/$T_STATE/team.json"
  member "$r" orchestrator o "${1:-exits}" 1 "${2:-}" "${3:-}"
  session 60; printf '## START HERE\nx\n' > "$HANDOFF"
  task proj-1 proj asked; task proj-1 proj "done"; task proj-1 proj note; task other-1 other asked
}
by_orchestrator() {  # by_orchestrator <command line>: run by the orchestrator's own stand-in; prints its output, returns its status
  local c="$TYPED.orchestrator" i=0 v
  rm -f "$c.rc" "$c.out"
  { for v in PATH HOME TMPDIR HIVEHOUSE_HOME HH_TMUX_SOCKET TMUX_TMPDIR T_RUN_DIR T_REAL_TMUX T_STRAY CLAUDE_CONFIG_DIR HH_MANAGED_SETTINGS HH_SLOT_LOCAL HH_HUB; do
      printf 'export %s=%q\n' "$v" "${!v:-}"; done
    printf 'cd %q && %s\n' "${FROM:-$r}" "$1"; } > "$c.new" && mv "$c.new" "$c.cmd"
  while [ ! -s "$c.rc" ] && [ "$i" -lt 100 ]; do sleep 0.2; i=$((i + 1)); done
  cat "$c.out" 2>/dev/null; return "$(cat "$c.rc" 2>/dev/null || echo 98)"
}
self_close() { by_orchestrator "hh-self-close orchestrator --still 2 --max ${MAX:-20}"; }
hub_close() { (cd "$H" && hh-hub close proj --still 2 --max "${MAX:-20}"); }
CRC=0
close() { "${FORM}_close" > "$T_TMP/out" 2>&1; CRC=$?; return "$CRC"; }
out() { cat "$T_TMP/out"; }
finished() {  # wait for the detached copy to log how it ended; a close that was not accepted has none
  local i=0
  [ "$CRC" = 0 ] || return 0
  while ! log | grep -Eq ' (closed|FAILED) orchestrator' && [ "$i" -lt 80 ]; do sleep 0.5; i=$((i + 1)); done; sleep 1
}
refused() {  # refused <what> <status> <words in the message>: told to the caller, and nothing is typed, then or later
  close; assert_status "$FORM: $1" $? "$2"
  assert_contains "...saying why" "$(out)" "$3"
  sleep 4; assert_eq "...nothing is typed" "$(typed)" ""
}
stopped() {  # stopped <what> <words in the log>: the detached copy gave up and typed nothing, into the session or the shell
  finished
  assert_contains "$FORM: $1" "$(log)" "FAILED orchestrator"
  assert_contains "...logged why" "$(log)" "$2"
  assert_eq "...nothing was typed" "$(typed)" ""
}

for FORM in self hub; do
  echo "-- $FORM: it closes"
  reset exits; p=$(cpid)
  t0=$(date +%s); close; assert_status "$FORM: nothing is owed: accepted" $? 0
  [ $(($(date +%s) - t0)) -le 2 ] && ok "...returns at once" || bad "the call waited for the close"
  finished
  assert_eq "...typed /exit and nothing else" "$(typed)" "/exit"
  ps -p "$p" >/dev/null 2>&1 && bad "the Claude process still runs" || ok "...the Claude process ended"
  assert_contains "...and it is logged" "$(log)" "closed orchestrator"
  [ -n "$(pane_of o)" ] && ok "...the pane and the shell under it stay" || bad "the pane is gone"

  echo "-- $FORM: the orchestrator is its pane's own process, on a tmux server of its own"
  reset exits own "$T_TMP/other.sock"; p=$(cpid)
  close; assert_status "$FORM: accepted" $? 0
  finished
  assert_eq "...typed into the recorded server's pane" "$(typed)" "/exit"
  assert_contains "...and logged as closed, though the pane went with the process" "$(log)" "closed orchestrator"
  ps -p "$p" >/dev/null 2>&1 && bad "the Claude process still runs" || ok "...the Claude process ended"
  tmux -S "$T_TMP/other.sock" kill-server 2>/dev/null

  echo "-- $FORM: the session does not end on /exit"
  reset stays; MAX=8 close; assert_status "$FORM: accepted" $? 0
  finished
  MAX=8 close; assert_status "$FORM: after a failed close another is accepted: the first let go of its lock" $? 0
  sleep 1; finished; : > "$ST/close.log"; : > "$TYPED.orchestrator"; reset stays; MAX=8 close; finished
  assert_contains "...logged as failed" "$(log)" "FAILED orchestrator"
  assert_contains "...saying the process did not end" "$(log)" "did not end"
  case "$(log)" in *" closed orchestrator"*) bad "it also reads as closed" ;; *) ok "...and never as closed" ;; esac
  sleep 3; assert_eq "...and /exit was typed once, never again" "$(typed)" "/exit"

  echo "-- $FORM: an agent of the team runs"
  reset; member "$r" impl a stays 0
  refused "an agent of the team runs" 4 "impl is running"
  reset; member "$WT" side s stays 0
  refused "an agent of a worktree's team runs" 4 "side is running"
  reset; edit '.agents += [{name:"impl", pane:"%999"}]'
  refused "an agent nothing proves stopped" 4 "impl"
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
  else refused "another process in the pane" 2 "not running"; fi

  echo "-- $FORM: what changes while it waits for an idle prompt"
  reset gated-gone; close; assert_status "$FORM: accepted while busy" $? 0
  sleep 3; assert_eq "...nothing is typed while it is busy" "$(typed)" ""
  : > "$FLAG"
  stopped "the Claude in the pane ended just before the keys, its prompt still on screen" "not the one recorded"
  reset gated-exits; close; sleep 2
  edit '(.agents[] | select(.name == "orchestrator") | .socket) = "/nowhere/tmux.sock"'; : > "$FLAG"
  stopped "the recorded socket changed" "not the one recorded"
  reset gated-exits; close; sleep 2; member "$r" impl a stays 0; : > "$FLAG"
  stopped "an agent was started meanwhile" "impl is running"
  reset gated-exits; close; sleep 2; task proj-3 proj asked; : > "$FLAG"
  stopped "a task arrived meanwhile" "proj-3"
  reset gated-exits; close; sleep 2; record "$(cpid)" s2 proj-orchestrator; : > "$FLAG"
  stopped "the session was cleared meanwhile" "cleared"
  reset half; MAX=6 close
  finished
  assert_contains "$FORM: the owner's half-typed text is never added to" "$(log)" "FAILED orchestrator"
  assert_eq "...nothing was typed" "$(typed)" ""
  for m in dlgonkey drop; do
    reset "$m"; MAX=8 close; finished
    assert_contains "$FORM: /exit that does not reach the prompt ($m) is logged as failed" "$(log)" "FAILED orchestrator"
    assert_eq "...typed once, no Enter and nothing to clear it" "$(typed; printf '|%s' "$(wc -l < "$TYPED.orchestrator" | tr -d ' ')")" "/exit|0"
  done
  reset asks; p=$(cpid); MAX=8 close; finished
  assert_contains "$FORM: a question instead of an end is logged as not closed" "$(log)" "did not end"
  sleep 3; assert_eq "...and nothing is typed after /exit" "$(typed; printf '|%s' "$(wc -l < "$TYPED.orchestrator" | tr -d ' ')")" "/exit|1"
  ps -p "$p" >/dev/null 2>&1 && ok "...the session is left as it is" || bad "the session was ended"
  reset dialog; close; assert_status "$FORM: accepted with a dialog up" $? 0
  stopped "a dialog is never typed into" "dialog"
  reset busy; MAX=5 close
  stopped "a pane that never goes idle" "never went idle"

  echo "-- $FORM: one close at a time"
  reset gated-exits; close; assert_status "$FORM: the first" $? 0
  close; assert_status "$FORM: a second while it is pending" $? 4
  assert_contains "...saying so" "$(out)" "already"
  (cd "$r" && hh-rotate orchestrator --still 2 --settle 1 --max 3 >"$T_TMP/rot" 2>&1); assert_status "$FORM: a rotation is refused while a close is pending" $? 4
  : > "$FLAG"; CRC=0; finished; assert_eq "...and /exit is typed once" "$(exits)" "1"
done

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
named; hub_up; hh_tmux kill-session -t =h1; sleep 1
not_found "a left-over record of a session that has ended"
named; hub_up; jq -nc '{projects:[]}' > "$HD/projects.json"
not_found "the hub found does not list this project"
named; hub_up; mkdir -p "$E2/$T_HUB"; cp "$HD/projects.json" "$HD/tasks.jsonl" "$E2/$T_HUB/"; running h2 "$E2" boss; hubrec "$E2" boss "$SPID"
not_found "two hubs of that name: which one cannot be told"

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
FROM=$WT refused "an open task of the repository holds a worktree's orchestrator" 4 "proj-9"

echo "-- no hub named, one found through HH_HUB"
reset; hubs_gone; listing proj; rm -f "$HD/hub.json"; task proj-9 proj asked
HH_HUB=$E refused "it lists this project: an open task holds" 4 "proj-9"
reset; jq -nc '{projects:[{name:"other", home:"/nowhere", repos:["/nowhere"]}]}' > "$HD/projects.json"; task other-9 other asked
HH_HUB=$E closes "it does not list this project: go on"
hubs_gone

echo "-- closing is pre-approved nowhere"
n=$(grep -rhE 'allowed-tools:|^ALLOWED=' "$HH_REPO_ROOT/skills" "$HH_REPO_ROOT/bin/hh-spawn" | grep -cE 'hh-self-close|hh-hub close|hh-hub c?\*|Bash\(hh-hub \*\)')
assert_eq "no skill and no agent setting lists a close command" "$n" "0"

t_done

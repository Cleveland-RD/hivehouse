# shellcheck shell=bash
# Shared by test_close_session.sh, test_close_refusals.sh and test_close_hub.sh, each with its own run folder and tmux server. The
# orchestrator is a stand-in under a shell that records whatever reaches it afterwards.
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
# show in the box. quits: ends on the first key, leaving /exit on its screen. working: a still working line above an empty prompt. half: the owner's text is already in the box. dialog: a question on screen. above: a dialog drawn above an empty prompt box, as captured. abovekey: the first key opens that one. asksnew: answers /exit with a picker drawn as 2.1.356 draws it. busy: never idle. gated-*: never idle until
# $FLAG exists; gated-gone then draws an idle prompt and ends, leaving that screen above the shell.
cat > "$T_TMP/cl/claude" <<'EOF'
mode=$1; typed=$2; flag=$3; buf=""
box() { printf '\n────────────────────────────── fake ──\n❯\xc2\xa0%s\n────────────────────────────── fake ──\n  footer line\n' "${1:-}"; }
ask() { printf '────────────────────────────── fake ──\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Enter to confirm · Esc to cancel\n'; }
bgask() { printf '\033[2J\033[H'; cat "${0%/*}/background-exit.ansi"; }   # the question /exit opens beside a background command, as captured
poll() { [ ! -f "$typed.cmd" ] || { mv "$typed.cmd" "$typed.run"; bash "$typed.run" > "$typed.out" 2>&1; echo $? > "$typed.rc"; }; }
stty -icanon -echo
case "$mode" in gated-*) while [ ! -e "$flag" ]; do poll; date; sleep 0.3; done; printf '\033[2J\033[H'; mode=${mode#gated-} ;; esac
case "$mode" in
  gone) box; stty icanon echo; exit 0 ;;
  busy) while :; do poll; date; sleep 0.3; done ;;
  dialog) ask ;;
  above) printf '\033[2J\033[H'; cat "${0%/*}/above-box.ansi" ;;
  half) buf="the owner's half" ; box "$buf" ;;
  working) printf '\n✳ Effecting… (3s · thinking)'; box ;;
  *) box ;;
esac
while :; do
  poll
  IFS= read -rsn1 -t 1 k || continue
  if [ -n "$k" ]; then
    printf '%s' "$k" >> "$typed"; buf="$buf$k"
    case "$mode" in quits) box /exit; stty icanon echo; exit 0 ;; dlgonkey) ask; mode=dialog ;; abovekey) printf '\033[2J\033[H'; cat "${0%/*}/above-box.ansi"; mode=dialog ;; drop|dialog|above) ;; *) box "$buf" ;; esac
  else
    printf '\n' >> "$typed"
    case "$mode:$buf" in
      exits:/exit) stty icanon echo; exit 0 ;;
      asks:/exit) bgask; mode=dialog ;;
      asksnew:/exit) printf '\033[2J\033[H'; cat "${0%/*}/new-picker.ansi"; mode=dialog ;;
      dialog:*|above:*) ;;
      *) buf=""; box ;;
    esac
  fi
done
EOF
cp "$HH_REPO_ROOT/tests/fixtures/dialogs/09-background-exit.ansi" "$T_TMP/cl/background-exit.ansi"
cp "$HH_REPO_ROOT/tests/fixtures/dialogs/18-single-after-digit-2.ansi" "$T_TMP/cl/above-box.ansi"
cp "$HH_REPO_ROOT/tests/fixtures/dialogs/10-ask-single.ansi" "$T_TMP/cl/new-picker.ansi"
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
record() { jq -nc --argjson p "$1" --arg s "$2" --arg n "$3" --arg st "${4:-idle}" '{pid:$p, sessionId:$s, name:$n, kind:"interactive", status:$st}' > "$CLAUDE_CONFIG_DIR/sessions/$1.json"; }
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
  { for v in PATH HOME TMPDIR HIVEHOUSE_HOME HH_TMUX_SOCKET TMUX_TMPDIR T_RUN_DIR T_REAL_TMUX T_STRAY CLAUDE_CONFIG_DIR HH_MANAGED_SETTINGS HH_SLOT_LOCAL HH_HUB HH_PROJECT; do
      printf 'export %s=%q\n' "$v" "${!v:-}"; done
    printf 'cd %q && %s\n' "${FROM:-$r}" "$1"; } > "$c.new" && mv "$c.new" "$c.cmd"
  while [ ! -s "$c.rc" ] && [ "$i" -lt 100 ]; do sleep 0.2; i=$((i + 1)); done
  cat "$c.out" 2>/dev/null; return "$(cat "$c.rc" 2>/dev/null || echo 98)"
}
self_close() { by_orchestrator "hh-self-close orchestrator --still 1 --max ${MAX:-20}"; }
hub_close() { (cd "$H" && hh-hub close proj --still 1 --max "${MAX:-20}"); }
CRC=0
close() { "${FORM}_close" > "$T_TMP/out" 2>&1; CRC=$?; return "$CRC"; }
out() { cat "$T_TMP/out"; }
finished() {  # finished [n]: wait for the nth line that says how a detached copy ended; a close that was not accepted has none
  local i=0
  [ "$CRC" = 0 ] || return 0
  while [ "$(log | grep -Ec ' (closed|FAILED) orchestrator')" -lt "${1:-1}" ] && [ "$i" -lt 80 ]; do sleep 0.5; i=$((i + 1)); done; sleep 1
}
refused() {  # refused <what> <status> <words in the message>: told to the caller, and nothing is typed, then or later
  close; assert_status "$FORM: $1" $? "$2"
  assert_contains "...saying why" "$(out)" "$3"
  sleep 3; assert_eq "...nothing is typed" "$(typed)" ""
}
stopped() {  # stopped <what> <words in the log>: the detached copy gave up and typed nothing, into the session or the shell
  finished
  assert_contains "$FORM: $1" "$(log)" "FAILED orchestrator"
  assert_contains "...logged why" "$(log)" "$2"
  assert_eq "...nothing was typed" "$(typed)" ""
}

# shellcheck shell=bash
# Closing an orchestrator's session, sourced by hh-self-close (the orchestrator, its last act) and hh-hub close (the hub): what refuses a
# close, asked before the call returns and again after the wait, and the background copy that types /exit once. It needs hh-lib.sh.

hh_close_no() { HH_CLOSE_WHY="$2"; return "$1"; }   # hh_close_no <status> <why>

hh_close_field() {  # hh_close_field <team root> <name> <key>: from that member's team.json record
  jq -r --arg a "$2" --arg k "$3" '[.agents[]? | select(.name == $a)][0][$k] // empty' "$1/$HH_STATE_DIR/team.json" 2>/dev/null
}
hh_close_record() {  # hh_close_record <team root> <name>: every field a close must find unchanged
  jq -c --arg a "$2" '[.agents[]? | select(.name == $a)][0] | [.socket, .pane, .pane_pid, .pane_started, .claude_pid, .claude_started]' "$1/$HH_STATE_DIR/team.json" 2>/dev/null
}

hh_close_home() {  # hh_close_home <team root>: the home the hub lists this team under
  local h; h=$(hh_project_home "$1") && (cd -P "$h" 2>/dev/null && pwd -P)
}
# hh_close_listed <hub root> <home>: the hub's names for the projects whose home is that folder, one per line
hh_close_listed() {
  local n h
  while IFS=$'\x1f' read -r n h <&4; do
    case "$h" in /*) ;; *) h="$1/$h" ;; esac
    [ "$(cd -P "$h" 2>/dev/null && pwd -P)" != "$2" ] || printf '%s\n' "$n"
  done 4< <(jq -r '.projects[]? | [.name, .home] | join("\u001f")' "$1/$HH_HUB_DIR/projects.json" 2>/dev/null)
}

# hh_close_tasks <hub root> <project names, one per line>: refuses while one of them has a task that is neither done nor cancelled
hh_close_tasks() {
  local f="$1/$HH_HUB_DIR/tasks.jsonl" open
  [ -n "$2" ] || return 0
  open=$(jq -rs --arg p "$2" --arg c "$HH_HUB_CLOSED" '($p | split("\n")) as $p | ($c | split(" ")) as $c
    | [group_by(.id)[] | select(.[0].project as $n | $p | index($n)) | select([.[] | select(.event != "note")] | last | .event // "" | . as $e | $c | index($e) | not) | .[0].id] | join(" ")' "$f" 2>/dev/null) \
    || { hh_close_no 4 "the hub's ledger $f cannot be read, so whether a task is open cannot be told"; return; }
  [ -z "$open" ] || hh_close_no 4 "the hub has an open task of this project: $open"
}

# The hub a team reports to, for hh-self-close. A project need not sit below its hub's folder, so a named hub that no walk up finds is
# found by the running session of that name which the hub.json of a folder at or above it records as the hub's own Claude.
hh_close_named_hubs() {  # hh_close_named_hubs <hub name>: the folders of such hubs, one per line
  local f p n d hf
  for f in "$(hh_claude_dir)"/sessions/*.json; do
    [ -f "$f" ] || continue
    IFS=$'\x1f' read -r p n d <<< "$(jq -r '[.pid, .name, .cwd] | map(. // "" | tostring) | join("\u001f")' "$f" 2>/dev/null)"
    hh_is_number "$p" && [ "$n" = "$1" ] && [ -n "$d" ] || continue
    d=$(cd -P "$d" 2>/dev/null && pwd -P) || continue
    while :; do
      hf="$d/$HH_HUB_DIR/hub.json"
      if [ -f "$hf" ]; then
        [ "$(hh_json_get "$hf" .claude_pid)" = "$p" ] && [ "$(hh_json_get "$hf" .name)" = "$1" ] \
          && hh_claude_is "$p" "$(hh_json_get "$hf" .claude_started)" && printf '%s\n' "$d"
        break
      fi
      [ "$d" != / ] || break
      d=${d%/*}; [ -n "$d" ] || d=/
    done
  done | sort -u
}
# hh_close_hub_tasks <team root> <name>: finds that hub and asks its ledger. HH_CLOSE_UNCHECKED is 1 when there was no hub to ask.
hh_close_hub_tasks() {
  local named home hub names found="" why
  HH_CLOSE_UNCHECKED=0
  named=$(hh_close_field "$1" "$2" hub)
  home=$(hh_close_home "$1") || { hh_close_no 4 "the project's folder cannot be read"; return; }
  hub=$(cd "$1" && hh_hub_find) || hub=""
  if [ -z "$named" ]; then
    names=""; [ -z "$hub" ] || names=$(hh_close_listed "$hub" "$home")
    [ -n "$names" ] || { HH_CLOSE_UNCHECKED=1; return 0; }
    hh_close_tasks "$hub" "$names"; return
  fi
  why="cannot tell which tasks are open: the hub $named this team reports to"
  if [ -n "$hub" ]; then
    [ "$(hh_json_get "$hub/$HH_HUB_DIR/hub.json" .name)" = "$named" ] && found=$hub
  else
    found=$(hh_close_named_hubs "$named")
  fi
  names=""
  case "$found" in ''|*$'\n'*) ;; *) names=$(hh_close_listed "$found" "$home") ;; esac
  [ -n "$names" ] || { hh_close_no 4 "$why cannot be found, or is not the only one, or does not list this project; the hub closes it instead: run hh-hub close $(basename "$home") from the hub's folder (the hub may know the project by another name: hh-hub status lists them)"; return; }
  hh_close_tasks "$found" "$names"
}

# The handoff the next session would be started from must be this session's work: saved since the session's start was recorded, and the
# recorded start must be of the session that is running (a /clear the hook did not record is another one).
hh_close_handoff() {  # hh_close_handoff <team root> <name>
  local sj="$1/$HH_STATE_DIR/team/$2/session.json" at sid live h m
  h=$(hh_handoff_path "$1" "$2")
  sid=$(hh_json_get "$sj" .session_id)
  at=$(jq -r '.at | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601' "$sj" 2>/dev/null)
  hh_is_number "$at" || { hh_close_no 4 "no record of when this session started, so the handoff $h cannot be shown to be saved in it"; return; }
  live=$(hh_session_record "$(hh_close_field "$1" "$2" claude_pid)" .sessionId)
  [ -z "$live" ] || [ "$live" = "$sid" ] || { hh_close_no 4 "the session was cleared or restarted since its start was recorded, so the handoff cannot be shown to be saved in it"; return; }
  m=$(hh_mtime "$h") && [ "$m" -ge "$at" ] || hh_close_no 4 "the handoff $h was not saved in this session: update it first"
}

# hh_close_check <team root> <name> [<hub root> <the hub's name for the project>]: 0 nothing is owed; else HH_CLOSE_WHY says what, and the
# status is 2 no such orchestrator, 4 something is owed or cannot be told, 6 the pane is not the recorded one. A rotate.lock this
# process holds is its own.
hh_close_check() {
  local root="$1" name="$2" cpid home r a c l members
  HH_CLOSE_WHY=""
  [ -n "$(jq -r --arg a "$name" '.agents[]? | select(.name == $a) | .name' "$root/$HH_STATE_DIR/team.json" 2>/dev/null)" ] || { hh_close_no 2 "no agent named $name in this project's team"; return; }
  cpid=$(hh_close_field "$root" "$name" claude_pid)
  [ -n "$cpid" ] || { hh_close_no 4 "$name is not the orchestrator: an agent is ended by its orchestrator, then hh-spawn --close"; return; }
  hh_team_agent_is "$root" "$name" || { hh_close_no 6 "the pane is not the one recorded for $name (or its Claude is gone)"; return; }
  home=$(hh_close_home "$root") || { hh_close_no 4 "the project's folder cannot be read"; return; }
  while IFS= read -r r <&3; do
    members=""
    [ ! -e "$r/$HH_STATE_DIR/team.json" ] || members=$(jq -r '.agents[]? | [.name, .claude_pid // ""] | map(tostring) | join("\u001f")' "$r/$HH_STATE_DIR/team.json" 2>/dev/null) \
      || { hh_close_no 4 "$r/$HH_STATE_DIR/team.json cannot be read, so whether an agent runs cannot be told"; return; }
    while IFS=$'\x1f' read -r a c <&4; do
      [ -n "$a" ] || continue
      { [ "$r" = "$root" ] && [ "$a" = "$name" ]; } || [ "$c" = "$cpid" ] && continue
      hh_team_agent_is "$r" "$a"; case $? in
        0) hh_close_no 4 "$a is running: end the team's agents first"; return ;;
        1) ;;
        *) hh_close_no 4 "cannot tell whether $a is running"; return ;;
      esac
    done 4<<< "$members"
    for l in "$r/$HH_STATE_DIR"/team/*/rotate.lock; do
      [ -d "$l" ] && ! hh_lock_stale "$l" && [ "$(hh_json_get "$l/holder.json" .pid)" != "${HH_CLOSE_ME:-$$}" ] || continue
      a=${l%/rotate.lock}; hh_close_no 4 "a rotation of ${a##*/}, or the watcher's continue line into it, is pending"; return
    done
  done 3< <(hh_team_roots "$home")
  # /exit while a background command runs opens a dialog instead of ending the session (seen in 2.1.356), and closing answers none
  [ "$(hh_session_record "$cpid" .status)" != shell ] || { hh_close_no 4 "$name has a background command running: it is stopped or waited for first"; return; }
  hh_close_handoff "$root" "$name" || return
  if [ -n "${3:-}" ]; then HH_CLOSE_UNCHECKED=0; hh_close_tasks "$3" "$4"; else hh_close_hub_tasks "$root" "$name"; fi
}

# hh_close_start <team root> <name> <still s> <max s> [<hub root> <project name>]: refuses (exiting) or starts the background copy and
# returns. The orchestrator's rotate.lock is the close's too, so that neither runs beside the other; it is handed to that copy.
hh_close_start() {
  local root="$1" name="$2" still="$3" max="$4" lock rc
  [ -z "$(git -C "$root" ls-files -- "$HH_STATE_DIR" 2>/dev/null)" ] || hh_die 3 "files under $HH_STATE_DIR/ are tracked by git; untrack them before using hivehouse here"
  mkdir -p "$root/$HH_STATE_DIR/team/$name" || exit 1
  lock="$root/$HH_STATE_DIR/team/$name/rotate.lock"
  hh_lock_try "$lock" "$(hh_holder_json $$)" || hh_die 4 "a close, a rotation or the watcher's continue line is already pending for $name (process $(hh_json_get "$lock/holder.json" .pid)): nothing was started"
  hh_close_check "$root" "$name" "${5:-}" "${6:-}"; rc=$?
  [ "$rc" -eq 0 ] || { hh_lock_release "$lock" $$; hh_die "$rc" "$HH_CLOSE_WHY; nothing was typed"; }
  [ "$HH_CLOSE_UNCHECKED" = 0 ] || echo "$HH_PREFIX: no hub lists this project, so no hub task was checked"
  # the copy that waits and types is a background part of this checked call: it has no command line of its own, so nothing else can start it,
  # and it outlives the call and the Claude that made it
  ( trap - EXIT; trap '' HUP; export HH_PROJECT="$root"
    hh_close_run "$root" "$name" "$still" "$max" "${5:-}" "${6:-}" ) </dev/null >>"$root/$HH_STATE_DIR/close.out" 2>&1 &
  hh_lock_hand "$lock" $!
  echo "$HH_PREFIX: closing $name: /exit is typed once its prompt is idle and empty; how it ended is in $root/$HH_STATE_DIR/close.log"
}

# The background copy: wait for an idle, empty prompt, ask everything again, type /exit once, press Enter only when the prompt holds exactly
# that, and see the recorded process end. After the Enter the pane is the owner's shell or gone, so nothing is ever typed again.
hh_close_run() {  # hh_close_run <team root> <name> <still s> <max s> [<hub root> <project name>]
  local root="$1" name="$2" still="$3" max="$4" record sock pane cpid cstarted seen rc i
  lock="$root/$HH_STATE_DIR/team/$name/rotate.lock"   # not local: the EXIT trap reads it
  # this part's own process id ($$ is the parent's in a background part, and bash 3.2 has no BASHPID): the lock is handed to it
  HH_CLOSE_ME=$(exec sh -c 'echo $PPID')   # not local: the EXIT trap reads it
  i=0
  until [ "$(hh_json_get "$lock/holder.json" .pid)" = "$HH_CLOSE_ME" ]; do
    [ "$i" -lt 25 ] || hh_die 4 "the close's lock was not handed over: nothing was typed"
    sleep 0.2; i=$((i + 1))
  done
  trap 'hh_lock_release "$lock" "$HH_CLOSE_ME"' EXIT
  note() { printf '%s %s\n' "$(hh_now)" "$*" >> "$root/$HH_STATE_DIR/close.log"; }
  failed() { note "FAILED $name $1"; exit 1; }
  record=$(hh_close_record "$root" "$name")
  sock=$(hh_close_field "$root" "$name" socket); pane=$(hh_close_field "$root" "$name" pane)
  cpid=$(hh_close_field "$root" "$name" claude_pid); cstarted=$(hh_close_field "$root" "$name" claude_started)
  seen=$(hh_session_record "$cpid" .sessionId)   # the session the close was asked for
  unchanged() { [ "$(hh_close_record "$root" "$name")" = "$record" ] && hh_team_agent_is "$root" "$name"; }
  gone="the pane is not the one recorded for $name (or its Claude is gone); nothing was typed"
  wait_idle "$pane" "$still" "$max" "$sock"; rc=$?
  case "$rc" in
    0) ;;
    3) failed "a dialog is waiting in the pane; nothing was typed" ;;
    *) unchanged || failed "$gone"   # a pane that went during the wait reads as never idle
       failed "the pane never went idle with an empty prompt within ${max}s$(hh_idle_why); nothing was typed" ;;
  esac
  [ "$(hh_session_record "$cpid" .sessionId)" = "$seen" ] || failed "the session was cleared since the close was asked for; nothing was typed"
  hh_close_check "$root" "$name" "${5:-}" "${6:-}" || failed "$HH_CLOSE_WHY; nothing was typed"
  ! hh_pane_text "$pane" "$sock" | hh_pane_working_seconds >/dev/null || failed "the pane shows a working line; nothing was typed"
  # the call itself was made while the turn ran; now only a session its own record calls idle is typed into
  [ "$(hh_session_record "$cpid" .status)" = idle ] || failed "the session's record does not say it is idle; nothing was typed"
  unchanged || failed "$gone"   # the identity again, just before the keys
  hh_tmux_on "$sock" send-keys -t "$pane" -l '/exit'
  hh_pane_arrived "$pane" "$sock" /exit && unchanged \
    || failed "/exit did not reach the prompt as typed, or a dialog opened: no Enter was pressed"
  hh_tmux_on "$sock" send-keys -t "$pane" Enter
  i=0
  while hh_claude_is "$cpid" "$cstarted"; do
    [ "$i" -lt 3 ] || { hh_pane_text "$pane" "$sock" | hh_pane_idle_text; [ $? -ne 3 ]; } \
      || failed "not closed: a question is on the screen; nothing more is typed"
    [ "$i" -lt "$max" ] || failed "$name did not end within ${max}s of /exit; nothing more is typed"
    sleep 1; i=$((i + 1))
  done
  note "closed $name"
}

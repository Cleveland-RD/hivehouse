#!/usr/bin/env bash
# The watcher's one exception to typing nothing, off until the owner switches the watch_continue_line option on: a session whose turn
# ended on a usage limit whose reset time has passed is sent one fixed line, once per session and reset time. Everything else is
# test_watch.sh's, unchanged.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
CFG=$CLAUDE_CONFIG_DIR; TR="$CFG/projects/p"; mkdir -p "$CFG/sessions" "$TR" "$T_TMP/cl"
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep "cat > '$T_TMP/typed.keep'"
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P); HD="$H/$T_HUB"
(cd "$H" && hh-hub init >/dev/null)
r=$(t_repo work/proj); r=$(cd "$r" && pwd -P); ST="$r/$T_STATE"; mkdir -p "$ST/team"
echo '{"projects":[{"name":"proj","home":"proj","repos":["proj"]}]}' > "$HD/projects.json"
LINE="from the watcher, information: the usage limit's reset time has passed. Carry on with the task you were on."

# The stand-in: it draws what is typed into its prompt box, records every key (Enter as a newline), and on the first key does what its
# mode says. plain: nothing. dlgonkey: a dialog opens. drop: keys never show. newentry: its transcript gets an entry. exitonkey: it ends,
# leaving the whole line on its screen above a shell. probe: notes whether the record and the rotation lock were there. half: the owner's text is already in the box.
# dialog: a dialog is up. working: a still working line above an empty prompt. slow: a prompt that changes every 6 seconds.
cat > "$T_TMP/cl/claude" <<'EOF'
mode=$1; typed=$2; tr=$3; dir=$4; buf=""; first=1
box() { printf '\n────────────────────────────── fake ──\n❯\xc2\xa0%s\n────────────────────────────── fake ──\n  footer line\n' "${1:-}"; }
ask() { printf '────────────────────────────── fake ──\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Enter to confirm · Esc to cancel\n'; }
stty -icanon -echo
case "$mode" in
  dialog) ask ;;
  working) printf '\n✳ Effecting… (3s · thinking)'; box ;;
  half) buf="the owner's half"; box "$buf" ;;
  slow) while :; do printf '\033[2J\033[H%s\n' "$RANDOM$RANDOM"; box; n=0; while [ $n -lt 6 ]; do n=$((n+1)); IFS= read -rsn1 -t 1 k && printf '%s' "$k" >> "$typed"; done; done ;;
  *) box ;;
esac
while :; do
  IFS= read -rsn1 k || continue
  if [ -n "$k" ]; then
    printf '%s' "$k" >> "$typed"; buf="$buf$k"
    if [ "$first" = 1 ]; then first=0
      case "$mode" in
        probe) printf '%s %s\n' "$([ -s "$dir/continued.json" ] && echo record || echo norecord)" "$([ -d "$dir/rotate.lock" ] && echo locked || echo unlocked)" > "$typed.probe" ;;
        newentry) printf '{"type":"user","timestamp":"%s","message":{"role":"user","content":"from the owner"}}\n' "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" >> "$tr" ;;
        exitonkey) box "from the watcher, information: the usage limit's reset time has passed. Carry on with the task you were on."; stty icanon echo; exit 0 ;;
        dlgonkey) sleep 0.2; ask; mode=dialog ;;
      esac
    fi
    case "$mode" in drop|dialog) ;; *) box "$buf" ;; esac
  else
    printf '\n' >> "$typed"; [ "$mode" = dialog ] || { buf=""; box; }
  fi
done
EOF
NOW=$(date +%s)
iso() { date -u -r "$1" '+%Y-%m-%dT%H:%M:%S.000Z' 2>/dev/null || date -u -d "@$1" '+%Y-%m-%dT%H:%M:%S.000Z'; }
ago() { iso $((NOW - $1 * 60)); }
typed() { cat "$T_TMP/typed.$1" 2>/dev/null; }
enters() { wc -l < "$T_TMP/typed.$1" | tr -d ' '; }
pid_of() { jq -r --arg a "$1" '.agents[] | select(.name == $a) | .pane_pid' "$ST/team.json"; }
rec() {  # rec <agent> [jq filter over the record]
  local p c; p=$(pid_of "$1"); c=$(jq -r --arg a "$1" '.agents[] | select(.name == $a) | .claude_pid // empty' "$ST/team.json"); c=${c:-$p}
  jq -nc --argjson p "$c" --arg s "s-$1" --arg n "proj-$1" "{pid:\$p, sessionId:\$s, name:\$n, kind:\"interactive\", status:\"idle\", messagingSocketPath:(\"/tmp/cc-socks/\" + (\$p|tostring) + \".sock\")} | ${2:-.}" > "$CFG/sessions/$c.json"
}
member() {  # member <agent> [mode [own [socket]]]: a stand-in recorded as the team would. As --self records an orchestrator, it sits below a
  local p pane ident cmd c="" i=0 k=${4:-$HH_TMUX_SOCKET}   # shell and has a claude_pid; own, as hh-spawn records an agent: it is the pane's own process
  hh_tmux kill-session -t "=s-$1" 2>/dev/null; mkdir -p "$ST/team/$1"
  cmd="bash \"$T_TMP/cl/claude\" ${2:-plain} \"$T_TMP/typed.$1\" \"$TR/s-$1.jsonl\" \"$ST/team/$1\""
  [ "${3:-}" = own ] || cmd="bash -c '$cmd; while IFS= read -r l; do printf \"SHELL %s\\n\" \"\$l\" >> \"$T_TMP/typed.$1\"; done'"
  env -u HIVEHOUSE_HOME tmux -S "$k" new-session -d -x 200 -y 40 -s "s-$1" "$cmd"
  pane=$(tmux -S "$k" list-panes -t "=s-$1" -F '#{pane_id}'); p=$(tmux -S "$k" display-message -p -t "$pane" '#{pane_pid}')
  if [ "${3:-}" = own ]; then c=""; else
    while [ -z "$c" ] && [ "$i" -lt 50 ]; do c=$(ps -A -o pid=,ppid= | awk -v pp="$p" '$2 == pp {print $1; exit}'); sleep 0.1; i=$((i + 1)); done
  fi
  ident=$(hh_pane_identity "$k" "$pane")
  jq --arg n "$1" --arg k "$k" --arg p "$pane" --arg pp "${ident%%$'\t'*}" --arg ps "${ident#*$'\t'}" --arg c "$c" --arg cs "$([ -z "$c" ] || hh_lstart "$c")" \
    '.agents = [.agents[] | select(.name != $n)] + [{name:$n, socket:$k, pane:$p, pane_pid:$pp, pane_started:$ps} + (if $c != "" then {claude_pid:$c, claude_started:$cs} else {} end)]' \
    "$ST/team.json" > "$ST/team.json.n" && mv "$ST/team.json.n" "$ST/team.json"
  jq -nc --arg s "s-$1" --arg t "$TR/s-$1.jsonl" --arg at "$(ago 90)" '{session_id:$s, transcript_path:$t, source:"startup", at:$at}' > "$ST/team/$1/session.json"
  : > "$T_TMP/typed.$1"; rm -f "$T_TMP/typed.$1.probe"; : > "$TR/s-$1.jsonl"; rec "$1"
}
limit() {  # limit <agent> <seconds since the reset time; negative: still ahead> [minutes since the turn ended, else 60]: it ended on a usage limit
  RESET=$((NOW - $2))
  jq -nc --arg t "$(ago "${3:-60}")" --argjson r "$RESET" '{type:"assistant", timestamp:$t, isApiErrorMessage:true, error:"rate_limit",
    message:{role:"assistant", model:"<synthetic>", content:[{type:"text", text:"limit"}]}, quotaLimits:{status:"rejected", resetsAt:$r}}' >> "$TR/s-$1.jsonl"
}
option() { jq -nc --arg p "$T_PLUGIN@x" --argjson v "$1" '{pluginConfigs:{($p):{options:{watch_continue_line:$v}}}}' > "$CFG/settings.json"; }   # option <json value>
team() {  # team <name> [mode]: that one agent only, limited, its reset 90 s past
  hh_tmux kill-session -t =s-a 2>/dev/null; hh_tmux kill-session -t =s-b 2>/dev/null
  echo '{"agents":[]}' > "$ST/team.json"; NOW=$(date +%s); rm -f "$ST/team/a/continued.json" "$ST/team/b/continued.json"
  member "$1" "${2:-plain}"; limit "$1" 90
}
unlocked() { [ ! -e "$ST/team/a/rotate.lock" ] && ok "...and the rotation lock is let go" || bad "$1: the rotation lock stays"; }
pass() { (cd "${1:-$H}" && hh-watch --once >"$T_TMP/pass.out" 2>&1); assert_status "a pass runs" $? 0; }
what() { jq -r --arg a "$1" '.items[]? | select(.agent == $a) | .what' "$HD/watch.json" 2>/dev/null; }
silent() {  # silent <what>: a pass types nothing into a, and still lists it
  pass; assert_eq "$1: nothing typed" "$(typed a)" ""
  assert_contains "...and the session is listed" "$(what a)" "usage limit"
}

echo "-- off"
option false; team a; silent "the option off"
rm -f "$CFG/settings.json"; silent "no value saved"
option '""'; silent "an empty value"
option '"yes please"'; silent "a value that is not true"
option '"${user_config.watch_continue_line}"'; silent "the unfilled placeholder"
assert_eq "the plugin declares it, off" "$(jq -r '.userConfig.watch_continue_line | "\(.type) \(.default)"' "$HH_REPO_ROOT/.claude-plugin/plugin.json")" "boolean false"

option true
echo "-- on: the line, once"
team a probe; pass
assert_eq "the fixed line, byte for byte, and Enter" "$(typed a; echo "|$(enters a)")" "$LINE
|1"
assert_eq "...recorded before the keys, under the rotation lock" "$(cat "$T_TMP/typed.a.probe" 2>/dev/null)" "record locked"
[ ! -e "$ST/team/a/rotate.lock" ] && ok "...and the lock is let go" || bad "the rotation lock stays"
assert_contains "...and the list says it was sent" "$(what a)" "continue line sent"
pass; assert_eq "a second pass, a restarted watcher, types nothing" "$(enters a)" "1"
pass "$r"; assert_eq "...nor does the project's own watcher" "$(enters a)" "1"
limit a 70; pass; assert_eq "a new reset time may be answered" "$(enters a)" "2"

echo "-- when"
team a; : > "$TR/s-a.jsonl"; limit a 30; silent "the reset 30 seconds ago"
: > "$TR/s-a.jsonl"; limit a -600; silent "the reset still ahead"
: > "$TR/s-a.jsonl"; jq -nc --arg t "$(ago 60)" '{type:"assistant", timestamp:$t, isApiErrorMessage:true, error:"rate_limit", message:{role:"assistant", model:"<synthetic>", content:[]}}' >> "$TR/s-a.jsonl"; silent "no reset time"
: > "$TR/s-a.jsonl"; jq -nc --arg t "$(ago 60)" '{type:"assistant", timestamp:$t, isApiErrorMessage:true, error:"rate_limit", quotaLimits:{resetsAt:"soon"}, message:{role:"assistant", content:[]}}' >> "$TR/s-a.jsonl"; pass; assert_eq "a reset time that is no number: nothing typed" "$(typed a)" ""
for later in '{type:"user", message:{role:"user", content:"go on"}}' '{type:"assistant", message:{role:"assistant", content:[{type:"text", text:"ok"}]}}' \
             '{type:"attachment", attachment:{type:"queued_command", prompt:"hello", origin:{kind:"peer", msg_id:"m9", from:"uds:/x", body:"hello"}}}' \
             '{type:"assistant", isApiErrorMessage:true, error:"server_error", message:{role:"assistant", content:[]}}'; do
  : > "$TR/s-a.jsonl"; limit a 90; jq -nc --arg t "$(ago 1)" "$later + {timestamp:\$t}" >> "$TR/s-a.jsonl"; pass
  assert_eq "an entry after the limit: nothing typed" "$(typed a)" ""
done

echo "-- not an idle, known session"
: > "$TR/s-a.jsonl"; limit a 90
for f in '.status = "busy"' '.status = "shell"' '.kind = "bg"' 'del(.kind)' '.sessionId = "s-other"'; do
  rec a "$f"; pass; assert_eq "the record with $f: nothing typed" "$(typed a)" ""
done
rec a '.status = "shell"'; silent "a limited session with a background command"
rec a
team a half; silent "the owner's half-typed text"
team a dialog; silent "a dialog"
team a working; silent "a still working line above an empty prompt"
team a slow; silent "a screen that stays still for less than a rotation asks"
team a; jq '.agents[0].pane_started = "Thu Jan  1 00:00:00 1970"' "$ST/team.json" > "$ST/team.json.n" && mv "$ST/team.json.n" "$ST/team.json"
pass; assert_eq "a pane that is not the recorded one: nothing typed" "$(typed a)" ""

echo "-- what else holds it"
team a; hh_lock_try "$ST/team/a/rotate.lock" "$(hh_holder_json $$)"
silent "a rotation or a close pending"
hh_lock_release "$ST/team/a/rotate.lock" $$
team a; mkdir -p "$ST/team/a/continued.json"
silent "a record that cannot be written"
unlocked "a record that cannot be written"
rmdir "$ST/team/a/continued.json"

echo "-- something changes between the text and Enter"
for m in dlgonkey drop newentry; do
  team a "$m"; pass
  assert_eq "$m: the text once, no Enter, nothing cleared" "$(typed a; echo "|$(enters a)")" "$LINE|0"
  assert_contains "...listed as not sent" "$(what a)" "continue line not sent"
  unlocked "$m"
  pass; assert_eq "...and not typed again" "$(typed a)" "$LINE"
done

team a exitonkey; pass
assert_eq "the session ends while the text is typed: no Enter reaches the shell" "$(enters a)" "0"
assert_contains "...listed as not sent" "$(what a)" "continue line not sent"
unlocked exitonkey

echo "-- one session a pass"
team a; member b; limit b 90
pass; assert_eq "one of two is typed into" "$(( $(enters a) + $(enters b) ))" "1"
pass; assert_eq "...the other on the next pass" "$(enters a)$(enters b)" "11"
team a half; member b; limit b 90
pass; assert_eq "a first that cannot take it does not stop the second" "$(typed a)|$(enters b)" "|1"

echo "-- an agent as hh-spawn records it: no claude_pid, its pane's own process"
echo '{"agents":[]}' > "$ST/team.json"; hh_tmux kill-session -t =s-b 2>/dev/null; NOW=$(date +%s); rm -f "$ST/team/a/continued.json"
member a plain own; limit a 90; pass
assert_eq "it is continued" "$(typed a; echo "|$(enters a)")" "$LINE
|1"

echo "-- the server the session was recorded on"
hh_tmux kill-session -t =s-a 2>/dev/null; echo '{"agents":[]}' > "$ST/team.json"; NOW=$(date +%s); rm -f "$ST/team/a/continued.json"
member a plain own "$T_TMP/other.sock"; limit a 90
assert_eq "(its pane has the id of a pane on hivehouse's own server)" "$(jq -r '.agents[0].pane' "$ST/team.json")" "$(hh_tmux list-panes -t =keep -F '#{pane_id}')"
pass
assert_eq "the line arrives there" "$(enters a)" "1"
assert_eq "...and the pane of the same id on the first server gets nothing" "$(cat "$T_TMP/typed.keep" 2>/dev/null)" ""
tmux -S "$T_TMP/other.sock" kill-server 2>/dev/null

echo "-- the same reset time in another session of the agent"
team a; pass; assert_eq "sent" "$(enters a)" "1"
rec a '.sessionId = "s-a2"'; jq '.session_id = "s-a2"' "$ST/team/a/session.json" > "$T_TMP/sj" && cp "$T_TMP/sj" "$ST/team/a/session.json"
cp "$TR/s-a.jsonl" "$TR/s-a2.jsonl"; pass
assert_eq "may be sent there once" "$(enters a)" "2"
pass; assert_eq "...and only once" "$(enters a)" "2"

echo "-- the hub's own pane is never typed into"
team a; : > "$TR/s-a.jsonl"; hh_tmux kill-session -t =s-hub 2>/dev/null; member hub; limit hub 90
jq -c '.agents[] | select(.name == "hub") | . + {name:"hub"} | del(.handoff)' "$ST/team.json" > "$HD/hub.json"
jq '.agents = [.agents[] | select(.name != "hub")]' "$ST/team.json" > "$ST/team.json.n" && mv "$ST/team.json.n" "$ST/team.json"
pass
assert_eq "a limited hub: nothing typed" "$(typed hub)" ""
assert_contains "...and it is listed" "$(what hub)" "usage limit"
case "$(what hub)" in *"continue line"*) bad "the watcher tried to continue the hub: $(what hub)" ;; *) ok "...with no attempt at the line" ;; esac
rm -f "$HD/hub.json"; hh_tmux kill-session -t =s-hub

echo "-- a project the owner put on hold"
unrecorded() { [ ! -e "$ST/team/a/continued.json" ] && ok "...and nothing is recorded" || bad "$1: continued.json was written"; }
team a; mkdir -p "$HD/holds"; date -u > "$HD/holds/proj"; silent "a held project"
assert_contains "...saying why" "$(what a)" "continue line not sent: the project is held"
unrecorded "held"; unlocked "held"
rm -f "$HD/holds/proj"; pass; assert_eq "released, the same session is sent it on the next pass" "$(enters a)" "1"
# a second project, not held, listed after the held one
r2=$(t_repo work/proj2); r2=$(cd "$r2" && pwd -P); mkdir -p "$r2/$T_STATE/team"; echo '{"agents":[]}' > "$r2/$T_STATE/team.json"
echo '{"projects":[{"name":"proj","home":"proj","repos":["proj"]},{"name":"proj2","home":"proj2","repos":["proj2"]}]}' > "$HD/projects.json"
team a; date -u > "$HD/holds/proj"
keep_st=$ST; ST="$r2/$T_STATE"; member b; limit b 90; ST=$keep_st
pass; assert_eq "a held project does not use up the pass" "$(typed a)|$(enters b)" "|1"
rm -f "$HD/holds/proj"; hh_tmux kill-session -t =s-b
echo '{"projects":[{"name":"proj","home":"proj","repos":["proj"]}]}' > "$HD/projects.json"

echo "-- a limit that reset long ago"
team a; : > "$TR/s-a.jsonl"; limit a $((7 * 3600)) 480; silent "reset seven hours ago"
assert_contains "...saying why" "$(what a)" "continue line not sent: the limit reset long ago"
unrecorded "reset long ago"
: > "$TR/s-a.jsonl"; limit a $((5 * 3600)) 360; pass; assert_eq "reset five hours ago: sent" "$(enters a)" "1"
team a; : > "$TR/s-a.jsonl"; limit a $((7 * 3600)) 480; member b; limit b 90
pass; assert_eq "one that reset long ago does not use up the pass" "$(typed a)|$(enters b)" "|1"

echo "-- the docs"
grep -q watch_continue_line "$HH_REPO_ROOT/docs/watch.md" && ok "the watcher's page names the option" || bad "docs/watch.md does not name watch_continue_line"
grep -qi "never.*hub's pane" "$HH_REPO_ROOT/docs/watch.md" && ok "...says the hub's pane is never typed into" || bad "docs/watch.md does not say the hub's pane is never typed into"
grep -qi "background.*never continued" "$HH_REPO_ROOT/docs/watch.md" && ok "...and that a session with a background task is listed, never continued" || bad "docs/watch.md does not say a session with a background task is never continued"
grep -qi "inside a project.*hold" "$HH_REPO_ROOT/docs/watch.md" && ok "...that a project's own watcher does not know the hub's holds" || bad "docs/watch.md does not say a project's own watcher knows no holds"
grep -qi "6 hours" "$HH_REPO_ROOT/docs/watch.md" && ok "...and the upper age" || bad "docs/watch.md does not say how old a reset may be"

t_done

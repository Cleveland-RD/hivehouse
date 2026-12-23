#!/usr/bin/env bash
# hh-hub recover and a session it started that has not registered yet: it lists that pane for the owner when a dialog waits on it,
# and not when the pane only shows a reply that ends in a quoted dialog. Both screens are captures of Claude Code.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
SCREENS="$HH_REPO_ROOT/tests/fixtures/dialogs"
H="$T_TMP/work"; mkdir -p "$H"; H=$(cd "$H" && pwd -P); t_repo work/eps >/dev/null
(cd "$H" && hh-hub init && hh-hub add eps --home eps && hh-hub task eps --text "New") >/dev/null
assert_eq "(the hub lists the project)" "$(jq -r '[.projects[].name] | join(",")' "$H/$T_HUB/projects.json")" "eps"
D="$T_TMP/dg/area"; F="$D/delegate"; mkdir -p "$D"; chmod 755 "$D" "$T_TMP/dg"
printf "$T_DELEGATE_LINE1"'\nhub=%s\nuntil=%s\nmcp=\n' "$H" "$(($(date +%s) + 3600))" > "$F"; chmod 644 "$F"
if ! hh_delegate_read "$F" "$(id -u)" "$(date +%s)" >/dev/null 2>&1; then echo "  SKIP the fixture folder is not eligible here: $HH_DELEGATE_WHY"; t_done; exit 0; fi
READABLE=0; ep=$(t_env_probe HH_PROBE=1) || ep=""
if [ -n "$ep" ]; then t_track "$ep"; sleep 0.5; hh_env_has "$ep" HH_PROBE=1 && READABLE=1; kill "$ep" 2>/dev/null; fi
if [ "$READABLE" != 1 ]; then echo "  SKIP no process here shows its launch environment (a node script is needed): recover refuses there"; t_done; exit 0; fi
DB=$(t_delegate_bin "$F"); CL=$(t_node_claude "$H" "$DB/hh-hub")
listed() {  # listed <capture>: how many panes recover lists for the owner when the pane it started for eps shows that screen
  local pane ident out
  pane=$(hh_tmux new-session -d -x 100 -y 60 -P -F '#{pane_id}' "cat '$SCREENS/$1.ansi'; sleep 60"); sleep 0.5
  ident=$(hh_pane_identity "$HH_TMUX_SOCKET" "$pane"); mkdir -p "$H/$T_HUB/panes"
  jq -nc --arg k "$HH_TMUX_SOCKET" --arg p "$pane" --arg pp "${ident%%$'\t'*}" --arg ps "${ident#*$'\t'}" \
    '{socket:$k, pane:$p, pane_pid:$pp, pane_started:$ps}' > "$H/$T_HUB/panes/eps.json"
  out=$(HH_AWAY_BYPASS=1 HH_PROJECT="$H" node "$CL" "$DB/hh-hub" recover --json 2>"$T_TMP/rec.err")
  printf '%s' "$out" | jq -r 'select(.away == true) | [.actions[] | select(.action == "list" and .project == "eps")] | length'
  hh_tmux kill-pane -t "$pane" 2>/dev/null
}
assert_eq "a picker above an empty box is listed for the owner" "$(listed 18-single-after-digit-2)" "1"
assert_eq "a reply that ends in a quoted dialog is not" "$(listed 33-quoted-reply-fenced)" "0"
t_done

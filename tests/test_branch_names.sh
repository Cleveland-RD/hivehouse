#!/usr/bin/env bash
# Branch names. hh-spawn and hh-remote-sync start-agent refuse a new --branch that does not match the branch_pattern option, before
# any work tree exists; --base and an agent's recorded branch at --respawn are not checked. branch_prefix is the name new branches
# start with.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
r=$(t_repo proj); cd "$r" || exit 2; echo role > "$T_TMP/impl.md"; echo rules > "$T_TMP/RULES.md"
env -u HIVEHOUSE_HOME tmux -S "$HH_TMUX_SOCKET" new-session -d -s keep 'sleep 600'
DEF='^[a-z0-9]+/[a-z0-9]+(-[a-z0-9]+)*$'
opts() {  # opts [<key> <value>]...: the saved plugin options, and no others
  local j='{}'
  while [ $# -ge 2 ]; do j=$(printf '%s' "$j" | jq -c --arg k "$1" --arg v "$2" '.[$k] = $v'); shift 2; done
  printf '%s' "$j" | jq -c --arg p "$T_PLUGIN@x" '{pluginConfigs:{($p):{options:.}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
}
N=0
spawn() {  # spawn <branch>: a new agent with a work tree on that branch; sets OUT, RC, WT and AG
  N=$((N + 1)); AG="a$N"; WT="$T_TMP/proj-$AG"
  OUT=$(hh-spawn --agent "$AG" --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 15 \
    --worktree "$WT" --branch "$1" --base main 2>&1); RC=$?
}
refused() {  # refused <label> <branch> <text in the message>
  spawn "$2"
  assert_eq "$1: refused [$2]" "$RC" "4"
  assert_contains "...saying why" "$OUT" "$3"
  [ ! -e "$WT" ] && ! git -C "$r" rev-parse --verify -q "refs/heads/$2" >/dev/null && ok "...before any work tree or branch" || bad "a work tree or branch was made for $2"
}
accepted() {  # accepted <label> <branch>
  spawn "$2"
  assert_eq "$1: accepted [$2]" "$RC" "0"
  assert_eq "...with its work tree on it" "$(git -C "$WT" rev-parse --abbrev-ref HEAD 2>/dev/null)" "$2"
}

assert_eq "branch_pattern's default" "$(hh_option_default branch_pattern 2>&1)" "$DEF"
assert_eq "branch_prefix is empty by default" "$(hh_option_default branch_prefix 2>&1)" ""

# ---- the default pattern ----
opts
for b in b feat-wt Ana/add-export ana/add_export ana/add/export ana/-x ana/x-; do refused "default" "$b" "$DEF"; done
assert_contains "...the message gives an example that passes" "$OUT" "ana/add-export-button"
for loc in C en_US.UTF-8; do export LC_ALL=$loc; refused "an upper-case letter under $loc" Ana/fix "$DEF"; unset LC_ALL; done
accepted "default" ana/add-export-button
[ -n "$(hh_tmux list-panes -a -F '#{pane_id}' | tail -1)" ] && ok "...--base main, which matches no pattern, is not checked" || bad "no pane"

# ---- a project with other names ----
opts branch_pattern '^(feature|fix)/[A-Z]+-[0-9]+$'
accepted "a pattern with groups and signs" feature/ABC-12
refused "...and the default's names no longer pass it" ana/add-export '^(feature|fix)/[A-Z]+-[0-9]+$'
opts branch_pattern '.*'
accepted "'.*' switches the check off" Legacy_name
LEGACY=$AG; LEGACY_WT=$WT; LEGACY_PANE=$(printf '%s\n' "$OUT" | tail -1)
opts branch_pattern ''
refused "an empty value is the default, not no check" b "$DEF"
opts
hh_tmux kill-pane -t "$LEGACY_PANE" 2>/dev/null; sleep 0.5
OUT=$(hh-spawn --respawn "$LEGACY" --still 2 --max-wait 15 2>&1); assert_status "an agent on a branch that does not match is respawned: branches are not renamed" $? 0
hh_tmux kill-pane -t "$(printf '%s\n' "$OUT" | tail -1)" 2>/dev/null; sleep 0.5
opts branch_pattern '('
OUT=$(hh-spawn --respawn "$LEGACY" --still 2 --max-wait 15 2>&1); assert_status "...and an invalid pattern does not stop a respawn" $? 0
opts
hh_tmux kill-pane -t "$(printf '%s\n' "$OUT" | tail -1)" 2>/dev/null; sleep 0.5
git -C "$r" worktree remove --force "$LEGACY_WT" && git -C "$r" branch -q -D Legacy_name || bad "could not take the old tree and branch away"
OUT=$(hh-spawn --respawn "$LEGACY" --still 2 --max-wait 15 2>&1); assert_status "a respawn that has to make its tree again makes it under the recorded name" $? 0
assert_eq "...on that branch" "$(git -C "$LEGACY_WT" rev-parse --abbrev-ref HEAD 2>&1)" "Legacy_name"
# a second agent on a work tree that is already there makes no branch, so there is nothing to check
OUT=$(hh-spawn --agent joiner --role "$T_TMP/impl.md" --rules "$T_TMP/RULES.md" --model sonnet --effort medium --mode auto --still 2 --max-wait 15 \
  --worktree "$LEGACY_WT" --branch Legacy_name --base main 2>&1); assert_status "a new agent joins an existing work tree whose branch has an old name" $? 0
assert_eq "...the tree's branch is as it was" "$(git -C "$LEGACY_WT" rev-parse --abbrev-ref HEAD)" "Legacy_name"
refused "...while a new tree with such a name is still refused" Legacy_two "$DEF"

# ---- a pattern that is no pattern ----
for p in '(' '[a-'; do
  opts branch_pattern "$p"
  refused "an invalid pattern [$p] is never read as matching all" ana/add-export "not a valid regular expression"
done

# ---- a remote start refuses it too, before anything reaches the host ----
export HH_FAKE_LOG="$T_TMP/ssh.log"
remote() { : > "$HH_FAKE_LOG"; OUT=$(hh-remote-sync start-agent testhost /srv/proj impl --model m --effort low --mode auto --worktree /srv/wt --branch "$1" --base main 2>&1); RC=$?; }
opts
remote b
assert_eq "remote: refused" "$RC" "4"
assert_contains "...with the pattern" "$OUT" "$DEF"
assert_eq "...and no call to the host" "$(cat "$HH_FAKE_LOG")" ""
remote ana/add-export
case "$OUT" in *branch_pattern*) bad "a matching name was refused for the remote: $OUT" ;; *) ok "remote: a matching name passes the check" ;; esac
opts branch_pattern '('
remote ana/add-export
assert_contains "remote: an invalid pattern is refused in words" "$OUT" "not a valid regular expression"

# ---- the prefix ----
pre() { opts branch_prefix "$1"; OUT=$(hh-settings option branch_prefix 2>&1); RC=$?; }
pre ""; assert_eq "no prefix: nothing printed, exit 0" "$RC:$OUT" "0:"
pre ana; assert_eq "a prefix is printed" "$RC:$OUT" "0:ana"
for p in ana/ -x 'a b' 'a;b'; do pre "$p"; assert_eq "a prefix that is no branch name, or ends in '/', is refused [$p]" "$RC" "4"; done

# ---- the words ----
rules=$(cat "$HH_REPO_ROOT/rules/RULES.md")
for w in "project's own standard" "<name>/<short-description>" "3 to 5 words"; do assert_contains "the rule: $w" "$rules" "$w"; done
for s in start overnight; do
  text=$(cat "$HH_REPO_ROOT/skills/$s/SKILL.md")
  assert_contains "the $s skill names the prefix option" "$text" "branch_prefix"
  assert_contains "...and the form" "$text" "<branch_prefix>/<short-description>"
done
assert_contains "the start skill asks for an empty prefix, once" "$(cat "$HH_REPO_ROOT/skills/start/SKILL.md")" "ask the owner for it once"
# overnight: the names are settled while the owner is still there, in the steps every night goes through (section 4 is for a remote host only)
step() { awk -v h="## $1. " 'index($0, "## ") == 1 {p = index($0, h) == 1} p' "$HH_REPO_ROOT/skills/overnight/SKILL.md" | tr '\n' ' '; }
assert_contains "overnight step 1 asks for an empty prefix" "$(step 1)" "branch_prefix"
assert_contains "...the queue of step 2 names each branch" "$(step 2)" "each branch name"
assert_contains "...and step 5 takes them from it, asking nothing" "$(step 5)" "from the approved queue, never from a question"
assert_contains "...the remote step points at the same queue" "$(step 4)" "from the approved queue"
row=$(grep -F '| `branch_pattern` |' "$HH_REPO_ROOT/docs/customise.md")
assert_contains "docs: a remote host's own setting decides there" "$row" "remote host"
assert_contains "docs: one pattern serves every project, several joined with '|'" "$row" "every project"
for k in branch_prefix branch_pattern; do
  assert_contains "docs: a row for $k" "$(cat "$HH_REPO_ROOT/docs/customise.md")" "| \`$k\` |"
done
assert_contains "the changelog says other names are refused until the pattern is set" "$(cat "$HH_REPO_ROOT/CHANGELOG.md")" "branch_pattern"

t_done

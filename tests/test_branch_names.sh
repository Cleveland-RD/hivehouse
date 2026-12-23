#!/usr/bin/env bash
# Branch names. The branch_pattern option is off by default: with no value no name is checked against a pattern. Set, hh-spawn and
# hh-remote-sync start-agent refuse a new --branch that does not match it, before any work tree exists; --base and an agent's
# recorded branch at --respawn are not checked. branch_prefix is the name new branches start with.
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

out=$(hh_option_default branch_pattern 2>&1); assert_status "branch_pattern is declared" $? 0
assert_eq "...and empty by default: no check" "$out" ""
assert_eq "branch_prefix is empty by default" "$(hh_option_default branch_prefix 2>&1)" ""

# ---- off by default ----
opts
for b in feature/ABC-123 Legacy_default plain; do accepted "no pattern set" "$b"; done
opts branch_pattern ''
accepted "a value saved as empty is no check too" Saved_empty/Name
for b in -x 'a b' 'a;b' $'ana/\xc3\xa9'; do
  spawn "$b"
  assert_eq "with no pattern, what is no branch name is still refused [$b]" "$RC" "4"
  assert_contains "...as a bad name" "$OUT" "bad branch name"
  [ ! -e "$WT" ] && ok "...before any work tree" || bad "a work tree was made for $b"
done
# only an empty value means no check: an option that cannot be read is refused
(hh_option_value() { return 4; }; hh_check_new_branch ana/add-export) >"$T_TMP/unread" 2>&1; assert_status "an option that cannot be read is no silent pass" $? 4
assert_contains "...saying so" "$(cat "$T_TMP/unread")" "cannot read the branch_pattern option"

# ---- set to the former default ----
opts branch_pattern "$DEF"
for b in b feat-wt Ana/add-export ana/add_export ana/add/export ana/-x ana/x-; do refused "default" "$b" "$DEF"; done
assert_contains "...the message names the option" "$OUT" "branch_pattern"
case "$OUT" in *"default pattern"*) bad "the message still speaks of a default pattern: $OUT" ;; *) ok "...and speaks of no default pattern" ;; esac
for loc in C en_US.UTF-8; do export LC_ALL=$loc; refused "an upper-case letter under $loc" Ana/fix "$DEF"; unset LC_ALL; done
accepted "default" ana/add-export-button
[ -n "$(hh_tmux list-panes -a -F '#{pane_id}' | tail -1)" ] && ok "...--base main, which matches no pattern, is not checked" || bad "no pane"

# ---- a project with other names ----
opts branch_pattern '^(feature|fix)/[A-Z]+-[0-9]+$'
accepted "a pattern with groups and signs" feature/ABC-12
refused "...and the default's names no longer pass it" ana/add-export '^(feature|fix)/[A-Z]+-[0-9]+$'
opts branch_pattern '.*'
accepted "'.*' matches every name" Legacy_name
LEGACY=$AG; LEGACY_WT=$WT; LEGACY_PANE=$(printf '%s\n' "$OUT" | tail -1)
opts branch_pattern "$DEF"
hh_tmux kill-pane -t "$LEGACY_PANE" 2>/dev/null; sleep 0.5
OUT=$(hh-spawn --respawn "$LEGACY" --still 2 --max-wait 15 2>&1); assert_status "an agent on a branch that does not match is respawned: branches are not renamed" $? 0
hh_tmux kill-pane -t "$(printf '%s\n' "$OUT" | tail -1)" 2>/dev/null; sleep 0.5
opts branch_pattern '('
OUT=$(hh-spawn --respawn "$LEGACY" --still 2 --max-wait 15 2>&1); assert_status "...and an invalid pattern does not stop a respawn" $? 0
opts branch_pattern "$DEF"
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
remote feature/ABC-123
case "$OUT" in *branch_pattern*) bad "remote: refused with no pattern set: $OUT" ;; *) ok "remote: no pattern set, no refusal" ;; esac
[ -s "$HH_FAKE_LOG" ] && ok "...and the host is called" || bad "the host was not called: $OUT"
opts branch_pattern "$DEF"
remote b
assert_eq "remote: refused" "$RC" "4"
assert_contains "...with the pattern" "$OUT" "$DEF"
assert_contains "...and the option's name" "$OUT" "branch_pattern"
assert_eq "...and no call to the host" "$(cat "$HH_FAKE_LOG")" ""
remote ana/add-export
case "$OUT" in *branch_pattern*) bad "a matching name was refused for the remote: $OUT" ;; *) ok "remote: a matching name passes the check" ;; esac
opts branch_pattern '('
remote ana/add-export
assert_contains "remote: an invalid pattern is refused in words" "$OUT" "not a valid regular expression"

# the whole remote start, with no pattern set: the host's own hh-spawn makes the branch
opts
rr=$(t_repo remote-agent); mkdir -p "$rr/$T_STATE/team/impl1" "$T_TMP/remote-home"
echo role > "$rr/$T_STATE/team/impl1/role.md"; echo rules > "$rr/$T_STATE/team/impl1/RULES.md"
hh-remote-sync check testhost --min-gb 0 --plugin-version 0.1.0 >/dev/null 2>&1; assert_status "remote: the host passes its check" $? 0
OUT=$(HOME="$T_TMP/remote-home" SHELL=/bin/bash hh-remote-sync start-agent testhost "$rr" impl1 --model m --effort low --mode auto --worktree "$T_TMP/wt-remote" --branch feature/ABC-123 --base main 2>&1); assert_status "remote: an agent on feature/ABC-123 is started" $? 0
assert_eq "...its work tree is on that branch" "$(git -C "$T_TMP/wt-remote" rev-parse --abbrev-ref HEAD 2>&1)" "feature/ABC-123"
pane=$(printf '%s\n' "$OUT" | grep -E '^%[0-9]+$' | tail -1)
assert_contains "...and the stand-in runs in its pane, no real claude" "$(hh_tmux capture-pane -p -J -S - -t "${pane:-no-pane}" 2>&1)" "ARGV: "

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
assert_contains "docs: off by default" "$row" "Off by default"
assert_contains "docs: the former default stands there as the example to set" "$row" "${DEF}"
assert_contains "docs: the default column says empty" "$row" "| \`empty\` |"
desc=$(jq -r '.userConfig.branch_pattern.description' "$HH_REPO_ROOT/.claude-plugin/plugin.json")
assert_contains "the option's own text says it is off" "$desc" "Off by default"
case "$desc$row" in *'.*'*"switches the check off"*|*"means the default"*) bad "the old words are still there" ;; *) ok "...and the old words are gone" ;; esac
log=$(cat "$HH_REPO_ROOT/CHANGELOG.md")
assert_contains "the changelog says the pattern is a new option, off by default" "$log" "\`branch_pattern\`, off by default"
case "$log" in *"is refused until it sets"*) bad "the changelog still says other names are refused until the pattern is set" ;; *) ok "...and no longer that other names are refused" ;; esac

t_done

#!/usr/bin/env bash
# The owner's push allowance (delegate file version 6, push=<name>/*,...): while the away marker is set, hh-push pushes only a branch
# that matches a push= pattern in the root-owned file, never one on the fixed never-list, only to a configured remote, and only from a
# project home listed in the hub's projects.json or a worktree of one. The away hook lets hh-push through only when the file has a
# push=; every other push form stays refused. Everything runs on a scratch fake root (a scratch copy of bin/ reading a fixture file).
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
ME=$(id -u); NOW=$(date +%s)
D="$T_TMP/dg/area"; F="$D/delegate"; mkdir -p "$D"; chmod 755 "$D" "$T_TMP/dg"

# ---- the file: version 6, push= on line 10 ----
mk6() {  # mk6 <push value> [until] [hub]: a version 6 file
  printf "$T_DELEGATE_TAG 6"'\nhub=%s\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\npush=%s\n' "${3:-/work}" "${2:-$((NOW + 3600))}" "$1" > "$F"; chmod 644 "$F"
}
ok_() { hh_delegate_read "$F" "$ME" "$NOW" >/dev/null 2>&1; }
# eligibility is probed with a version 1 file, which every release reads, so a release without push= fails below instead of skipping
printf "$T_DELEGATE_LINE1"'\nhub=/work\nuntil=%s\nmcp=\n' "$((NOW + 3600))" > "$F"; chmod 644 "$F"
if ! ok_; then echo "  SKIP the fixture folder is not eligible here: $HH_DELEGATE_WHY"; t_done; exit 0; fi
mk6 "dias/*"; ok_ || bad "a version 6 file with push=dias/* is refused: $HH_DELEGATE_WHY"
assert_eq "a version 6 file with push=dias/* is valid and exposes the list" "${HH_DR_PUSH-}" "dias/*"
mk6 "dias/*,team-a.b_c/*,0x/*"; ok_ && assert_eq "...several patterns" "${HH_DR_PUSH-}" "dias/*,team-a.b_c/*,0x/*" || bad "several patterns refused: $HH_DELEGATE_WHY"
mk6 ""; ok_ && assert_eq "...an empty push= is valid and allows nothing" "${HH_DR_PUSH-}" "" || bad "empty push= refused: $HH_DELEGATE_WHY"
for w in "*" "**" "main" "dias" "dias/" "dias/x" "dias/x*" "dias/*/*" "a/b/*" "/*" "-x/*" "Dias/*" "di as/*" "dias/*,,x/*" ",dias/*" "dias/*," "dias/**" "*/*" "dias/?" "dias\\/*" 'dias/*;x'; do
  mk6 "$w"; ok_ && bad "push=$w is valid" || assert_contains "push=$w makes the file invalid" "$HH_DELEGATE_WHY" "push="
done
printf "$T_DELEGATE_TAG 6"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\nnopush\n' "$((NOW + 60))" > "$F"; ok_ && bad "line 10 that is not push= is valid" || assert_contains "line 10 that is not push= is invalid" "$HH_DELEGATE_WHY" "line 10 is not push="
printf "$T_DELEGATE_TAG 6"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\n' "$((NOW + 60))" > "$F"; ok_ && bad "a v6 file with 9 lines is valid" || ok "a v6 file with line 10 missing is invalid"
mk6 "dias/*"; printf 'extra\n' >> "$F"; ok_ && bad "a v6 file with 11 lines is valid" || assert_contains "a v6 file with an 11th line is invalid" "$HH_DELEGATE_WHY" "more than 10 lines"
mk6 "dias/*"; printf '\n' >> "$F"; ok_ && bad "a v6 file with a blank 11th line is valid" || ok "a v6 file with a blank 11th line is invalid"
mk6 "dias/*"; printf 'push=a/*\n' >> "$F"; ok_ && bad "two push lines are valid" || ok "a second push= line is invalid"
mk6 "dias/*"; sed -i.bak 's/$/\r/' "$F"; rm -f "$F.bak"; ok_ && bad "carriage returns are valid" || ok "carriage returns are invalid"
mk6 "dias/*"; sed -i.bak '1s/ 6$/ 5/' "$F"; rm -f "$F.bak"; ok_ && bad "a file tagged 5 with a push= line is valid" || ok "a v5-tagged file with a 10th line is invalid (the tag decides the line count)"
for v in 5 4 3 2 1; do
  case "$v" in
    5) printf "$T_DELEGATE_LINE5"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\n' "$((NOW + 60))" > "$F" ;;
    4) printf "$T_DELEGATE_LINE4"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\n' "$((NOW + 60))" > "$F" ;;
    3) printf "$T_DELEGATE_LINE3"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\n' "$((NOW + 60))" > "$F" ;;
    2) printf "$T_DELEGATE_LINE2"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\n' "$((NOW + 60))" > "$F" ;;
    1) printf "$T_DELEGATE_LINE1"'\nhub=/work\nuntil=%s\nmcp=\n' "$((NOW + 60))" > "$F" ;;
  esac
  chmod 644 "$F"; ok_ && assert_eq "a version $v file is still read, with no push allowance" "${HH_DR_PUSH-}" "" || bad "version $v refused: $HH_DELEGATE_WHY"
done
mk6 "dias/*"; ok_; mk6 "dias"; ok_ || assert_eq "an invalid file leaves no push value behind" "${HH_DR_PUSH-}" ""
assert_eq "HH_DELEGATE_WRITE is 7" "$HH_DELEGATE_WRITE" "7"
assert_eq "the never-list is one line in hh-lib.sh" "$(grep -c "^HH_PUSH_NEVER=' main master qa qa-postgres tenancy-lightsail prod production staging '" "$HH_REPO_ROOT/bin/hh-lib.sh")" "1"

# ---- the never-list ----
for b in main master qa qa-postgres tenancy-lightsail prod production staging Main MASTER QA-Postgres Tenancy-Lightsail PRODUCTION Staging; do
  hh_push_never "$b" && ok "$b is on the never-list" || bad "$b is not on the never-list"
done
for b in dias/main dias/prod mainline qa2 product stag main/x dias/staging; do hh_push_never "$b" && bad "$b is on the never-list" || ok "$b is not on the never-list"; done

# ---- hh-push under the marker, on a scratch fake root ----
proj=$(t_repo proj); hub="$T_TMP/hub"; mkdir -p "$hub/$T_HUB" "$proj/$T_STATE"
unl=$(t_repo unlisted); mkdir -p "$unl/$T_STATE"
printf '{}\n' > "$hub/$T_HUB/hub.json"
jq -nc --arg a "$proj" '{projects:[{name:"proj",home:$a,repos:[]}]}' > "$hub/$T_HUB/projects.json"
hubr=$(cd "$hub" && pwd -P)
bare="$T_TMP/remote.git"; git init -q --bare -b main "$bare"
for r in "$proj" "$unl"; do git -C "$r" remote add up "$bare"; done
git -C "$proj" worktree add -q "$T_TMP/wt-ok" -b dias/wt-base; git -C "$unl" worktree add -q "$T_TMP/wt-unl" -b dias/unl-base
h1=$(git -C "$proj" rev-parse HEAD)
echo two > "$proj/two"; git -C "$proj" add two; git -C "$proj" -c user.email=t@t -c user.name=t commit -qm two; h2=$(git -C "$proj" rev-parse HEAD)
git -C "$unl" fetch -q "$proj" "$h2" 2>/dev/null; u1=$(git -C "$unl" rev-parse HEAD)
RUNBIN=$(t_delegate_bin "$F"); HP="$RUNBIN/hh-push"
tip() { git --git-dir="$bare" rev-parse --verify -q "refs/heads/$1" 2>/dev/null; }
mkfile() { mk6 "$1" "${2:-}" "${3:-$hubr}"; }
push() {  # push <cwd> <remote> <hash> <branch>: hh-push as a marked session of the hub; sets RC and ERR
  ERR=$(cd "$1" && HH_AWAY_BYPASS=1 HH_AWAY_HUB="${HUBENV-$hubr}" "$HP" "$2" "$3" "$4" 2>&1 >/dev/null); RC=$?
}
refused() {  # refused <label> <cwd> <remote> <hash> <branch> [<expected text>]: exit 4, nothing at that branch there
  push "$2" "$3" "$4" "$5"
  [ "$RC" -eq 4 ] && ok "refused: $1" || bad "$1: exit $RC [$ERR]"
  [ -z "$(tip "$5")" ] && ok "...and nothing reached the remote" || bad "the branch landed after: $1"
  [ -z "${6:-}" ] || assert_contains "...saying why" "$ERR" "$6"
}
mkfile "dias/*"
hh_delegate_read "$F" "$ME" "$NOW" >/dev/null 2>&1 || bad "the version 6 fixture is not valid: $HH_DELEGATE_WHY"
push "$proj" up "$h2" dias/away-1; [ "$RC" -eq 0 ] && ok "the allowed path: a project home, a configured remote, a branch matching push=" || bad "the allowed path: exit $RC [$ERR]"
assert_eq "...the remote branch is the hash" "$(tip dias/away-1)" "$h2"
push "$proj" up "$h2" dias/deeper/name; [ "$RC" -eq 0 ] && ok "...a deeper name under the pattern's segment" || bad "deeper name: exit $RC [$ERR]"
push "$T_TMP/wt-ok" up "$h1" dias/from-wt; [ "$RC" -eq 0 ] && ok "...a worktree of the listed home" || bad "worktree: exit $RC [$ERR]"
mkdir -p "$proj/sub/dir"; push "$proj/sub/dir" up "$h1" dias/from-sub; [ "$RC" -eq 0 ] && ok "...a folder inside the home" || bad "folder inside: exit $RC [$ERR]"
mkfile "other/*,dias/*"; push "$proj" up "$h2" dias/second-pattern; [ "$RC" -eq 0 ] && ok "...the second of two patterns" || bad "second pattern: exit $RC [$ERR]"
mkfile "dias/*"
refused "a branch outside the pattern" "$proj" up "$h2" other/x "match"
refused "the bare name of the pattern's segment" "$proj" up "$h2" dias "match"
refused "main" "$proj" up "$h2" main "never pushed"
refused "a never-list branch whose name only the case differs" "$proj" up "$h2" Staging "never pushed"
mkfile ""; refused "an empty push=" "$proj" up "$h2" dias/x "push= is empty"
mkfile "dias/*"
printf "$T_DELEGATE_LINE5"'\nhub=%s\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\n' "$hubr" "$((NOW + 3600))" > "$F"; chmod 644 "$F"
refused "a version 5 file (no push=)" "$proj" up "$h2" dias/x "push="
mkfile "dias/*" "$((NOW - 5))"; refused "an expired file" "$proj" up "$h2" dias/x "not valid"
mkfile "dias/*"; chmod 666 "$F"; refused "a file anyone can write" "$proj" up "$h2" dias/x "not valid"; chmod 644 "$F"
hub2="$T_TMP/hub2"; mkdir -p "$hub2/$T_HUB"; cp "$hub/$T_HUB/hub.json" "$hub/$T_HUB/projects.json" "$hub2/$T_HUB/"; hub2r=$(cd "$hub2" && pwd -P)
mkfile "dias/*" "" "$hub2r"; refused "a file naming another hub" "$proj" up "$h2" dias/x "another hub"
mkfile "dias/*"; mv "$F" "$F.off"; refused "no delegate file" "$proj" up "$h2" dias/x "not valid"; mv "$F.off" "$F"
HUBENV=""; refused "a session with an empty hub folder in its launch env" "$proj" up "$h2" dias/x "HH_AWAY_HUB"
HUBENV="$hub2r"; refused "a session launched under another folder than the file's hub" "$proj" up "$h2" dias/x "another hub"; unset HUBENV
pm=$(stat -f %Lp "$proj" 2>/dev/null || stat -c %a "$proj"); chmod g+w "$proj"
refused "a project home the group can write" "$proj" up "$h2" dias/x "not this user's"; chmod "$pm" "$proj"
refused "a repository the hub does not list" "$unl" up "$u1" dias/x "not a project home"
refused "a worktree of a repository the hub does not list" "$T_TMP/wt-unl" up "$u1" dias/x "not a project home"
# a folder that only claims to be a worktree of the listed home: the home's own pointer does not name it
mkdir -p "$T_TMP/fake-wt"; git -C "$unl" worktree list >/dev/null
printf 'gitdir: %s/.git/worktrees/wt-ok\n' "$proj" > "$T_TMP/fake-wt/.git"
refused "a folder whose .git claims the listed home's worktree" "$T_TMP/fake-wt" up "$h2" dias/x "cannot be proved"
refused "a URL as the remote" "$proj" "$bare" "$h2" dias/x
refused "a remote that is not configured" "$proj" nosuch "$h2" dias/x
refused "a short hash" "$proj" up "${h2:0:12}" dias/x
# no force, no extra argument, fast-forward only: the existing rules still hold under the marker
ERR=$(cd "$proj" && HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" "$HP" up "$h2" dias/x --force 2>&1 >/dev/null); assert_status "an extra --force is refused" $? 4
echo three > "$proj/three"; git -C "$proj" add three; git -C "$proj" -c user.email=t@t -c user.name=t commit -qm three; h3=$(git -C "$proj" rev-parse HEAD)
push "$proj" up "$h3" dias/ff; [ "$RC" -eq 0 ] && ok "(a branch to move)" || bad "setup push: exit $RC [$ERR]"
git -C "$proj" checkout -q -b diverge "$h1"; echo d > "$proj/d"; git -C "$proj" add d; git -C "$proj" -c user.email=t@t -c user.name=t commit -qm d; hd=$(git -C "$proj" rev-parse HEAD); git -C "$proj" checkout -q -
push "$proj" up "$hd" dias/ff; [ "$RC" -eq 4 ] && ok "a non-fast-forward is refused under the marker" || bad "non-ff: exit $RC [$ERR]"
assert_eq "...the remote did not move" "$(tip dias/ff)" "$h3"
# no marker: exactly as before (no file needed, no pattern, any branch)
out=$(cd "$proj" && env -u HH_AWAY_BYPASS "$HP" up "$h2" feat/free 2>&1); assert_status "an unmarked caller is held to the file too while it is in force (the owner's own push as well)" $? 4
assert_contains "...and the refusal says how to end away mode" "$out" "hh-hub back"
mv "$F" "$F.off"; (cd "$proj" && env -u HH_AWAY_BYPASS "$HP" up "$h2" feat/free2 >/dev/null 2>&1); assert_status "...and with no file at all" $? 0; mv "$F.off" "$F"
mkfile "dias/*"
# ---- R1: the marker is the Claude's launch environment too, not only the process's own variable ----
mkfile "dias/*"
READABLE=0; ep=$(t_env_probe HH_PROBE=1) || ep=""
if [ -n "$ep" ]; then t_track "$ep"; sleep 0.5; hh_env_has "$ep" HH_PROBE=1 && READABLE=1; kill "$ep" 2>/dev/null; fi
if [ "$READABLE" = 1 ]; then
  NC=$(t_node_claude "$proj"); NODEBIN=$(command -v node)
  mpush() {  # mpush <launch vars...> -- <command...>: the command, run by a Claude launched with those variables; sets RC and ERR
    local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
    ERR=$(env ${envs[@]+"${envs[@]}"} "$NODEBIN" "$NC" "$@" 2>&1 >/dev/null); RC=$?
  }
  gone() { [ -z "$(tip "$1")" ] && ok "...and nothing reached the remote" || bad "$1 landed"; }
  MK="HH_AWAY_BYPASS=1"; HB="HH_AWAY_HUB=$hubr"
  mpush "$MK" "$HB" -- env -u HH_AWAY_BYPASS "$HP" up "$h2" other/r1a; [ "$RC" -eq 4 ] && ok "a marked Claude's command that unsets HH_AWAY_BYPASS is still held to push=" || bad "unset: exit $RC [$ERR]"; gone other/r1a
  mpush "$MK" "$HB" -- env HH_AWAY_BYPASS=0 "$HP" up "$h2" other/r1b; [ "$RC" -eq 4 ] && ok "...and one that sets HH_AWAY_BYPASS=0" || bad "zero: exit $RC [$ERR]"; gone other/r1b
  mpush "$MK" "$HB" -- env -u HH_AWAY_BYPASS "$HP" up "$h2" main; [ "$RC" -eq 4 ] && ok "...main is not pushed that way" || bad "main: exit $RC [$ERR]"; gone main
  mpush "$MK" "$HB" -- env -u HH_AWAY_BYPASS "$HP" up "$h2" dias/r1c; [ "$RC" -eq 0 ] && ok "...an allowed branch still goes (the launch marker applies the same rules, it does not block)" || bad "allowed: exit $RC [$ERR]"
  mpush "$HB" -- env -u HH_AWAY_BYPASS "$HP" up "$h2" feat/r1d; [ "$RC" -eq 4 ] && ok "a Claude launched with no marker is held to the file too while it is in force" || bad "unmarked: exit $RC [$ERR]"
else echo "  SKIP no process here shows its launch environment (a node script is needed): the launch-marker cases"; fi
# a Claude whose launch environment cannot be read (a bash stand-in shows none), while the owner's file exists: refused; with no file: unchanged
mkdir -p "$T_TMP/bcl"; printf '#!/usr/bin/env bash\ncd "%s" && "$@"\n' "$proj" > "$T_TMP/bcl/claude"
ERR=$(env -u HH_AWAY_BYPASS /bin/bash "$T_TMP/bcl/claude" "$HP" up "$h2" feat/r1e 2>&1 >/dev/null); RC=$?
printf '#!/usr/bin/env bash\nsleep 30\n' > "$T_TMP/bcl/claude-probe"; mkdir -p "$T_TMP/bcl/p"; cp "$T_TMP/bcl/claude-probe" "$T_TMP/bcl/p/claude"
/bin/bash "$T_TMP/bcl/p/claude" & bp=$!; t_track "$bp"; sleep 0.4; hh_env_has "$bp" HH_AWAY_BYPASS=1; erc=$?; kill "$bp" 2>/dev/null
if [ "$erc" -eq 2 ]; then
  [ "$RC" -eq 4 ] && ok "a Claude whose launch environment cannot be read, with the owner's file present: refused" || bad "unreadable: exit $RC [$ERR]"
  assert_contains "...saying it cannot be read" "$ERR" "cannot be read"; gone feat/r1e
else echo "  SKIP this machine shows a bash stand-in's environment: the unreadable-environment case"; fi
mv "$F" "$F.off"; env -u HH_AWAY_BYPASS /bin/bash "$T_TMP/bcl/claude" "$HP" up "$h2" feat/r1f >/dev/null 2>&1; assert_status "...and with no delegate file the same caller is unchanged" $? 0; mv "$F.off" "$F"

# ---- R2: git reads its repository, config and remote from variables the caller's Bash sets for one call ----
pushenv() {  # pushenv <VAR=value>... -- <branch>: a marked process push with those variables; sets RC and ERR
  local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  ERR=$(cd "$proj" && env HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" ${envs[@]+"${envs[@]}"} "$HP" up "$h2" "$1" 2>&1 >/dev/null); RC=$?
}
pushenv GIT_DIR="$unl/.git" -- dias/r2a; [ "$RC" -eq 4 ] && ok "GIT_DIR set: refused" || bad "GIT_DIR: exit $RC [$ERR]"; assert_contains "...naming the variable" "$ERR" "GIT_DIR"; gone dias/r2a
pushenv GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=remote.up.pushurl GIT_CONFIG_VALUE_0="$unl" -- dias/r2b; [ "$RC" -eq 4 ] && ok "GIT_CONFIG_COUNT/KEY/VALUE set: refused" || bad "GIT_CONFIG: exit $RC [$ERR]"; gone dias/r2b
pushenv GIT_WORK_TREE=/tmp -- dias/r2c; [ "$RC" -eq 4 ] && ok "GIT_WORK_TREE set: refused" || bad "GIT_WORK_TREE: exit $RC [$ERR]"
pushenv GIT_SSH_COMMAND=false -- dias/r2d; [ "$RC" -eq 4 ] && ok "GIT_SSH_COMMAND set: refused (any GIT_ variable)" || bad "GIT_SSH_COMMAND: exit $RC [$ERR]"
pushenv XDG_CONFIG_HOME="$T_TMP/xdg" -- dias/r2e; [ "$RC" -eq 4 ] && ok "XDG_CONFIG_HOME set: refused (git reads a config there)" || bad "XDG: exit $RC [$ERR]"
pushenv GIT_EDITOR=true -- dias/r2f; [ "$RC" -eq 0 ] && ok "GIT_EDITOR, which a stock Claude Code Bash tool sets itself, is not refused" || bad "GIT_EDITOR: exit $RC [$ERR]"
ERR=$(cd "$proj" && env -u HH_AWAY_BYPASS GIT_DIR="$unl/.git" "$HP" up "$u1" feat/r2g 2>&1 >/dev/null); RC=$?; [ -z "$(tip feat/r2g)" ] && ok "(unmarked: GIT_DIR is git's own business, as before; hh-push is refused here only because the hash is not in that repo)" || ok "(unmarked: unchanged)"

# ---- A2: the reviewer's routes, each of which pushed main or pushed somewhere else ----
mkfile "dias/*"
A2=$(cd "$proj" && git rev-parse HEAD)
# A1 a detached process has no Claude above it, so it is neither marked nor readable: the file in force still holds it
ERR=$(cd "$proj" && bash -c "( env HH_AWAY_BYPASS=0 '$HP' up '$h2' main ) & wait" 2>&1 >/dev/null); sleep 1
[ -z "$(tip main)" ] && ok "A1: a detached call with HH_AWAY_BYPASS=0 pushed nothing to main" || bad "A1: main landed"
ERR=$(cd "$proj" && bash -c "( sleep 0.2; '$HP' up '$h2' other/a1 ) & wait" 2>&1 >/dev/null); sleep 1
[ -z "$(tip other/a1)" ] && ok "A1: a detached call outside push= pushed nothing" || bad "A1: other/a1 landed"
# A2 a fake HOME with a url.insteadOf that would send the push to another repository
FH="$T_TMP/fakehome"; mkdir -p "$FH"; printf '[url "%s"]\n\tinsteadOf = %s\n' "$unl" "$bare" > "$FH/.gitconfig"
ERR=$(cd "$proj" && env HOME="$FH" HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" "$HP" up "$h2" dias/a2 2>&1 >/dev/null); RC=$?
assert_eq "A2: a fake HOME/.gitconfig insteadOf does not redirect the push (it lands in the listed remote)" "$(tip dias/a2)" "$h2"
assert_eq "...and not in the other repository" "$(git -C "$unl" rev-parse --verify -q refs/heads/dias/a2 || echo none)" "none"
# A3 a fake git first on PATH
mkdir -p "$T_TMP/fakegit"; printf '#!/bin/sh\necho used >> "%s/fakegit.log"\nexec /usr/bin/git "$@"\n' "$T_TMP" > "$T_TMP/fakegit/git"; chmod +x "$T_TMP/fakegit/git"
(cd "$proj" && env PATH="$T_TMP/fakegit:$PATH" HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" "$HP" up "$h2" dias/a3 >/dev/null 2>&1)
[ ! -e "$T_TMP/fakegit.log" ] && ok "A3: a fake git first on PATH is never run" || bad "A3: the fake git ran"
# A4 a pre-push hook in the repository, and core.hooksPath: neither runs
printf '#!/bin/sh\ntouch "%s/hook.ran"\nexit 1\n' "$T_TMP" > "$proj/.git/hooks/pre-push"; chmod +x "$proj/.git/hooks/pre-push"
push "$proj" up "$h2" dias/a4; [ "$RC" -eq 0 ] && [ ! -e "$T_TMP/hook.ran" ] && ok "A4: a pre-push hook does not run (the push still goes)" || bad "A4: exit $RC, hook ran: $(ls "$T_TMP/hook.ran" 2>&1)"
rm -f "$proj/.git/hooks/pre-push"
mkdir -p "$T_TMP/hp"; printf '#!/bin/sh\ntouch "%s/hp.ran"\nexit 1\n' "$T_TMP" > "$T_TMP/hp/pre-push"; chmod +x "$T_TMP/hp/pre-push"
git -C "$proj" config core.hooksPath "$T_TMP/hp"; push "$proj" up "$h2" dias/a4b; [ "$RC" -eq 0 ] && [ ! -e "$T_TMP/hp.ran" ] && ok "A4: core.hooksPath does not run" || bad "A4b: exit $RC"
git -C "$proj" config --unset core.hooksPath
printf '#!/bin/sh\ntouch "%s/rt.ran"\n' "$T_TMP" > "$proj/.git/hooks/reference-transaction"; chmod +x "$proj/.git/hooks/reference-transaction"
push "$proj" up "$h2" dias/a4c; rm -f "$proj/.git/hooks/reference-transaction"
[ ! -e "$T_TMP/rt.ran" ] && ok "A4: a reference-transaction hook does not run" || bad "A4: reference-transaction ran"
# the git it runs is root's /usr/bin/git: a scratch library that names another git refuses
SB="$T_TMP/nogit-bin"; rm -rf "$SB"; cp -R "$RUNBIN" "$SB"
sed -i.bak 's|/usr/bin/git|/usr/bin/gitx|g' "$SB/hh-lib.sh"; rm -f "$SB/hh-lib.sh.bak"
ERR=$(cd "$proj" && HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" "$SB/hh-push" up "$h2" dias/a5 2>&1 >/dev/null); RC=$?
[ "$RC" -eq 4 ] && ok "a missing /usr/bin/git refuses" || bad "no git: exit $RC [$ERR]"; assert_contains "...saying so" "$ERR" "/usr/bin/git"
# /usr/bin/git must be root's: a scratch library naming a git this user owns refuses
OG="$T_TMP/owned-git"; mkdir -p "$OG"; printf '#!/bin/sh\nexec /usr/bin/git "$@"\n' > "$OG/git"; chmod 755 "$OG/git"
SB2="$T_TMP/ownedgit-bin"; rm -rf "$SB2"; cp -R "$RUNBIN" "$SB2"; sed -i.bak "s|/usr/bin/git|$OG/git|g" "$SB2/hh-lib.sh"; rm -f "$SB2/hh-lib.sh.bak"
ERR=$(cd "$proj" && HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" "$SB2/hh-push" up "$h2" dias/a6 2>&1 >/dev/null); RC=$?
[ "$RC" -eq 4 ] && ok "a git that this user owns is refused (root's /usr/bin/git only)" || bad "owned git: exit $RC [$ERR]"; gone dias/a6
# the account's home must be readable from the account database
SB3="$T_TMP/nohome-bin"; rm -rf "$SB3"; cp -R "$RUNBIN" "$SB3"; sed -i.bak 's/NFSHomeDirectory/NoSuchKey/; s/-f6)/-f99)/' "$SB3/hh-lib.sh"; rm -f "$SB3/hh-lib.sh.bak"
ERR=$(cd "$proj" && HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" "$SB3/hh-push" up "$h2" dias/a7 2>&1 >/dev/null); RC=$?
[ "$RC" -eq 4 ] && ok "an account home that cannot be read refuses" || bad "no home: exit $RC [$ERR]"; assert_contains "...saying so" "$ERR" "home folder"; gone dias/a7
# T1: a push queued while the file was valid and run after it expired is still refused (a present file guards, valid or not)
mkfile "dias/*" "$((NOW + 4))"
ERR=$(cd "$proj" && bash -c "( sleep 6; env -u HH_AWAY_BYPASS '$HP' up '$h2' main ) & wait" 2>&1 >/dev/null); sleep 1
[ -z "$(tip main)" ] && ok "T1: a detached push run after the file expired pushed nothing to main" || bad "T1: main landed after expiry"
ERR=$(cd "$proj" && env -u HH_AWAY_BYPASS "$HP" up "$h2" dias/t1 2>&1 >/dev/null); RC=$?
[ "$RC" -eq 4 ] && ok "T1: an expired file refuses even an allowed branch" || bad "T1: exit $RC [$ERR]"; assert_contains "...saying the away file is expired and how to go on" "$ERR" "hh-hub back"
mkfile "dias/*"; chmod 666 "$F"; ERR=$(cd "$proj" && env -u HH_AWAY_BYPASS "$HP" up "$h2" dias/t1b 2>&1 >/dev/null); RC=$?; chmod 644 "$F"
[ "$RC" -eq 4 ] && ok "T1: an invalid file (writable by anyone) refuses every push" || bad "T1b: exit $RC [$ERR]"
mkfile "dias/*"
# B2: a worktree whose commondir was pointed at another repository is no worktree of the listed home
WTD=$(ls -d "$proj/.git/worktrees/"* | head -1); cp "$WTD/commondir" "$T_TMP/commondir.good"
printf '%s\n' "$unl/.git" > "$WTD/commondir"
refused "a listed worktree whose commondir names another repository" "$T_TMP/wt-ok" up "$h1" dias/b2 "cannot be proved"
cp "$T_TMP/commondir.good" "$WTD/commondir"
push "$T_TMP/wt-ok" up "$h1" dias/b2ok; [ "$RC" -eq 0 ] && ok "(the real commondir pushes again)" || bad "real commondir: exit $RC [$ERR]"
# a usage error under the file is a refusal, not a usage error
ERR=$(cd "$proj" && "$HP" 2>&1 >/dev/null); assert_status "no arguments while the file is in force is a refusal" $? 4

# ---- R3 belt: the remote's push URL is its fetch URL, and only one ----
git -C "$proj" config remote.up.pushurl "$unl"; refused "a remote with a pushurl of its own" "$proj" up "$h2" dias/r3a "push URL"
git -C "$proj" config --unset remote.up.pushurl
git -C "$proj" config remote.up.pushurl "$bare"; push "$proj" up "$h2" dias/r3b; [ "$RC" -eq 0 ] && ok "a pushurl equal to the fetch URL is one push URL, the same" || bad "equal pushurl: exit $RC [$ERR]"
git -C "$proj" config --add remote.up.pushurl "$bare"; refused "...two push URLs" "$proj" up "$h2" dias/r3c "push URL"
git -C "$proj" config --unset-all remote.up.pushurl
git -C "$proj" config "url.$unl.pushInsteadOf" "$bare"; refused "a pushInsteadOf that rewrites the push URL" "$proj" up "$h2" dias/r3d "push URL"
git -C "$proj" config --unset "url.$unl.pushInsteadOf"
push "$proj" up "$h2" dias/r3e; [ "$RC" -eq 0 ] && ok "(the clean remote pushes again)" || bad "clean again: exit $RC [$ERR]"

# a raw git push is not hh-push: the library and the script are the only places that read push=
assert_eq "bin/hh-push still has exactly one push, no forcing option" "$(grep -E '^[^#]*\[@\]\}" push' "$HH_REPO_ROOT/bin/hh-push" | wc -l | tr -d ' ')" "1"

# ---- the away hook: hh-push passes only with a push= in the file; every other push form stays refused ----
HOOK="$RUNBIN/hh-away-hook"
tc() { jq -nc --arg c "$1" --arg d "$proj" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}'; }
hook() { ERR=$(printf '%s' "$(tc "$1")" | HH_AWAY_BYPASS=1 HH_PROJECT="$proj" HH_AWAY_HUB="$hub" HH_AWAY_MCP_ALLOW= "$HOOK" 2>&1 >/dev/null); RC=$?; }
allowed() { hook "$2"; [ "$RC" -eq 0 ] && ok "$1" || bad "$1: exit $RC [$ERR]"; }
denied()  { hook "$2"; [ "$RC" -eq 2 ] && [ -n "$ERR" ] && ok "$1" || bad "$1: exit $RC [$ERR]"; }
PC="hh-push up $h2 dias/away-2"
mkfile "dias/*"
allowed "push= set: the hook lets hh-push through (hh-push itself decides the branch)" "$PC"
allowed "...even for a branch hh-push will refuse (the hook is not the branch check)" "hh-push up $h2 main"
denied "...but an absolute path is read as a script, which holds a git push, and stays refused (as before)" "$HH_REPO_ROOT/bin/hh-push up $h2 dias/x"
allowed "...inside hh-slot run" "hh-slot run --wait x -- $PC"
denied "...but a raw git push is still refused" "git push origin dias/x"
denied "...and a git push after an hh-push" "$PC && git push origin dias/x"
denied "...and git push -f" "git push -f origin dias/x"
denied "...and docker push" "docker push img"
denied "...and hh-remote-sync" "hh-remote-sync up"
mkfile ""; denied "an empty push=: hh-push is refused by the hook" "$PC"
printf "$T_DELEGATE_LINE5"'\nhub=%s\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\n' "$hubr" "$((NOW + 3600))" > "$F"; chmod 644 "$F"
denied "a version 5 file: hh-push is refused by the hook" "$PC"
mkfile "dias/*" "$((NOW - 5))"; denied "an expired file with a push=" "$PC"
mkfile "dias/*" "" "$hub2r"; denied "a file naming another hub" "$PC"
mkfile "dias/*"; chmod 666 "$F"; denied "a file anyone can write" "$PC"; chmod 644 "$F"
mkfile "dias/*"; mv "$F" "$F.off"; denied "no delegate file" "$PC"; mv "$F.off" "$F"
r=$(printf '%s' "$(tc "$PC")" | HH_AWAY_BYPASS=1 HH_DG_PUSH='dias/*' HH_DR_PUSH='dias/*' HH_PROJECT="$proj" HH_AWAY_HUB="$hub" HH_AWAY_MCP_ALLOW= "$HH_REPO_ROOT/bin/hh-away-hook" 2>&1 >/dev/null); assert_status "the production hook, no root-owned file: HH_DG_PUSH in the environment allows nothing" $? 2
cd /; t_teardown; t_done

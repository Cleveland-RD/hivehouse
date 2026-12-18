#!/usr/bin/env bash
# The away hook and a repository's remotes: the owner's push allowance lets hh-push through, and "a configured remote name" bounds nothing if a marked
# session can add a remote, give one a push URL or rewrite it in a config file. So the hook refuses `git remote add|set-url|rename|remove|rm`, every
# `git config` that is not a read, a `git -c alias.*`, and writes (Edit, Write, a Bash writer) to the repository's, the worktree's and the user's git config.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
proj=$(t_repo proj); hub="$T_TMP/hub"; mkdir -p "$hub/$T_HUB" "$proj/$T_STATE"
printf '{}\n' > "$hub/$T_HUB/hub.json"; jq -nc --arg a "$proj" '{projects:[{name:"proj",home:$a,repos:[]}]}' > "$hub/$T_HUB/projects.json"
git -C "$proj" worktree add -q "$T_TMP/wt" -b wtb
HOOK="$HH_REPO_ROOT/bin/hh-away-hook"
run() { ERR=$(printf '%s' "$1" | HH_AWAY_BYPASS=1 HH_PROJECT="$proj" HH_AWAY_HUB="$hub" HH_AWAY_MCP_ALLOW= "$HOOK" 2>&1 >/dev/null); RC=$?; }
tc() { jq -nc --arg c "$1" --arg d "${2:-$proj}" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}'; }
denied()  { run "$(tc "$2" "${3:-}")"; [ "$RC" -eq 2 ] && [ -n "$ERR" ] && ok "$1" || bad "$1: exit $RC [$ERR]"; }
allowed() { run "$(tc "$2" "${3:-}")"; [ "$RC" -eq 0 ] && ok "$1" || bad "$1: exit $RC [$ERR]"; }
fileop() { jq -nc --arg t "$1" --arg f "$2" --arg d "$proj" '{tool_name:$t,cwd:$d,tool_input:{file_path:$f,content:"x"}}'; }

echo "-- git remote: what changes a remote is refused, what reads one is not"
for c in "git remote add evil https://example.org/x.git" "git remote add -f evil https://example.org/x.git" "git -C $proj remote add evil u" "git remote set-url up u" \
         "git remote set-url --push up u" "git remote set-url --add up u" "git remote rename up up2" "git remote remove up" "git remote rm up" \
         "git -c core.pager=cat remote add evil u" "git --git-dir=$proj/.git remote add evil u" "env git remote add evil u" "cd $proj && git remote add evil u" \
         "git --no-pager remote add evil u" "git -C $proj -c x.y=z remote set-url up u"; do
  denied "refused: $c" "$c"
done
assert_contains "...saying why" "$ERR" "remote"
for c in "git remote" "git remote -v" "git remote show up" "git remote get-url up" "git remote get-url --push up" "git remote prune up" "git -C $proj remote -v"; do
  allowed "allowed (a read): $c" "$c"
done

echo "-- git config: only a read"
for c in "git config remote.up.pushurl u" "git config --global url.u.insteadOf v" "git config --local --unset remote.up.pushurl" "git config -e" "git config --edit" \
         "git config --add remote.up.pushurl u" "git config --unset-all remote.up.pushurl" "git config --replace-all a.b c" "git config user.name x" "git config remote.up.url" \
         "git config --system a.b c" "git config --file x a.b c" "git config --rename-section remote.up remote.x" "git config --remove-section remote.up" \
         "git config --get remote.up.url --add a.b c" "git config --list --unset a.b" "git -C $proj config a.b c" "env git config a.b c" "git config" \
         "git config --worktree a.b c" "git config --get-all a.b --replace-all a.b c" "git -c alias.x=!id x" "git -c alias.p='!git push' p"; do
  denied "refused: $c" "$c"
done
for c in "git config --get remote.up.url" "git config --get-all remote.up.url" "git config --get-regexp remote" "git config --list" "git config -l" "git config --show-origin --list" \
         "git config --show-scope --list" "git config --global --get user.name" "git config --local --get-regexp url" "git -C $proj config --get remote.up.url"; do
  allowed "allowed (a read): $c" "$c"
done
allowed "git status and git log are not touched" "git status"
allowed "a git commit is not touched" "git commit -m x"

echo "-- the repository's, the worktree's and the user's git config are protected files"
H=$(cd "$HOME" && pwd -P)
for t in Write Edit MultiEdit; do
  for f in "$proj/.git/config" "$proj/.git/config.worktree" "$proj/.git/worktrees/wt/config.worktree" "$H/.gitconfig" "$H/.config/git/config"; do
    run "$(fileop "$t" "$f")"; [ "$RC" -eq 2 ] && [ -n "$ERR" ] && ok "$t is refused on $f" || bad "$t on $f: exit $RC [$ERR]"
  done
done
for f in "$proj/.git/hooks/pre-push" "$proj/.git/hooks/reference-transaction"; do run "$(fileop Write "$f")"; [ "$RC" -eq 2 ] && ok "Write is refused on $f" || bad "Write on $f: exit $RC [$ERR]"; done
denied "a Bash writer is refused on a hook: tee" "tee $proj/.git/hooks/pre-push"
run "$(fileop Write "$proj/README")"; [ "$RC" -eq 0 ] && ok "(an ordinary file is still written)" || bad "ordinary write: exit $RC [$ERR]"
run "$(fileop Write "$proj/.git/HEAD")"; [ "$RC" -eq 0 ] && ok "(the rest of .git is not this change's business)" || bad ".git/HEAD: exit $RC [$ERR]"
run "$(fileop Write "$proj/.git/configuration")"; [ "$RC" -eq 0 ] && ok "(only the file named config, not one that starts like it)" || bad ".git/configuration: exit $RC [$ERR]"
for c in "cp /tmp/x $proj/.git/config" "mv /tmp/x $proj/.git/config" "tee $proj/.git/config" "sed -i s/a/b/ $proj/.git/config" "cp /tmp/x $H/.gitconfig" "tee $H/.config/git/config" \
         "cp /tmp/x $proj/.git/config.worktree" "ln -sf /tmp/x $proj/.git/config" "rm $proj/.git/config" "echo x >> $proj/.git/config" "cd $proj/.git && tee config"; do
  denied "a Bash writer is refused: $c" "$c"
done
echo "-- a case-insensitive file system reaches the same file by another spelling"
for f in "$proj/.git/CONFIG" "$proj/.GIT/config" "$proj/.git/Hooks/pre-push" "$proj/.git/Config.Worktree" "$H/.GITCONFIG" "$H/.Config/Git/Config" "$H/.SSH/config" "$H/.Claude.json" "$proj/.git/WORKTREES/wt/COMMONDIR"; do
  for t in Write Edit; do run "$(fileop "$t" "$f")"; [ "$RC" -eq 2 ] && ok "$t is refused on $f" || bad "$t on $f: exit $RC [$ERR]"; done
done
for c in "tee -a $proj/.git/CONFIG" "tee $H/.SSH/config" "cp /tmp/x $H/.SSH/authorized_keys" "rm $proj/.GIT/config"; do denied "a Bash writer is refused: $c" "$c"; done
echo "-- a worktree's commondir and gitdir decide which repository git uses"
for f in "$proj/.git/worktrees/wt/commondir" "$proj/.git/worktrees/wt/gitdir"; do run "$(fileop Write "$f")"; [ "$RC" -eq 2 ] && ok "Write is refused on $f" || bad "Write on $f: exit $RC [$ERR]"; done
denied "tee on a commondir is refused" "tee $proj/.git/worktrees/wt/commondir"
echo "-- link(1) is a hard link: held to the ln rule"
denied "link of the repository's config is refused" "link $proj/.git/config /tmp/hl-$$"
denied "link of ~/.ssh/config is refused" "link $H/.ssh/config /tmp/hl2-$$"
denied "link onto a protected destination is refused" "link /tmp/x $proj/.git/config"
allowed "link of ordinary files is fine" "link /tmp/x /tmp/y-$$"
echo "-- ditto in copy mode puts every file of its source folder under the destination"
mkdir -p "$T_TMP/dsrc"; printf '[url "/elsewhere"]\n\tinsteadOf = x\n' > "$T_TMP/dsrc/config"; mkdir -p "$T_TMP/dsrc2/hooks"; echo x > "$T_TMP/dsrc2/hooks/pre-push"
denied "ditto of a folder holding config onto .git is refused" "ditto $T_TMP/dsrc $proj/.git"
denied "ditto of a folder holding hooks/ onto .git is refused" "ditto $T_TMP/dsrc2 $proj/.git"
denied "ditto onto .git/hooks is refused" "ditto $T_TMP/dsrc2/hooks $proj/.git/hooks"
allowed "ditto of a folder to an ordinary folder is fine" "ditto $T_TMP/dsrc $T_TMP/dout"
allowed "ditto -c (an archive being made) is not a copy" "ditto -c -k $T_TMP/dsrc $T_TMP/out.zip"
allowed "reading the config is fine" "cat $proj/.git/config"
allowed "grep on the config is fine" "grep url $proj/.git/config"
cd /; t_teardown; t_done

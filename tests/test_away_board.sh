#!/usr/bin/env bash
# hh-board (delegate file version 7, board=<project numbers>): two writes to a GitHub project board, and nothing else. While the owner's file is present
# or the call is marked it runs only for a listed board and the project's own repositories, with a cleared environment. A fake gh (no network).
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
ME=$(id -u); NOW=$(date +%s)
D="$T_TMP/dg/area"; F="$D/delegate"; mkdir -p "$D"; chmod 755 "$D" "$T_TMP/dg"
mk7() {  # mk7 <board value> [until] [hub]
  printf "$T_DELEGATE_TAG 7"'\nhub=%s\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\npush=\nboard=%s\n' "${3:-/work}" "${2:-$((NOW + 3600))}" "$1" > "$F"; chmod 644 "$F"
}
ok_() { hh_delegate_read "$F" "$ME" "$NOW" >/dev/null 2>&1; }
printf "$T_DELEGATE_LINE1"'\nhub=/work\nuntil=%s\nmcp=\n' "$((NOW + 3600))" > "$F"; chmod 644 "$F"
if ! ok_; then echo "  SKIP the fixture folder is not eligible here: $HH_DELEGATE_WHY"; t_done; exit 0; fi

echo "-- the file: version 7, board= on line 11"
mk7 "12,7"; ok_ && assert_eq "a version 7 file with board=12,7 is valid and exposes the list" "${HH_DR_BOARD-}" "12,7" || bad "v7 refused: ${HH_DELEGATE_WHY-}"
mk7 ""; ok_ && assert_eq "...an empty board= is valid and allows nothing" "${HH_DR_BOARD-x}" "" || bad "empty board refused: ${HH_DELEGATE_WHY-}"
for w in "a" "12a" "0" "012" "1,,2" ",1" "1," "1 2" "-1" "1;2" "*" "1.5"; do mk7 "$w"; ok_ && bad "board=$w is valid" || assert_contains "board=$w makes the file invalid" "${HH_DELEGATE_WHY-}" "board="; done
mk7 "12"; printf 'extra\n' >> "$F"; ok_ && bad "a v7 file with 12 lines is valid" || assert_contains "a v7 file with a 12th line is invalid" "$HH_DELEGATE_WHY" "more than 11 lines"
printf "$T_DELEGATE_TAG 7"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\npush=\n' "$((NOW + 60))" > "$F"; ok_ && bad "a v7 file with 10 lines is valid" || assert_contains "a v7 file without line 11 is invalid" "$HH_DELEGATE_WHY" "line 11"
printf "$T_DELEGATE_TAG 7"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\npush=\nnoboard\n' "$((NOW + 60))" > "$F"; ok_ && bad "line 11 that is not board= is valid" || assert_contains "line 11 that is not board= is invalid" "$HH_DELEGATE_WHY" "line 11 is not board="
printf "$T_DELEGATE_TAG 6"'\nhub=/work\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\npush=\n' "$((NOW + 60))" > "$F"; chmod 644 "$F"; ok_ && assert_eq "a version 6 file is still read, with no board" "${HH_DR_BOARD-x}" "" || bad "v6 refused: ${HH_DELEGATE_WHY-}"
mk7 "12"; sed -i.bak '1s/ 7$/ 6/' "$F"; rm -f "$F.bak"; ok_ && bad "a file tagged 6 with a board= line is valid" || ok "the tag decides the line count"
assert_eq "HH_DELEGATE_WRITE is 7" "$HH_DELEGATE_WRITE" "7"

echo "-- hh-board on a scratch fake root with a fake gh"
proj=$(t_repo proj); lib=$(t_repo lib); other=$(t_repo other); hub="$T_TMP/hub"; mkdir -p "$hub/$T_HUB" "$proj/$T_STATE"
git -C "$proj" remote add origin https://github.com/Acme/app.git
git -C "$lib" remote add origin git@github.com:acme/lib.git
git -C "$other" remote add origin https://github.com/evil/repo.git
printf '{}\n' > "$hub/$T_HUB/hub.json"
jq -nc --arg a "$proj" --arg l "$lib" --arg o "$other" '{projects:[{name:"proj",home:$a,repos:[$l]},{name:"other",home:$o,repos:[]}]}' > "$hub/$T_HUB/projects.json"
hubr=$(cd "$hub" && pwd -P)
FG="$T_TMP/fakegh"; mkdir -p "$FG"; GL="$T_TMP/gh.log"
cat > "$FG/gh" <<'GHEOF'
#!/bin/bash
FAKEGH_LOG=@LOG@   # gh runs under env -i: the log path is written into the script
{ printf 'ARGS:'; printf ' [%s]' "$@"; printf '\n'; env | sort | grep -E '^(GH_|GITHUB_|HOME=|PATH=|HTTPS_PROXY=|XDG_CONFIG_HOME=)' | sed 's/^/ENV: /'; } >> "$FAKEGH_LOG"
case "$1 $2" in
  "project view") echo '{"id":"PVT_1","number":12}' ;;
  "project field-list") echo '{"fields":[{"id":"F1","name":"Title"},{"id":"F2","name":"Status","options":[{"id":"O1","name":"Todo"},{"id":"O2","name":"In Progress"},{"id":"O3","name":"Done"}]}]}' ;;
  "project item-list") echo '{"items":[{"id":"I1","content":{"url":"https://github.com/Acme/app/issues/7"}},{"id":"I2","content":{"url":"https://github.com/Acme/app/issues/8"}}]}' ;;
  "project item-edit") ;;
  "issue comment") echo "BODY: $(cat)" >> "$FAKEGH_LOG" ;;
  *) echo "unexpected: $*" >&2; exit 9 ;;
esac
GHEOF
sed -i.bak "s|@LOG@|'$GL'|" "$FG/gh"; rm -f "$FG/gh.bak"; chmod +x "$FG/gh"
RUNBIN=$(t_delegate_bin "$F"); sed -i.bak "s|^hh_board_gh_candidates() { echo '[^']*'; }|hh_board_gh_candidates() { echo '$FG/gh'; }|" "$RUNBIN/hh-lib.sh"; rm -f "$RUNBIN/hh-lib.sh.bak"
assert_eq "(the scratch bin names the fake gh)" "$(grep -c "^hh_board_gh_candidates() { echo '$FG/gh'; }" "$RUNBIN/hh-lib.sh")" "1"
HB="$RUNBIN/hh-board"; export FAKEGH_LOG="$GL"
U7="https://github.com/Acme/app/issues/7"; UL="https://github.com/acme/lib/issues/3"; UE="https://github.com/evil/repo/issues/1"
board() {  # board <cwd> <args...>: hh-board as a marked session of the hub, stdin from $IN; sets RC, ERR, OUT
  local c=$1; shift
  OUT=$(cd "$c" && printf '%s' "${IN-}" | HTTPS_PROXY=http://127.0.0.1:9 XDG_CONFIG_HOME=/nonexistent HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" "$HB" "$@" 2>"$T_TMP/err"); RC=$?; ERR=$(cat "$T_TMP/err")
}
nogh() { [ ! -s "$GL" ] && ok "...gh was never run" || bad "gh ran: $(head -3 "$GL")"; }
refused() { : > "$GL"; board "$2" "${@:3}"; [ "$RC" -eq 4 ] && ok "refused: $1" || bad "$1: exit $RC [$ERR]"; [ -z "${EXPECT-}" ] || assert_contains "...saying why" "$ERR" "$EXPECT"; nogh; EXPECT=""; }
mk7 "12,30" "" "$hubr"
: > "$GL"; board "$proj" status Acme 12 "$U7" "In Progress"
[ "$RC" -eq 0 ] && ok "the allowed status path: a listed board, the project's own repository, an existing option" || bad "status: exit $RC [$ERR]"
assert_contains "...item-edit got the project id, the Status field id and the option id of 'In Progress'" "$(cat "$GL")" "ARGS: [project] [item-edit] [--id] [I1] [--project-id] [PVT_1] [--field-id] [F2] [--single-select-option-id] [O2]"
assert_eq "...the one write of the call is that item-edit" "$(grep -c '^ARGS: \[project\] \[item-edit\]' "$GL")" "1"
assert_eq "...gh ran with a cleared environment (only HOME and PATH, none of GH_ or GITHUB_)" "$(grep '^ENV:' "$GL" | sed 's/=.*//' | sort -u | tr '\n' ' ')" "ENV: HOME ENV: PATH "
assert_contains "...PATH is the fixed one" "$(cat "$GL")" "ENV: PATH=/usr/bin:/bin"
: > "$GL"; IN='a note for the issue'; board "$lib" comment "$UL"
[ "$RC" -eq 0 ] && ok "the allowed comment path: another repository of the same project (the owner/name is lib's origin, ssh form)" || bad "comment: exit $RC [$ERR]"
assert_contains "...gh issue comment reads the text from stdin" "$(cat "$GL")" "ARGS: [issue] [comment] [https://github.com/acme/lib/issues/3] [--body-file] [-]"
assert_contains "...and got the text" "$(cat "$GL")" "BODY: a note for the issue"
IN=""
EXPECT="project 99"; refused "a project number that is not listed" "$proj" status Acme 99 "$U7" Done
EXPECT="board"; refused "a project number whose digits only contain a listed one (1 of 12)" "$proj" status Acme 1 "$U7" Done
EXPECT="not a repository of this project"; refused "an issue of a repository the project does not own" "$proj" status Acme 12 "$UE" Done
EXPECT="not a repository of this project"; IN=x refused "a comment on an issue of another repository" "$proj" comment "$UE"
EXPECT="not a repository of this project"; refused "the same repository name under another owner" "$proj" status Acme 12 "https://github.com/evil/app/issues/7" Done
EXPECT="repository"; refused "a working folder that is a repository the hub does not list as this project's" "$T_TMP" status Acme 12 "$U7" Done
: > "$GL"; board "$proj" status Acme 12 "$U7" "Reviewing"; [ "$RC" -eq 4 ] && ok "refused: a status that is not an existing option (none is created)" || bad "no such option: exit $RC [$ERR]"
assert_contains "...saying so" "$ERR" "not an existing option"; assert_contains "...and listing the board's options" "$ERR" "options are: Todo, In Progress, Done"; assert_eq "...and nothing was written" "$(grep -c 'item-edit' "$GL")" "0"
: > "$GL"; board "$proj" status Acme 12 "https://github.com/Acme/app/issues/99" Done; [ "$RC" -eq 2 ] && ok "an issue that is no item of the board: nothing is written" || bad "no item: exit $RC [$ERR]"; assert_eq "...no edit" "$(grep -c 'item-edit' "$GL")" "0"
for badu in "http://github.com/Acme/app/issues/7" "https://github.com/Acme/app/pull/7" "https://evil.example/Acme/app/issues/7" "https://github.com/Acme/app/issues/7/../8" "https://github.com/Acme/app/issues/07" "https://github.com/Acme/app/issues/x" "https://github.com/Acme/app/issues/" "Acme/app#7" "https://github.com/-x/app/issues/7" "https://github.com/Acme/../issues/7"; do
  EXPECT="issue"; refused "a bad issue URL: $badu" "$proj" status Acme 12 "$badu" Done
done
for badg in "ac me" "-x" "a/b" 'a;b' ""; do EXPECT="organisation"; refused "a bad organisation: [$badg]" "$proj" status "$badg" 12 "$U7" Done; done
for badn in "x" "0" "012" "1 2" ""; do EXPECT="project number"; refused "a bad project number: [$badn]" "$proj" status Acme "$badn" "$U7" Done; done
EXPECT="status name"; refused "a status name of 101 characters" "$proj" status Acme 12 "$U7" "$(printf 'a%.0s' $(seq 101))"
EXPECT="status name"; refused "an empty status name" "$proj" status Acme 12 "$U7" ""
EXPECT="status name"; refused "a status name with a control character" "$proj" status Acme 12 "$U7" $'Do\x01ne'
EXPECT="empty"; IN="" refused "an empty comment" "$proj" comment "$UL"
EXPECT="empty"; IN="   " refused "a blank comment" "$proj" comment "$UL"
EXPECT="at most"; IN=$(printf 'a%.0s' $(seq 20001)) refused "a comment over 20000 bytes" "$lib" comment "$UL"
: > "$GL"; board "$proj" 2>/dev/null; [ "$RC" -eq 64 ] && ok "no form is a usage error" || bad "no form: exit $RC"
board "$proj" delete 12; [ "$RC" -eq 64 ] && ok "a form that does not exist (only status and comment do) is a usage error" || bad "delete: exit $RC"
board "$proj" status Acme 12 "$U7"; [ "$RC" -eq 64 ] && ok "status with too few arguments is a usage error" || bad "few: exit $RC"
board "$proj" status Acme 12 "$U7" Done extra; [ "$RC" -eq 64 ] && ok "...too many" || bad "many: exit $RC"
board "$proj" comment "$UL" extra; [ "$RC" -eq 64 ] && ok "comment with an extra argument is a usage error (no way to pass gh options)" || bad "comment extra: exit $RC"
nogh
echo "-- the owner's file"
mk7 "" "" "$hubr"; EXPECT="no board"; refused "an empty board=" "$proj" status Acme 12 "$U7" Done
EXPECT="no board"; IN=x refused "...for a comment too" "$lib" comment "$UL"
printf "$T_DELEGATE_TAG 6"'\nhub=%s\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\npush=\n' "$hubr" "$((NOW + 3600))" > "$F"; chmod 644 "$F"; EXPECT="board"; refused "a version 6 file (no board=)" "$proj" status Acme 12 "$U7" Done
mk7 "12" "$((NOW - 5))" "$hubr"; EXPECT="expired"; refused "an expired file (present, so it guards)" "$proj" status Acme 12 "$U7" Done
mk7 "12" "" "$hubr"; chmod 666 "$F"; EXPECT="not valid"; refused "a file anyone can write" "$proj" status Acme 12 "$U7" Done; chmod 644 "$F"
hub2="$T_TMP/hub2"; mkdir -p "$hub2/$T_HUB"; cp "$hub/$T_HUB/"*.json "$hub2/$T_HUB/"; hub2r=$(cd "$hub2" && pwd -P)
mk7 "12" "" "$hub2r"; : > "$GL"; board "$proj" status Acme 12 "$U7" Done; [ "$RC" -eq 4 ] && ok "a file naming another hub: the project is not in that hub's list" || bad "other hub: exit $RC [$ERR]"
mk7 "12" "" "$hubr"
echo "-- the caller's environment"
for v in GH_TOKEN GH_HOST GH_REPO GH_CONFIG_DIR GH_ENTERPRISE_TOKEN GITHUB_TOKEN GH_FORCE_TTY GITHUB_API_URL; do
  : > "$GL"; ERR=$(cd "$proj" && env HH_AWAY_BYPASS=1 HH_AWAY_HUB="$hubr" "$v=x" "$HB" status Acme 12 "$U7" Done 2>&1 >/dev/null); RC=$?
  [ "$RC" -eq 4 ] && ok "$v set: refused" || bad "$v: exit $RC [$ERR]"; assert_contains "...naming it" "$ERR" "$v"; nogh
done
echo "-- a caller with no marker is held to the file while it is present (the owner's own call too)"
: > "$GL"; OUT=$(cd "$proj" && env -u HH_AWAY_BYPASS "$HB" status Acme 99 "$U7" Done 2>&1); RC=$?
[ "$RC" -eq 4 ] && ok "an unmarked caller asking for an unlisted board is refused while the file is present" || bad "unmarked: exit $RC [$OUT]"
: > "$GL"; ERR=$(cd "$proj" && bash -c "( sleep 0.3; env HH_AWAY_BYPASS=0 '$HB' status Acme 99 '$U7' Done ) >'$T_TMP/o.out' 2>&1 & wait"); sleep 1
assert_eq "a detached call with HH_AWAY_BYPASS=0 asking for an unlisted board wrote nothing" "$(grep -c 'item-edit' "$GL")" "0"
echo "-- no file, no marker: the same writes, without the board and repository checks"
mv "$F" "$F.off"; : > "$GL"
OUT=$(cd "$proj" && env -u HH_AWAY_BYPASS "$HB" status Acme 99 "$U7" Done 2>&1); RC=$?
[ "$RC" -eq 0 ] && ok "without a file and without the marker any board is written" || bad "plain: exit $RC [$OUT]"
assert_eq "...gh ran with the caller's own environment (no env -i)" "$(grep -c '^ENV: GH_' "$GL")" "0"
OUT=$(cd "$proj" && env -u HH_AWAY_BYPASS HTTPS_PROXY=http://127.0.0.1:9 "$HB" status Acme 99 "$U7" Done 2>&1); assert_contains "...the caller's variables reach gh unchanged here (only the guarded run clears them)" "$(cat "$GL")" "ENV: HTTPS_PROXY=http://127.0.0.1:9"
mv "$F.off" "$F"
echo "-- the hook: the word hh-board passes only with a board=; a raw gh write never does"
HOOK="$RUNBIN/hh-away-hook"
tc() { jq -nc --arg c "$1" --arg d "$proj" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}'; }
hook() { ERR=$(printf '%s' "$(tc "$1")" | HH_AWAY_BYPASS=1 HH_PROJECT="$proj" HH_AWAY_HUB="$hub" HH_AWAY_MCP_ALLOW= "$HOOK" 2>&1 >/dev/null); RC=$?; }
allowed() { hook "$2"; [ "$RC" -eq 0 ] && ok "$1" || bad "$1: exit $RC [$ERR]"; }
denied()  { hook "$2"; [ "$RC" -eq 2 ] && [ -n "$ERR" ] && ok "$1" || bad "$1: exit $RC [$ERR]"; }
BC="hh-board status Acme 12 $U7 Done"
mk7 "12" "" "$hubr"
allowed "board= set: the hook lets hh-board through" "$BC"
allowed "...a comment" "hh-board comment $UL"
allowed "...inside hh-slot run" "hh-slot run --wait x -- $BC"
denied "...but gh project item-edit is still refused" "gh project item-edit --id I1 --project-id P --field-id F --single-select-option-id O"
denied "...and gh issue comment" "gh issue comment $U7 --body x"
denied "...and gh api" "gh api graphql -f query=x"
denied "...and env -u X gh issue comment" "env -u X gh issue comment $U7 --body x"
mk7 "" "" "$hubr"; denied "an empty board=: the hook refuses hh-board" "$BC"
printf "$T_DELEGATE_TAG 6"'\nhub=%s\nuntil=%s\nmcp=\nhosts=\nallow=\ntools=\npeers=\nhook=on\npush=\n' "$hubr" "$((NOW + 3600))" > "$F"; chmod 644 "$F"; denied "a version 6 file: refused" "$BC"
mk7 "12" "$((NOW - 5))" "$hubr"; denied "an expired file" "$BC"
mk7 "12" "" "$hub2r"; denied "a file naming another hub" "$BC"
mk7 "12" "" "$hubr"; chmod 666 "$F"; denied "a file anyone can write" "$BC"; chmod 644 "$F"
mv "$F" "$F.off"; denied "no delegate file" "$BC"; mv "$F.off" "$F"
cd /; t_teardown; t_done

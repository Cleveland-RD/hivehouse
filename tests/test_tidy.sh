#!/usr/bin/env bash
# The tidy skill and what it measures with. hh-tidy reads sizes and changes nothing: a handoff's START HERE block and whole file
# against their caps, and what a session reads at its start against the budget. The skill shows the owner everything first.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
D="$T_TMP/p"; mkdir -p "$D"; cd "$D" || exit 2
pad() { head -c "$1" /dev/zero | tr '\0' x; }
# handoff <file> <bytes of the START HERE block> <bytes of the whole file>: the block runs from its heading to the next "## " one
handoff() {
  local head='## START HERE\n### a sub-heading stays in the block\n' f="$1" n used
  printf "# h\n\n$head" > "$f"; n=$(printf "$head" | wc -c)
  { pad $(($2 - n - 1)); echo; printf '## Log\n'; } >> "$f"
  used=$(wc -c < "$f"); [ "$3" -le "$used" ] || pad $(($3 - used)) >> "$f"
}
tidy() { OUT=$(hh-tidy "$@" 2>&1); RC=$?; }

# ---- a handoff's two caps: at the cap is fine, one byte over is not ----
handoff under.md 1000 5000; tidy handoff under.md
assert_eq "under both caps" "$RC" "0"
assert_contains "...its START HERE bytes and the cap" "$OUT" "START HERE 1000 of 12288"
assert_contains "...the whole file and its cap" "$OUT" "whole 5000 of 65536"
case "$OUT" in *OVER*) bad "under the caps is called over" ;; *) ok "...nothing is over" ;; esac
handoff at.md 12288 65536; tidy handoff at.md
assert_contains "at both caps: the block" "$OUT" "START HERE 12288 of 12288"
case "$OUT" in *OVER*) bad "at the cap is called over" ;; *) ok "...is not over" ;; esac
handoff sh.md 12289 20000; tidy handoff sh.md
assert_contains "one byte over in the block" "$OUT" "START HERE 12289 of 12288 OVER"
assert_eq "...the whole file is not" "$(printf '%s\n' "$OUT" | grep -c 'whole 20000 of 65536 OVER')" "0"
assert_eq "...something over: exit 1" "$RC" "1"
handoff wh.md 1000 65537; tidy handoff wh.md
assert_eq "over in the file alone: exit 1" "$RC" "1"
assert_contains "one byte over in the whole file" "$OUT" "whole 65537 of 65536 OVER"
printf '## START HERE\n' > mb.md; for i in $(seq 1 4100); do printf '€'; done >> mb.md; echo >> mb.md
tidy handoff mb.md
assert_contains "multi-byte text is counted in bytes, not characters" "$OUT" "START HERE 12315 of 12288 OVER"
printf '# only a log\n\n## Log\nx\n' > none.md; tidy handoff none.md
assert_contains "a file with no START HERE block says so" "$OUT" "no START HERE block"
assert_eq "...could not measure it: exit 2, never a fine 0" "$RC" "2"
assert_contains "...the whole file is still measured" "$OUT" "whole $(wc -c < none.md | tr -d ' ') of 65536"
printf '## START HERE \xe2\x80\x94 machine, written Tuesday\nnew\n## START HERE \xe2\x80\x94 older\n%s\n' "$(pad 20000)" > two.md; tidy handoff two.md
assert_contains "a heading that goes on after START HERE is found, and only the first block counts" "$OUT" "START HERE $(sed -n '1,2p' two.md | wc -c | tr -d ' ') of 12288"
assert_eq "...inside the caps: exit 0" "$RC" "0"
printf '```\n## START HERE\nan example\n```\n## START HERE\n~~~~\n## not a heading\n~~~\nstill fenced\n~~~~\nlast\n## Log\ny\n' > fence.md; tidy handoff fence.md
assert_contains "a '## ' line inside a code fence ends nothing and starts nothing" "$OUT" "START HERE $(sed -n '5,11p' fence.md | wc -c | tr -d ' ') of 12288"
printf '## Rules first\nr\n## START HERE\nabc\n## Log\nz\n' > later.md; tidy handoff later.md
assert_contains "a '## ' heading before START HERE: the block is still found" "$OUT" "START HERE 18 of 12288"
printf '```x``` is inline\n## START HERE\nabc\n## Log\n' > inline.md; tidy handoff inline.md
assert_contains "a line that only starts with three backticks and closes them is no fence" "$OUT" "START HERE 18 of 12288"
printf '## START HERE\nabc' > nonl.md; tidy handoff nonl.md
assert_contains "no newline at the end: the bytes there are" "$OUT" "START HERE 17 of 12288"
printf '## START HERE\r\nabc\r\n## Log\r\nz\r\n' > crlf.md; tidy handoff crlf.md
assert_contains "CRLF lines: the block is found, its bytes counted" "$OUT" "START HERE 20 of 12288"
tidy handoff under.md gone.md sh.md
assert_eq "a missing file: exit 2" "$RC" "2"
assert_contains "...named" "$OUT" "gone.md: missing"
assert_contains "...and the others are still measured" "$OUT" "START HERE 12289 of 12288 OVER"
assert_eq "...2 wins over 'something over'" "$RC" "2"
# what cannot be read is never 0 bytes
mkdir "$T_TMP/folder"; : > "$T_TMP/locked.md"; printf '## START HERE\n' > "$T_TMP/locked.md"; chmod 000 "$T_TMP/locked.md"
for x in "$T_TMP/folder" "$T_TMP/locked.md"; do
  [ ! -r "$x" ] || [ -d "$x" ] || { ok "(this user reads a mode-000 file: not tried)"; continue; }
  tidy handoff "$x"; assert_eq "handoff: ${x##*/} cannot be measured: exit 2" "$RC" "2"
  case "$OUT" in *"whole 0 "*|*"HERE 0 "*) bad "it was measured as 0 bytes: $OUT" ;; *) ok "...and is not called 0 bytes" ;; esac
  tidy budget "$x"; assert_eq "budget: the same" "$RC" "2"
  case "$OUT" in *"0 $x"*) bad "it was counted as 0 tokens" ;; *) ok "...and is not counted as 0" ;; esac
done
chmod 600 "$T_TMP/locked.md"
tidy handoff; assert_eq "no file named: usage" "$RC" "64"
tidy nonsense x; assert_eq "an unknown command: usage" "$RC" "64"

# ---- the start-up budget: bytes / 4, said to be an estimate ----
pad 4000 > small.md; pad 40000 > big.md
tidy budget small.md big.md
assert_eq "within the budget" "$RC" "0"
assert_contains "...the total, as an estimate" "$OUT" "about 11000 of 80000 tokens (estimate: bytes / 4)"
assert_contains "...the largest first" "$(printf '%s\n' "$OUT" | head -1)" "big.md"
assert_contains "...with each file's share" "$OUT" "10000 big.md"
case "$OUT" in *OVER*) bad "within the budget is called over" ;; *) ok "...nothing is over" ;; esac
pad 320000 > full.md; tidy budget full.md
case "$OUT" in *OVER*) bad "at the budget is called over" ;; *) ok "at the budget is not over" ;; esac
pad 320001 > rest.md; tidy budget rest.md
assert_contains "a rest of the division counts as one token more" "$OUT" "about 80001 of 80000 tokens (estimate: bytes / 4) OVER"
pad 320004 > over.md; tidy budget over.md
assert_contains "past the budget" "$OUT" "about 80001 of 80000 tokens (estimate: bytes / 4) OVER"
assert_eq "...exit 1" "$RC" "1"
tidy budget small.md gone.md
assert_eq "budget: a missing file: exit 2" "$RC" "2"
assert_contains "...named" "$OUT" "gone.md: missing"
assert_eq "hh-tidy changed nothing" "$(ls | tr '\n' ' ')" "at.md big.md crlf.md fence.md full.md inline.md later.md mb.md none.md nonl.md over.md rest.md sh.md small.md two.md under.md wh.md "

# ---- the away hook lets a session run it ----
mkdir -p "$T_TMP/hub/$T_HUB"
hook_in=$(jq -nc --arg d "$D" '{tool_name:"Bash",cwd:$d,tool_input:{command:"hh-tidy handoff under.md"}}')
printf '%s' "$hook_in" | HH_AWAY_BYPASS=1 HH_PROJECT="$D" HH_AWAY_HUB="$T_TMP/hub" HH_AWAY_MCP_ALLOW= "$HH_REPO_ROOT/bin/hh-away-hook" >/dev/null 2>&1
assert_status "the away hook lets hh-tidy run" $? 0

# ---- the skill's words ----
s=$(cat "$HH_REPO_ROOT/skills/tidy/SKILL.md" 2>/dev/null)
flat() { tr '\n' ' ' < "$HH_REPO_ROOT/$1" 2>/dev/null | tr -s ' '; }   # a file as one line, so that a sentence can be looked for
s=$(flat skills/tidy/SKILL.md)
for w in "hh-tidy handoff" "hh-tidy budget" '"superseded by <id>"' "archive/<YYYY-MM-DD>/" "$T_HUB/archive/" "mv -n" "12288" "65536" "80000" \
    "only after the owner has seen the whole list and said yes" "Never delete anything" \
    "write the older log lines to the archive file, read it back and compare, and only then rewrite the handoff" \
    "only the handoff of the session this runs in" "For another live agent, list the file and ask that agent to do it" \
    "The archive file is added to, never overwritten" "a second tidy on the same day puts its lines after the first ones" \
    "check that the source is gone and the target is there" "can exit 0 when it moved nothing" "No link is moved or followed" \
    "search for what names it" "is not stale" "the reason for each file, not only its age" \
    "While the owner is away" "hand the list to the hub and change nothing" \
    "The mark is added beside the ruling: its own words are never altered or cut" \
    "A file that git tracks is only listed" "team.json, hivehouse's records and registry" "session transcripts and chats" \
    "the logs of an open task" "another project's folder" \
    "CLAUDE.md files with what they import" "the memory index" "RULES.md" "role.md" "rounded up"; do
  assert_contains "the tidy skill: $w" "$s" "$w"
done
for k in cleanup doc-updater tidy; do
  d=$(sed -n '2,8{/^description:/p;}' "$HH_REPO_ROOT/skills/$k/SKILL.md" 2>/dev/null)
  case "$k" in cleanup) o=tidy ;; doc-updater) o=tidy ;; *) o=cleanup ;; esac
  assert_contains "the description of $k tells it from $o" "$d" "$o"
done
assert_contains "...and tidy's from doc-updater" "$(grep '^description:' "$HH_REPO_ROOT/skills/tidy/SKILL.md" 2>/dev/null)" "doc-updater"
h=$(flat skills/handoff/SKILL.md)
assert_contains "the handoff skill says what to do over the cap" "$h" "run tidy"
assert_contains "...an agent about to rotate does not wait for it" "$h" "rewrite your own block shorter now"
assert_contains "...and reports the need" "$h" "tell your orchestrator that tidy is needed"
for f in skills/handoff/SKILL.md skills/hub/SKILL.md rules/hub-handoff.md skills/tidy/SKILL.md; do
  assert_contains "one number for the block in $f" "$(cat "$HH_REPO_ROOT/$f" 2>/dev/null)" "12 KB (12288 bytes)"
done
assert_contains "README lists it" "$(cat "$HH_REPO_ROOT/README.md")" "/$T_PLUGIN:tidy"
assert_contains "the docs name the archive" "$(cat "$HH_REPO_ROOT/docs/state-and-restarts.md")" "archive/<YYYY-MM-DD>/"
assert_contains "the changelog names it" "$(cat "$HH_REPO_ROOT/CHANGELOG.md")" "/$T_PLUGIN:tidy"

t_done

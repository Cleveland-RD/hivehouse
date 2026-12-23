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
assert_eq "...over is an answer, not a failure" "$RC" "0"
handoff wh.md 1000 65537; tidy handoff wh.md
assert_contains "one byte over in the whole file" "$OUT" "whole 65537 of 65536 OVER"
printf '## START HERE\n' > mb.md; for i in $(seq 1 4100); do printf '€'; done >> mb.md; echo >> mb.md
tidy handoff mb.md
assert_contains "multi-byte text is counted in bytes, not characters" "$OUT" "START HERE 12315 of 12288 OVER"
printf '# only a log\n\n## Log\nx\n' > none.md; tidy handoff none.md
assert_contains "a file with no START HERE block says so" "$OUT" "no START HERE block"
tidy handoff under.md gone.md sh.md
assert_eq "a missing file: exit 2" "$RC" "2"
assert_contains "...named" "$OUT" "gone.md: missing"
assert_contains "...and the others are still measured" "$OUT" "START HERE 12289 of 12288 OVER"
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
pad 320004 > over.md; tidy budget over.md
assert_contains "past the budget" "$OUT" "about 80001 of 80000 tokens (estimate: bytes / 4) OVER"
tidy budget small.md gone.md
assert_eq "budget: a missing file: exit 2" "$RC" "2"
assert_contains "...named" "$OUT" "gone.md: missing"
assert_eq "hh-tidy changed nothing" "$(ls | tr '\n' ' ')" "at.md big.md full.md mb.md none.md over.md sh.md small.md under.md wh.md "

# ---- the away hook lets a session run it ----
hook_in=$(jq -nc --arg d "$D" '{tool_name:"Bash",cwd:$d,tool_input:{command:"hh-tidy handoff under.md"}}')
printf '%s' "$hook_in" | HH_AWAY_BYPASS=1 HH_PROJECT="$D" HH_AWAY_HUB="$D" HH_AWAY_MCP_ALLOW= "$HH_REPO_ROOT/bin/hh-away-hook" >/dev/null 2>&1
assert_status "the away hook lets hh-tidy run" $? 0

# ---- the skill's words ----
s=$(cat "$HH_REPO_ROOT/skills/tidy/SKILL.md" 2>/dev/null)
for w in "hh-tidy handoff" "hh-tidy budget" "superseded by <id>" "archive/<YYYY-MM-DD>/" "$T_HUB/archive/" "mv -n" "only after" "never delete" "tracked" \
    "team.json" "registry" "transcripts" "another project" "open task" "SendMessage" "12288" "65536" "80000" "estimate"; do
  assert_contains "the tidy skill: $w" "$s" "$w"
done
for k in cleanup doc-updater tidy; do
  d=$(sed -n '2,8{/^description:/p;}' "$HH_REPO_ROOT/skills/$k/SKILL.md" 2>/dev/null)
  case "$k" in cleanup) o=tidy ;; doc-updater) o=tidy ;; *) o=cleanup ;; esac
  assert_contains "the description of $k tells it from $o" "$d" "$o"
done
assert_contains "...and tidy's from doc-updater" "$(grep '^description:' "$HH_REPO_ROOT/skills/tidy/SKILL.md" 2>/dev/null)" "doc-updater"
assert_contains "the handoff skill says what to do over the cap" "$(cat "$HH_REPO_ROOT/skills/handoff/SKILL.md")" "run tidy"
assert_contains "README lists it" "$(cat "$HH_REPO_ROOT/README.md")" "/$T_PLUGIN:tidy"
assert_contains "the docs name the archive" "$(cat "$HH_REPO_ROOT/docs/state-and-restarts.md")" "archive/<YYYY-MM-DD>/"
assert_contains "the changelog names it" "$(cat "$HH_REPO_ROOT/CHANGELOG.md")" "/$T_PLUGIN:tidy"

t_done

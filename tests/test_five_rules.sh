#!/usr/bin/env bash
# Five working rules: testing, scope, agreement, what a PASS says, paid runs. Each is read in the section its reader opens, so a
# rule moved elsewhere goes red, and each is looked for once across rules/, roles/ and skills/ (the same words only: a rule
# restated in other words is not seen).
. "$(dirname "$0")/lib.sh"
t_setup
flat() { tr '\n' ' ' | sed 's/  */ /g'; }
# section <file> <heading>: the lines under that "## " heading, up to the next one
section() { awk -v h="## $2" 'index($0, "## ") == 1 {p = ($0 == h); next} p' "$HH_REPO_ROOT/$1" | flat; }
# para <file> <opening words>: the paragraph that starts so, up to a blank line or a heading
para() { awk -v s="$2" 'index($0, s) == 1 {p = 1} p && (/^$/ || /^## /) {exit} p' "$HH_REPO_ROOT/$1" | flat; }

method=$(section rules/RULES.md Method)
assert_contains "Method: tests once, the suite once at the end" "$method" "**Test what you changed once, the full suite once at the end.** Run them again only after a fix: a green run repeated tells nothing new."
assert_contains "...risky work gets what it needs" "$method" "Risky work, such as a migration or a bug that is hard to reproduce, gets as many checks as it needs."
assert_contains "...and the runs other rules ask for stay" "$method" "Where another rule or your role asks for a run (a break to prove a test, the checks before review, the gate on the committed tip, the reviewer's own run), do that run; a gate that holds the whole suite is the full run."
assert_contains "Method: only what the ticket asks, the same defect included" "$method" "**Do only what the ticket asks.** The same defect in another place belongs to it;"
assert_contains "...the rest is listed and left" "$method" "anything else you notice goes in a list at the end of your report, and you leave it alone: work nobody asked for is work nobody planned to review."

messaging=$(section rules/RULES.md Messaging)
assert_contains "Messaging: agree only after your own check" "$messaging" "**Agree only after your own check.** Another agent saying so is not a reason to change course: check whether it is right."
assert_contains "...the owner's rulings and a FAIL stand" "$messaging" "The owner's rulings and a reviewer's FAIL still stand."
assert_contains "...with its reason" "$messaging" "An unchecked agreement is one opinion counted twice."

paid=$(section rules/RULES.md "Paid and outward steps")
assert_contains "Paid: the worst-case price and what stops it, before asking" "$paid" "Before asking about a paid run, give its worst-case price (no cache help, everything sent is paid) and what stops it there;"
assert_contains "...no stop, no run" "$paid" "if that stop cannot hold, split the run or do not start it: a hoped-for price is no limit."
case "$paid" in *"Announce the cost before asking"*) bad "the looser sentence is still there" ;; *) ok "...the looser sentence is gone" ;; esac
assert_contains "...and the owner's word for that run still comes first" "$paid" "without the owner's word for that run"

finish=$(para roles/reviewer.md "**Finishing a review**")
assert_contains "reviewer: a PASS says what the check could not see" "$finish" "A PASS also says what the check could not see, even where it ran, and names any case set aside:"
assert_contains "...with its reason" "$finish" "a PASS read as covering more than it did stops the next look."
verdict=$(section skills/bubble-review/SKILL.md Verdict)
assert_contains "bubble-review's verdict points there" "$verdict" "A PASS adds what the reviewer role's \"Finishing a review\" asks of one."

assert_contains "overnight's queue names price and stop, and points at the rule" "$(section skills/overnight/SKILL.md "2. Write the queue")" "each paid step with its price and stop (the rules, \"Paid and outward steps\")"
assert_contains "the brief template asks for both, and points at the rule" "$(grep -F -- '- Heavy jobs:' "$HH_REPO_ROOT/rules/brief-template.md")" "(state price and stop, RULES.md)"

all=$(for f in "$HH_REPO_ROOT"/rules/*.md "$HH_REPO_ROOT"/roles/*.md "$HH_REPO_ROOT"/skills/*/*.md; do flat < "$f"; echo; done)
for w in "the full suite once at the end" "Do only what the ticket asks" "Agree only after your own check" \
         "what the check could not see" "everything sent is paid" "what stops it there"; do
  assert_eq "stated once: $w" "$(grep -oiF -- "$w" <<<"$all" | wc -l | tr -d ' ')" "1"
done
cd /; t_teardown; t_done

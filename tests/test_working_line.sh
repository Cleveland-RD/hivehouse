#!/usr/bin/env bash
# hh_pane_working_seconds (bin/hh-lib.sh): Claude Code's working line ("✳ Effecting… (3s · thinking)") read from a pane, as the
# elapsed seconds. Anything it does not recognise is unknown (the function fails), never working and never hung.
# Fixtures: tests/fixtures/working/06-working-4s and -7s are REAL captures (Claude Code 2.1.291, capture-pane -p -e -J, scrubbed per
# A67), as is tests/fixtures/dialogs/02-working-1s. The minutes and hours forms are HAND-BUILT here from the 7s capture by replacing
# its working line, because no capture of a long run was taken; they follow the lines seen in panes: "✽ Processing… (5m 29s ·
# ↓ 7.2k tokens)" and "✻ Booping… (36m 18s · ↓ 75.0k tokens)". The hours form is a guess at the format, so it is hand-built too.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
W="$HH_REPO_ROOT/tests/fixtures/working"; D="$HH_REPO_ROOT/tests/fixtures/dialogs"
secs() { hh_pane_working_seconds < "$1"; }
# built <line> -> a file: the 7s capture with its working line replaced (hand-built)
built() { hh_pane_clean < "$W/06-working-7s.ansi" | sed "s/✶ Effecting… (6s · thinking)/$1/" > "$T_TMP/built.ansi"; echo "$T_TMP/built.ansi"; }

echo "-- real captures"
assert_eq "0s (real: Elucidating)" "$(secs "$D/02-working-1s.ansi")" "0"
assert_eq "3s (real: Effecting)" "$(secs "$W/06-working-4s.ansi")" "3"
assert_eq "6s (real: Effecting, another glyph)" "$(secs "$W/06-working-7s.ansi")" "6"
echo "-- hand-built"
assert_eq "minutes and seconds" "$(secs "$(built '✽ Processing… (5m 29s · ↓ 7.2k tokens)')")" "329"
assert_eq "minutes with a token count" "$(secs "$(built '✻ Booping… (36m 18s · ↓ 75.0k tokens)')")" "2178"
assert_eq "hours" "$(secs "$(built '✻ Booping… (1h 36m 18s · ↓ 75.0k tokens)')")" "5778"
assert_eq "an exact minute" "$(secs "$(built '✳ Thinking… (2m 0s · thinking)')")" "120"
assert_eq "no detail after the time" "$(secs "$(built '✢ Thinking… (45s)')")" "45"
assert_eq "an asterisk glyph" "$(secs "$(built '* Thinking… (4s · thinking)')")" "4"
assert_eq "an ellipsis written as three dots" "$(secs "$(built '✳ Thinking... (8s · thinking)')")" "8"
assert_eq "a hyphenated verb" "$(secs "$(built '✳ Cross-checking… (11s · thinking)')")" "11"
assert_eq "a middle-dot glyph" "$(secs "$(built '· Thinking… (9s · thinking)')")" "9"
echo "-- unknown: the function fails and prints nothing"
for f in "$D/07-idle-after-answer.ansi" "$W/06-working-10s.ansi" "$D/03-bash-permission.ansi" "$D/01-trust-folder.ansi"; do
  out=$(secs "$f"); rc=$?
  [ "$rc" -ne 0 ] && [ -z "$out" ] && ok "a screen with no working line: $(basename "$f")" || bad "$(basename "$f"): rc $rc out [$out]"
done
for l in '✳ Effecting… (soon)' '✳ Effecting…' '✳ Effecting (3s)' 'Effecting… (3s · thinking)' '✳ Effecting… (3 s)' '✳ Effecting… (-3s)' '✳ Effecting… (3s'; do
  out=$(secs "$(built "$l")"); rc=$?
  [ "$rc" -ne 0 ] && [ -z "$out" ] && ok "unrecognised line is unknown: $l" || bad "$l: rc $rc out [$out]"
done
out=$(printf '' | hh_pane_working_seconds); [ $? -ne 0 ] && [ -z "$out" ] && ok "an empty pane is unknown" || bad "empty pane: [$out]"
out=$(printf '✳ Effecting… (3s · thinking)\n' | hh_pane_working_seconds); [ $? -ne 0 ] && ok "no prompt box on the screen is unknown" || bad "no box: [$out]"
out=$(hh_pane_clean < "$W/06-working-7s.ansi" | sed 's/^\(.*\)✶ Effecting… (6s · thinking)/see: ✶ Effecting… (6s · thinking)/' | hh_pane_working_seconds); [ $? -ne 0 ] && [ -z "$out" ] && ok "a working line that does not start its line is unknown (hand-built)" || bad "mid-line working text: [$out]"
{ hh_pane_clean < "$W/06-working-7s.ansi" | awk '/^[[:space:]]*(─){4,}/ { n++; if (n == 2) exit } { print }'; } > "$T_TMP/onerule.ansi"
out=$(secs "$T_TMP/onerule.ansi"); [ $? -ne 0 ] && [ -z "$out" ] && ok "a screen with only one rule is unknown (hand-built: the capture cut at its second rule)" || bad "one rule: [$out]"
# repl <replacement lines...> -> a file: the 7s capture with its working line replaced by those lines (hand-built)
repl() { local f="$T_TMP/repl.$$.ansi"; printf '%s\n' "$@" > "$T_TMP/repl.lines"; hh_pane_clean < "$W/06-working-7s.ansi" | awk -v rf="$T_TMP/repl.lines" '/Effecting… \(6s/ { while ((getline l < rf) > 0) print l; next } { print }' > "$f"; echo "$f"; }
unknown() { local out rc; out=$(secs "$1"); rc=$?; [ "$rc" -ne 0 ] && [ -z "$out" ] && ok "unknown: $2" || bad "$2: rc $rc out [$out]"; }
echo "-- the working line starts its line and is the last thing above the box (A10, R1 of the review)"
# the reviewer's probe: the real idle capture with a reply that quotes a spinner line, indented as reply text is, above the box
n=$(hh_pane_clean < "$D/07-idle-after-answer.ansi" | grep -cE '^[[:space:]]*(─){4,}')
hh_pane_clean < "$D/07-idle-after-answer.ansi" | awk -v n="$n" '/^[[:space:]]*(─){4,}/ { k++; if (k == n - 1) { print "  The spinner line looks like this:"; print "  ✳ Effecting… (6s · thinking)" } } { print }' > "$T_TMP/probe.ansi"
grep -q '^  ✳ Effecting' "$T_TMP/probe.ansi" && ok "(the probe holds the quoted spinner line above the box)" || bad "the probe was not built"
unknown "$T_TMP/probe.ansi" "an indented spinner line quoted in a reply above an idle prompt (hand-built from the real idle capture)"
unknown "$(repl '  ✳ Effecting… (6s · thinking)')" "an indented spinner line is not the session's own"
unknown "$(repl '✳ Effecting… (6s · thinking)' '  some reply text')" "text between the spinner and the box"
unknown "$(repl '✳ Effecting… (6s · thinking)' '  ⎿  Tip: x' '  more text')" "a trailer followed by other text"
unknown "$(repl '  ⎿  Tip: use /help')" "a trailer with no spinner"
unknown "$(repl 'Cursor disconnected')" "a notice with no spinner"
assert_eq "a Tip line under the spinner (hand-built)" "$(secs "$(repl '✳ Effecting… (6s · thinking)' '  ⎿  Tip: use /help for more')")" "6"
assert_eq "Cursor disconnected under the spinner (hand-built)" "$(secs "$(repl '✳ Effecting… (6s · thinking)' '                      Cursor disconnected')")" "6"
assert_eq "the focus-events notice under the spinner (hand-built)" "$(secs "$(repl '✳ Effecting… (6s · thinking)' "                tmux focus-events off · add 'set -g focus-events on' to ~/.tmux.conf and reattach for focus tracking")")" "6"
assert_eq "a Tip line and a notice together (hand-built)" "$(secs "$(repl '✳ Effecting… (6s · thinking)' '  ⎿  Tip: x' '          Cursor disconnected')")" "6"
echo "-- only the line above the prompt box counts"
# hand-built: a working line quoted in the conversation, far above the box, on an idle screen
{ printf '✳ Effecting… (3s · thinking)\n'; for i in 1 2 3 4 5 6; do printf 'conversation line %s\n' $i; done; cat "$D/07-idle-after-answer.ansi"; } > "$T_TMP/quoted.ansi"
out=$(secs "$T_TMP/quoted.ansi"); [ $? -ne 0 ] && [ -z "$out" ] && ok "a quoted working line far above the box is unknown" || bad "quoted line read as working: [$out]"
# hand-built: a working line inside the footer, below the box's top rule
{ cat "$D/07-idle-after-answer.ansi"; printf '✳ Effecting… (3s · thinking)\n'; } > "$T_TMP/footer.ansi"
out=$(secs "$T_TMP/footer.ansi"); [ $? -ne 0 ] && [ -z "$out" ] && ok "a working line below the box is unknown" || bad "footer line read as working: [$out]"
echo "-- it reads a raw or a cleaned pane alike"
assert_eq "a cleaned pane" "$(hh_pane_clean < "$W/06-working-4s.ansi" | hh_pane_working_seconds)" "3"
echo "-- parts of a working screen drawn dim (Claude Code 2.1.357): read as the same screen without the codes"
# dimline <line...> -> a file: the 7s capture with its working line replaced by those lines, escape codes and all
dimline() { local f="$T_TMP/dim.$$.ansi"; printf '%s\n' "$@" > "$T_TMP/dim.lines"; perl -pe 's/\e\[[0-9;?]*[A-Za-z]//g' "$W/06-working-7s.ansi" | awk -v rf="$T_TMP/dim.lines" '/Effecting/ { while ((getline l < rf) > 0) print l; next } { print }' > "$f"; echo "$f"; }
grep -q $'\e\\[2m' "$(dimline $'\e[2mx\e[0m')" && ok "(the made screen holds the dim line)" || bad "the dim line was not put in"
assert_eq "a dim time and detail" "$(secs "$(dimline $'✶ Effecting… \e[2m\e[37m(6s · thinking)\e[0m')")" "6"
assert_eq "a dim detail only" "$(secs "$(dimline $'✶ Effecting… (6s · \e[2mthinking\e[0m)')")" "6"
assert_eq "a whole dim working line" "$(secs "$(dimline $'\e[2m✶ Effecting… (6s · thinking)\e[0m')")" "6"
assert_eq "a dim Tip line under the spinner" "$(secs "$(dimline '✶ Effecting… (6s · thinking)' $'  \e[2m⎿  Tip: use /help\e[0m')")" "6"
unknown "$(dimline '✶ Effecting… (6s · thinking)' $'  \e[2msome reply text\e[0m')" "dim text between the spinner and the box, judged like any other"
echo "-- a real working screen of the dark-ansi theme: the elapsed time is dim, and the hung check needs it"
assert_eq "a real dim sleep screen gives its seconds" "$(secs "$W/11-dim-sleep.ansi")" "11"
a=$(hh_pane_clean < "$W/11-dim-sleep.ansi"); b=$(sed 's/(11s/(12s/g' "$W/11-dim-sleep.ansi" | hh_pane_clean)
[ "$a" != "$b" ] && ok "...and a change of only the time changes what stillness compares" || bad "the dim time does not reach the stillness check"
echo "-- the pattern sits beside the idle check's header"
a=$(grep -n '^# TIED TO THE CLAUDE CODE TERMINAL UI (checked' "$HH_REPO_ROOT/bin/hh-lib.sh" | cut -d: -f1); b=$(grep -n '^HH_WORKING_RE=' "$HH_REPO_ROOT/bin/hh-lib.sh" | cut -d: -f1)
[ -n "$a" ] && [ -n "$b" ] && [ "$((b - a))" -le 12 ] && [ "$b" -ge "$a" ] && ok "HH_WORKING_RE is within twelve lines of the idle check's header" || bad "HH_WORKING_RE ($b) is not beside the idle check's header ($a)"
t_done

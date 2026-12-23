#!/usr/bin/env bash
# hh_dialog_parse (bin/hh-lib.sh): what a dialog on a Claude Code screen says, as the hub shows it, and the options it
# offers, read from real captures of Claude Code 2.1.291 to 2.1.357 (tests/fixtures/dialogs/*.ansi, capture-pane -p -e -J).
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
F="$HH_REPO_ROOT/tests/fixtures/dialogs"
dlg() { hh_dialog_parse < "$F/$1.ansi"; }
j() { printf '%s' "$1" | jq -r "$2"; }

# ---- a numbered permission dialog ----
d=$(dlg 03-bash-permission); assert_status "a Bash permission dialog is read" $? 0
assert_eq "...numbered" "$(j "$d" .kind)" "numbered"
assert_eq "...three options, by their digits" "$(j "$d" '[.options[].n] | join(",")')" "1,2,3"
assert_eq "...each as Claude Code words it" "$(j "$d" '[.options[].label] | join("|")')" "Yes|Yes, and always allow access to /tmp/work from|No"
assert_eq "...a wrapped option keeps its second line" "$(j "$d" '.options[1].detail')" "this project"
assert_eq "...only the one that saves a rule says so" "$(j "$d" '[.options[].saves_rule] | map(tostring) | join(",")')" "false,true,false"
assert_eq "...all are offered" "$(j "$d" '[.options[].offered] | map(tostring) | join(",")')" "true,true,true"
assert_eq "...the cursor is on the first" "$(j "$d" .cursor)" "1"
assert_eq "...Escape is offered" "$(j "$d" .esc)" "true"
assert_contains "...the text holds the command" "$(j "$d" .text)" "touch made-by-test.txt"
assert_contains "...and the question" "$(j "$d" .text)" "Do you want to proceed?"
case "$(j "$d" .text)" in *"Run exactly this shell command"*) bad "the conversation above the dialog is in its text" ;; *) ok "...not the conversation above it" ;; esac
fp=$(j "$d" .fingerprint)
assert_eq "...a fingerprint of 40 hex digits" "$(printf '%s' "$fp" | grep -Ec '^[0-9a-f]{40}$')" "1"
assert_eq "...the same screen gives the same fingerprint" "$(j "$(dlg 03-bash-permission)" .fingerprint)" "$fp"
assert_eq "...padding does not change it" "$(j "$(sed 's/$/   /' "$F/03-bash-permission.ansi" | hh_dialog_parse; )" .fingerprint)" "$fp"
assert_eq "...nor blank lines after the screen" "$(j "$( (cat "$F/03-bash-permission.ansi"; printf '\n\n\n') | hh_dialog_parse)" .fingerprint)" "$fp"
d=$(dlg 04-write-permission)
assert_eq "an edit permission dialog: three options" "$(j "$d" '[.options[].n] | join(",")')" "1,2,3"
assert_eq "...the one that switches to accept edits saves a rule" "$(j "$d" '[.options[].saves_rule] | map(tostring) | join(",")')" "false,true,false"
assert_contains "...its text names the file" "$(j "$d" .text)" "notes.txt"
[ "$(j "$d" .fingerprint)" != "$fp" ] && ok "...another dialog, another fingerprint" || bad "two dialogs share a fingerprint"

# a rule in the conversation above (a markdown rule, a tool's output) is not the dialog's own top rule
assert_eq "...a rule in the conversation above does not move its start" "$(j "$( (printf '%s\n' '──────────────────────────'; cat "$F/03-bash-permission.ansi") | hh_dialog_parse)" .fingerprint)" "$fp"

# ---- AskUserQuestion: the owner's own text is never offered ----
d=$(dlg 05-ask-user-question)
assert_eq "an AskUserQuestion dialog: four options" "$(j "$d" '[.options[].label] | join("|")')" "Red|Blue|Type something.|Chat about this"
assert_eq "...the first two are offered, the two that need the owner's own text are not" "$(j "$d" '[.options[].offered] | map(tostring) | join(",")')" "true,true,false,false"
assert_eq "...an option's description" "$(j "$d" '.options[0].detail')" "The colour red"
assert_contains "...the question is in the text" "$(j "$d" .text)" "Which colour do you prefer?"
case "$(j "$d" .text)" in *"Use the AskUserQuestion tool"*) bad "the user's earlier line is in the text" ;; *) ok "...not the conversation above it" ;; esac

# ---- the folder-trust dialog has no digits: a menu with a cursor ----
d=$(dlg 01-trust-folder)
assert_eq "an unnumbered menu" "$(j "$d" .kind)" "menu"
assert_eq "...its rows, top down" "$(j "$d" '[.options[].label] | join("|")')" "No, exit|Yes, I trust this folder"
assert_eq "...the cursor is on the first" "$(j "$d" .cursor)" "1"
assert_eq "...Escape is offered" "$(j "$d" .esc)" "true"
fp1=$(j "$d" .fingerprint)
d2=$(dlg 01c-trust-after-down)
assert_eq "...after one Down the cursor is on the second" "$(j "$d2" .cursor)" "2"
[ "$(j "$d2" .fingerprint)" != "$fp1" ] && ok "...and the fingerprint moved" || bad "the fingerprint did not change with the cursor"

# ---- no dialog ----
for n in 02-working-1s 07-idle-after-answer 03b-bash-after-digit-1; do
  dlg "$n" >/dev/null; assert_status "$n is no dialog" $? 3
done
# a dialog whose options cannot be read: no options, and the hub says to answer in the pane
d=$(printf '%s\n' '────────────────────────' ' Do you want to proceed?' ' something new' '' ' Esc to cancel' | hh_dialog_parse); assert_status "an unreadable dialog is still a dialog" $? 0
assert_eq "...of no kind" "$(j "$d" .kind)" "none"
assert_eq "...with no options" "$(j "$d" '.options | length')" "0"
# ---- Claude Code 2.1.356: lower-case footers, and a rule with the session's name BELOW the dialog ----
idle_of() { hh_pane_clean < "$F/$1.ansi" | hh_pane_idle_text; echo $?; }
for n in 10-ask-single 11-ask-two 12-two-after-digit-2 13-ask-multi 14-multi-after-digit-2 15-bash-permission 16-write-permission 17-trust 18-single-after-digit-2; do
  assert_eq "$n is a dialog to whatever waits for idle" "$(idle_of "$n")" "3"
  d=$(dlg "$n"); assert_status "...and is read" $? 0
  assert_eq "...Escape is offered" "$(j "$d" .esc)" "true"
done
assert_eq "an idle prompt of this version is idle" "$(idle_of 19-idle)" "0"
dlg 19-idle >/dev/null; assert_status "...and no dialog" $? 3
d=$(dlg 10-ask-single)
assert_eq "a question: its choices, and the own-text row is not offered" "$(j "$d" '[.options[] | "\(.label):\(.offered)"] | join("|")')" "Blue (calm):true|Green (fresh):true|Type something else:false"
d=$(dlg 12-two-after-digit-2)
assert_eq "the last page of two questions" "$(j "$d" '[.options[].label] | join("|")')" "Submit answers|Cancel"
d=$(dlg 13-ask-multi)
assert_eq "a multi-select: the own-text row is not offered" "$(j "$d" '[.options[] | select(.offered) | .label] | join("|")')" "[ ] Roof|[ ] Door|[ ] Window"
d=$(dlg 15-bash-permission)
assert_eq "new permission rows: a saved rule and the switch to auto mode are not pressed unasked" "$(j "$d" '[.options[].saves_rule] | map(tostring) | join(",")')" "false,true,true,false"
d=$(dlg 16-write-permission)
assert_eq "...switching to accept edits still counts" "$(j "$d" '[.options[].saves_rule] | map(tostring) | join(",")')" "false,true,false"
d=$(dlg 17-trust)
assert_eq "the trust menu, cursor on the refusal" "$(j "$d" '"\(.kind) \(.cursor) \([.options[].label] | join("|"))"')" "menu 1 No, exit|Yes, I trust this folder"
d=$(dlg 18-single-after-digit-2)
assert_eq "a dialog above an empty prompt box: its options" "$(j "$d" '[.options[].label] | join("|")')" "Yes|Not now|Don't show again"

# ---- the question /exit opens beside a background command, and the idle screen it was typed at ----
assert_eq "21-bg-exit is a dialog" "$(idle_of 21-bg-exit)" "3"
d=$(dlg 21-bg-exit); assert_status "...and is read" $? 0
assert_eq "...its choices" "$(j "$d" '[.options[].label] | join("|")')" "Exit and stop tasks|Move to background and exit|Stay"
assert_eq "an idle prompt with a shell still running is no dialog" "$(idle_of 20-bg-idle)" "0"
assert_eq "a two-question picker on its second tab" "$(idle_of 22-two-after-digit-1)" "3"
assert_eq "the trust menu after one Down" "$(j "$(dlg 23-trust-down)" .cursor)" "2"
for n in 24-multi-after-esc 25-after-esc; do assert_eq "$n is idle" "$(idle_of "$n")" "0"; done

# ---- a quoted footer in the conversation is no dialog; a real one below it is ----
quote='⏺ The footer reads: enter to confirm · esc to cancel'
q=$( (printf '%s\n' "$quote"; cat "$F/19-idle.ansi") | hh_pane_clean | hh_pane_idle_text; echo $?)
assert_eq "a conversation that quotes the footer, above an idle prompt, is idle" "$q" "0"
q=$( (printf '%s\n' "$quote"; cat "$F/18-single-after-digit-2.ansi") | hh_pane_clean | hh_pane_idle_text; echo $?)
assert_eq "...and with a real dialog below it is a dialog" "$q" "3"

# the same quote as the last thing above the box: the conversation's own lines are no dialog
box() { printf '%s\n' "$@" '──────────────────────── sample-agent ─' '❯ ' '────────────────────────' '  ? for shortcuts'; }
q=$(box "$quote" | hh_pane_idle_text; echo $?); assert_eq "a quoted footer right above the box is idle" "$q" "0"
q=$(box '⏺ The footer reads:' '  ↑/↓ to navigate · enter to select · esc to cancel' | hh_pane_idle_text; echo $?)
assert_eq "...on a line of its own too" "$q" "0"
# words in the owner's unsent text are not a dialog: the box is there, so nothing replaced it
typed=$(printf '%s\n' '⏺ done' '────────────────────────' '❯ Do you want to proceed, or Press Enter to continue' '────────────────────────' '  ? for shortcuts')
q=$(printf '%s\n' "$typed" | hh_pane_idle_text; echo $?); assert_eq "dialog words in the unsent text of the box: text there, no dialog" "$q" "1"
# a command being typed: its menu is open above the box, with a cursor row and no footer
assert_eq "a typed command with its menu open is no dialog" "$(idle_of 26-exit-typed)" "1"
dlg 26-exit-typed >/dev/null; assert_status "...and nothing to answer" $? 3
assert_eq "...the box holds the command" "$(hh_pane_prompt_text < "$F/26-exit-typed.ansi")" "/exit"

# ---- what a press would do ----
assert_eq "two questions: each page has its own fingerprint" "$( (j "$(dlg 11-ask-two)" .fingerprint; j "$(dlg 22-two-after-digit-1)" .fingerprint; j "$(dlg 12-two-after-digit-2)" .fingerprint) | sort -u | grep -c .)" "3"
assert_eq "a multi-select says so: a digit only toggles there" "$(j "$(dlg 13-ask-multi)" .multi)" "true"
assert_eq "...after a box is ticked too" "$(j "$(dlg 14-multi-after-digit-2)" .multi)" "true"
assert_eq "...a single choice does not" "$(j "$(dlg 10-ask-single)" .multi)" "false"

# ---- a prompt no capture exists of (a made-up screen from its reported words): seen as a dialog, never read into options ----
later=$(printf '%s\n' '────────────────────────' ' We recommend compacting earlier' '❯ Autocompact at ‹ 400k › tokens' '   Keep auto' ' esc not now')
q=$(printf '%s\n' "$later" | hh_pane_idle_text; echo $?); assert_eq "a made-up autocompact prompt is a dialog to whatever waits" "$q" "3"
d=$(printf '%s\n' "$later" | hh_dialog_parse); assert_status "...and is shown" $? 0
assert_eq "...with no options to press" "$(j "$d" '"\(.kind) \(.options | length) \(.esc)"')" "none 0 false"

# ---- a right-aligned notice sits where a footer would: it is skipped, not read as the last line ----
notice="$(printf '%49s' '')You've used 91% of your 5-hour limit · resets 10:30pm (UTC)"
# noted <capture>: that screen with the notice directly above the prompt box (the second-to-last rule)
noted() { perl -e 'my ($n, $f) = @ARGV; open my $h, "<", $f or die; my @l = <$h>; my @r = grep { $l[$_] =~ /(?:\xe2\x94\x80){4,}/ } 0 .. $#l; splice @l, $r[-2], 0, "$n\n"; print @l' "$notice" "$F/$1.ansi"; }
q=$(noted 18-single-after-digit-2 | hh_pane_idle_text; echo $?); assert_eq "a dialog above an empty box, a notice under it: still a dialog" "$q" "3"
q=$(noted 20-bg-idle | hh_pane_idle_text; echo $?); assert_eq "the notice alone, above an idle prompt, is idle" "$q" "0"

# ---- a footer we do not know yet: not typed into, and not read as a dialog ----
odd=$(box '⏺ done' '────────────────────────' ' A new question' '  ❯ 1. Yes' '    2. No' '  press y to choose')
q=$(printf '%s\n' "$odd" | hh_pane_idle_text; echo $?); assert_eq "a numbered row under a rule with an unknown footer above the box: not idle" "$q" "1"
printf '%s\n' "$odd" | hh_dialog_parse >/dev/null; assert_status "...and nothing to answer" $? 3
q=$(box '────────────────────────' '⏺ Choose one:' '  ❯ 1. Yes' | hh_pane_idle_text; echo $?); assert_eq "...a list in a reply, under a markdown rule, is idle" "$q" "0"

# ---- the screens read before keep their text, so a fingerprint the hub was shown still matches ----
# 04 keeps the dim line number of its file preview, which was dropped before
for p in 01-trust-folder:146973816aaa6a19b7010df303925d6608e34b6c 01c-trust-after-down:dc8fa1bfdb51f6275950e1b3b724a6c32dd1e9e4 \
  03-bash-permission:ab2cacee742c1bf93c448b77089a288f46c5c45a 04-write-permission:bc2f4e1347a8b7da037dd570ce75498e3ed860ee \
  05-ask-user-question:058c9b735e01460fbd105da4b376cdd660ab3cad; do
  assert_eq "${p%%:*}: the same fingerprint as before" "$(j "$(dlg "${p%%:*}")" .fingerprint)" "${p#*:}"
done

# ---- a status line of several rows below the box; the same question narrow and wide ----
assert_eq "an idle prompt above a status line of three rows" "$(idle_of 27-status-idle)" "0"
dlg 27-status-idle >/dev/null; assert_status "...and no dialog" $? 3
for n in 28-ask-narrow 29-ask-wide; do
  assert_eq "$n is a dialog" "$(idle_of "$n")" "3"
  assert_eq "...with its choices" "$(j "$(dlg "$n")" '[.options[].label] | join("|")')" "Small|Large|Type something else"
done

# made up from the two captures: a right-aligned notice between a dialog's footer and the box under it
q=$(N="$(printf '%60s' '')✔ Update installed · Restart to update" perl -pe 's/$/\n$ENV{N}/ if /enter to confirm/' "$F/18-single-after-digit-2.ansi" | hh_pane_idle_text; echo $?)
assert_eq "synthetic: a notice under the footer of a dialog above an empty box: still a dialog" "$q" "3"

# ---- screens made from the captures: what a narrower pane, a taller dialog or a new notice would draw ----
idle() { hh_pane_clean | hh_pane_idle_text; echo $?; }
never0() { case "$1" in 1|3) ok "$2" ;; *) bad "$2: reads $1" ;; esac; }   # never0 <result> <text>: no pipe, or bad counts in a subshell
norule() { perl -pe 'if (!$d && /(?:\xe2\x94\x80){4,}/) { $_ = ""; $d = 1 }' "$F/$1.ansi"; }   # the dialog's top line scrolled away
never0 "$(norule 11-ask-two | idle)" "a picker whose top rule is gone is never idle"
never0 "$(norule 18-single-after-digit-2 | idle)" "...nor one above an empty box"
narrow="         You've used 91% of your 5-hour limit · resets 10:30pm (UTC)"
under() { N="$1" perl -pe 's/$/\n$ENV{N}/ if /enter to confirm/' "$F/18-single-after-digit-2.ansi"; }
never0 "$(under "$narrow" | idle)" "a notice only a few columns in, under the footer above an empty box: never idle"
never0 "$(under "$narrow
$(printf '%60s' '')◐ medium · /effort" | idle)" "...nor two notices"
q=$( (under "$(printf '%60s' '')◐ medium · /effort"; printf '  status line one\n  second status row\n') | idle); assert_eq "a notice under the footer and status rows below the box: a dialog" "$q" "3"
never0 "$(perl -pe 's/to confirm/to choose/' "$F/18-single-after-digit-2.ansi" | idle)" "one word changed in the footer of a dialog above an empty box: never idle"
boxed=$(perl -pe 's/(\xe2\x9d\xaf\xc2\xa0)/$1\/exit/ if /\xe2\x9d\xaf\xc2\xa0(?:\e\[[0-9;]*m|\s)*$/' "$F/18-single-after-digit-2.ansi")
assert_eq "(the made screen holds /exit in its box)" "$(printf '%s\n' "$boxed" | hh_pane_prompt_text)" "/exit"
q=$(printf '%s\n' "$boxed" | idle); assert_eq "text in the box below a dialog: a dialog, not text" "$q" "3"
# lines inside a dialog that look like the conversation's: a command with a rule, a mark or a prompt in it
odd=$(perl -pe 's/$/\n   ────────\n   ❯ x\n   ⏺ y/ if /touch sample\.txt\s*(?:\e\[[0-9;]*m)*\s*$/ && !/\$/' "$F/15-bash-permission.ansi")
assert_eq "a permission dialog whose command holds a rule and marks is a dialog" "$(printf '%s\n' "$odd" | idle)" "3"
t=$(j "$(printf '%s\n' "$odd" | hh_dialog_parse)" .text)
assert_contains "...read from its own top" "$t" "Bash command"
assert_contains "...the added lines with it" "$t" "⏺ y"

# ---- what is quoted or typed is no dialog ----
whole=('⏺ The dialog looks like this:' '  ────────────────────────' '  Which colour?' '  ❯ 1. Blue' '    2. Green' '  enter to select · esc to cancel')
assert_eq "a whole dialog quoted in a reply, with the reply going on, is idle" "$(box "${whole[@]}" '✻ Worked for 1s' | idle)" "0"
assert_eq "...and with a plain line after it" "$(box "${whole[@]}" '  That is all.' '✻ Worked for 1s' | idle)" "0"
q=$( (printf '%s\n' "${whole[@]}" '✻ Worked for 1s'; cat "$F/10-ask-single.ansi") | hh_dialog_parse)
assert_eq "...with a real dialog below it, the lower one is read" "$(j "$q" .fingerprint)" "$(j "$(dlg 10-ask-single)" .fingerprint)"
assert_eq "a numbered list in a reply under a rule, right above the box, is idle" "$(box '⏺ Steps:' '────────────────────────' '  1. First' '  2. Second' | idle)" "0"
assert_eq "the owner's own numbered lines, echoed, are idle" "$(box '────────────────────────' '❯ 1. fix this' '  2. and that' | idle)" "0"
assert_eq "...and an echoed line that names the footer" "$(box '────────────────────────' '❯ what does Esc to cancel do' | idle)" "0"
q=$(printf '%s\n' '⏺ done' '────────────────────────' '❯ what does Esc to cancel do' '────────────────────────' '  ? for shortcuts' | idle)
assert_eq "footer words typed in the prompt: text there, no dialog" "$q" "1"

# ---- what is read of one ----
auto=$(printf '%s\n' '────────────────────────' ' Do you want to proceed?' ' ❯ 1. Yes, about auto mode' '   2. No' ' Enter to confirm' | hh_dialog_parse)
assert_eq "an option that only names auto mode saves nothing" "$(j "$auto" '.options[0].saves_rule')" "false"
assert_eq "...and a footer without esc offers none" "$(j "$auto" .esc)" "false"
for n in 21-bg-exit 09-background-exit; do
  case "$(j "$(dlg "$n")" .text)" in ▔*) ok "$n: its text starts at its own top line" ;; *) bad "$n: its text does not start at the ▔ line" ;; esac
done
t=$(j "$(dlg 21-bg-exit)" .text); assert_contains "the question /exit opens: its own title" "$t" "Background work is running"
case "$t" in *Crunched*) bad "the conversation above it is in its text" ;; *) ok "...and nothing above it" ;; esac
case "$(j "$(dlg 10-ask-single)" .text)" in *"Call the AskUserQuestion"*) bad "the prompt above a question is in its text" ;; *) ok "a question's text starts at its own rule" ;; esac
fpa=$(j "$(dlg 18-single-after-digit-2)" .fingerprint)
assert_eq "the fingerprint takes nothing below the footer: a notice and more status rows do not move it" "$(j "$( (under "$(printf '%60s' '')◐ medium · /effort"; printf '  another row\n') | hh_dialog_parse)" .fingerprint)" "$fpa"
for p in 13-ask-multi:14-multi-after-digit-2 17-trust:23-trust-down; do
  [ "$(j "$(dlg "${p%:*}")" .fingerprint)" != "$(j "$(dlg "${p#*:}")" .fingerprint)" ] && ok "${p%:*} and ${p#*:} differ" || bad "${p%:*} and ${p#*:} share a fingerprint"
done

# ---- 80 columns: the notice above the box starts at column 2, cut short ----
for n in 30-after-turn-narrow 31-reply-list-narrow; do
  assert_eq "$n is idle" "$(idle_of "$n")" "0"
  dlg "$n" >/dev/null; assert_status "...and no dialog" $? 3
done
# one row between a dialog's footer and the box is taken for a notice, at any indentation; two are not
under '  tmux focus-events off · add it to ~/.tmux.conf and re…' | hh_pane_idle_text; assert_eq "synthetic: a notice at column 2 under the footer: a dialog" "$?" "3"

# the real narrow notice, above the box of a dialog: directly, and with blank rows before it
row=$(grep -a 'focus-events' "$F/30-after-turn-narrow.ansi")
# aboved <blank rows>: screen 18 with that row, after the given blank rows, above the box
aboved() { perl -e 'my ($row, $gap, $f) = @ARGV; open my $h, "<", $f or die; my @l = <$h>; my @r = grep { $l[$_] =~ /(?:\xe2\x94\x80){4,}/ } 0 .. $#l; splice @l, $r[-2], 0, ("\n") x $gap, "$row\n"; print @l' "$row" "$1" "$F/18-single-after-digit-2.ansi"; }
assert_eq "(the row is the cut notice)" "$(printf '%s\n' "$row" | hh_pane_clean | grep -c 're…')" "1"
q=$(aboved 0 | idle); assert_eq "a dialog above an empty box with the 80-column notice: a dialog" "$q" "3"
q=$(aboved 3 | idle); assert_eq "...blank rows before the notice are not rows" "$q" "3"

# the walk up stops at the conversation: an older numbered line and rule further up do not make a quoted footer a dialog
q=$(box '────────────────────────' '❯ 1. fix this' '⏺ The footer reads:' '  enter to select · esc to cancel' | idle); assert_eq "a quoted footer under a reply, an older rule and numbered line above, is idle" "$q" "0"
# a dialog above the box is read down to its own footer: footer words in a status row below the box are not its end
q=$( (cat "$F/18-single-after-digit-2.ansi"; printf '  press enter to confirm · esc to cancel\n') | hh_dialog_parse)
assert_eq "footer words in a status row below the box do not move a dialog's end" "$(j "$q" .fingerprint)" "$(j "$(dlg 18-single-after-digit-2)" .fingerprint)"

# ---- a menu without digits above an empty box, and words that are no footer ----
# pick <footer and what follows it>: a menu under a rule, then those lines, then an empty box
pick() { box '⏺ done' '────────────────────────' '  Pick' '  ❯ Yes' '    No' "$@"; }
q=$(pick '  press y' | idle); assert_eq "an unnumbered menu with an unknown footer above an empty box is not idle" "$q" "1"
never0 "$(pick '  enter to select · esc to cancel' '   a notice' '   another notice' | idle)" "...nor one with a known footer under two notices"
q=$(printf '%s\n' '⏺ The task asks: do you want to stop?' '  Press enter to confirm it, the text says.' | idle); assert_eq "a reply that words a question, with no box on the screen, is no dialog" "$q" "1"
q=$(box '────────────────────────' '❯ explain this' '  enter to select · esc to cancel' | idle); assert_eq "an echoed line at column 0 is no dialog cursor" "$q" "0"

# ---- no box: the rule above a footer is enough, a conversation before it on the screen or not ----
plain=$(printf '%s\n' '⏺ done' '✻ Worked for 1s' '────────────────────────' ' Do you want to proceed?' ' something new' '' ' Esc to cancel')
assert_eq "a dialog with no cursor row under a conversation, known by its rule" "$(printf '%s\n' "$plain" | idle)" "3"
# a mark is one at column 0: an indented one is the dialog's own words
ind=$(box '⏺ done' '────────────────────────' '  Run this?' '    $ grep x' '    ⏺ y' '  ❯ 1. Yes' '    2. No' '  enter to confirm · esc to cancel')
assert_eq "an indented mark inside a dialog above the box does not end the walk" "$(printf '%s\n' "$ind" | idle)" "3"
assert_contains "...and its text starts at its own top" "$(j "$(printf '%s\n' "$ind" | hh_dialog_parse)" .text)" "Run this?"

# ---- one predicate: a screen is a dialog to what waits for idle exactly where it can be read ----
split=""
for f in "$F"/*.ansi; do
  q=$(idle < "$f"); hh_dialog_parse < "$f" >/dev/null; r=$?
  { [ "$q" = 3 ] && [ "$r" = 0 ]; } || { [ "$q" != 3 ] && [ "$r" = 3 ]; } || split="$split ${f##*/}:$q,$r"
done
assert_eq "over every captured screen" "$split" ""
assert_eq "the older /exit question, under a ▔ line" "$(idle_of 09-background-exit)" "3"
# ---- a reply that ends in a quoted dialog: two real screens of 2.1.357, the empty box right under it ----
for n in 32-quoted-reply-plain 33-quoted-reply-fenced; do
  assert_eq "$n is idle" "$(idle_of "$n")" "0"
  dlg "$n" >/dev/null; assert_status "...and no dialog to answer" $? 3
done
# closed <capture>: that screen with one more sentence of the reply under its last quoted footer
closed() { perl -0pe 's/\A(.*enter to select[^\n]*\n)/$1  That is all.\n/s' "$F/$1.ansi"; }
for n in 32-quoted-reply-plain 33-quoted-reply-fenced; do
  assert_eq "(the sentence is there)" "$(closed "$n" | grep -c 'That is all')" "1"
  assert_eq "$n with one closing sentence under the quoted footer is idle" "$(closed "$n" | idle)" "0"
done
q=$(box '⏺ done' '  ────────────────────────' '  A new question' '  ❯ 1. Yes' '    2. No' '  press y to choose' | idle); assert_eq "a quoted dialog with a footer we do not know, under an indented rule, is idle" "$q" "0"
q=$(box '⏺ ────────────────────────' '  A new question' '  ❯ 1. Yes' '  press y to choose' | idle); assert_eq "...and with the rule on the reply's own line" "$q" "0"
q=$( (cat "$F/33-quoted-reply-fenced.ansi" "$F/10-ask-single.ansi") | hh_dialog_parse)
assert_eq "a quoted one with a real dialog below it: the lower one is read" "$(j "$q" .fingerprint)" "$(j "$(dlg 10-ask-single)" .fingerprint)"
# the other way round: a real picker above an empty box, under a reply that ends in a quote or holds an indented rule. The walk ends
# at the picker's own rule and never goes on to the reply
RULE_LINE='^(?:\e\[[0-9;]*m)*(?:\xe2\x94\x80){4,}'
picker() { perl -ne '$s ||= /'"$RULE_LINE"'/; print if $s' "$F/18-single-after-digit-2.ansi"; }   # screen 18 from its top rule down
quoted() { perl -ne '$s ||= /Note first/; next unless $s; print; last if /enter to select/' "$F/33-quoted-reply-fenced.ansi"; }
assert_eq "(the quote is there, to its footer)" "$(quoted | grep -c 'Which colour\|enter to select')" "2"
q=$( (quoted; picker) | idle); assert_eq "a real picker under a reply that ends in a quoted dialog is a dialog" "$q" "3"
assert_eq "...and its options are the ones offered, none of the quoted" "$(j "$( (quoted; picker) | hh_dialog_parse)" '[.options[].label] | join("|")')" "$(j "$(dlg 18-single-after-digit-2)" '[.options[].label] | join("|")')"
q=$( (printf '%s\n' '⏺ done' '  ────────' '  more text'; picker) | idle); assert_eq "...and under a plain reply that holds an indented rule" "$q" "3"
never0 "$( (printf '%s\n' '⏺ done' '  some more of the reply'; picker | tail -n +2) | idle)" "a real picker whose top rule is gone, drawn right under a reply"
# what cannot be told from a drawing nobody knows stays not idle
never0 "$(box '⏺ done' '  Pick' '  ❯ 1. Yes' '  enter to select · esc to cancel' | idle)" "an indented cursor row and footer with no rule at all"
never0 "$(box '  ────────────────────────' '  Which colour?' '  ❯ 1. Blue' '  enter to select · esc to cancel' | idle)" "the same quote with the reply's start scrolled off"
never0 "$(box '⏺ done' ' ────────────────────────' ' Which colour?' ' ❯ 1. Blue' ' enter to select · esc to cancel' | idle)" "a block indented by one column, as some dialogs are"
# every real dialog with its own top rule cut off: the conversation above it must not turn it into a quote
cut_rule() { perl -e 'open my $h, "<", $ARGV[0] or die; my @l = <$h>; my ($f) = grep { $l[$_] =~ /(?:Esc|Enter) to /i } reverse 0 .. $#l; for (my $i = $f; $i >= 0; $i--) { (my $t = $l[$i]) =~ s/\e\[[0-9;]*m//g; if ($t =~ /^(?:\xe2\x94\x80|\xe2\x96\x94){4,}/) { splice @l, $i, 1; last } } print @l' "$F/$1.ansi"; }
for n in 01-trust-folder 03-bash-permission 04-write-permission 09-background-exit 10-ask-single 11-ask-two 12-two-after-digit-2 13-ask-multi 14-multi-after-digit-2 15-bash-permission 16-write-permission 17-trust 18-single-after-digit-2 21-bg-exit 22-two-after-digit-1 23-trust-down 28-ask-narrow 29-ask-wide; do
  never0 "$(cut_rule "$n" | idle)" "$n with its top rule cut off"
done

# ---- the one question status and recover ask of a pane ----
t_setup
on_pane() {  # on_pane <capture>: 0 when hh_pane_question says a dialog waits on a real pane that shows it
  local p
  p=$(hh_tmux new-session -d -x 100 -y 60 -P -F '#{pane_id}' "cat '$F/$1.ansi'; sleep 60"); sleep 0.5
  hh_pane_question "" "$p"; echo $?
  hh_tmux kill-pane -t "$p" 2>/dev/null
}
assert_eq "a pane with a picker above an empty box waits on a question" "$(on_pane 18-single-after-digit-2)" "0"
assert_eq "a pane whose reply ends in a quoted dialog does not" "$(on_pane 33-quoted-reply-fenced)" "1"

# ---- secondary text drawn DIM (Claude Code 2.1.357): footer, option digits, notes. Only the prompt box's placeholder is dropped ----
# 34 is a real capture with -e, 35 the same screen without: one dialog, one answer.
for n in 34-dim-permission 35-dim-permission-plain; do
  assert_eq "$n is a dialog to whatever waits for idle" "$(idle_of "$n")" "3"
  q=$(hh_tmux_on() { cat "$F/$n.ansi"; }; hh_pane_question "" x; echo $?)
  assert_eq "...and a question to whatever asks for one" "$q" "0"
  d=$(dlg "$n"); assert_status "...and is read" $? 0
  assert_eq "...numbered, four options" "$(j "$d" '"\(.kind) \([.options[].n] | join(","))"')" "numbered 1,2,3,4"
  assert_eq "...their labels" "$(j "$d" '[.options[].label] | join("|")')" "Yes|Yes, and always allow access to /private/tmp/hhrestart.3PDnMM/work/sample|Yes, and switch to auto mode · auto mode handles these prompts for you|No"
  assert_eq "...the wrapped line of the second" "$(j "$d" '.options[1].detail')" "from this project"
  assert_eq "...the second and third save a rule" "$(j "$d" '[.options[].saves_rule] | map(tostring) | join(",")')" "false,true,true,false"
  assert_eq "...cursor on the first, Escape offered" "$(j "$d" '"\(.cursor) \(.esc)"')" "1 true"
done

# ---- every stored screen, as stored and with every escape code taken out: the same answer ----
T_PLAIN="$T_TMP/plain"; mkdir "$T_PLAIN"
bare() { perl -pe 's/\e\][^\a\e]*(?:\a|\e\\)//g; s/\e\[[0-9;?]*[A-Za-z]//g' "$1"; }
read_n=0
for f in "$HH_REPO_ROOT"/tests/fixtures/dialogs/*.ansi "$HH_REPO_ROOT"/tests/fixtures/working/*.ansi; do
  read_n=$((read_n + 1)); n=$(basename "$f" .ansi); bare "$f" > "$T_PLAIN/$n"
  a=$(hh_dialog_parse < "$f"); ra=$?; b=$(hh_dialog_parse < "$T_PLAIN/$n"); rb=$?
  assert_eq "$n: the same dialog, or none, without its escape codes" "$rb $b" "$ra $a"
  a=$(hh_pane_clean < "$f" | hh_pane_idle_text; echo $?); b=$(hh_pane_clean < "$T_PLAIN/$n" | hh_pane_idle_text; echo $?)
  case "$n" in
    # without the codes nothing tells a placeholder from typed text: not idle then, which is the safe side
    19-idle|25-after-esc|27-status-idle|40-dim-idle) assert_eq "...its placeholder: idle as stored, not without the codes" "$a$b" "01" ;;
    # a dim prompt mark is a session at work: not idle as stored; without the codes it looks like an empty prompt
    43-dim-working|44-dim-sleep-first|11-dim-sleep) assert_eq "...its dim mark: not idle as stored" "$a$b" "10" ;;
    *) assert_eq "...the same word on idle" "$b" "$a" ;;
  esac
  a=$(hh_pane_working_seconds < "$f"; echo $?); b=$(hh_pane_working_seconds < "$T_PLAIN/$n"; echo $?)
  assert_eq "...and on the working line" "$b" "$a"
done
[ "$read_n" -ge 48 ] && ok "(stored screens read: $read_n)" || bad "only $read_n stored screens read"

# ---- every stored dialog redrawn with its secondary text dim, alone and above an empty prompt box ----
# dimmed <part> <file without codes>: that part of the screen drawn dim; all = one dim run from the first line to the last
dimmed() { P="$1" R="$HH_DIALOG_FOOTER" perl -0pe '
  my ($on, $off, $p) = ("\e[2m\e[37m", "\e[0m", $ENV{P});
  if ($p eq "footer") { s/^(.*(?:$ENV{R}).*)$/$on$1$off/gmi }
  elsif ($p eq "digits") { s/^([ \t]*(?:\xe2\x9d\xaf[ \t]*)?)(\d\.[ \t])/$1$on$2$off/gm }
  elsif ($p eq "mark") { s/^([ \t]+)(\xe2\x9d\xaf)/$1$on$2$off/gm }
  elsif ($p eq "cursor") { s/^([ \t]+\xe2\x9d\xaf)([ \t].*)$/$1$on$2$off/gm }
  elsif ($p eq "rules") { s/^([ \t]*(?:\xe2\x94\x80|\xe2\x96\x94){4}.*)$/$on$1$off/gm }
  else { $_ = "$on$_$off" }' "$2"; }
emptybox() { printf '%s\n' '──────────────────────── sample-agent ─' $'\xe2\x9d\xaf\xc2\xa0\e[2mTry "a thing"\e[0m' '────────────────────────' '  ? for shortcuts'; }
seen=0
for f in "$HH_REPO_ROOT"/tests/fixtures/dialogs/*.ansi; do
  n=$(basename "$f" .ansi); hh_dialog_parse < "$T_PLAIN/$n" >/dev/null || continue
  seen=$((seen + 1))
  # not put above a box: a screen that has one, and a picker with its cursor row at column 0 (05, an older drawing), which with a
  # box below is taken for the box itself
  boxes=alone; LC_ALL=C grep -qE $'^\xe2\x9d\xaf(\xc2\xa0[[:space:]]*$| [0-9]\\.)' "$T_PLAIN/$n" || boxes="alone boxed"
  for where in $boxes; do
    tail_of() { [ "$where" = alone ] || emptybox; }
    want=$( (cat "$T_PLAIN/$n"; tail_of) | hh_dialog_parse) || { bad "$n $where: the plain redraw is no dialog"; continue; }
    wrong=""
    dimmed all "$T_PLAIN/$n" | cmp -s - "$T_PLAIN/$n" && wrong=" nothing-redrawn"
    for part in footer digits cursor mark rules all; do
      got=$( (dimmed "$part" "$T_PLAIN/$n"; tail_of) | hh_dialog_parse)
      i=$( (dimmed "$part" "$T_PLAIN/$n"; tail_of) | hh_pane_clean | hh_pane_idle_text; echo $?)
      [ "$i" = 3 ] && [ "$got" = "$want" ] || wrong="$wrong $part(idle $i)"
    done
    assert_eq "$n $where: dim text changes nothing" "$wrong" ""
  done
done
[ "$seen" -ge 20 ] && ok "(the stored dialogs were redrawn: $seen)" || bad "only $seen stored dialogs redrawn"

# rule rows drawn dim on any stored screen: the box is still a box, the same word on idle and on the working line
moved=""
for f in "$T_PLAIN"/*; do
  dimmed rules "$f" > "$T_TMP/ruled"
  a="$(hh_pane_clean < "$f" | hh_pane_idle_text; echo $?) $(hh_pane_working_seconds < "$f"; echo $?)"
  b="$(hh_pane_clean < "$T_TMP/ruled" | hh_pane_idle_text; echo $?) $(hh_pane_working_seconds < "$T_TMP/ruled"; echo $?)"
  [ "$a" = "$b" ] || moved="$moved $(basename "$f")"
done
assert_eq "dim rule rows move nothing" "$moved" ""

# ---- real screens of the dark-ansi theme (Claude Code 2.1.357), which draws secondary text dim ----
for n in 36-dim-write-permission 37-dim-ask-single 38-dim-ask-two 39-dim-ask-multi; do
  assert_eq "$n is a dialog" "$(idle_of "$n")" "3"
  d=$(dlg "$n"); assert_status "...and is read" $? 0
  assert_eq "...numbered, cursor on the first, Escape offered" "$(j "$d" '"\(.kind) \(.cursor) \(.esc)"')" "numbered 1 true"
done
assert_eq "the write permission: switching to accept edits saves a rule" "$(j "$(dlg 36-dim-write-permission)" '[.options[].saves_rule] | map(tostring) | join(",")')" "false,true,false"
assert_eq "one question: its choices" "$(j "$(dlg 37-dim-ask-single)" '[.options[] | select(.offered) | .label] | join("|")')" "Small|Large"
assert_eq "a multi-select says so" "$(j "$(dlg 39-dim-ask-multi)" .multi)" "true"
assert_eq "an idle prompt with its dim placeholder" "$(idle_of 40-dim-idle)" "0"
assert_eq "half-typed text is text" "$(idle_of 41-dim-typed) $(hh_pane_prompt_text < "$F/41-dim-typed.ansi")" "1 halftypedtext"
for n in 42-dim-clear-typed 45-dark-clear-typed; do
  assert_eq "$n: /clear stands in the box" "$(idle_of "$n") $(hh_pane_prompt_text < "$F/$n.ansi")" "1 /clear"
done
for n in 43-dim-working 44-dim-sleep-first; do
  assert_eq "$n: at work, its mark dim: not idle, nothing typed in it" "$(idle_of "$n") [$(hh_pane_prompt_text < "$F/$n.ansi")]" "1 []"
done

# ---- tmux writes a link as an escape code that is no style: its text, and the line break after it, stay ----
lost=""
for f in "$HH_REPO_ROOT"/tests/fixtures/dialogs/*.ansi "$HH_REPO_ROOT"/tests/fixtures/working/*.ansi; do
  [ "$(hh_pane_clean < "$f" | wc -l)" -eq "$(wc -l < "$f")" ] || lost="$lost $(basename "$f")"
done
assert_eq "every stored screen keeps its number of lines" "$lost" ""
link=$'\e[34m\e]8;;http://x.example\e\\docs\e[39m\e]8;;\e\\'
rule='────────────────────────'; empty=$'\xe2\x9d\xaf\xc2\xa0'
q=$(printf '%s\n' '⏺ done' "see $link" "$rule" ' Pick one' '  ❯ 1. Yes' '    2. No' '  enter to select · esc to cancel' "$rule" "$empty" "$rule" | hh_pane_clean | hh_pane_idle_text; echo $?)
assert_eq "a row ending in a link above a dialog above an empty box: still a dialog" "$q" "3"
q=$(printf '%s\n' '✳ Effecting… (6s · thinking)' "  ⎿  Tip: see $link" "$rule" "$empty" "$rule" | hh_pane_working_seconds)
assert_eq "a Tip row ending in a link above the box: the working line is read" "$q" "6"

# ---- the placeholder is still dropped, where it stands ----
rule='────────────────────────'
ph() { printf '%s\n' '⏺ done' "$rule" "$@" "$rule" '  ? for shortcuts'; }
two=$(ph $'\xe2\x9d\xaf\xc2\xa0\e[2mTry "a long suggestion that' $'  goes on"\e[0m')
assert_eq "a dim placeholder over two lines: idle" "$(printf '%s\n' "$two" | hh_pane_clean | hh_pane_idle_text; echo $?)" "0"
assert_eq "...and nothing in the box" "$(printf '%s\n' "$two" | hh_pane_prompt_text)" ""
assert_eq "a dim completion after typed text is not typed text" "$(ph $'\xe2\x9d\xaf\xc2\xa0/ex\e[2mit\e[0m' | hh_pane_prompt_text)" "/ex"
mark=$'\e[2m\e[37m\xe2\x9d\xaf\e[0m\xc2\xa0'
q=$(ph "$mark"'do this'); assert_eq "text typed after a dim mark is read" "$(printf '%s\n' "$q" | hh_pane_prompt_text) $(printf '%s\n' "$q" | hh_pane_clean | hh_pane_idle_text; echo $?)" "dothis 1"
q=$(ph "$mark"); assert_eq "an empty prompt under a dim mark is not idle" "$(printf '%s\n' "$q" | hh_pane_clean | hh_pane_idle_text; echo $?)" "1"
q=$(printf '%s\n' '⏺ done' "$rule" $'\xe2\x9d\xaf\xc2\xa0' "$rule"; printf '  \e[2mrow%s\e[0m\n' 1 2 3 4 5); assert_eq "five dim status rows under an empty box: idle" "$(printf '%s\n' "$q" | hh_pane_clean | hh_pane_idle_text; echo $?)" "0"
for c in '38;2;1;2;3' '48;2;1;2;3' '38;5;2' '48;5;2'; do
  q=$(ph $'\xe2\x9d\xaf\xc2\xa0\e['"$c"$'mtyped\e[0m')
  assert_eq "text typed in colour $c is text" "$(printf '%s\n' "$q" | hh_pane_prompt_text) $(printf '%s\n' "$q" | hh_pane_clean | hh_pane_idle_text; echo $?)" "typed 1"
done
# made screens: a dialog whose every faint part is dim, above an empty box, and above a box whose mark is dim too
dlgrows=('⏺ done' "$rule" ' Pick one' $' \e[2m\xe2\x9d\xaf\e[0m \e[2m1. \e[0mYes' $'   \e[2m2. \e[0mNo' $' \e[2menter to select · esc to cancel\e[0m')
q=$(printf '%s\n' "${dlgrows[@]}" "$rule" $'\xe2\x9d\xaf\xc2\xa0' "$rule" | hh_pane_clean | hh_pane_idle_text; echo $?)
assert_eq "cursor mark, digits and footer dim above an empty box: a dialog" "$q" "3"
q=$(printf '%s\n' "${dlgrows[@]}" "$rule" "$mark" "$rule" | hh_pane_clean | hh_pane_idle_text; echo $?)
case "$q" in 1|3) ok "...above a box whose mark is dim: never idle" ;; *) bad "...above a box whose mark is dim: reads $q" ;; esac
q=$(printf '%s\n' '⏺ done' $'\e[2m'"$rule" ' Pick one' ' ❯ 1. Yes' '   2. No' $' zz · esc to frobnicate\e[0m' "$rule" $'\xe2\x9d\xaf\xc2\xa0' "$rule" | hh_pane_clean | hh_pane_idle_text; echo $?)
case "$q" in 1|3) ok "one dim run with an unknown footer above an empty box: never idle" ;; *) bad "one dim run, unknown footer: reads $q" ;; esac
q=$(printf '%s\n' '⏺ done' "$rule" ' Pick one' "$rule" $'\xe2\x9d\xaf \e[2m1. Yes' $'  2. No\e[0m' $'\e[2menter to select · esc to cancel\e[0m' "$rule" | hh_pane_clean | hh_pane_idle_text; echo $?)
assert_eq "a cursor row at column 0 with a dim digit, between two rules: a dialog, not a prompt" "$q" "3"

assert_eq "a dim completion that begins with the mark is not typed text either" "$(ph $'\xe2\x9d\xaf\xc2\xa0cat x \e[2m> y\e[0m' | hh_pane_prompt_text)" "catx"
assert_eq "a true-colour code holds no dim" "$(printf '\e[38;2;1;2;3mkept\e[0m\n' | hh_pane_clean)" "kept"

t_done

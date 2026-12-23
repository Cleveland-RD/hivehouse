#!/usr/bin/env bash
# The hub's handoff: what the template asks to be kept, and the freshness check. After a /clear `hh-hub self` says when the handoff
# is older than the last message of the owner or of another session in the conversation before this one, and when it cannot tell.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
H="$T_TMP/work"; mkdir -p "$H/$T_HUB/memory" "$T_TMP/cl" "$CLAUDE_CONFIG_DIR/projects/p" "$CLAUDE_CONFIG_DIR/sessions"; H=$(cd "$H" && pwd -P)
HJ="$H/$T_HUB/hub.json"; HF="$H/$T_HUB/memory/hub-handoff.md"
echo '{"projects":[]}' > "$H/$T_HUB/projects.json"
export H T_TMP

# One run of the hub's Claude: a bash script named claude that does the steps it is given, in one process. rec <id>: Claude Code's
# record of its conversation; clear <id>: a /clear, as the record and the SessionStart hook see it; me: hh-hub self, whose output
# the case reads.
cat > "$T_TMP/cl/claude" <<'CL'
#!/usr/bin/env bash
cd "$H" || exit 9
R="$CLAUDE_CONFIG_DIR/sessions/$$.json"
rec() { jq -nc --argjson p "$$" --arg s "$1" '{pid:$p, sessionId:$s, name:"hub"}' > "$R"; }
clear() { rec "$1"; jq -nc --arg c "$H" --arg s "$1" '{cwd:$c, session_id:$s, source:"clear", hook_event_name:"SessionStart"}' | hh-session-hook >/dev/null 2>&1; }
me() { hh-hub self --name hub "$@" > "$T_TMP/self.out" 2> "$T_TMP/self.err"; }
eval "$1"
rm -f "$R"
CL
run() { rm -f "$T_TMP/self.out" "$T_TMP/self.err"; bash "$T_TMP/cl/claude" "$1"; }
said() { grep -E -o 'handoff: (STALE|unknown): .*' "$T_TMP/self.err" 2>/dev/null; }   # what self said of the handoff, on stderr like its other notes
lacks() { case "$2" in *"$3"*) bad "$1: it holds [$3]" ;; *) ok "$1" ;; esac; }
tr_of() { printf '%s\n' "$CLAUDE_CONFIG_DIR/projects/p/$1.jsonl"; }
# entries as Claude Code writes them: who wrote a message is in origin.kind, and the time has milliseconds
ms() { case "$1" in *.*) printf '%s' "$1" ;; *) printf '%s.245Z' "${1%Z}" ;; esac; }
typed() { jq -nc --arg t "$(ms "$1")" --arg w "$2" '{type:"user", timestamp:$t, origin:{kind:"human"}, message:{role:"user", content:$w}}'; }
peer() { jq -nc --arg t "$(ms "$1")" --arg w "$2" '{type:"user", isMeta:true, timestamp:$t, origin:{kind:"peer", from:"uds:/x.sock"}, message:{role:"user", content:$w}}'; }
queued() { jq -nc --arg t "$(ms "$1")" --arg k "$2" --arg w "$3" '{type:"attachment", timestamp:$t, attachment:{type:"queued_command", origin:{kind:$k}, prompt:$w}}'; }
others() {  # what is nobody's message: a background task's note, a tool result, a command's caveat, the session's own words
  jq -nc --arg t "$(ms "$1")" '{type:"user", timestamp:$t, origin:{kind:"task-notification"}, message:{content:"done"}},
    {type:"attachment", timestamp:$t, attachment:{type:"queued_command", origin:{kind:"task-notification"}, prompt:"done"}},
    {type:"user", timestamp:$t, message:{content:[{type:"tool_result", tool_use_id:"a", content:"ok"}]}},
    {type:"user", isMeta:true, timestamp:$t, message:{content:"<local-command-caveat>x</local-command-caveat>"}},
    {type:"assistant", timestamp:$t, message:{content:[{type:"text", text:"noted"}]}}'
}
# written <YYYYMMDDhhmm>: the hub wrote its handoff then (UTC): filled in, no longer the template
written() { printf '# Hub handoff\n\n## START HERE\nfilled in\n' > "$HF"; TZ=UTC touch -t "$1" "$HF"; }
# a typed slash command, as Claude Code records it
cmd() { typed "$1" "$(printf '<command-message>%s</command-message>\n<command-name>/%s</command-name>\n<command-args>%s</command-args>' "$2" "$2" "$3")"; }
AT9=202612010900; AT10=202612011000; AT11=202612011100
NINE=2026-12-01T09:00:00Z; TEN=2026-12-01T10:00:00Z; ELEVEN=2026-12-01T11:00:00Z; NOON=2026-12-01T12:00:00Z
start() { rm -f "$HJ"; }   # a hub with no session before this one
CLEARED='rec s1; me; clear s2; me'
after_clear() { start; run "$CLEARED"; }   # after_clear: s1 is the conversation before, s2 this one

# ---- the first hub ever: nothing to compare ----
start; run 'rec s1; me'
assert_eq "no conversation before and no handoff file: nothing said" "$(said)" ""
assert_eq "...self's stdout is the name alone" "$(cat "$T_TMP/self.out")" "hub"
[ -f "$HF" ] && ok "...and the handoff is made from the template" || bad "no handoff was written"

# ---- after a /clear ----
typed $TEN "owner words one" > "$(tr_of s1)"; written $AT11; after_clear
assert_eq "the handoff written after the last message: nothing said" "$(said)" ""
assert_eq "...the hub's record names the conversation before this one" "$(jq -r '.prior_session_id // empty' "$HJ")" "s1"
written $AT9; after_clear; out=$(said)
assert_contains "an owner message newer than the handoff: stale" "$out" "handoff: STALE: "
assert_contains "...with the message's time" "$out" "$TEN"
assert_contains "...and the handoff's" "$out" "$NINE"
assert_contains "...and where those messages are" "$out" "$(tr_of s1)"
for w in "tell the owner" "read that session's last messages" "act on nothing old"; do assert_contains "...and what to do: $w" "$out" "$w"; done
assert_contains "...naming the command that reads them" "$out" "hh-hub heard"
lacks "...never the words themselves" "$(cat "$T_TMP/self.err" "$T_TMP/self.out")" "owner words one"
assert_eq "...one line" "$(said | grep -c .)" "1"
case "$out" in *"act on nothing old") ok "...ending with what to do" ;; *) bad "...ending with what to do: [$out]" ;; esac
assert_eq "...and stdout stays the name alone" "$(cat "$T_TMP/self.out")" "hub"
typed 2026-12-01T10:00:00.900Z "owner words one" > "$(tr_of s1)"; written $AT10; after_clear
assert_eq "a message in the same second as the handoff: not older, nothing said" "$(said)" ""
written $AT9; after_clear
run 'rec s2; me'
assert_contains "a second self in the same conversation still compares with the one before" "$(said)" "$TEN"
touch "$HF"; run 'rec s2; me'
assert_eq "...and says nothing once the handoff is written again" "$(said)" ""
written $AT9; run 'rec s2; me --window 123456'
assert_contains "...the record of the one before survives a self that changes the window" "$(said)" "$TEN"
typed $NOON two > "$(tr_of s2)"; written $AT11; run 'rec s1; me; clear s2; me; clear s3; me; me'
assert_eq "two clears in a row move it on by one, and a repeated self leaves it" "$(jq -r '.prior_session_id // empty' "$HJ")" "s2"
assert_contains "...the newer conversation is the one compared" "$(said)" "$NOON"

{ typed $TEN one; peer $NOON "a lead's report"; } > "$(tr_of s1)"; written $AT11; after_clear
assert_contains "a newer message of another session counts" "$(said)" "$NOON"
{ typed $TEN one; queued $NOON human two; } > "$(tr_of s1)"; after_clear
assert_contains "an owner message taken in mid-turn counts" "$(said)" "$NOON"
{ typed $TEN one; queued $NOON peer two; } > "$(tr_of s1)"; after_clear
assert_contains "...and another session's" "$(said)" "$NOON"
{ typed $TEN one; jq -nc --arg t "$(ms $NOON)" '{type:"attachment", timestamp:$t, attachment:{type:"queued_command", prompt:"two"}}'; } > "$(tr_of s1)"; after_clear
assert_contains "a queued message with no origin is the owner's" "$(said)" "$NOON"
{ typed $TEN one; others $NOON; cmd $NOON clear "" | jq -c 'del(.origin)'; } > "$(tr_of s1)"; after_clear
assert_eq "task notes, tool results, command notes and the session's own words are nobody's message" "$(said)" ""
# a message with a picture is a list of blocks, not a string
blocks='[{"type":"text","text":"see this"},{"type":"image","source":{"type":"base64","media_type":"image/png","data":"AA=="}}]'
{ typed $TEN one; typed $NOON x | jq -c --argjson b "$blocks" '.message.content = $b'; } > "$(tr_of s1)"; after_clear
assert_contains "an owner message of text and a picture counts" "$(said)" "$NOON"
{ typed $TEN one; queued $NOON human x | jq -c --argjson b "$blocks" '.attachment.prompt = $b'; } > "$(tr_of s1)"; after_clear
assert_contains "...and one taken in mid-turn" "$(said)" "$NOON"

# the case the check is for: the handoff is saved, then a lead writes, then the /clear
typed $TEN one > "$(tr_of s1)"; written $AT11; peer $NOON "after the save" >> "$(tr_of s1)"; after_clear
assert_contains "saved, then another session's message, then the clear: stale" "$(said)" "handoff: STALE: "

# ---- the hub's own start is nobody's message ----
PICK=$(HH_PROJECT="$H" hub_pickup_line "$H" hub)
case "$PICK" in "/$T_PLUGIN:hub "?*) ok "the pickup line these cases use is the hub's command with words" ;; *) bad "no pickup line: [$PICK]" ;; esac
own() { { typed $TEN one; "$@"; } > "$(tr_of s1)"; after_clear; }
own cmd $NOON "$T_PLUGIN:hub" "${PICK#* }"; assert_eq "the pickup line typed after a rotation does not count" "$(said)" ""
own cmd $NOON "$T_PLUGIN:hub" ""; assert_eq "...nor the bare command hh-hub start launches with" "$(said)" ""
own queued $NOON human "$PICK"; assert_eq "...nor the pickup line taken in mid-turn" "$(said)" ""
own cmd $NOON "$T_PLUGIN:hub" "status of the app"; assert_contains "the owner's words after the hub command count" "$(said)" "$NOON"
CU="$H/$T_STATE/$T_CUSTOM/rules"; mkdir -p "$CU"; chmod 755 "$H/$T_STATE" "$H/$T_STATE/$T_CUSTOM" "$CU"
printf '/{plugin}:hub status: then read {handoff}\n' > "$CU/hub-pickup.md"; chmod 644 "$CU/hub-pickup.md"
own cmd $NOON "$T_PLUGIN:hub" "status of the app"; assert_contains "a custom line that is a command does not swallow the owner's words that begin alike" "$(said)" "$NOON"
own cmd $NOON "$T_PLUGIN:hub" "status: then read $HF"; assert_eq "...while that line itself does not count" "$(said)" ""
rm -f "$CU/hub-pickup.md"
own cmd $NOON "goal" "ship it"; assert_contains "...and another slash command" "$(said)" "$NOON"
CU="$H/$T_STATE/$T_CUSTOM/rules"; mkdir -p "$CU"; chmod 755 "$H/$T_STATE" "$H/$T_STATE/$T_CUSTOM" "$CU"
printf 'Hub {name}, carry on from {handoff}\n' > "$CU/hub-pickup.md"; chmod 644 "$CU/hub-pickup.md"
own typed $NOON "Hub hub, carry on from $HF"; assert_eq "a custom pickup line, plain text, does not count" "$(said)" ""
rm -f "$CU/hub-pickup.md"
# the quiet rotation: the conversation between two clears holds only its pickup line, typed after the handoff
typed $TEN one > "$(tr_of s1)"; cmd $NOON "$T_PLUGIN:hub" "${PICK#* }" > "$(tr_of s2)"; written $AT11; start; run 'rec s1; me; clear s2; me; clear s3; me'
assert_contains "a conversation with only the pickup line holds no message: unknown, not stale" "$(said)" "handoff: unknown: "

# ---- unknown is said, never taken for fresh ----
written $AT11
rm -f "$(tr_of s1)"; after_clear
assert_contains "no transcript of the conversation before: unknown" "$(said)" "handoff: unknown: "
others $NOON > "$(tr_of s1)"; after_clear
assert_contains "a transcript with no such message: unknown" "$(said)" "handoff: unknown: "
printf 'not json\n' > "$(tr_of s1)"; after_clear
assert_contains "a transcript that cannot be read: unknown" "$(said)" "handoff: unknown: "
start; run 'rec s2; me'
assert_contains "a handoff and no record of a conversation before (a record from before this field): unknown" "$(said)" "handoff: unknown: "
typed $TEN one > "$(tr_of s1)"; rm -f "$HF"; after_clear
assert_contains "no handoff was written before the clear: said, though self has just copied the template" "$(said)" "handoff: unknown: no handoff was written"
run 'rec s2; me'
assert_contains "...and the next self says it again: the unfilled template is no handoff" "$(said)" "handoff: unknown: no handoff was written"
start; run 'rec s2; me'
assert_eq "the unfilled template and no conversation before: nothing to say" "$(said)" ""

# the very first conversation knows there was none before it: its own handoff is no cause for a warning
typed $NOON one > "$(tr_of s1)"; start; rm -f "$HF"; run 'rec s1; me'; written $AT9; run 'rec s1; me'
assert_eq "the first conversation writes its handoff and runs self again: nothing said" "$(said)" ""
CU="$H/$T_STATE/$T_CUSTOM/rules"; mkdir -p "$CU"; chmod 755 "$H/$T_STATE" "$H/$T_STATE/$T_CUSTOM" "$CU"
printf '# my hub handoff\n\n## START HERE\nto fill\n' > "$CU/hub-handoff.md"; chmod 644 "$CU/hub-handoff.md"
rm -f "$HF"; after_clear
assert_contains "an unfilled custom template is no handoff either" "$(said)" "handoff: unknown: no handoff was written"
rm -f "$CU/hub-handoff.md"

# ---- a restart with a new conversation: self records the one before ----
typed $NOON one > "$(tr_of s1)"; written $AT11; start; run 'rec s1; me'
run 'rec s3; me'
assert_eq "a new conversation without the hook: the recorded one is the one before" "$(jq -r '.prior_session_id // empty' "$HJ")" "s1"
assert_contains "...and it is compared" "$(said)" "$NOON"

# ---- hh-hub heard: the last messages of the conversation before ----
skill=$(cat "$HH_REPO_ROOT/skills/hub/SKILL.md")
heard() { (cd "$H" && hh-hub heard 2>&1); }
blocks='[{"type":"text","text":"see this"},{"type":"image","source":{"type":"base64","media_type":"image/png","data":"AA=="}}]'
{ typed $TEN "owner words one"; others $TEN; peer $NOON "a lead's report"; queued $NOON human "$(printf 'two\nlines')"
  typed $NOON x | jq -c --argjson b "$blocks" '.message.content = $b'
  peer $NOON "Another session sent a message: <wrapper> in /x/y" | jq -c '.origin.body = "the sender own words"'
  cmd $NOON "$T_PLUGIN:hub" "${PICK#* }"; } > "$(tr_of s1)"
after_clear; got=$(heard); assert_status "heard" $? 0
assert_contains "...it prints the owner's words" "$got" "owner: owner words one"
assert_contains "...another session's" "$got" "session: a lead's report"
assert_contains "...a queued message on one line" "$got" "two lines"
assert_contains "...the words of a message with a picture" "$got" "see this"
assert_contains "...a sender's own words where the entry has them" "$got" "the sender own words"
lacks "...not the wrapper around them" "$got" "wrapper"
lacks "...no task note" "$got" "done"
lacks "...not the pickup line" "$got" "START HERE"
assert_contains "...each with its time" "$got" "$TEN"
# the owner's last 4 are kept apart from the other sessions' last 8, so that a busy team cannot push the owner's words out
{ for i in $(seq -w 1 30); do typed "2026-12-01T10:00:${i}Z" "own-$i"; done; for i in $(seq -w 1 30); do peer "2026-12-01T10:01:${i}Z" "lead-$i"; done; } > "$(tr_of s1)"
got=$(heard)
assert_contains "...the owner's newest is there" "$got" "own-30"
assert_contains "...and the fourth newest" "$got" "own-27"
lacks "...not the fifth" "$got" "own-26"
assert_contains "...the other sessions' newest" "$got" "lead-30"
assert_contains "...and their eighth newest" "$got" "lead-23"
lacks "...not the ninth" "$got" "lead-22"
assert_eq "...12 lines" "$(printf '%s\n' "$got" | grep -c '')" "12"
{ typed $TEN "the one owner message"; for i in $(seq -w 1 20); do peer "2026-12-01T11:00:${i}Z" "lead-$i"; done; } > "$(tr_of s1)"
got=$(heard)
assert_contains "an owner message followed by 20 of others is still printed, first in time" "$(printf '%s\n' "$got" | head -1)" "owner: the one owner message"
# a cut message says so, with its whole length
long() { local t; t=$(printf '%*s' "$1" ''); printf '%s' "${t// /x}"; }
{ typed $TEN "$(long 5000)"; typed $ELEVEN "$(long 3997)END"; peer $NOON "$(long 1500)"; peer $NOON "short one"; } > "$(tr_of s1)"
got=$(heard)
assert_contains "a long owner message is marked as cut" "$got" "[cut, 5000 characters]"
assert_contains "...and another session's" "$got" "[cut, 1500 characters]"
assert_contains "the owner's words are whole up to 4000 characters" "$got" "xxxEND"
assert_eq "...and nothing else is marked" "$(printf '%s\n' "$got" | grep -c 'cut, ')" "2"
assert_eq "...a session's message keeps 1000 characters" "$(printf '%s\n' "$got" | grep 'cut, 1500' | sed 's/.*session: //; s/\.\.\. \[cut.*//' | tr -d '\n' | wc -c | tr -d ' ')" "1000"
rm -f "$(tr_of s1)"; heard >/dev/null; assert_status "no transcript of the session before is said" $? 2
start; run 'rec s2; me'; heard >/dev/null; assert_status "no session before is said" $? 2
heard_hook=$(jq -nc --arg d "$H" '{tool_name:"Bash",cwd:$d,tool_input:{command:"hh-hub heard"}}')
printf '%s' "$heard_hook" | HH_AWAY_BYPASS=1 HH_PROJECT="$H" HH_AWAY_HUB="$H" HH_AWAY_MCP_ALLOW= "$HH_REPO_ROOT/bin/hh-away-hook" >/dev/null 2>&1
assert_status "the away hook lets the hub run it" $? 0
assert_contains "the skill names the command" "$skill" "hh-hub heard"
for w in "last 4" "last 8" "4000" "1000" "[cut"; do assert_contains "...and what it prints and cuts: $w" "$skill" "$w"; done

# ---- the first start after an update: a record an older version wrote has no field for the conversation before ----
note() { grep -F 'handoff: not checked' "$T_TMP/self.err" 2>/dev/null; }
older() { typed $NOON one > "$(tr_of s1)"; written $AT9; start; run 'rec s1; me'; jq "del(.prior_session_id)${1:-}" "$HJ" > "$HJ.n" && mv "$HJ.n" "$HJ"; }
for how in "" " | del(.session_id)"; do
  older "$how"; run 'rec s1; me'
  case "$how" in "") of="of this conversation" ;; *) of="with no session id" ;; esac
  assert_contains "a record from an older version, $of: said plainly" "$(note)" "older version"
  assert_eq "...in one line" "$(note | grep -c .)" "1"
  assert_eq "...not as stale or unknown" "$(said)" ""
  lacks "...without telling the hub to act on nothing" "$(cat "$T_TMP/self.err")" "act on nothing"
  lacks "...and without sending it to heard" "$(cat "$T_TMP/self.err")" "heard"
  assert_eq "...stdout stays the name alone" "$(cat "$T_TMP/self.out")" "hub"
  run 'rec s1; me'
  assert_eq "...and it is said once" "$(note)$(said)" ""
  (cd "$H" && hh-hub heard >/dev/null 2>&1); assert_status "...heard still says there is no session before" $? 2
done
older; run 'rec s1; me; clear s2; me'
assert_contains "...and from the next /clear the check works" "$(said)" "handoff: STALE: "
older; run 'rec s3; me'
assert_contains "an older record of another conversation is compared, as any" "$(said)" "handoff: STALE: "
assert_eq "...with no word of an older version" "$(note)" ""

written $AT9; start; run 'rec s1; me'
assert_contains "a handoff and no hub.json: unknown" "$(said)" "handoff: unknown: "
run 'rec s1; me'
lacks "...and the next self does not blame an older version for the record it wrote itself" "$(cat "$T_TMP/self.err")" "older version"

# ---- the owner's answer to the hub's own question ----
# as Claude Code records it: a tool result with no origin, the questions and the answers beside it
answer() {  # answer <time> <answers as JSON> [<jq filter>]
  jq -nc --arg t "$(ms "$1")" --argjson a "$2" '{type:"user", isSidechain:false, timestamp:$t,
    message:{role:"user", content:[{type:"tool_result", tool_use_id:"q1", content:"Your questions have been answered"}]},
    toolUseResult:{questions:($a | keys_unsorted | map({question:., header:"h", options:[], multiSelect:false})), answers:$a}}' | jq -c "${3:-.}"; }
{ typed $TEN one; answer $NOON '{"Ship it today?":"not before the review"}'; } > "$(tr_of s1)"; written $AT11; after_clear
assert_contains "an answer newer than the handoff: stale" "$(said)" "handoff: STALE: "
assert_contains "...with the answer's time" "$(said)" "$NOON"
lacks "...never the words themselves" "$(cat "$T_TMP/self.err")" "not before the review"
got=$(heard)
line=$(printf '%s\n' "$got" | grep -F "not before the review")
assert_contains "heard prints it as the owner's" "$line" " owner: "
assert_contains "...the question with the answer, on one line" "$line" "Ship it today?"
{ typed $TEN one; answer $NOON '{"Which first?":"the fix","And then?":"the docs"}'; } > "$(tr_of s1)"; after_clear
line=$(heard | grep -F "the fix")
for w in "Which first?" "And then?" "the docs"; do assert_contains "two questions of one picker: $w" "$line" "$w"; done
{ typed $TEN one; answer $NOON '{}'; answer $NOON '{"Q?":"a"}' '.isSidechain = true'; answer $NOON '{"Q?":"a"}' 'del(.toolUseResult.questions)'; } > "$(tr_of s1)"; after_clear
assert_eq "no answer, a subagent's, or a result that is no picker's: nobody's message" "$(said)" ""
{ typed $TEN one; answer $NOON '{"Which ones?":["the fix","the docs"]}'; } > "$(tr_of s1)"; after_clear
assert_contains "a multi-select answer is a list: stale as any" "$(said)" "handoff: STALE: "
line=$(heard | grep -F "Which ones?")
for w in "the fix" "the docs"; do assert_contains "...and heard shows both choices with the question: $w" "$line" "$w"; done
# most tool results are a string or a list, and none of them may make the transcript unreadable
result() { jq -nc --arg t "$(ms "$1")" --argjson r "$2" '{type:"user", isSidechain:false, timestamp:$t, message:{role:"user", content:[{type:"tool_result", tool_use_id:"b", content:"x"}]}, toolUseResult:$r}'; }
{ typed $NOON "owner words one"; result $NOON '"Error: it failed"'; result $NOON '[{"type":"text","text":"ok"}]'; } > "$(tr_of s1)"; after_clear
assert_contains "tool results that are a string or a list leave the transcript readable" "$(said)" "handoff: STALE: "
assert_contains "...and heard still prints the owner's words" "$(heard)" "owner words one"
{ for i in 1 2 3 4; do typed "2026-12-01T09:00:0${i}Z" "own-$i"; done; answer $NOON '{"Q?":"the newest"}'; } > "$(tr_of s1)"; after_clear; got=$(heard)
assert_contains "an answer is one of the owner's last 4" "$got" "the newest"
lacks "...so the oldest of five goes" "$got" "own-1"

# ---- the words: the template, the skill, the pickup line, the docs ----
tpl=$(cat "$HH_REPO_ROOT/rules/hub-handoff.md")
for w in "last 3 to 5 messages" "word for word" "open question" "Rules the next session must follow" "Promises" "60 lines" "never append" "never leave"; do
  assert_contains "the template: $w" "$tpl" "$w"
done
n=$(printf '%s\n' "$tpl" | awk '/^## START HERE/{p=1} /^## Log/{p=0} p' | grep -c '')
[ "$n" -gt 1 ] && [ "$n" -le 60 ] && ok "the template's own START HERE block is within the limit" || bad "START HERE is $n lines"
for w in "handoff: STALE" "handoff: unknown" "act on nothing" "60 lines" "never append"; do assert_contains "the skill: $w" "$skill" "$w"; done
pick=$(cat "$HH_REPO_ROOT/rules/hub-pickup.md")
assert_contains "the pickup line says what to do with a stale or unknown handoff" "$pick" "stale or unknown"
assert_eq "...and stays one line" "$(printf '%s\n' "$pick" | grep -c '')" "1"
assert_contains "docs: an update rewrites no handoff that exists" "$(cat "$HH_REPO_ROOT/docs/hub.md")" "not rewritten by an update"

t_done

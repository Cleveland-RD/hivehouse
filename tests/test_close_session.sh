#!/usr/bin/env bash
# Closing an orchestrator's session, hh-self-close and hh-hub close: what is typed, and how it ends. Both return at once, and a detached
# copy types /exit once into the recorded pane when it is idle, then sees the Claude process end.
. "$(dirname "$0")/close_lib.sh"

for FORM in self hub; do
  echo "-- $FORM: it closes"
  reset exits; p=$(cpid)
  t0=$(date +%s); close; assert_status "$FORM: nothing is owed: accepted" $? 0
  [ $(($(date +%s) - t0)) -le 2 ] && ok "...returns at once" || bad "the call waited for the close"
  finished
  assert_eq "...typed /exit and nothing else" "$(typed)" "/exit"
  ps -p "$p" >/dev/null 2>&1 && bad "the Claude process still runs" || ok "...the Claude process ended"
  assert_contains "...and it is logged" "$(log)" "closed orchestrator"
  [ -n "$(pane_of o)" ] && ok "...the pane and the shell under it stay" || bad "the pane is gone"

  echo "-- $FORM: a caller that reads through a pipe is not held by the detached copy"
  reset gated-exits; t0=$(date +%s); x=$(${FORM}_close); t1=$(($(date +%s) - t0))
  [ "$t1" -le 3 ] && ok "$FORM: returns at once through a pipe" || bad "a pipe held the caller ${t1}s"
  : > "$FLAG"; CRC=0; finished
  [ ! -e "$ST/team/orchestrator/rotate.lock" ] && ok "...and its lock is gone at the end" || bad "the lock is left"

  echo "-- $FORM: the orchestrator is its pane's own process, on a tmux server of its own"
  reset exits own "$T_TMP/other.sock"; p=$(cpid)
  close; assert_status "$FORM: accepted" $? 0
  finished
  assert_eq "...typed into the recorded server's pane" "$(typed)" "/exit"
  assert_contains "...and logged as closed, though the pane went with the process" "$(log)" "closed orchestrator"
  ps -p "$p" >/dev/null 2>&1 && bad "the Claude process still runs" || ok "...the Claude process ended"
  tmux -S "$T_TMP/other.sock" kill-server 2>/dev/null

  echo "-- $FORM: the session does not end on /exit"
  reset stays; MAX=4 close; assert_status "$FORM: accepted" $? 0
  finished
  MAX=4 close; assert_status "$FORM: after a failed close another is accepted: the first let go of its lock" $? 0
  finished 2; reset stays; MAX=4 close; finished
  assert_contains "...logged as failed" "$(log)" "FAILED orchestrator"
  assert_contains "...saying the process did not end" "$(log)" "did not end"
  case "$(log)" in *" closed orchestrator"*) bad "it also reads as closed" ;; *) ok "...and never as closed" ;; esac
  sleep 3; assert_eq "...and /exit was typed once, never again" "$(typed)" "/exit"

  echo "-- $FORM: what changes while it waits for an idle prompt"
  reset gated-gone; close; assert_status "$FORM: accepted while busy" $? 0
  sleep 3; assert_eq "...nothing is typed while it is busy" "$(typed)" ""
  : > "$FLAG"
  stopped "the Claude in the pane ended just before the keys, its prompt still on screen" "not the one recorded"
  reset gated-exits; close; sleep 2
  edit "(.agents[] | select(.name == \"orchestrator\") | .socket) = \"$T_TMP/nowhere.sock\""; : > "$FLAG"
  stopped "the recorded socket changed" "not the one recorded"
  reset gated-exits; close; sleep 2; member "$r" impl a stays 0; : > "$FLAG"
  stopped "an agent was started meanwhile" "impl is running"
  reset gated-exits; close; sleep 2; task proj-3 proj asked; : > "$FLAG"
  stopped "a task arrived meanwhile" "proj-3"
  reset gated-exits; close; sleep 2; record "$(cpid)" s2 proj-orchestrator; : > "$FLAG"
  stopped "the session was cleared meanwhile" "cleared"
  reset half; MAX=3 close
  finished
  assert_contains "$FORM: the owner's half-typed text is never added to" "$(log)" "FAILED orchestrator"
  assert_eq "...nothing was typed" "$(typed)" ""
  for m in dlgonkey abovekey drop; do
    reset "$m"; MAX=4 close; finished
    assert_contains "$FORM: /exit that does not reach the prompt ($m) is logged as failed" "$(log)" "FAILED orchestrator"
    assert_eq "...typed once, no Enter and nothing to clear it" "$(typed; printf '|%s' "$(wc -l < "$TYPED.orchestrator" | tr -d ' ')")" "/exit|0"
  done
  reset quits; MAX=4 close; finished
  assert_contains "$FORM: a Claude that ends while /exit is typed is logged as failed" "$(log)" "FAILED orchestrator"
  sleep 2; assert_eq "...and no Enter reaches the shell" "$(wc -l < "$TYPED.orchestrator" | tr -d ' ')" "0"
  reset working; MAX=4 close; finished
  assert_contains "$FORM: a still working line above an empty prompt is logged" "$(log)" "working line"
  assert_eq "...nothing typed" "$(typed)" ""
  reset asks; p=$(cpid); MAX=4 close; finished
  assert_contains "$FORM: a question instead of an end is logged as not closed" "$(log)" "not closed: a question is on the screen"
  sleep 3; assert_eq "...and nothing is typed after /exit" "$(typed; printf '|%s' "$(wc -l < "$TYPED.orchestrator" | tr -d ' ')")" "/exit
|1"
  ps -p "$p" >/dev/null 2>&1 && ok "...the session is left as it is" || bad "the session was ended"
  reset asksnew; MAX=4 close; finished
  assert_contains "$FORM: a question drawn above the session's named rule is logged as not closed" "$(log)" "not closed: a question is on the screen"
  reset gated-exits; close; sleep 2; record "$(cpid)" s1 proj-orchestrator shell; : > "$FLAG"
  stopped "a background command was started meanwhile" "background"
  reset busy; MAX=15 close; assert_status "$FORM: accepted while busy" $? 0
  sleep 2; hh_tmux kill-session -t =o
  stopped "the pane went during the wait" "not the one recorded"
  reset dialog; close; assert_status "$FORM: accepted with a dialog up" $? 0
  stopped "a dialog is never typed into" "dialog"
  reset above; close; assert_status "$FORM: accepted with a dialog above an empty prompt box" $? 0
  stopped "a dialog above an empty prompt box is never typed into" "dialog"
  reset busy; MAX=3 close
  stopped "a pane that never goes idle" "never went idle"
  assert_contains "...and the log says what the last look showed" "$(log)" "no empty prompt"

  echo "-- $FORM: one close at a time"
  reset gated-exits; close; assert_status "$FORM: the first" $? 0
  close; assert_status "$FORM: a second while it is pending" $? 4
  assert_contains "...saying so" "$(out)" "already"
  (cd "$r" && hh-rotate orchestrator --still 2 --settle 1 --max 3 >"$T_TMP/rot" 2>&1); assert_status "$FORM: a rotation is refused while a close is pending" $? 4
  : > "$FLAG"; CRC=0; finished; assert_eq "...and /exit is typed once" "$(exits)" "1"
done

t_done

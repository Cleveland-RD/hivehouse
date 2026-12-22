#!/usr/bin/env bash
# No test reaches a tmux server but the run's own: tests/bin/tmux stands in front of the real tmux, works out which socket a
# call would use (-S, -L, $TMUX, or the default under $TMUX_TMPDIR) and refuses one outside the run folder, and t_setup
# proves that guard is in front before a test goes on. Every call here ends in a fake tmux that only records it: the fake
# stands behind tests/bin on PATH and in T_REAL_TMUX, and a recorded call proves it before any case aims outside the run
# folder. Those cases only list sessions, so that a guard with a hole in it, or one broken on purpose, can harm no server.
# The guard cannot see a call that does not go through it: a pane's shell that rebuilds PATH, or a tool that puts another
# folder before tests/bin (hh-remote-sync's start-agent puts the Homebrew folder first). HH_TMUX_SOCKET and TMUX_TMPDIR,
# both inside the run folder, are all that hold those.
# A refused call fails the test file however that file ends (lib.sh's t_exit; the last cases here), and also in a file that
# never calls t_setup, where there is no run folder: every call is refused there, noted in T_STRAY and reported.
. "$(dirname "$0")/lib.sh"
# A short scratch folder of this test's own holds its TMPDIR: t_setup sweeps stopped runs with the fake tmux, which would
# delete another run's folder and leave its server running. TMPDIR is a folder inside the scratch folder and is put back
# before the delete, so what is deleted is never the temporary folder in use.
START_TMPDIR=${TMPDIR-}
TMP_ROOT=$(cd /tmp && pwd -P)
FAKE=$(mktemp -d /tmp/hmfake.XXXXXX) && FAKE=$(cd "$FAKE" && pwd -P) || { echo "test_tmux_guard: cannot make a scratch folder under /tmp" >&2; exit 2; }
remove_fake() {  # only a real folder of the shape mktemp gave, directly under /tmp
  if [ -n "$START_TMPDIR" ]; then export TMPDIR="$START_TMPDIR"; else unset TMPDIR; fi
  case "${FAKE##*/}" in hmfake.??????) [ "${FAKE%/*}" = "$TMP_ROOT" ] && [ -d "$FAKE" ] && [ ! -L "$FAKE" ] ;; *) false ;; esac \
    || { echo "test_tmux_guard: not removing $FAKE: it is not the scratch folder this test made" >&2; return 0; }
  rm -rf -- "${FAKE:?}"
}
trap remove_fake EXIT
mkdir "$FAKE/t" || exit 2
LOG="$FAKE/calls"; : > "$LOG"
printf '#!/bin/sh\nprintf "%%s | TMUX_TMPDIR=%%s\\n" "$*" "${TMUX_TMPDIR:-}" >> "%s"\n' "$LOG" > "$FAKE/tmux"; chmod +x "$FAKE/tmux"
export PATH="$HH_REPO_ROOT/tests/bin:$FAKE:$PATH" TMPDIR="$FAKE/t"
t_setup
trap 't_teardown; remove_fake' EXIT
export T_REAL_TMUX="$FAKE/tmux"   # after t_setup, which unsets what it does not know
SHIM="$HH_REPO_ROOT/tests/bin/tmux"
mkdir -p "$T_TMP/sub" "$T_TMP/deftmp"
OUT=$(t_outside_tmp)   # a real folder that is not the run's

calls() { wc -l < "$LOG" | tr -d ' '; }
last() { tail -n 1 "$LOG"; }
reaches() {  # reaches <what> <command>...: the call gets through to tmux, once
  local what="$1" n; shift; n=$(calls)
  "$@" >/dev/null 2>&1; assert_status "$what: runs" $? 0
  assert_eq "...and reaches tmux" "$(calls)" "$((n + 1))"
}
refused() {  # refused <what> <command>...: the guard says no, the call fails and tmux is never run
  local what="$1" n rc err; shift; n=$(calls)
  err=$("$@" 2>&1 >/dev/null); rc=$?
  [ "$rc" -ne 0 ] && ok "$what: fails" || bad "$what: exit 0"
  assert_contains "...the guard says so" "$err" "tmux guard:"
  assert_eq "...and never reaches tmux" "$(calls)" "$n"
}

tmux -S "$HH_TMUX_SOCKET" list-sessions >/dev/null 2>&1
case "$(last)" in "-S $HH_TMUX_SOCKET list-sessions |"*) ;; *) echo "test_tmux_guard: the fake tmux is not behind the guard; nothing else was run" >&2; exit 2 ;; esac

echo "-- t_setup"
assert_eq "the guard is the tmux a test finds" "$(command -v tmux)" "$SHIM"
case "${TMUX_TMPDIR:-}" in "$T_TMP"|"$T_TMP"/*) ok "tmux's default server is inside the run folder" ;; *) bad "TMUX_TMPDIR is [${TMUX_TMPDIR:-}]" ;; esac

echo "-- the run's own servers"
reaches "the harness socket" "$SHIM" -S "$HH_TMUX_SOCKET" list-sessions
assert_contains "...with the arguments as given" "$(last)" "-S $HH_TMUX_SOCKET list-sessions |"
reaches "a second socket in the run folder" "$SHIM" -S "$T_TMP/second.sock" list-sessions
reaches "one in a folder of the run folder" "$SHIM" -S "$T_TMP/sub/s" list-sessions
reaches "attached to its flag" "$SHIM" "-S$T_TMP/second.sock" list-sessions
reaches "a socket TMUX names" env TMUX="$HH_TMUX_SOCKET,1,0" "$SHIM" list-sessions
reaches "a label under the run's TMUX_TMPDIR" "$SHIM" -L other list-sessions
reaches "the default under a TMUX_TMPDIR inside the run folder" env -u TMUX TMUX_TMPDIR="$T_TMP/deftmp" "$SHIM" list-sessions
reaches "-S in the run folder wins over a TMUX outside it, as in tmux" env TMUX="$OUT/s,1,0" "$SHIM" -S "$HH_TMUX_SOCKET" list-sessions
reaches "a -S after the tmux command is that command's own" "$SHIM" -S "$HH_TMUX_SOCKET" capture-pane -p -S -
reaches "asking the version needs no server" env -u T_RUN_DIR -u TMUX_TMPDIR "$SHIM" -V

echo "-- a relative socket is taken from the folder of the call, as tmux takes it"
mkdir -p "$T_TMP/sub/rel" "$OUT/rel"
from() { local d="$1"; shift; (cd "$d" && "$@"); }
reaches "relative, from a folder inside the run folder" from "$T_TMP/sub" "$SHIM" -S rel/s list-sessions

echo "-- any other server"
refused "the default server" env -u TMUX -u TMUX_TMPDIR "$SHIM" list-sessions
refused "TMUX set to nothing, the default server" env -u TMUX_TMPDIR TMUX= "$SHIM" list-sessions
refused "a TMUX_TMPDIR set to nothing" env -u TMUX TMUX_TMPDIR= "$SHIM" list-sessions
refused "a TMUX_TMPDIR that does not exist (tmux would fall back to /tmp)" env -u TMUX TMUX_TMPDIR="$T_TMP/missing" "$SHIM" list-sessions
refused "a TMUX_TMPDIR outside the run folder" env -u TMUX TMUX_TMPDIR="$OUT" "$SHIM" list-sessions
refused "a label outside the run folder" env -u TMUX_TMPDIR "$SHIM" -L other list-sessions
refused "a label ignores TMUX, so one inside does not clear it" env TMUX="$HH_TMUX_SOCKET,1,0" TMUX_TMPDIR="$OUT" "$SHIM" -L other list-sessions
refused "a label that walks out" "$SHIM" -L "../../x" list-sessions
refused "TMUX naming a socket outside" env TMUX="$OUT/s,1,0" "$SHIM" list-sessions
refused "-S outside" "$SHIM" -S "$OUT/s" list-sessions
refused "-S outside, attached to its flag" "$SHIM" "-S$OUT/s" list-sessions
refused "-S outside, in a cluster of flags" "$SHIM" -uS "$OUT/s" list-sessions
refused "-S outside, after -f and its value" "$SHIM" -f /dev/null -S "$OUT/s" list-sessions
refused "-S outside, after -T and its value" "$SHIM" -T RGB -S "$OUT/s" list-sessions
refused "-S outside, after -c and its value" "$SHIM" -c true -S "$OUT/s" list-sessions
refused "a second -S that leaves the run folder" "$SHIM" -S "$HH_TMUX_SOCKET" -S "$OUT/s" list-sessions
refused "-S with nothing, the empty socket variable" "$SHIM" -S "" list-sessions
refused "relative, from a folder outside the run folder" from "$OUT" "$SHIM" -S rel/s list-sessions
refused "relative, climbing out of the run folder" from "$T_TMP" "$SHIM" -S ../s list-sessions
refused "a path that climbs out of the run folder" "$SHIM" -S "$T_TMP/../s" list-sessions
ln -s "$OUT" "$T_TMP/way-out"; refused "a linked folder that leads out" "$SHIM" -S "$T_TMP/way-out/s" list-sessions
ln -s "$OUT/s" "$T_TMP/linked.sock"; refused "a socket that is a link out" "$SHIM" -S "$T_TMP/linked.sock" list-sessions
refused "no run folder" env -u T_RUN_DIR "$SHIM" -S "$HH_TMUX_SOCKET" list-sessions
refused "a run folder that is no harness folder" env T_RUN_DIR=/ "$SHIM" -S "$OUT/s" list-sessions
refused "nor is another real folder one" env T_RUN_DIR="$OUT" "$SHIM" -S "$OUT/s" list-sessions
refused "no tmux named behind the guard, which never goes looking for one" env -u T_REAL_TMUX "$SHIM" -S "$HH_TMUX_SOCKET" list-sessions
assert_contains "a refusal is kept for the run" "$(cat "$T_TMP/tmux.refused" 2>/dev/null)" "$OUT/s"
rm -f "$T_TMP/tmux.refused"   # the refusals above are this test's own
[ -z "${T_STRAY:-}" ] || rm -f "$T_STRAY"   # those made with no run folder among them

echo "-- the product's tmux calls, from a test"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
n=$(calls); HH_TMUX_SOCKET= hh_tmux list-sessions >/dev/null 2>&1
assert_eq "with the socket variable empty, hh_tmux still runs" "$(calls)" "$((n + 1))"
assert_contains "...on the run's own default server" "$(last)" "TMUX_TMPDIR=$T_TMP"
no_tmpdir() { (unset TMUX_TMPDIR HH_TMUX_SOCKET; hh_tmux list-sessions); }
refused "with TMUX_TMPDIR lost as well" no_tmpdir
rm -f "$T_TMP/tmux.refused"

echo "-- a test that made a refused call fails"
out=$(bash -c '. "$1"; t_setup; tmux -S "$2" list-sessions 2>/dev/null; t_done' _ "$HH_REPO_ROOT/tests/lib.sh" "$OUT/elsewhere" 2>&1 </dev/null); rc=$?
[ "$rc" -ne 0 ] && ok "t_done fails it, though the test ignored the refusal" || bad "a test that reached for another server passed"
assert_contains "...and names the call" "$out" "$OUT/elsewhere"

echo "-- ...however the file ends"
# ends <what> <status> <line>...: a test file of those lines, run as a test is, exits with that status. CALL in a line is a
# refused call whose own failure the file ignores; a file that made one must also name it.
ELSEWHERE="$OUT/ignored"
ends() {
  local what="$1" want="$2" f="$T_TMP/ends.sh" line out rc; shift 2
  printf '. "%s"\n' "$HH_REPO_ROOT/tests/lib.sh" > "$f"
  for line in "$@"; do printf '%s\n' "${line//CALL/tmux -S \"$ELSEWHERE\" list-sessions 2>/dev/null}" >> "$f"; done
  out=$(bash "$f" 2>&1 </dev/null); rc=$?
  assert_eq "$what: exit $want" "$rc" "$want"
  case "$*" in *CALL*) assert_contains "...and names the call" "$out" "$ELSEWHERE" ;; esac
  ENDS_OUT=$out
}
ends "t_teardown before t_done" 1 t_setup CALL t_teardown t_done
ends "falls off the end, the last command succeeding" 1 t_setup CALL true
ends "exit 0" 1 t_setup CALL 'exit 0'
ends "a status that was not zero stays" 3 t_setup CALL 'exit 3'
ends "a signal's status stays" 143 t_setup CALL 'kill -TERM $$' 'sleep 1'
ends "a failed assertion and a refusal" 1 t_setup 'assert_eq x 1 2' CALL t_done
ends "t_teardown and nothing after it" 1 t_setup CALL t_teardown
ends "a call after t_teardown" 1 t_setup t_teardown CALL true
ends "the file's own EXIT trap" 1 t_setup "trap 'echo own-trap-ran' EXIT" CALL true
assert_contains "...which still runs" "$ENDS_OUT" "own-trap-ran"
ends "no t_setup" 1 CALL true
ends "no t_setup and an own EXIT trap" 1 "trap 'echo own-trap-ran' EXIT" CALL 'exit 0'
assert_contains "...which still runs" "$ENDS_OUT" "own-trap-ran"
ends "no refused call" 0 t_setup true
ends "no refused call, exit 3" 3 t_setup 'exit 3'
ends "no refused call, no t_setup" 0 true
ends "no refused call, an own EXIT trap" 0 "trap 'echo own-trap-ran' EXIT" true
assert_contains "...which still runs" "$ENDS_OUT" "own-trap-ran"
ends "no refused call, an own trap taken back" 0 "trap 'echo own-trap-ran' EXIT" 'trap - EXIT' true
case "$ENDS_OUT" in *own-trap-ran*) bad "a trap that was taken back ran" ;; *) ok "...which does not run" ;; esac
ends "no refused call, an EXIT trap set in a subshell" 0 t_setup "( trap 'echo sub-trap-ran' EXIT; true )" true
assert_contains "...which runs when the subshell ends" "$ENDS_OUT" "sub-trap-ran"
ends "t_teardown in a subshell" 1 t_setup CALL "( t_teardown )" true

echo "-- a harness that cannot prove the guard does not start"
mkdir -p "$T_TMP/copy/tests"; cp "$HH_REPO_ROOT/tests/lib.sh" "$T_TMP/copy/tests/lib.sh"; t_plugin_beside "$T_TMP/copy/tests"   # no tests/bin beside it
out=$(bash -c '. "$1"; t_setup; echo started; t_teardown' _ "$T_TMP/copy/tests/lib.sh" 2>&1 </dev/null); rc=$?
assert_eq "t_setup without the guard: exit 2" "$rc" "2"
case "$out" in *started*) bad "the test went on" ;; *) ok "...before the test goes on" ;; esac
assert_contains "...and says why" "$out" "tmux"

echo "-- the harness's own tmux calls"
n=$(calls); bash -c '. "$1"; t_setup; HH_TMUX_SOCKET=; t_teardown; ' _ "$HH_REPO_ROOT/tests/lib.sh" >/dev/null 2>&1 </dev/null
assert_contains "teardown stops the run's own server, whatever the test left in the socket variable" "$(tail -n "+$((n + 1))" "$LOG")" "/tmux.sock kill-server"
SW="$T_TMP/sw"; D="$SW/hhtest.stale1"; mkdir -p "$D"
printf '99999999\tMon Jan  1 00:00:00 2001\n' > "$D/run.owner"
mksock() { perl -MIO::Socket::UNIX -e 'IO::Socket::UNIX->new(Local => $ARGV[0], Listen => 1) or exit 1' "$1"; }
mksock "$D/tmux.sock"; assert_status "a stopped run's socket is made" $? 0
mkdir -p "$D/tmux-$UID"; mksock "$D/tmux-$UID/default"; assert_status "...and one of its default server" $? 0
n=$(calls); ( TMPDIR="$SW" t_sweep_stale ) >/dev/null 2>&1
assert_contains "the sweep still stops a stopped run's server" "$(tail -n "+$((n + 1))" "$LOG")" "-S $D/tmux.sock kill-server"
assert_contains "...and its default server" "$(tail -n "+$((n + 1))" "$LOG")" "-S $D/tmux-$UID/default kill-server"
n=$(calls); bash -c '. "$1"; t_setup; mkdir -p "$TMUX_TMPDIR/tmux-$UID"; perl -MIO::Socket::UNIX -e "IO::Socket::UNIX->new(Local => \$ARGV[0], Listen => 1) or exit 1" "$TMUX_TMPDIR/tmux-$UID/default"; t_teardown' _ "$HH_REPO_ROOT/tests/lib.sh" >/dev/null 2>&1 </dev/null
assert_contains "teardown stops the run's default server too" "$(tail -n "+$((n + 1))" "$LOG")" "/tmux-$UID/default kill-server"
t_done

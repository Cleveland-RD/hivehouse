#!/usr/bin/env bash
# No test reaches a tmux server but the run's own: tests/bin/tmux stands in front of the real tmux, works out which socket a
# call would use (-S, -L, $TMUX, or the default under $TMUX_TMPDIR) and refuses one outside the run folder, and t_setup
# proves that guard is in front before a test goes on. Every call here ends in a fake tmux that only records it: the fake
# stands behind tests/bin on PATH and in T_REAL_TMUX, so no line of this test can reach a real server.
. "$(dirname "$0")/lib.sh"
FAKE=$(mktemp -d "${TMPDIR:-/tmp}/hmfake.XXXXXX") && FAKE=$(cd "$FAKE" && pwd -P) || { echo "test_tmux_guard: cannot make a scratch folder" >&2; exit 2; }
trap 'rm -rf "${FAKE:?}"' EXIT
LOG="$FAKE/calls"; : > "$LOG"
printf '#!/bin/sh\nprintf "%%s | TMUX_TMPDIR=%%s\\n" "$*" "${TMUX_TMPDIR:-}" >> "%s"\n' "$LOG" > "$FAKE/tmux"; chmod +x "$FAKE/tmux"
export PATH="$HH_REPO_ROOT/tests/bin:$FAKE:$PATH" T_REAL_TMUX="$FAKE/tmux"
t_setup
trap 't_teardown; rm -rf "${FAKE:?}"' EXIT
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

echo "-- any other server"
refused "the default server" env -u TMUX -u TMUX_TMPDIR "$SHIM" kill-server
refused "a TMUX_TMPDIR set to nothing" env -u TMUX TMUX_TMPDIR= "$SHIM" kill-server
refused "a TMUX_TMPDIR that does not exist (tmux would fall back to /tmp)" env -u TMUX TMUX_TMPDIR="$T_TMP/missing" "$SHIM" kill-server
refused "a TMUX_TMPDIR outside the run folder" env -u TMUX TMUX_TMPDIR="$OUT" "$SHIM" kill-server
refused "a label outside the run folder" env -u TMUX_TMPDIR "$SHIM" -L other kill-server
refused "a label that walks out" "$SHIM" -L "../../x" kill-server
refused "TMUX naming a socket outside" env TMUX="$OUT/s,1,0" "$SHIM" kill-server
refused "-S outside" "$SHIM" -S "$OUT/s" kill-server
refused "-S outside, attached to its flag" "$SHIM" "-S$OUT/s" kill-server
refused "-S outside, in a cluster of flags" "$SHIM" -uS "$OUT/s" kill-server
refused "-S outside, after other options" "$SHIM" -f /dev/null -S "$OUT/s" kill-server
refused "a second -S that leaves the run folder" "$SHIM" -S "$HH_TMUX_SOCKET" -S "$OUT/s" kill-server
refused "-S with nothing, the empty socket variable" "$SHIM" -S "" kill-server
refused "a relative socket" "$SHIM" -S s kill-server
refused "a path that climbs out of the run folder" "$SHIM" -S "$T_TMP/../s" kill-server
ln -s "$OUT" "$T_TMP/way-out"; refused "a linked folder that leads out" "$SHIM" -S "$T_TMP/way-out/s" kill-server
ln -s "$OUT/s" "$T_TMP/linked.sock"; refused "a socket that is a link out" "$SHIM" -S "$T_TMP/linked.sock" kill-server
refused "no run folder" env -u T_RUN_DIR "$SHIM" -S "$HH_TMUX_SOCKET" kill-server
refused "a run folder that is no harness folder" env T_RUN_DIR=/ "$SHIM" -S "$OUT/s" kill-server
assert_contains "a refusal is kept for the run" "$(cat "$T_TMP/tmux.refused" 2>/dev/null)" "$OUT/s"
rm -f "$T_TMP/tmux.refused"   # the refusals above are this test's own

echo "-- the product's tmux calls, from a test"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
n=$(calls); HH_TMUX_SOCKET= hh_tmux list-sessions >/dev/null 2>&1
assert_eq "with the socket variable empty, hh_tmux still runs" "$(calls)" "$((n + 1))"
assert_contains "...on the run's own default server" "$(last)" "TMUX_TMPDIR=$T_TMP"
no_tmpdir() { (unset TMUX_TMPDIR HH_TMUX_SOCKET; hh_tmux kill-server); }
refused "with TMUX_TMPDIR lost as well" no_tmpdir
rm -f "$T_TMP/tmux.refused"

echo "-- a test that made a refused call fails"
out=$(bash -c '. "$1"; t_setup; tmux -S "$2" list-sessions 2>/dev/null; t_done' _ "$HH_REPO_ROOT/tests/lib.sh" "$OUT/elsewhere" 2>&1 </dev/null); rc=$?
[ "$rc" -ne 0 ] && ok "t_done fails it, though the test ignored the refusal" || bad "a test that reached for another server passed"
assert_contains "...and names the call" "$out" "$OUT/elsewhere"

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
perl -MIO::Socket::UNIX -e 'IO::Socket::UNIX->new(Local => $ARGV[0], Listen => 1) or exit 1' "$D/tmux.sock"; assert_status "a stopped run's socket is made" $? 0
n=$(calls); ( TMPDIR="$SW" t_sweep_stale ) >/dev/null 2>&1
assert_contains "the sweep still stops a stopped run's server" "$(tail -n "+$((n + 1))" "$LOG")" "-S $D/tmux.sock kill-server"
t_done

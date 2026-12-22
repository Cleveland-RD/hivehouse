#!/usr/bin/env bash
# The two places a lock is removed never delete with an empty name. rm, and what leads up to it, are stubs that only record, in a
# scratch folder: nothing is deleted whatever the code under test does.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
fake="$T_TMP/fake-root"; mkdir -p "$fake"; calls="$T_TMP/rm.calls"
refused() {  # refused <what> <shell code>: run with the stubs, inside the fake root
  : > "$calls"
  ( cd "$fake" || exit 0
    rm() { printf 'rm %s\n' "$*" >> "$calls"; }
    eval "$2" ) >/dev/null 2>&1; local rc=$?
  [ "$rc" -ne 0 ] && ok "$1: refused" || bad "$1: went through"
  assert_eq "$1: nothing is removed" "$(cat "$calls")" ""
}
echo "-- releasing a lock with no name"
refused "release" 'hh_json_get() { echo $$; }; hh_lstart_is() { true; }; hh_lock_release "" $$'
echo "-- taking over a stale lock with no name"
refused "takeover" 'hh_lock_stale() { true; }; mv() { :; }; hh_lock_try "" "{}"'
t_done

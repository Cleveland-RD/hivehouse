#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
t_setup
r=$(t_repo a)
assert_eq "repo has a commit" "$(git -C "$r" rev-list --count HEAD)" "1"
( T_LOST=/dev/null; FAILS=0; assert_eq "a failing assert fails" "1" "2" >/dev/null; [ "$FAILS" -eq 1 ] ) && ok "harness counts failures" || bad "harness counts failures"

# ---- a failure in a subshell is not lost: the file that had one exits 1 ----
LIB="$HH_REPO_ROOT/tests/lib.sh"; N="$T_TMP/notes"; mkdir -p "$N" "$T_TMP/r"
run() {  # run <body>: a test file of its own with that body; sets OUT and RC
  printf '. "%s"\n%s\n' "$LIB" "$1" > "$T_TMP/r/test_x.sh"
  OUT=$(TMPDIR="$N" bash "$T_TMP/r/test_x.sh" 2>&1); RC=$?
}
for body in 'echo | bad piped; t_done' '( bad inparens ); t_done' 'x=$(bad insubst); t_done' \
  'echo | bad piped; [ "$FAILS" -eq 0 ] || exit 1' 'echo | bad piped' "trap 'exit 0' EXIT; echo | bad piped; t_done"; do
  run "$body"
  assert_eq "$body: exit 1" "$RC" "1"
  assert_contains "...saying one was lost" "$OUT" "a failure was lost: 1 failed, 0 counted"
done
run 'x=$(bad insubst); t_done'; assert_contains "a swallowed line is named" "$OUT" "  insubst"
run 'bad inmain; echo | bad piped; t_done'; assert_eq "one counted and one lost: exit 1" "$RC" "1"
assert_contains "...the lost one is named" "$OUT" "  piped"
run 'bad inmain; t_done'; assert_eq "a counted failure: exit 1" "$RC" "1"
case "$OUT" in *"was lost"*) bad "...it was called lost too" ;; *) ok "...counted once" ;; esac
run 'echo | bad piped; exit 3'; assert_eq "another status stays as it is" "$RC" "3"
run 'ok fine; t_done'; assert_eq "no failure: exit 0" "$RC" "0"
assert_eq "no note stays behind, green or red" "$(ls -A "$N")" ""
run 'chmod 400 "$T_LOST"; echo | bad piped; t_done'; assert_eq "a note that cannot be written: not green" "$RC" "1"
assert_contains "...the failure is still printed" "$OUT" "FAIL piped"
run "printf '. \"$LIB\"\\necho | bad inner\\n' > \"$T_TMP/r/inner.sh\"; bash \"$T_TMP/r/inner.sh\" >/dev/null 2>&1; t_done"
assert_eq "a test file run by a test fails on its own" "$RC" "0"
printf '. "%s"\necho | bad piped\nt_done\n' "$LIB" > "$T_TMP/r/test_x.sh"; cp "$HH_REPO_ROOT/tests/run.sh" "$T_TMP/r/run.sh"
TMPDIR="$N" bash "$T_TMP/r/run.sh" test_x.sh >/dev/null 2>&1; assert_status "the runner's exit code turns red" $? 1
d="$T_TMP"; ( t_teardown ); [ -e "$d" ] && bad "teardown removes the scratch dir" || ok "teardown removes the scratch dir"
T_TMP="$d"
t_done

#!/usr/bin/env bash
# The plugin directory's validator cannot place a here-document (<<WORD) in bin/: none may be written there (here-strings, <<<, are fine).
# And the one text that used to sit in a here-document, the Perl program in hh-lib.sh, must be byte for byte what was last reviewed (length and sha-256 of its last reviewed text).
. "$(dirname "$0")/lib.sh"
t_setup
hits=$(grep -rnE "(^|[^<\"])<<-?[ ]*[\\\\\"'A-Za-z_]" "$HH_REPO_ROOT/bin" | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#')
assert_eq "no here-document in bin/ (a comment line is not one)" "$hits" ""
( . "$HH_REPO_ROOT/bin/hh-lib.sh" >/dev/null 2>&1; printf '%s' "$HH_DIALOG_PERL" | wc -c | tr -d ' ' ) > "$T_TMP/len"
( . "$HH_REPO_ROOT/bin/hh-lib.sh" >/dev/null 2>&1; printf '%s' "$HH_DIALOG_PERL" | shasum -a 256 | cut -d' ' -f1 ) > "$T_TMP/sha"
assert_eq "HH_DIALOG_PERL has the length of its last reviewed text" "$(cat "$T_TMP/len")" "2785"
assert_eq "HH_DIALOG_PERL has the bytes of its last reviewed text" "$(cat "$T_TMP/sha")" "941a99abd7893ada1b4cf8b605a49df9f8256bba5d6e8d01523285b72626bbd0"
t_done

#!/usr/bin/env bash
# The away hook's command word: past a wrapper's options AND their operands. `env -u NAME cmd` once read NAME as the command, so every refused
# command passed behind it. Each refused command is tried behind each wrapper option that takes an operand; an option the hook cannot read is refused.
. "$(dirname "$0")/lib.sh"
. "$HH_REPO_ROOT/bin/hh-lib.sh"
t_setup
proj=$(t_repo proj); hub="$T_TMP/hub"; mkdir -p "$hub/$T_HUB" "$proj/$T_STATE"
printf '{}\n' > "$hub/$T_HUB/hub.json"; jq -nc --arg a "$proj" '{projects:[{name:"proj",home:$a,repos:[]}]}' > "$hub/$T_HUB/projects.json"
HOOK="$HH_REPO_ROOT/bin/hh-away-hook"
run() { ERR=$(printf '%s' "$1" | HH_AWAY_BYPASS=1 HH_PROJECT="$proj" HH_AWAY_HUB="$hub" HH_AWAY_MCP_ALLOW= "$HOOK" 2>&1 >/dev/null); RC=$?; }
tc() { jq -nc --arg c "$1" --arg d "$proj" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}'; }
denied()  { run "$(tc "$2")"; [ "$RC" -eq 2 ] && [ -n "$ERR" ] && ok "$1" || bad "$1: exit $RC [$ERR]"; }
allowed() { run "$(tc "$2")"; [ "$RC" -eq 0 ] && ok "$1" || bad "$1: exit $RC [$ERR]"; }
BAD="ssh somehost"
for pre in "env -u FOO" "env --unset FOO" "env -uFOO" "env -i -u FOO" "env -C /tmp" "env --chdir /tmp" "env -P /usr/bin" "env -a x" "env -u FOO -u BAR" "env -u FOO FOO2=x" \
           "nice -n 5" "nice -5" "nice --adjustment 5" "ionice -c 3" "ionice -c 2 -n 7" "time -p" "time -f %e" "time -o /tmp/t" "timeout 5" "timeout 5s" "timeout 1.5m" "timeout -s KILL 5" "timeout -k 3 5" "timeout --signal KILL 5s" \
           "sudo -u root" "sudo -g wheel" "sudo -u root -g wheel" "doas -u root" "stdbuf -o L" "stdbuf -oL -e0" "exec -a name" "command -p" "setsid -f" "nohup" "env nice -n 5" "nice -n 5 env -u FOO" "timeout 5 sudo -u root env -u X" \
           "/usr/bin/env -u FOO" "/usr/bin/env" "/usr/bin/nice -n 5" "/usr/bin/timeout 5" "sh -o pipefail -c" "bash -o errexit -c" "env -- "; do
  denied "refused behind: $pre $BAD" "$pre $BAD"
  denied "refused behind: $pre hh-push up 0123456789012345678901234567890123456789 main" "$pre hh-push up 0123456789012345678901234567890123456789 main"
  denied "refused behind: $pre hh-remote-sync up" "$pre hh-remote-sync up"
done
for pre in "env -u FOO" "nice -n 5" "timeout 5" "timeout 5s" "sudo -u root"; do
  denied "git remote add behind: $pre" "$pre git remote add evil u"
  denied "scp behind: $pre" "$pre scp a b:c"
done
echo "-- an option the hook cannot read is refused"
denied "env -S with a quoted ssh line is read as ssh" "env -S 'ssh somehost' x"
denied "env --split-string with a quoted ssh line" "env --split-string 'ssh h' x"
denied "env -S 'hh-push ...' behind another wrapper" "nice -n 5 env -S 'hh-push up 0123456789012345678901234567890123456789 main'"
allowed "env -S with a harmless line passes" "env -S 'ls -l'"
for c in "env -S'ssh h'" "env -z ssh h" "env --bogus ssh h" "nice -z ssh h" "timeout -z 5 ssh h" "sudo -h ssh h" "sudo --bogus ssh h" "xargs -z ssh" "exec -z ssh h" "ionice -z ssh h"; do
  denied "refused: $c" "$c"
done
assert_contains "...saying the option cannot be read" "$ERR" "cannot read"
echo "-- ordinary uses still pass"
for c in "env FOO=bar ls" "env -u FOO ls" "env -i ls" "nice -n 5 ls" "timeout 5 ls" "timeout 5s ls" "timeout -s KILL 5 ls" "sudo -u root ls" "time ls" "time -p ls" "nohup ls" "exec ls" "command -v ls" "stdbuf -oL ls" "ionice -c 3 ls" "env -- ls" "/usr/bin/env -u FOO ls" "bash -c ls" "sh -c ls" "bash -o pipefail -c ls" "cat x | xargs -n 1 cat" "env -u FOO cat file"; do
  allowed "allowed: $c" "$c"
done
cd /; t_teardown; t_done

#!/usr/bin/env bash
# Shared by every hh-* executable. bash 3.2 compatible. Reads no plugin variables: settings arrive as arguments
# or HH_* environment set by hh-spawn. The one exception is hh_option_saved, which reads an option's saved value from Claude Code's
# settings.json when a skill passed none.
# A command substitution does not stop its caller: write x=$(hh_project_root) || exit $?, never a bare x=$(...).
# ---- the names: each is spelled here and nowhere else in bin/ (tests/test_names.sh holds it to that); the hub screen has a twin of them
# ---------------------------------------------------------------------------------------------------------------------
HH_PREFIX='hivehouse'                     # what a message to the user begins with: "<prefix>: ..."
HH_STATE_DIR='.hivehouse'                 # a project's state folder, under its root
HH_HUB_DIR='.hivehouse-hub'               # the hub's folder, under its work folder
HH_HOME_DIR='.hivehouse'                  # the per-user home (slot, registry, queue), under $HOME
HH_MAC_BASE='/Library/Application Support/hivehouse'   # the delegate files' folder, and the machine slot's, on macOS
HH_LINUX_BASE='/etc/hivehouse'            # the delegate files' folder on Linux
HH_LINUX_SLOT='/var/lib/hivehouse/slot'   # the machine slot on Linux
HH_DELEGATE_TAG='hivehouse-delegate'  # the delegate file's first word; the first line is the tag, a space and a version
HH_DELEGATE_VERSIONS=' 1 2 3 4 5 6 7 '    # the versions hh_delegate_read accepts (1: hub, until, mcp; 2: adds hosts and allow; 3: adds tools; 4: adds peers; 5: adds hook=on|off; 6: adds push=; 7: adds board=)
HH_PUSH_NEVER=' main master qa qa-postgres tenancy-lightsail prod production staging '   # branches hh-push never pushes while the owner is away, whatever push= says (compared in lower case)
HH_DELEGATE_TOOLS=' Workflow WebFetch DesignSync ArtifactCheck PushNotification Chrome '   # the only extra tools an away session may be given (tools=); Chrome names no tool, it is the owner's switch for browser access
HH_DELEGATE_WRITE=7                   # the version hh-hub away writes
HH_HUB_CLOSED='done cancelled'             # the hub's task events that end a task
HH_HUB_NEEDS_OWNER='plan question blocked'  # ...and those after which it waits on the owner
HH_VERDICT_WORDS='DONE|PASS|FAIL|BLOCKED|READY|LOCKED'   # a report: one of these as a whole word in a message's first line
HH_PEER_LOG='peers.jsonl'             # the hub's audit log of messages sent to a listed peer, in its $HH_HUB_DIR
HH_CUSTOM_DIR='custom'                    # the user's overrides of the plugin's roles, rules and brief template: under a project's state folder and under the per-user home
HH_WINDOW_DEFAULT=1000000                      # the one context window assumed when none was measured or given: Claude Code's own default, and plugin.json's three window_* defaults
hh_plugin_name() {  # use as x=$(hh_plugin_name) || exit $?. The plugin's name, read with built-ins from .claude-plugin/plugin.json (its top-level "name" line)
  local f l n="" pre='  "name": "'; f="$(dirname "${BASH_SOURCE[0]}")/../.claude-plugin/plugin.json"
  while IFS= read -r l; do
    case "$l" in "$pre"*) n=${l#"$pre"}; n=${n%%\"*}; break ;; esac
  done 2>/dev/null < "$f"
  case "$n" in ''|*[!a-z0-9-]*) echo "$HH_PREFIX: cannot read the plugin's name from $f" >&2; return 2 ;; esac
  printf '%s\n' "$n"
}
# A skill's ${user_config.X} reaches the session as written when no value of X was ever saved (Claude Code fills a placeholder only from a
# saved value, never from the plugin's default). hh_option_default is plugin.json's default for an option; hh_option_value is the value a
# skill passed, or the value saved in settings.json, or that default when the value is missing, empty or still the placeholder. The one
# place either is decided.
hh_option_default() {  # hh_option_default <key>: prints the default; 4 when plugin.json declares no such option
  local f; f="$(dirname "${BASH_SOURCE[0]}")/../.claude-plugin/plugin.json"
  jq -e --arg k "$1" '.userConfig | has($k)' "$f" >/dev/null 2>&1 || return 4
  jq -r --arg k "$1" '.userConfig[$k] | if has("default") then (.default | tostring) else "" end' "$f"
}
# The value saved for an option: Claude Code keeps a non-sensitive one in settings.json under pluginConfigs["<plugin>@<marketplace>"].options,
# read from user and managed settings only (settings-reference, pluginConfigs: Scope "User or managed"; checked 29 Oct 2026). Managed is
# read first, being the higher level. A sensitive option lives in the credential store and is never read here. Prints nothing and returns 1
# when no value is saved; the marketplace is not named, so any "<plugin>@*" entry counts.
hh_option_saved() {  # hh_option_saved <key>
  local k="$1" f name v pj; pj="$(dirname "${BASH_SOURCE[0]}")/../.claude-plugin/plugin.json"
  name=$(hh_plugin_name) || return 1
  jq -e --arg k "$k" '.userConfig[$k].sensitive != true' "$pj" >/dev/null 2>&1 || return 1
  for f in "$(hh_managed_settings)" "$(hh_claude_dir)/settings.json"; do
    [ -f "$f" ] || continue
    v=$(jq -r --arg k "$k" --arg p "$name@" '[(.pluginConfigs // {}) | to_entries[] | select(.key | startswith($p)) | .value.options | select(type == "object" and has($k)) | .[$k] | select(. != null) | tostring] | first // empty' "$f" 2>/dev/null)
    [ -z "$v" ] || { printf '%s\n' "$v"; return 0; }
  done
  return 1
}
hh_option_value() {  # hh_option_value <key> [<value the skill passed>]: the passed value, else the saved one, else plugin.json's default
  local k="$1" v="${2:-}"
  case "$v" in '${user_config.'*'}') k=${v#'${user_config.'}; k=${k%'}'}; v="" ;; esac
  [ -z "$v" ] || { printf '%s\n' "$v"; return 0; }
  hh_option_saved "$k" && return 0
  hh_option_default "$k"
}
# Remote Control names (option remote_control, off by default): a Claude hivehouse starts, or prints a line to start, is then given
# --remote-control=<its own name>, joined: the flag's value is optional, so as a word of its own a name that starts with '-' would be
# read by claude as a flag, and a name left out would let the next word become the name.
hh_remote_control_on() { [ "$(hh_option_value remote_control 2>/dev/null)" = true ]; }
hh_remote_control_items() { ! hh_remote_control_on || printf 'arg --remote-control=%s\n' "$1"; }   # hh_remote_control_items <name>: as hh_away_hub_items prints them
hh_die()  { echo "$HH_PREFIX: $2" >&2; exit "$1"; }
# A session hivehouse launched in bypass while the owner is away carries HH_AWAY_BYPASS=1. Whatever leaves the machine or ends the
# run for good is refused to it. This is a second layer: a Bash command can unset the variable for itself, so hh-away-hook is the guard.
hh_refuse_away() {  # hh_refuse_away <what>: exit 4 when this process is in a marked session
  [ "${HH_AWAY_BYPASS:-}" != 1 ] || hh_die 4 "hivehouse's away mode refuses $1 while the owner is away (HH_AWAY_BYPASS is set); tell the owner what you needed"
}
hh_home() { printf '%s\n' "${HIVEHOUSE_HOME:-$HOME/$HH_HOME_DIR}"; }
hh_now()  { /bin/date -u +%Y-%m-%dT%H:%M:%SZ; }
hh_project_root() {
  if [ -n "${HH_PROJECT:-}" ]; then
    [ -d "$HH_PROJECT" ] || hh_die 2 "HH_PROJECT is not a directory: $HH_PROJECT"
    (cd "$HH_PROJECT" && pwd -P); return
  fi
  local common; common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) \
    || hh_die 2 "not inside a git repository and HH_PROJECT is not set"
  case "$common" in */.git) (cd "${common%/.git}" && pwd -P) ;; *) hh_die 2 "unsupported repository layout: $common" ;; esac
}
# ---- where a project's team is: the home, then each worktree of its repository that has a team ------------------------------------------
# Read with built-ins only, from the two pointers git keeps: <home>/.git/worktrees/<name>/gitdir (one line, <worktree>/.git) and the worktree's
# own .git file (gitdir: <home>/.git/worktrees/<name>). A worktree counts only when both agree, each side compared after cd -P (git records a
# path as it was typed). git 2.48+ can write relative paths (worktree.useRelativePaths): a relative line is resolved against the folder of the
# file it is in, and one that cannot be resolved means that worktree is no root. These run on the grant path, so none runs the program named
# by the first word git on PATH, which an away session's own Bash command sets.
hh_repo_home() {  # hh_repo_home <dir>: the home of the repository <dir> is the top of: a .git folder is itself, a .git file the home it points to. Never walks up.
  local d line g gd home rest back b
  d=$(cd -P "$1" 2>/dev/null && pwd -P) || return 1
  if [ -d "$d/.git" ] && [ ! -L "$d/.git" ]; then printf '%s\n' "$d"; return 0; fi
  [ -f "$d/.git" ] && [ ! -L "$d/.git" ] || return 1
  IFS= read -r line < "$d/.git" || [ -n "$line" ] || return 1
  case "$line" in "gitdir: "*) g=${line#gitdir: } ;; *) return 1 ;; esac
  case "$g" in /*) ;; *) g="$d/$g" ;; esac
  gd=$(cd -P "$g" 2>/dev/null && pwd -P) || return 1
  home=${gd%/.git/worktrees/*}; rest=${gd#"$home/.git/worktrees/"}   # no match leaves $rest the whole path, which has a slash: a submodule's git folder is refused here too
  case "$rest" in ''|*/*) return 1 ;; esac
  IFS= read -r back < "$gd/gitdir" || [ -n "$back" ] || return 1
  case "$back" in */.git) ;; *) return 1 ;; esac
  case "$back" in /*) ;; *) back="$gd/$back" ;; esac
  b=$(cd -P "${back%/.git}" 2>/dev/null && pwd -P) || return 1
  [ "$b" = "$d" ] || return 1
  # the worktree's commondir must lead to the home's own .git: a changed commondir makes git use another repository's refs, config and remotes
  IFS= read -r back < "$gd/commondir" || [ -n "$back" ] || return 1
  case "$back" in /*) ;; *) back="$gd/$back" ;; esac
  b=$(cd -P "$back" 2>/dev/null && pwd -P) || return 1
  [ "$b" = "$home/.git" ] || return 1
  printf '%s\n' "$home"
}
hh_team_roots() {  # hh_team_roots <home>: the home, then each worktree of its repository with $HH_STATE_DIR/team.json, one per line
  local h d line wt r seen=""
  h=$(cd -P "$1" 2>/dev/null && pwd -P) || return 1
  printf '%s\n' "$h"
  [ -d "$h/.git/worktrees" ] && [ -d "$h/.git" ] && [ ! -L "$h/.git" ] || return 0
  for d in "$h"/.git/worktrees/*/; do
    d=${d%/}; [ -f "$d/gitdir" ] || continue
    IFS= read -r line < "$d/gitdir" || [ -n "$line" ] || continue
    case "$line" in */.git) ;; *) continue ;; esac
    case "$line" in /*) ;; *) line="$d/$line" ;; esac
    wt=$(cd -P "${line%/.git}" 2>/dev/null && pwd -P) || continue
    [ "$wt" != "$h" ] || continue
    r=$(hh_repo_home "$wt") || continue
    [ "$r" = "$h" ] || continue
    [ -f "$wt/$HH_STATE_DIR/team.json" ] || continue
    case "$seen" in *"|$wt|"*) continue ;; esac
    seen="$seen|$wt|"; printf '%s\n' "$wt"
  done
}
hh_project_home() {  # hh_project_home <root>: the home a team root takes its settings from; a folder that is no repository is its own
  hh_repo_home "$1" || (cd -P "$1" 2>/dev/null && pwd -P)
}
hh_project_key() {  # basename plus a short hash of the full path: app and app-impl never clash
  local p="$1"; printf '%s-%s\n' "$(basename "$p")" "$(printf '%s' "$p" | shasum | cut -c1-6)"
}
hh_state() { local root; root=$(hh_project_root) || exit $?; printf '%s/%s\n' "$root" "$HH_STATE_DIR"; }
# ---- custom/: the user's own roles, rules and brief template, which an update of the plugin never replaces ---------------------------
# hh_custom_file <rel>: prints the file to read for the plugin's <rel> (roles/<name>.md, rules/RULES.md, rules/brief-template.md, and the hub's rules/hub-pickup.md and rules/hub-handoff.md):
# the project's <state dir>/custom/<rel>, else the user's <home>/custom/<rel>, else the plugin's own. THE one place this is decided; every
# skill asks it through hh-resolve. A custom file is used only when it, its folder and custom/ are the user's own, not links and not
# writable by group or others (hh_path_trusted, as the delegate file's); otherwise a note names the file and why, and the next level
# answers. A note also says which level a used file came from. Exit 2 when no level has the file.
hh_custom_safe() {  # hh_custom_safe <custom dir> <rel> <uid>: 0 when every part of the path below the state folder is safe; HH_DELEGATE_WHY says what is not
  local base="$1" rel="$2" uid="$3"
  hh_path_trusted "$base" dir "$uid" strict || return 1
  hh_path_trusted "$base/${rel%/*}" dir "$uid" strict || return 1
  hh_path_trusted "$base/$rel" file "$uid" strict
}
hh_custom_file() {
  local rel="$1" plugin level base f root uid levels="project user"
  case "$rel" in roles/[${HH_LOWER}]*.md|rules/RULES.md|rules/brief-template.md|rules/hub-pickup.md|rules/hub-handoff.md) ;; *) return 4 ;; esac
  case "$rel" in *[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}._/-]*|*..*) return 4 ;; esac
  plugin=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P) || return 2
  uid=$(hh_real_uid) || return 2
  # the hub reads no custom/ file while the owner is away: an away agent can write one, and the hub would follow it (rules, pickup line, handoff template)
  if hh_hub_root_here && hh_away_for_hub "$HH_HUB_ROOT_HERE"; then
    levels=""; echo "$HH_PREFIX: $(hh_away_words), so the hub reads the plugin's own $rel and no custom file" >&2
  fi
  for level in $levels; do
    if [ "$level" = project ]; then root=$(hh_project_root 2>/dev/null) || continue; base="$root/$HH_STATE_DIR/$HH_CUSTOM_DIR"
    else base="$(hh_home)/$HH_CUSTOM_DIR"; fi
    f="$base/$rel"
    { [ -e "$f" ] || [ -L "$f" ]; } || continue
    if hh_custom_safe "$base" "$rel" "$uid"; then
      echo "$HH_PREFIX: using the $level's custom file $f" >&2
      printf '%s\n' "$f"; return 0
    fi
    echo "$HH_PREFIX: ignoring the $level's custom file $f: $HH_DELEGATE_WHY" >&2
  done
  f="$plugin/$rel"
  [ -f "$f" ] || return 2
  printf '%s\n' "$f"
}
hh_ensure_state() {  # creates $HH_STATE_DIR/, excludes it through info/exclude, refuses if any of it is tracked
  local root common excl
  root=$(hh_project_root) || exit $?
  common=$(git -C "$root" rev-parse --path-format=absolute --git-common-dir) || exit $?
  if [ -n "$(git -C "$root" ls-files -- "$HH_STATE_DIR")" ]; then
    hh_die 3 "files under $HH_STATE_DIR/ are tracked by git; untrack them before using hivehouse here"
  fi
  mkdir -p "$root/$HH_STATE_DIR" "$common/info"
  excl="$common/info/exclude"; touch "$excl"
  grep -qx "/$HH_STATE_DIR/" "$excl" || echo "/$HH_STATE_DIR/" >> "$excl"
}
hh_json_get() {  # hh_json_get <file> <jq path>: the root-owned jq (HH_JQ, set below) when there is one, else jq from PATH for scripts that decide nothing
  if [ -n "${HH_JQ:-}" ]; then "$HH_JQ" -r "$2 // empty" "$1" 2>/dev/null; else jq -r "$2 // empty" "$1" 2>/dev/null; fi
}
hh_registry_dir() { printf '%s/registry/panes\n' "$(hh_home)"; }
hh_pane_key() {  # hh_pane_key <socket> <pane id> -> filename-safe key
  printf '%s' "$1|$2" | shasum | cut -c1-16
}
hh_tmux() { if [ -n "${HH_TMUX_SOCKET:-}" ]; then tmux -S "$HH_TMUX_SOCKET" "$@"; else tmux "$@"; fi; }
HH_AWAY_VARS="HH_AWAY_BYPASS HH_AWAY_HUB HH_AWAY_MCP_ALLOW HH_AWAY_CHROME"
hh_tmux_unmarked() { if [ -n "${HH_TMUX_SOCKET:-}" ]; then /usr/bin/env -u HH_AWAY_BYPASS -u HH_AWAY_HUB -u HH_AWAY_MCP_ALLOW -u HH_AWAY_CHROME tmux -S "$HH_TMUX_SOCKET" "$@"; else /usr/bin/env -u HH_AWAY_BYPASS -u HH_AWAY_HUB -u HH_AWAY_MCP_ALLOW -u HH_AWAY_CHROME tmux "$@"; fi; }   # a tmux call whose client environment (copied into a new server) lacks the away variables
# hh_tmux_on <socket, or empty for hivehouse's own server> <tmux args>...: the one way to reach a session's pane on the server
# it was recorded on (team.json .socket), which is not always hivehouse's own
hh_tmux_on() { local s="$1"; shift; if [ -n "$s" ]; then tmux -S "$s" "$@"; else hh_tmux "$@"; fi; }
# A pane is identified by its process and that process's start time: a pane id alone is handed out again by a restarted
# tmux server. These three are the only place that is read and compared (the registry's writer and hook, the manifest
# and cleanup use them).
hh_pane_pid() { tmux -S "$1" display-message -p -t "$2" '#{pane_pid}' 2>/dev/null | grep -E '^[0-9]+$'; }   # hh_pane_pid <socket> <pane>: empty when the server has no such pane
hh_pane_identity() {  # hh_pane_identity <socket> <pane>: "<pid><TAB><start time>", or fails when the pane cannot be read
  local pid; pid=$(hh_pane_pid "$1" "$2") || return 1
  printf '%s\t%s\n' "$pid" "$(hh_lstart "$pid")"
}
hh_pane_is() {  # hh_pane_is <socket> <pane> <pid> <started>: 0 it is that pane, 1 the pane is another (or the record is empty), 2 the pane cannot be read
  local cur; cur=$(hh_pane_pid "$1" "$2") || return 2
  [ -n "$3" ] && [ -n "$4" ] && [ "$cur" = "$3" ] && hh_lstart_is "$cur" "$4"
}
hh_claude_ancestor() {  # hh_claude_ancestor [pid]: the nearest Claude process at or above pid (default: this process), or fails
  local p="${1:-$$}" i=0
  while [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null && [ "$i" -lt 64 ]; do
    hh_is_claude "$p" && { echo "$p"; return 0; }
    p=$(/bin/ps -o ppid= -p "$p" 2>/dev/null); p=${p//[[:space:]]/}; i=$((i + 1))
  done
  return 1
}
hh_claude_is() {  # hh_claude_is <pid> <started>: that very process (not a reused pid), still Claude
  [ -n "$1" ] && [ -n "$2" ] && hh_alive "$1" && hh_lstart_is "$1" "$2" && hh_is_claude "$1"
}
# The one place hivehouse stops a process it did not just start: a Claude whose working line has not moved for 15 minutes, by
# `hh-hub recover`, while the owner's delegate file is valid and the hub carries the away marker. It is never a pattern or a name:
# only the recorded pid, while that pid still has its recorded start time and is still Claude, and never a Claude above the caller
# (the hub's own), and only a Claude that has the pane's own process at or above it: the screen read is the pane's, so a record that ties
# one pane's frozen screen to another live Claude stops nothing. hh_stop_hung <pid> <started> <socket> <pane> <secs>: 0 stopped (or no
# longer that process); 1 not that process, or not under that pane, nothing sent; 2 the pane no longer shows a working line of <secs>,
# nothing sent; 3 still running after KILL. Before TERM the pid, the start time, the pane and the screen are read again; TERM, up to
# 10 s for it to end, then KILL only if the pid is still that process.
hh_under() {  # hh_under <pid> <ancestor pid>: 0 when the process is that one or has it above it
  local p="$1" i=0
  while [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null && [ "$i" -lt 64 ]; do
    [ "$p" = "$2" ] && return 0
    p=$(/bin/ps -o ppid= -p "$p" 2>/dev/null); p=${p//[[:space:]]/}; i=$((i + 1))
  done
  return 1
}
hh_stop_hung() {
  local pid="${1:-}" started="${2:-}" i pp
  hh_is_number "$pid" && [ "$pid" -gt 1 ] && hh_is_number "${5:-}" || return 1
  hh_claude_is "$pid" "$started" || return 1
  [ "$(hh_claude_ancestor "$$")" != "$pid" ] || return 1
  pp=$(hh_pane_pid "$3" "$4") && hh_under "$pid" "$pp" || return 1
  [ "$(hh_pane_text "$4" "$3" | hh_pane_working_seconds)" = "$5" ] || return 2
  kill -TERM "$pid" 2>/dev/null
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do hh_alive "$pid" || return 0; /bin/sleep 0.5; done
  hh_claude_is "$pid" "$started" || return 0
  kill -KILL "$pid" 2>/dev/null; /bin/sleep 0.5
  hh_alive "$pid" && hh_lstart_is "$pid" "$started" && return 3
  return 0
}
hh_agent_is() {  # hh_agent_is <socket> <pane> <pane pid> <pane started> [<claude pid> <claude started>]: 0 the agent is still there, as recorded; 1 it is not; 2 the pane cannot be read
  hh_pane_is "$1" "$2" "$3" "$4"; local rc=$?; [ "$rc" -eq 0 ] || return "$rc"
  [ -z "${5:-}" ] || hh_claude_is "$5" "${6:-}"
}
# Is a team member still running as team.json recorded it? 0 yes; 1 no; 2 cannot tell (its process is alive but no tmux
# answers for its pane); 3 not on the team, or recorded with no identity. The one check hh-rotate, hh-context and
# hh-spawn --respawn make. The recorded process is read first: a missing pane reads to tmux as "cannot be read", the same
# as a server that does not answer, yet after a restart it is simply gone. A spawned agent's pane process is its Claude;
# the --self orchestrator's pane is the owner's shell, so its own Claude is what is checked.
hh_team_agent_is() {  # hh_team_agent_is <project root> <agent>
  local e socket pane ppid pstarted cpid cstarted
  # one read, fields joined by the unit separator: a whitespace separator would fold an empty field into its neighbour
  e=$(jq -r --arg a "$2" '[.agents[]? | select(.name == $a)][0] // empty
      | [.socket, .pane, .pane_pid, .pane_started, .claude_pid, .claude_started] | map(. // "" | tostring) | join("\u001f")' \
      "$1/$HH_STATE_DIR/team.json" 2>/dev/null)
  [ -n "$e" ] || return 3
  IFS=$'\x1f' read -r socket pane ppid pstarted cpid cstarted <<< "$e"
  [ -n "$pane" ] && [ -n "$ppid" ] && [ -n "$pstarted" ] || return 3
  [ -n "$cpid" ] || { hh_recorded_pane_is "$socket" "$pane" "$ppid" "$pstarted"; return; }
  hh_claude_is "$cpid" "$cstarted" || return 1
  hh_agent_is "$socket" "$pane" "$ppid" "$pstarted" "$cpid" "$cstarted"
}
# hh_recorded_pane_is <socket> <pane> <pid> <started>: is a recorded pane still that pane? 0 yes; 1 no; 2 cannot tell. Its
# process first: a missing pane reads to tmux as "cannot be read", the same as a server that does not answer, yet after a
# restart it is simply gone. hh_team_agent_is (a spawned agent) and hh-hub (a pane the hub started) both read it here.
hh_recorded_pane_is() {
  [ -n "$3" ] && hh_alive "$3" && hh_lstart_is "$3" "$4" || return 1
  hh_pane_is "$1" "$2" "$3" "$4"
}
hh_socket() { if [ -n "${HH_TMUX_SOCKET:-}" ]; then echo "$HH_TMUX_SOCKET"; else tmux display -p '#{socket_path}'; fi; }

# ---- mkdir locks (macOS has no flock). Used by hh-slot and hh-manifest. -------------------------------------------
# A lock is a directory holding holder.json {pid, lstart, created, ...}. A holder is stale when its pid is dead, when
# the pid is alive with another start time (pid reuse), or when holder.json is missing or empty and the directory is
# older than 10 s. A stale lock is taken over inside a guard directory "<lock>.takeover" (itself stale after 30 s),
# after re-reading the holder, so exactly one contender removes it. `kill -9` of a holder frees its lock.
hh_alive()  { /bin/ps -p "$1" >/dev/null 2>&1; }
# ps prints a start time in the caller's locale (mar.  6 oct. in fr_FR, Tue Oct  6 in C): one fixed format, or a time recorded under
# one locale never matches under another and a live session reads as gone
hh_lstart() { local s; s=$(LC_ALL=C /bin/ps -o lstart= -p "$1" 2>/dev/null); s=${s#"${s%%[![:space:]]*}"}; printf '%s\n' "${s%"${s##*[![:space:]]}"}"; }   # built-ins only: the away checks read it
# A start time recorded by 0.2.0 is in the caller's locale, one recorded now is C. hh_lstart_local reads the caller's form;
# hh_lstart_is <pid> <recorded>: 0 when the recorded time is that process's in the C form, else (one more ps, only then) in the
# caller's form. Pid reuse still needs the same second, so this is no looser than one fixed form. Every comparison uses it.
hh_lstart_local() { local s; s=$(/bin/ps -o lstart= -p "$1" 2>/dev/null); s=${s#"${s%%[![:space:]]*}"}; printf '%s\n' "${s%"${s##*[![:space:]]}"}"; }
hh_lstart_is() {
  local s
  [ -n "${1:-}" ] && [ -n "${2:-}" ] || return 1
  [ "$(hh_lstart "$1")" = "$2" ] && return 0
  s=$(hh_lstart_local "$1"); [ "$s" = "$2" ]
}
# hh_lstart_fp <time>: a recorded start time's language-free numbers, "HH:MM:SS YYYY D" (day without a leading zero), or nothing. Its
# one HH:MM:SS token, its one 4-digit year and its one standalone 1-2 digit day; exactly one of each, or there is no fingerprint (a
# day written "6." has none). Languages differ in the words and their order ("Tue  6 Oct", "mar  6 ott", "Tue Oct  6") but not in these.
hh_lstart_fp() {
  local w t="" y="" d="" nt=0 ny=0 nd=0 ws
  IFS=' ' read -r -a ws <<< "$1"
  for w in ${ws[@]+"${ws[@]}"}; do
    case "$w" in
      [0-9][0-9]:[0-9][0-9]:[0-9][0-9]) t=$w; nt=$((nt + 1)) ;;
      [0-9][0-9][0-9][0-9]) y=$w; ny=$((ny + 1)) ;;
      [0-9]|[0-9][0-9]) d=$((10#$w)); nd=$((nd + 1)) ;;
    esac
  done
  [ "$nt" = 1 ] && [ "$ny" = 1 ] && [ "$nd" = 1 ] && printf '%s %s %s\n' "$t" "$y" "$d"
}
hh_is_claude() {  # hh_is_claude <pid>: 0 when the process is Claude Code's, which hivehouse stops only in hh_stop_hung (below)
  local args first second   # by argv: macOS ps reports comm from argv0 as well, so it would be the same reading
  args=$(/bin/ps -o args= -p "$1" 2>/dev/null) || return 1
  first=${args%% *}; second=${args#* }; second=${second%% *}
  [ "${first##*/}" = claude ] && return 0
  case "${first##*/}" in node|bash|sh|zsh) [ "${second##*/}" = claude ] && return 0 ;; esac   # run by an interpreter
  case "$args" in *@anthropic-ai/claude-code/*) return 0 ;; esac
  return 1
}
hh_dir_age() {  # seconds since the directory was last modified
  local m; m=$(stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null) || return 1
  echo $(( $(date +%s) - m ))
}
# A holder record names its process's start time twice: `lstart` in the caller's locale, as 0.2.0 reads it, and `lstart_c` in C. The
# slot is shared by every project on the machine, and a session keeps running the plugin version it was started with until it is
# restarted, so after any upgrade 0.2.0 and 0.3.0 meet in one lock: a 0.2.0 reader that finds a C-form lstart reads a live holder as
# gone and takes its lock. A 0.3.0 reader accepts either field.
hh_holder_json() {  # hh_holder_json <pid> [extra json object] -> the holder record
  local x="${2:-}"; [ -n "$x" ] || x='{}'
  jq -nc --argjson pid "$1" --arg l "$(hh_lstart_local "$1")" --arg lc "$(hh_lstart "$1")" --argjson c "$(date +%s)" --argjson x "$x" \
    '{pid:$pid,lstart:$l,lstart_c:$lc,created:$c} + $x'
}
# hh_lock_stale <lock>: 0 when the holder is gone. A dead pid is stale whatever the record says. A live pid is the holder when either
# record matches it exactly. Otherwise the record is judged by its language-free numbers (hh_lstart_fp): the holder when they equal
# the pid's own, stale (pid reuse) when they differ. A record with no fingerprint (junk, empty) is busy: not knowing is never a reason
# to take a live holder's lock. Words are not compared: en_GB, it_IT and pt_PT print the same shape in different languages.
hh_lock_stale() { hh_record_gone "$1/holder.json" "$1"; }
# hh_record_gone <record file> <path whose age judges a record with no pid>: 0 when the process the record names is gone (the
# rules above), 1 when it is there or cannot be told; a record with no pid is gone once the path is older than 10 s.
hh_record_gone() {
  local h="$1" pid ls lc age r fp cfp any=0
  pid=$(hh_json_get "$h" .pid); ls=$(hh_json_get "$h" .lstart); lc=$(hh_json_get "$h" .lstart_c)
  if [ -z "$pid" ]; then age=$(hh_dir_age "$2") || return 1; [ "$age" -gt 10 ]; return; fi
  hh_alive "$pid" || return 0
  hh_lstart_is "$pid" "$lc" && return 1
  hh_lstart_is "$pid" "$ls" && return 1
  cfp=$(hh_lstart_fp "$(hh_lstart "$pid")")
  for r in "$lc" "$ls"; do
    fp=$(hh_lstart_fp "$r"); [ -n "$fp" ] || continue
    [ "$fp" = "$cfp" ] && return 1
    any=1
  done
  [ "$any" = 1 ]
}
hh_lock_try() {  # hh_lock_try <lock> <holder json>: 0 taken, 1 busy
  local lock="$1" json="$2" guard age snap
  mkdir -p "$(dirname "$lock")"
  if mkdir "$lock" 2>/dev/null; then printf '%s\n' "$json" > "$lock/holder.json"; return 0; fi
  snap=$(cat "$lock/holder.json" 2>/dev/null)
  hh_lock_stale "$lock" || return 1
  guard="$lock.takeover"
  if ! mkdir "$guard" 2>/dev/null; then
    age=$(hh_dir_age "$guard") || return 1
    [ "$age" -gt 30 ] || return 1
    rmdir "$guard" 2>/dev/null; mkdir "$guard" 2>/dev/null || return 1
  fi
  if [ "$(cat "$lock/holder.json" 2>/dev/null)" != "$snap" ] || ! hh_lock_stale "$lock"; then
    rmdir "$guard" 2>/dev/null; return 1   # somebody else took it over first
  fi
  mv "$lock" "$lock.stale.$$" 2>/dev/null && rm -rf "${lock:?}.stale.$$"
  if mkdir "$lock" 2>/dev/null; then
    printf '%s\n' "$json" > "$lock/holder.json"; rmdir "$guard" 2>/dev/null; return 0
  fi
  rmdir "$guard" 2>/dev/null; return 1
}
hh_lock_hand() {  # hh_lock_hand <lock> <pid>: a lock this process took now names the detached copy that goes on with the work and releases it
  hh_holder_json "$2" > "$1/holder.json.tmp$$" 2>/dev/null && mv "$1/holder.json.tmp$$" "$1/holder.json" 2>/dev/null
}
hh_lock_release() {  # hh_lock_release <lock> <pid>: removes the lock only when the record is that process's own
  local hp hl hc
  hp=$(hh_json_get "$1/holder.json" .pid); hl=$(hh_json_get "$1/holder.json" .lstart); hc=$(hh_json_get "$1/holder.json" .lstart_c)
  [ -n "$hp" ] && [ "$hp" = "$2" ] && { hh_lstart_is "$2" "$hc" || hh_lstart_is "$2" "$hl"; } || return 1
  local lk="${1:?}"; rm -rf "${lk:?}"
}
# The one writer of a project's team.json (hh-spawn registers and closes agents, hh-hub window sets a window): under the file's own lock,
# read it (an empty team when there is none), run the jq filter over it with the given jq arguments, write a temporary file, mv it in.
# Returns jq's status, or 4 when the lock stays held by a live process (said on stderr).
hh_team_edit() {  # hh_team_edit <project root> <jq filter> [jq arguments]...
  local root="$1" filt="$2" f lock i=0 cur rc tmp
  shift 2
  f="$root/$HH_STATE_DIR/team.json"; lock="$f.lock"; tmp="$f.tmp$$"
  until hh_lock_try "$lock" "$(hh_holder_json $$)"; do
    i=$((i + 1)); [ "$i" -lt 50 ] || { echo "$HH_PREFIX: team.json is locked by another hivehouse command; nothing was written" >&2; return 4; }
    sleep 0.1
  done
  cur='{"agents":[]}'; [ ! -f "$f" ] || cur=$(cat "$f")
  printf '%s' "$cur" | jq "$@" "$filt" > "$tmp" && mv "$tmp" "$f"; rc=$?
  rm -f "$tmp"; hh_lock_release "$lock" $$
  return $rc
}

# ---- the slot's queue. A caller that waits files queue/<epoch seconds, 10 digits>-<pid>.json (a holder record) and takes the slot
# only as the oldest live ticket; tickets of one second are served by pid, as a number.
hh_queue_order() {  # hh_queue_order <queue dir>: the ticket names, oldest first
  local n
  for n in $(/bin/ls -1 "$1" 2>/dev/null); do
    case "$n" in [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-*.json) ;; *) continue ;; esac
    case "${n%.json}" in *[!0-9-]*) continue ;; esac
    printf '%s\n' "$n"
  done | /usr/bin/sort -t- -k1,1 -k2,2n
}
hh_queue_live() {  # hh_queue_live <queue dir>: the live tickets, oldest first; a ticket whose process is gone is removed here
  local n
  for n in $(hh_queue_order "$1"); do
    if hh_record_gone "$1/$n" "$1/$n"; then rm -f "$1/$n"; else printf '%s\n' "$n"; fi
  done
}

# ---- idle detection ------------------------------------------------------------------------------------------------
# TIED TO THE CLAUDE CODE TERMINAL UI (checked against 2.1.x). When a release changes how the prompt box is drawn or how a
# dialog is drawn or worded, update hh_pane_dialog_up and HH_DIALOG_FOOTER. The prompt box is a rule, "❯", a no-break space
# and a placeholder (dim; it comes back after C-u and /clear), a rule, and status rows. A pane is idle when it is
# still, its last lines show an empty prompt, and no dialog is up (hh_pane_dialog_up, the one check).
# Claude Code's working line, above the prompt box while it works: a spinner glyph, a verb and an ellipsis, then the elapsed time
# and a detail in parentheses: "✳ Effecting… (3s · thinking)", "✽ Processing… (5m 29s · ↓ 7.2k tokens)" (hours as "1h 2m 3s",
# which no capture has shown yet). It starts at column 0: an indented line is reply text quoting one. Anything else is not a working
# line. What Claude Code may draw between the spinner and the prompt box is HH_WORKING_TRAILER_RE (a tip under the spinner, and the
# right-aligned notices seen in real captures); any other line there makes the screen unknown. Read by hh_pane_working_seconds.
HH_WORKING_RE='^(✳|✶|✻|✽|✢|·|\*) [A-Za-z-]+(…|\.\.\.) \(([0-9]+h )?([0-9]+m )?[0-9]+s( ·[^)]*)?\)[[:space:]]*$'
HH_WORKING_TRAILER_RE='^[[:space:]]*(⎿[[:space:]]+Tip: .*|Cursor disconnected|tmux focus-events off .*)$'
# The row of the prompt box's input line among a screen's lines (no escape codes, decoded), else -1: the row under the second-to-last
# rule, at column 0 with the prompt mark and no option digit, so a dialog's own two rules are not taken for the box.
HH_BOX_PERL='use utf8; sub box_row { my @r = grep { $_[$_] =~ /^\s*─{4,}/ } 0 .. $#_; return @r >= 2 && ($_[$r[-2] + 1] // "") =~ /^(?:│ ?)?[>❯](?!\s*\d\.)/ ? $r[-2] + 1 : -1 }
'
# Claude Code draws a placeholder dim, and with some themes (dark-ansi) its secondary text too: a dialog's footer and option digits,
# the elapsed time, its prompt mark while it works. So dim is dropped only from the box's input line down (the placeholder, the status
# rows), rule rows kept. A dim mark goes too when nothing else drawn is left on its row: a session at work, not an empty prompt.
# A light theme colours the placeholder instead, so such a prompt reads as not idle.
HH_CLEAN_PERL='use strict; use warnings; use utf8;
my ($dim, @lines, @plain) = (0);
while (defined(my $l = <STDIN>)) {
  $l =~ s/\xc2\xa0/ /g;
  my @parts;   # [text, drawn dim]; tmux writes only changes of style, so the state is carried from line to line
  for my $t (split /(\e\[[0-9;?]*[A-Za-z])/, $l) {
    if ($t !~ /^\e\[[0-9;?]*[A-Za-z]\z/) { push @parts, [$t, $dim] if length $t; next }
    next unless $t =~ /^\e\[([0-9;]*)m$/;
    my @p = split /;/, $1, -1; @p = (0) unless @p;
    while (@p) {
      my $c = shift(@p) || 0;
      if ($c == 38 || $c == 48 || $c == 58) { my $k = shift(@p) || 0; splice @p, 0, $k == 5 ? 1 : $k == 2 ? 3 : 0 }   # a colour
      elsif ($c == 2) { $dim = 1 } elsif ($c == 0 || $c == 22) { $dim = 0 }
    }
  }
  push @lines, \@parts;
  my $s = join "", map { $_->[0] } @parts; utf8::decode($s); chomp $s; push @plain, $s;
}
my $box = box_row(@plain);
for my $i (0 .. $#lines) {
  my @parts = @{ $lines[$i] };
  if ($box < 0 || $i < $box || $plain[$i] =~ /^\s*─{4,}/) { print map { $_->[0] } @parts; next }
  my $rest = join "", map { $_->[0] } grep { !$_->[1] } @parts; utf8::decode($rest);
  my $keep = $i == $box && $rest =~ /[^\s│]/;   # something is drawn on the input line, so its mark stays
  for my $p (@parts) {
    my ($t, $d) = @$p;
    if (!$d) { print $t; $keep = 0 if $t =~ /[^ \t\r\n]/ && $t ne "\xe2\x94\x82" }
    elsif ($keep && $t =~ /^((?:[ \t]|\xe2\x94\x82)*(?:>|\xe2\x9d\xaf))/) { print $1; $keep = 0 }
    elsif ($t =~ /\n$/) { print "\n" }
  }
}
'
hh_pane_clean() {  # a pane captured with -e on stdin: drop the placeholder and what else is dim from the input line down (HH_CLEAN_PERL), escapes, no-break spaces
  perl -e "$HH_BOX_PERL$HH_CLEAN_PERL"
}
hh_pane_text() { hh_tmux_on "${2:-}" capture-pane -p -e -J -t "$1" 2>/dev/null | hh_pane_clean; }   # hh_pane_text <pane> [socket]
hh_pane_box() {  # a cleaned pane on stdin: the prompt box and what is below it (from the second-to-last rule), else all of it
  local text top
  text=$(cat)
  top=$(printf '%s\n' "$text" | grep -nE '^[[:space:]]*(─){4,}' | tail -2 | head -1 | cut -d: -f1)
  if [ "$(printf '%s\n' "$text" | grep -cE '^[[:space:]]*(─){4,}')" -ge 2 ] && [ -n "$top" ]; then
    printf '%s\n' "$text" | tail -n +"$top"
  else printf '%s\n' "$text"; fi
}
hh_pane_prompt_line() {  # a pane on stdin: the input line in its prompt box (the last line that starts with the prompt mark)
  hh_pane_clean | hh_pane_box | grep -E '^(│| )*(>|❯)' | tail -1
}
hh_prompt_squash() {  # stdin with every whitespace character and every box side (│) removed; bytes, whatever the locale
  LC_ALL=C sed -e $'s/\xe2\x94\x82//g' -e $'s/\xc2\xa0//g' | LC_ALL=C tr -d '[:space:]'
}
hh_pane_prompt_text() {  # a pane on stdin: what the prompt box holds, squashed (hh_prompt_squash): from the last line that starts with the prompt mark, minus the mark, down to the box's bottom rule. Claude Code wraps a long input inside the box: the continuation lines start with two spaces and no mark, and a word-wrapped line ends in spaces
  hh_pane_clean | hh_pane_box | perl -e '
    my @l = <STDIN>; my $s = -1;
    for my $i (0 .. $#l) { $s = $i if $l[$i] =~ /^(?:\xe2\x94\x82| )*(?:>|\xe2\x9d\xaf)/ }
    exit 0 if $s < 0;
    for my $i ($s .. $#l) { last if $i > $s && $l[$i] =~ /^\s*(?:\xe2\x94\x80){4,}/; my $t = $l[$i]; $t =~ s/^(?:\xe2\x94\x82| )*(?:>|\xe2\x9d\xaf)// if $i == $s; print $t }
  ' | hh_prompt_squash
}
# Where a dialog stands, on a cleaned pane. The prompt box, when there is one, and the status rows below it are dropped: its
# first line starts at column 0 with the prompt mark and no option digit, so a dialog's own two rules are not taken for it.
# Then blank lines and rules are dropped. What remains must end in a footer (two lines when it wrapped; with a box below,
# one more row under it may be a notice), with a rule above it and a cursor row between them (indented, above a box), and no conversation line (column 0) on the way up. So a
# footer quoted in a reply is no dialog; a dialog drawn above an empty box is one.
# With a box, only a rule at column 0 tops a dialog: every dialog captured starts so, and what a reply quotes is indented or stands on
# the line of its mark. A dialog quoted at the end of a reply is told by that: up to the mark every line is indented two columns or more,
# and the block has a rule of its own. Where the two cannot be told apart the screen stays not idle: a block with no rule, one indented
# by less than two columns, and a quote whose first line has scrolled off.
# Exit 0 a dialog (prints how many lines lead up to and include its footer); 4 a dialog with no cursor row, on a screen with
# no box; 2 a cursor row under a rule above the box with no footer known here: not typed into, not read; 3 a box and no
# dialog; 1 no box and no dialog.
HH_DIALOG_UP_PERL='use strict; use warnings; use utf8;
binmode(STDIN, '\'':utf8'\''); binmode(STDOUT, '\'':utf8'\'');
my ($footer) = @ARGV; utf8::decode($footer);
my @l = map { my $s = $_; $s =~ s/\s+$//; $s } <STDIN>;
my @rules = grep { $l[$_] =~ /^\s*─{4,}/ } 0 .. $#l;
my $box = box_row(@l) >= 0;
my $end = $box ? $rules[-2] - 1 : $#l;
my $blank = sub { $_[0] eq "" || $_[0] =~ /^\s*[─▔]{4,}/ };
$end-- while $end >= 0 && $blank->($l[$end]);
my $mark = qr/^[⏺⎿✻✳✽✢✶]/;
my $is = sub { $_[0] =~ /(?:$footer)/i && $_[0] !~ $mark && $_[0] !~ /^❯ (?!\s*\d\.)/ };   # nor the line the owner sent
my $F = -1;
# the last row; else, with a box below, the one above a single row that may be a notice (cut short, at any indentation);
# else a wrapped footer
if ($end >= 0 && $is->($l[$end])) { $F = $end }
elsif ($box && $end > 0 && $l[$end] !~ $mark) {
  my $i = $end - 1;
  $i-- while $i >= 0 && $blank->($l[$i]);
  $F = $i if $i >= 0 && $is->($l[$i]);
}
$F = $end if $F < 0 && $end > 0 && $l[$end] !~ $mark && $is->("$l[$end - 1] $l[$end]");
my $above = 0;   # a rule or a cursor row above the footer, before the conversation
my $top = $box ? qr/^[─▔]{4,}/ : qr/^\s*[─▔]{4,}/;   # a rule that can top a dialog
# quoted($i): the lines below mark line $i, down to the footer, are a block that the reply holds
my $quoted = sub {
  my ($i) = @_;
  return 0 unless $box && $l[$i] =~ /^⏺/;
  my @b = grep { $_ ne "" } @l[$i + 1 .. $F];
  return !(grep { !/^\s\s/ } @b) && ($l[$i] =~ /^⏺\s*[─▔]{4,}/ || grep { /^\s+[─▔]{4,}/ } @b);
};
if ($F >= 0) {
  my $row = 0;
  for (my $i = $F - 1; $i >= 0; $i--) {
    if ($l[$i] =~ $top) { if ($row) { print $F + 1, "\n"; exit 0 } $above = 1; next }
    exit 3 if $l[$i] =~ $mark && $quoted->($i);
    last if $l[$i] =~ $mark;
    $above = 1 if $l[$i] =~ /^\s*(?:│ ?)?❯\s*\S/;
    $row = 1 if $l[$i] =~ ($box ? qr/^\s+(?:│ ?)?❯\s*\S/ : qr/^\s*(?:│ ?)?❯\s*\S/);   # with a box, a cursor row is indented
  }
  exit 2 if $row && $box;   # its top rule is not on the screen: not typed into, not read
}
unless ($box) {
  # no box, so something replaced it: a footer as the last row with a rule or a cursor row above, or one between the last two rules
  exit 4 if $above || @rules >= 2 && grep { $is->($_) } @l[$rules[-2] .. $rules[-1]];
  # a bare screen, with no line of the conversation on it: a footer or the trust words as its last row are enough
  exit 4 if $end >= 0 && $l[$end] =~ /(?:$footer|I trust this folder)/i && !grep { $_ =~ $mark } @l;
  exit 1;
}
my $row = 0;
for (my $i = $end; $i >= 0; $i--) {
  if ($l[$i] =~ $top) { exit 2 if $row; next }
  last if $l[$i] =~ $mark;
  $row = 1 if $l[$i] =~ /^\s+❯\s*\S/;   # indented as a dialog draws its cursor row; an echoed line is not
}
exit 3;
'
hh_pane_dialog_up() {  # a cleaned pane on stdin: see HH_DIALOG_UP_PERL
  perl -e "$HH_BOX_PERL$HH_DIALOG_UP_PERL" -- "$HH_DIALOG_FOOTER"
}
hh_pane_idle_text() {  # a cleaned pane on stdin: 0 an empty prompt and no dialog, 1 no empty prompt, 3 a dialog is up
  local text
  text=$(hh_pane_clean)   # idempotent: callers may hand it a cleaned pane or a raw one
  printf '%s\n' "$text" | hh_pane_dialog_up >/dev/null
  case $? in
    0|4) return 3 ;;
    2) return 1 ;;
  esac
  printf '%s\n' "$text" | grep -v '^[[:space:]]*$' | tail -6 | grep -Eq '^(│| )*(>|❯)( |│)*$'
}
hh_pane_working_seconds() {  # a pane on stdin: the elapsed seconds on Claude Code's working line, or fails ("unknown": no such line)
  # The working line must be the last non-blank line above the prompt box, apart from HH_WORKING_TRAILER_RE lines under it: a line
  # quoted in the conversation, one in the footer, or one with other text after it is not the session's own. Not seeing the box is
  # unknown too. An unknown screen is never working and never hung.
  local text top lines line ts t secs=0
  text=$(hh_pane_clean)
  [ "$(printf '%s\n' "$text" | grep -cE '^[[:space:]]*(─){4,}')" -ge 2 ] || return 1
  top=$(printf '%s\n' "$text" | grep -nE '^[[:space:]]*(─){4,}' | tail -2 | head -1 | cut -d: -f1)
  lines=$(printf '%s\n' "$text" | head -n "$((top - 1))" | grep -v '^[[:space:]]*$')
  while printf '%s\n' "$lines" | tail -1 | grep -qE "$HH_WORKING_TRAILER_RE"; do lines=$(printf '%s\n' "$lines" | sed '$d'); done
  line=$(printf '%s\n' "$lines" | tail -1 | grep -E "$HH_WORKING_RE")
  [ -n "$line" ] || return 1
  ts=$(printf '%s' "$line" | sed -E 's/^[^(]*\(([0-9hms ]*s)( ·[^)]*)?\)[[:space:]]*$/\1/')
  for t in $ts; do
    case "$t" in
      *h) secs=$((secs + ${t%h} * 3600)) ;;
      *m) secs=$((secs + ${t%m} * 60)) ;;
      *s) secs=$((secs + ${t%s})) ;;
    esac
  done
  printf '%s\n' "$secs"
}
# tmux answers for a pane that does not exist (3.7b exits 0 and prints an empty id), so only an id says the pane is there
hh_pane_there() {  # hh_pane_there <socket, or empty for hivehouse's own server> <pane>
  [ -n "$(hh_tmux_on "$1" display-message -p -t "$2" '#{pane_id}' 2>/dev/null)" ]
}
# wait_idle <pane> <seconds still> <max seconds> [socket]: 0 idle, 1 timed out, 3 a dialog on screen (the caller tells the
# orchestrator; nothing here ever types into a pane). A dialog that has been still as long as idle must be is told then,
# not waited out: it does not go away by itself.
# HH_IDLE_WHY: after a wait that failed, what the last look showed, for the message that says it (hh_idle_why); else empty.
hh_idle_why() { [ -z "${HH_IDLE_WHY:-}" ] || printf '; last look: %s' "$HH_IDLE_WHY"; }
hh_idle_reason() {  # hh_idle_reason <cleaned pane> <hh_pane_idle_text's answer on it>: why that pane was not taken for idle
  local up text=""
  if printf '%s\n' "$1" | hh_pane_working_seconds >/dev/null; then echo "the pane shows a working line"; return 0; fi
  # text counts only where there is a prompt box to hold it; it is never quoted: it may be the owner's half-written message
  printf '%s\n' "$1" | hh_pane_dialog_up >/dev/null; up=$?
  case "$up" in 2|3) text=$(printf '%s\n' "$1" | hh_pane_prompt_text) ;; esac
  if [ -n "$text" ]; then echo "there is unsent text in its prompt (it is left as it is)"
  elif [ "$2" -eq 0 ]; then echo "the screen kept changing"
  else echo "no empty prompt found"; fi
}
wait_idle() {
  local prev="" cur text="" still=0 waited=0 rc=1
  HH_IDLE_WHY=""
  while [ "$waited" -lt "$3" ]; do
    hh_pane_there "${4:-}" "$1" || { HH_IDLE_WHY="the pane is gone"; return 1; }
    text=$(hh_pane_text "$1" "${4:-}")
    cur=$(printf '%s' "$text" | shasum)
    if [ "$cur" = "$prev" ]; then still=$((still + 1)); else still=0; fi
    prev="$cur"
    printf '%s\n' "$text" | hh_pane_idle_text; rc=$?
    [ "$still" -ge "$2" ] && [ "$rc" -eq 0 ] && return 0
    [ "$still" -ge "$2" ] && [ "$rc" -eq 3 ] && return 3
    sleep 1; waited=$((waited + 1))
  done
  [ "$rc" -eq 3 ] && return 3
  HH_IDLE_WHY=$(hh_idle_reason "$text" "$rc")
  return 1
}

# One rotation of an agent at a time: a second would wait for the same idle pane and type /clear into the session the first had just
# restarted. The lock is team/<agent>/rotate.lock; the caller releases it (hh_lock_release) as its rotation ends.
hh_rotate_lock() {  # hh_rotate_lock <project root> <agent>: taken for this process, else logs it and exits 4
  local l="$1/$HH_STATE_DIR/team/$2/rotate.lock"
  hh_lock_try "$l" "$(hh_holder_json $$)" && return 0
  printf '%s pending %s (nothing sent)\n' "$(hh_now)" "$2" >> "$1/$HH_STATE_DIR/rotate.log"
  hh_die 4 "a rotation, a close or the watcher's continue line is already pending for $2 (process $(hh_json_get "$l/holder.json" .pid)): nothing was started"
}
# Who types the pickup line after a clear. A rotation leaves a note, the Claude pid it is for, while its pickup line is owed by
# somebody else than itself: from its start until it types its own /clear, and again after it has failed. A
# session cleared while the note is there gets the line from the SessionStart hook. Whoever renames the note away owes the line, so
# there is exactly one.
hh_rotate_claim() { mv "$1" "$1.$$" 2>/dev/null && rm -f "$1.$$"; }   # hh_rotate_claim <note>: 0 for the one caller that took it
hh_rotate_owed() {  # hh_rotate_owed <note>: 0, once, when the note is for the Claude above this process
  local a
  [ -f "$1" ] || return 1
  a=$(hh_claude_ancestor) && [ "$(cat "$1" 2>/dev/null)" = "$a" ] || return 1
  hh_rotate_claim "$1"
}
# The hook put the line in the cleared session's context: the log's last word is that, not the failure before it. It is "given" and not
# "rotated", since nothing typed it and nothing says a turn started on it.
hh_rotate_given() {  # hh_rotate_given <rotate.log> <name>
  printf '%s given %s (the session hook put the pickup line in context; nothing says a turn started)\n' "$(hh_now)" "$2" >> "$1"
}
# Did the line reach session <id>? Its transcript holds it as, or inside, a user entry, or, typed while a turn was starting, as a
# queued_command attachment of the person at the pane (seen in Claude Code 2.1.354). A typed slash command is recorded with its
# arguments apart from its name, so the arguments are what is looked for.
hh_pickup_seen() {  # hh_pickup_seen <session id> <typed line>
  local t n="$2"
  case "$n" in /*) n=${n#* } ;; esac
  n=${n:0:80}
  t=$(hh_session_transcript "$1") || return 1
  "${HH_JQ:-jq}" -e -n --arg n "$n" 'first(inputs
      | if .type == "user" then .message.content
        elif .type == "attachment" and .attachment.type == "queued_command" and (.attachment.origin.kind // "human") == "human" then .attachment.prompt
        else empty end
      | if type == "string" then . else ([.[]? | .text? // empty] | join("")) end | select(contains($n))) | true' "$t" >/dev/null 2>&1
}
# THE one rotation of a pane, for hh-rotate (an agent) and hh-hub rotate (the hub): wait until the pane is idle, check it is still the
# one that was recorded, type /clear, wait until Claude Code's record of that process shows a new session id, type the pickup line, and
# wait until the new session's transcript holds it. Nothing is typed into a pane that is busy, shows a dialog, or is no longer the
# recorded one (a pane id is handed out again by a restarted tmux server, and an owner's shell outlives its Claude); the identity is
# checked again before every send, since the wait for an idle pane can last minutes. Without a session record before the /clear nothing
# can be confirmed: the rotation goes on by the screen alone and HH_ROTATE_UNCONFIRMED is 1.
#   hh_rotate_pane <pane> <socket, or empty> <still s> <max s> <settle s> <verify cmd> <pickup cmd> [<claude pid> [<note>]]
# <verify cmd> returns 0 while the pane is still the recorded one (it says so itself when not); <pickup cmd> prints the line to send,
# asked after the clear. Returns 0 rotated; 1 never idle (nothing sent); 5 a dialog (nothing sent); 6 not the recorded pane (nothing
# sent); 7 cleared but never idle again (pickup line not sent); 8 the /clear did not take effect (pickup line not sent); 9 the pickup
# line was typed, once, and the new session does not show it; 10 the session was cleared since the rotation was asked for (nothing sent).
HH_ROTATE_UNCONFIRMED=0
hh_rotate_pane() {
  local rc
  HH_ROTATE_TOOK=0
  hh_rotate_steps "$@"; rc=$?
  # a note this rotation took itself goes back after a failure, so that the next clear still gets the line from the hook. A note it
  # never took is as it should be: still there, or taken by the hook, which has then given the line. 8 has put it back already.
  case "$rc" in 0|8) ;; *) [ "$HH_ROTATE_TOOK" = 0 ] || printf '%s\n' "$8" > "$9" ;; esac
  return "$rc"
}
hh_rotate_steps() {
  local pane="$1" sock="$2" still="$3" max="$4" settle="$5" verify="$6" pickup="$7" cpid="${8:-}" note="${9:-}" rc seen new="" line i
  HH_ROTATE_UNCONFIRMED=0
  seen=$(hh_session_record "$cpid" .sessionId)   # the session the rotation was asked for
  [ -n "$seen" ] || HH_ROTATE_UNCONFIRMED=1
  [ -z "$note" ] || { mkdir -p "${note%/*}"; printf '%s\n' "$cpid" > "$note"; }   # owed until this rotation types its own /clear
  wait_idle "$pane" "$still" "$max" "$sock"; rc=$?
  case "$rc" in 0) ;; 3) return 5 ;; *) return 1 ;; esac
  "$verify" || return 6
  # cleared by hand, or by an earlier rotation's late /clear, while this one waited: that session has been cleared already
  new=$(hh_session_record "$cpid" .sessionId)
  [ -z "$seen" ] || [ -z "$new" ] || [ "$new" = "$seen" ] || return 10
  if [ -n "$note" ]; then
    hh_rotate_claim "$note" || return 10   # the session hook took it: a clear ran just now and the line is given
    HH_ROTATE_TOOK=1
  fi
  hh_tmux_on "$sock" send-keys -t "$pane" -l '/clear'; hh_tmux_on "$sock" send-keys -t "$pane" Enter
  sleep "$settle"
  # the UI left /clear on the input line (the last non-blank line of the pane is the footer): clear it and type it again, once
  if hh_pane_text "$pane" "$sock" | hh_pane_prompt_line | grep -Eq '^(│| )*(>|❯) */clear[[:space:]]*$'; then
    "$verify" || return 6
    hh_tmux_on "$sock" send-keys -t "$pane" C-u
    hh_tmux_on "$sock" send-keys -t "$pane" -l '/clear'; hh_tmux_on "$sock" send-keys -t "$pane" Enter
    sleep "$settle"
  fi
  if [ -n "$seen" ]; then
    i=0
    while new=$(hh_session_record "$cpid" .sessionId); [ -z "$new" ] || [ "$new" = "$seen" ]; do
      if [ "$i" -ge "$max" ]; then
        [ -z "$note" ] || printf '%s\n' "$cpid" > "$note"   # the /clear may still run: the session is then given its line by the hook
        new=$(hh_session_record "$cpid" .sessionId)
        # ...unless it ran just now, before the note was back: then this rotation goes on and types it
        [ -n "$new" ] && [ "$new" != "$seen" ] && hh_rotate_claim "$note" && break
        return 8
      fi
      hh_pane_there "$sock" "$pane" || return 1
      sleep 1; i=$((i + 1))
    done
  fi
  wait_idle "$pane" 2 "$max" "$sock" || return 7
  "$verify" || return 6
  line=$("$pickup")
  hh_tmux_on "$sock" send-keys -t "$pane" -l "$line"
  hh_tmux_on "$sock" send-keys -t "$pane" Enter
  [ -n "$seen" ] || return 0
  i=0
  until hh_pickup_seen "$(hh_session_record "$cpid" .sessionId)" "$line"; do
    [ "$i" -lt "$max" ] || return 9
    hh_pane_there "$sock" "$pane" || return 1
    sleep 1; i=$((i + 1))
  done
}

# The owner's statusLine as Claude Code picks it for a session started in <dir>: managed settings, then the project's
# local file, then the project's own, then the user's (checked against Claude Code 2.1.286). Prints the statusLine object,
# or nothing when none is set. HH_MANAGED_SETTINGS names the managed file (tests point it elsewhere).
hh_managed_settings() {
  if [ -n "${HH_MANAGED_SETTINGS:-}" ]; then echo "$HH_MANAGED_SETTINGS"
  elif [ "$(uname)" = Darwin ]; then echo "/Library/Application Support/ClaudeCode/managed-settings.json"
  else echo "/etc/claude-code/managed-settings.json"; fi
}
hh_owner_statusline() {  # hh_owner_statusline <session cwd>
  local f
  for f in "$(hh_managed_settings)" "$1/.claude/settings.local.json" "$1/.claude/settings.json" "$(hh_claude_dir)/settings.json"; do
    [ -f "$f" ] && jq -ce '.statusLine | select(type == "object")' "$f" 2>/dev/null && return 0
  done
  return 0
}

# The --settings value every session hivehouse starts (an agent, an orchestrator the hub starts) is launched with: its statusLine is
# hh-statusline, which keeps Claude Code's own window reading in <agent dir>/context.json for hh-context, then runs the owner's
# statusLine. The owner's command rides in the value as one quoted argument; it is never kept in a file an away session can write, and
# a statusline.json left in the folder (0.5.2 wrote one) is removed. The owner's other statusLine keys (padding and the like) are kept.
hh_agent_settings() {  # hh_agent_settings <bin dir> <session cwd> <agent dir>
  local o; o=$(hh_owner_statusline "$2")
  rm -f "$3/statusline.json" "$3/context.json"
  jq -nc --argjson o "${o:-null}" --arg bin "$(cd "$1" && pwd -P)/hh-statusline" --arg dir "$3" \
    '{statusLine: (($o // {}) + {type: "command", command: ([$bin, $dir] + (if (($o // {}).command | type) == "string" then [$o.command] else [] end) | map(@sh) | join(" "))})}'
}

# An agent's session record, .hivehouse/team/<agent>/session.json {session_id, transcript_path, source, at}: hh-context reads
# it. The one writer, for the SessionStart hook and for hh-spawn --self. Never writes for a bad agent name or into a tracked
# .hivehouse; the write is atomic. Returns 1 when nothing was written.
hh_write_session() {  # hh_write_session <project root> <agent> <session id> <transcript path> <source>
  local dir="$1/$HH_STATE_DIR/team/$2"
  hh_is_agent_name "$2" && [ -n "$3" ] || return 1
  [ -z "$(git -C "$1" ls-files -- "$HH_STATE_DIR" 2>/dev/null)" ] || return 1
  mkdir -p "$dir" 2>/dev/null || return 1
  jq -nc --arg s "$3" --arg t "$4" --arg src "$5" --arg at "$(hh_now)" '{session_id:$s, transcript_path:$t, source:$src, at:$at}' \
    > "$dir/session.json.tmp$$" 2>/dev/null && mv "$dir/session.json.tmp$$" "$dir/session.json" || { rm -f "$dir/session.json.tmp$$"; return 1; }
}

# What a session has used of its context, read from its transcript (Claude Code's own format, undocumented: this is the one place it is read
# for this): the last main-conversation assistant line that carries usage (a sidechain's or a synthetic line would read as another agent's,
# or as zero), its input, cache and output tokens added. Prints nothing when there is none. hh-context and hh-hub context both read it here.
hh_transcript_used() {  # hh_transcript_used <transcript file>
  jq -c 'select(.type == "assistant" and .message.model != "<synthetic>" and (.isSidechain // false) == false)
      | .message.usage | (.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.output_tokens // 0)
      | select(. > 0)' "$1" 2>/dev/null | tail -1
}
# A reading against a window nobody measured: tokens over a window that was only assumed are no percent (a 1M session read 158-188).
hh_assumed_level() {  # hh_assumed_level <used tokens> <assumed window>
  [ "$1" -le "$2" ] || { echo "$1 tokens (window unknown)"; return 0; }
  echo "$(( $1 * 100 / $2 )) (window assumed $2)"
}
# The handoff an agent is sent back to: the path hh-spawn recorded with --handoff (a project that keeps it elsewhere), else the default
# under the state folder. A recorded path that is not an absolute path hivehouse will type is ignored, never typed.
hh_handoff_path() {  # hh_handoff_path <project root> <agent>
  local p; p=$(jq -r --arg a "$2" '[.agents[]? | select(.name == $a) | .handoff][0] // empty' "$1/$HH_STATE_DIR/team.json" 2>/dev/null)
  [ -z "$p" ] || { p=$(hh_handoff_resolve "$1" "$p" 2>/dev/null) && { printf '%s\n' "$p"; return 0; }; }
  printf '%s/%s/handoffs/%s.md\n' "$1" "$HH_STATE_DIR" "$2"
}
# hh_handoff_resolve <project root> <path>: the handoff path as it is typed and recorded: absolute (a relative one is taken from the project
# root), with no .., a path hivehouse will type, in a folder that exists, and inside the project (its root or one of its worktrees, links
# resolved). Prints it, or fails with the reason in HH_HANDOFF_WHY.
HH_HANDOFF_WHY=""; HH_HANDOFF_OUT=""
hh_handoff_resolve() {
  local root="$1" p="$2" dir real t
  HH_HANDOFF_WHY=""; HH_HANDOFF_OUT=""
  case "$p" in /*) ;; *) p="$root/$p" ;; esac
  case "/$p/" in */../*|*/./*) HH_HANDOFF_WHY="a handoff path has no . or .. in it: $2"; return 1 ;; esac
  [ ! -L "$p" ] || { HH_HANDOFF_WHY="the last part is a link (the template would be written through it): $p"; return 1; }
  hh_is_typed_path "$p" || { HH_HANDOFF_WHY="not a path hivehouse will type (letters, digits, / . _ - and space, at most 256): $p"; return 1; }
  dir=${p%/*}; [ -d "$dir" ] || { HH_HANDOFF_WHY="the folder does not exist: $dir"; return 1; }
  real="$(cd -P "$dir" && pwd -P)/${p##*/}"
  while IFS= read -r t; do
    t=$(cd -P "$t" 2>/dev/null && pwd -P) || continue   # git writes a worktree's path as it was typed: /var is /private/var
    case "$real" in "$t"/*) HH_HANDOFF_OUT=$real; printf '%s\n' "$real"; return 0 ;; esac
  done < <(printf '%s\n' "$(cd -P "$root" && pwd -P)"; git -C "$root" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
  HH_HANDOFF_WHY="a handoff lives inside the project (its folder or one of its worktrees): $real"; return 1
}
# The hooks' one question: is this process the Claude hivehouse registered for the tmux pane it runs in? The project and agent come from the
# registry hh-spawn wrote, never from the cwd. 0 with HK_PROJECT and HK_AGENT set; 1 otherwise, and nothing is said. The registry file must
# still describe THIS pane: a restarted tmux server hands out pane ids again, and a file with no identity (an older format) proves nothing.
# Another pane, or no identity, removes the stale file; a tmux that cannot answer proves nothing either way, so the file stays. The nearest
# Claude above the caller must be the recorded one (--self recorded the Claude that called it, the pane's own process being the owner's
# shell; a spawned agent's pane runs claude itself, so its pane process is the record). A recorded Claude that is gone makes the file
# stale and it is removed. One that is alive but is not the nearest is a nested run (a `claude -p` from the agent's own Bash, which
# inherits the pane): nothing is written and the file stays, for the session it belongs to. /clear keeps the process.
HK_PROJECT=""; HK_AGENT=""
hh_hook_session() {
  local socket reg same cpid cstart anc
  HK_PROJECT=""; HK_AGENT=""
  [ -n "${TMUX:-}" ] && [ -n "${TMUX_PANE:-}" ] || return 1
  socket="${TMUX%%,*}"
  reg="$(hh_registry_dir)/$(hh_pane_key "$socket" "$TMUX_PANE").json"
  [ -f "$reg" ] || return 1
  HK_PROJECT=$(hh_json_get "$reg" .project); HK_AGENT=$(hh_json_get "$reg" .agent)
  [ -n "$HK_PROJECT" ] && [ -n "$HK_AGENT" ] && [ -d "$HK_PROJECT" ] || { HK_PROJECT=""; HK_AGENT=""; return 1; }
  hh_pane_is "$socket" "$TMUX_PANE" "$(hh_json_get "$reg" .pane_pid)" "$(hh_json_get "$reg" .pane_started)"; same=$?
  [ "$same" -ne 2 ] || { HK_PROJECT=""; HK_AGENT=""; return 1; }
  [ "$same" -eq 0 ] || { rm -f "$reg"; HK_PROJECT=""; HK_AGENT=""; return 1; }
  cpid=$(hh_json_get "$reg" .claude_pid); cstart=$(hh_json_get "$reg" .claude_started)
  [ -n "$cpid" ] || { cpid=$(hh_json_get "$reg" .pane_pid); cstart=$(hh_json_get "$reg" .pane_started); }
  hh_claude_is "$cpid" "$cstart" || { rm -f "$reg"; HK_PROJECT=""; HK_AGENT=""; return 1; }
  anc=$(hh_claude_ancestor) && [ "$anc" = "$cpid" ] || { HK_PROJECT=""; HK_AGENT=""; return 1; }
  return 0
}
# A session Claude Code runs as a background job has no pane of its own: the pane it was started from may hold another conversation.
# Only the positive sign counts, its command line "claude bg-spare" (tried with a stand-in only); anything else is an ordinary session.
hh_bg_job() {  # hh_bg_job <claude pid>
  local a; a=" $(/bin/ps -ww -o command= -p "$1" 2>/dev/null) "
  case "$a" in *"/claude bg-spare "*|" claude bg-spare "*) return 0 ;; esac
  return 1
}
# The hub's work folder (the one holding $HH_HUB_DIR/): $HH_HUB when set, else the nearest folder above the cwd that holds one. Prints it, or fails
# with the reason in HH_HUB_WHY. hh-hub and the Stop hook both find the hub here.
HH_HUB_WHY=""
hh_hub_find() {
  local d; HH_HUB_WHY=""
  if [ -n "${HH_HUB:-}" ]; then
    [ -d "$HH_HUB/$HH_HUB_DIR" ] || { HH_HUB_WHY="HH_HUB holds no $HH_HUB_DIR/: $HH_HUB"; return 1; }
    (cd "$HH_HUB" && pwd -P); return
  fi
  d=$(pwd -P)
  while :; do
    [ -d "$d/$HH_HUB_DIR" ] && [ ! -L "$d/$HH_HUB_DIR" ] && { printf '%s\n' "$d"; return 0; }
    [ "$d" = / ] && break; d=${d%/*}; [ -n "$d" ] || d=/
  done
  HH_HUB_WHY="no hub here: run hh-hub init in your work folder"; return 1
}
# The window the hub's level is read against: hub.json's, which hh-hub self recorded (printed with "recorded"), else the assumed
# $HH_WINDOW_DEFAULT (printed with "guess"). The one place that is decided: the level and the Stop hook's "a guess never asks" both use it.
hh_hub_window() {  # hh_hub_window <hub root>: "<recorded|guess> <window>"
  local rw; rw=$(hh_json_get "$1/$HH_HUB_DIR/hub.json" .window)
  if hh_is_number "$rw" && [ "$rw" -gt 0 ]; then echo "recorded $rw"; else echo "guess $HH_WINDOW_DEFAULT"; fi
}
# The hub's own session id: the session record of the recorded Claude (a /clear changes the id there), else the id hh-hub self recorded. The one
# place it is decided; the level and the Stop hook's "is this the hub's own session" both ask it.
hh_hub_session() {  # hh_hub_session <hub root>
  local hf="$1/$HH_HUB_DIR/hub.json" sid="" pid
  # the record of the pid counts only while that pid is still the recorded Claude: after a restart another one can hold it
  pid=$(hh_json_get "$hf" .claude_pid)
  ! hh_claude_is "$pid" "$(hh_json_get "$hf" .claude_started)" || sid=$(hh_session_record "$pid" .sessionId)
  [ -n "$sid" ] || sid=$(hh_json_get "$hf" .session_id)
  printf '%s' "$sid"
}
# The hub's own level, the one reading `hh-hub context` and the Stop hook share: its session's transcript (the session record of the recorded
# Claude, else the session id hh-hub self recorded), as a percent of <window> when one is given, else of hh_hub_window's. Prints "<n>" for a
# given window, else what hh_assumed_level prints. Fails with the reason in HH_HUB_WHY.
hh_hub_level() {  # hh_hub_level <hub root> [window] [session id, else the recorded hub's]
  local hf="$1/$HH_HUB_DIR/hub.json" sid tp used w
  HH_HUB_WHY=""
  sid=${3:-$(hh_hub_session "$1")}
  tp=$(hh_session_transcript "$sid") || { HH_HUB_WHY="no transcript is recorded for the hub's session: run hh-hub self"; return 1; }
  used=$(hh_transcript_used "$tp")
  [ -n "$used" ] || { HH_HUB_WHY="the hub's transcript has no usage line yet"; return 1; }
  if [ -n "${2:-}" ]; then echo $(( used * 100 / $2 )); return 0; fi
  w=$(hh_hub_window "$1")
  hh_assumed_level "$used" "${w#* }"
}
# The Stop hook's question for a session that is in no registry: is this process the hub hh-hub self recorded? 0 with HK_HUB_ROOT set when the
# Claude above the hook is the recorded process (same start time, still Claude) and the pane and tmux server are the recorded ones; anything
# else, or a tmux that cannot answer, is 1 and nothing is said.
HK_HUB_ROOT=""
hh_hook_hub() {
  local root hf
  HK_HUB_ROOT=""
  [ -n "${TMUX:-}" ] && [ -n "${TMUX_PANE:-}" ] || return 1
  root=$(hh_hub_find) || return 1; hf="$root/$HH_HUB_DIR/hub.json"
  [ -f "$hf" ] || return 1
  [ "$(hh_json_get "$hf" .socket)" = "${TMUX%%,*}" ] && [ "$(hh_json_get "$hf" .pane)" = "$TMUX_PANE" ] || return 1
  hh_pane_is "${TMUX%%,*}" "$TMUX_PANE" "$(hh_json_get "$hf" .pane_pid)" "$(hh_json_get "$hf" .pane_started)" || return 1
  hh_claude_is "$(hh_json_get "$hf" .claude_pid)" "$(hh_json_get "$hf" .claude_started)" || return 1
  [ "$(hh_claude_ancestor)" = "$(hh_json_get "$hf" .claude_pid)" ] || return 1
  HK_HUB_ROOT=$root
}
# The same question for a hub that is a background job: no pane to prove, so the process alone, with the positive sign.
hh_hook_bg_hub() {
  local root hf pid
  HK_HUB_ROOT=""
  root=$(hh_hub_find) || return 1; hf="$root/$HH_HUB_DIR/hub.json"
  [ -f "$hf" ] || return 1
  pid=$(hh_claude_ancestor) && [ "$pid" = "$(hh_json_get "$hf" .claude_pid)" ] || return 1
  hh_claude_is "$pid" "$(hh_json_get "$hf" .claude_started)" && hh_bg_job "$pid" || return 1
  HK_HUB_ROOT=$root
}
# Whether a Claude may act as the hub, by its launch environment: 0 it may (it carries no away marker, or it was launched with the marker
# for this hub), 1 it carries the marker and was not launched with HH_PROJECT=<hub root>, 2 its environment cannot be read while the owner
# is away. hh-hub asks it of its caller, and the session hook of a resumed Claude.
hh_marked_hub_ok() {  # hh_marked_hub_ok <hub root> <claude pid>
  local mrc prc
  hh_env_has "$2" HH_AWAY_BYPASS=1; mrc=$?
  case "$mrc" in
    1) return 0 ;;
    0) hh_env_has "$2" "HH_PROJECT=$1"; prc=$?; [ "$prc" -eq 0 ] || return 1 ;;
    *) ! hh_away_for_hub "$1" || return 2 ;;
  esac
}
# The caller rule of what types into a team's panes or writes the hub's records (hh-hub's such commands, a watcher pass): a caller under a
# Claude that carries the away marker must be the hub the start line launched. A caller with no Claude above it is for the caller to judge.
hh_only_marked_hub() {  # hh_only_marked_hub <hub root> <the command's words>: exits 4 when this caller's Claude is not that hub
  local cpid
  cpid=$(hh_claude_ancestor) || return 0
  hh_marked_hub_ok "$1" "$cpid"
  case "$?" in
    1) hh_die 4 "$2: this Claude carries the away marker but was not launched with HH_PROJECT=$1: only the hub that hh-hub away's start line launched may run it" ;;
    2) hh_die 4 "$2: this session's launch environment cannot be read, so the away marker cannot be checked: refused while the owner is away" ;;
  esac
}
# The SessionStart hook's update of hub.json, so that hh-hub rotate and the Stop hook still know the hub after `claude --resume` or a
# /clear, both of which make the record stale until the next hh-hub self. The recorded live Claude may record a new session id (a /clear
# gives one). Another process takes the record only when it is proven to be that hub resumed: the recorded Claude is gone, the session is
# the recorded one, the tmux server, pane and pane process are the recorded ones, the Claude runs inside that pane with no other Claude
# between (a `claude -p --resume` from a Claude's own Bash is not the hub), and the away marker rule holds. Anything else changes nothing.
hh_hub_reseat() {  # hh_hub_reseat <hub root> <session id of this start>
  local root="$1" sid="$2" hf pid rpid rstart pane ppid p i=0
  hf="$root/$HH_HUB_DIR/hub.json"
  [ -f "$hf" ] && [ -n "$sid" ] || return 1
  pid=$(hh_claude_ancestor) || return 1
  rpid=$(hh_json_get "$hf" .claude_pid); rstart=$(hh_json_get "$hf" .claude_started)
  [ -n "$rpid" ] || return 1
  if hh_claude_is "$rpid" "$rstart"; then
    [ "$pid" = "$rpid" ] && [ "$(hh_json_get "$hf" .session_id)" != "$sid" ] || return 1
    hh_hub_record "$hf" 'if (.session_id // "") != "" then .prior_session_id = .session_id else . end | .session_id = $sid' --arg sid "$sid"; return
  fi
  [ "$(hh_json_get "$hf" .session_id)" = "$sid" ] || return 1
  pane=$(hh_json_get "$hf" .pane); ppid=$(hh_json_get "$hf" .pane_pid)
  [ -n "$pane" ] && [ "${TMUX_PANE:-}" = "$pane" ] && [ -n "${TMUX:-}" ] && [ "${TMUX%%,*}" = "$(hh_json_get "$hf" .socket)" ] || return 1
  hh_pane_is "${TMUX%%,*}" "$pane" "$ppid" "$(hh_json_get "$hf" .pane_started)" || return 1
  p=$pid
  while [ "$p" != "$ppid" ]; do
    p=$(/bin/ps -o ppid= -p "$p" 2>/dev/null); p=${p//[[:space:]]/}; i=$((i + 1))
    [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null && [ "$i" -lt 64 ] || return 1
    ! hh_is_claude "$p" || return 1
  done
  hh_marked_hub_ok "$root" "$pid" || return 1
  hh_hub_record "$hf" '.claude_pid = $p | .claude_started = $s | .at = $at' --arg p "$pid" --arg s "$(hh_lstart "$pid")" --arg at "$(hh_now)"
}
hh_hub_record() {  # hh_hub_record <hub.json> <jq filter> [jq arguments]...: rewrites the record in place, whole or not at all
  local hf="$1" filt="$2"; shift 2
  jq "$@" "$filt" "$hf" > "$hf.tmp$$" 2>/dev/null && chmod go-w "$hf.tmp$$" && mv "$hf.tmp$$" "$hf" || { rm -f "$hf.tmp$$"; return 1; }
}
# The line that starts (hh-spawn) or restarts (hh-rotate) an agent from its handoff: one text, so they cannot drift. The
# orchestrator itself (hh-self-rotate) reports to nobody, waits for nobody, and --self gives it no role or rules dir.
hh_pickup_line() {  # hh_pickup_line <project name> <project root> <agent>
  if [ "$(hh_self_entry "$2" | jq -r '.name // empty' 2>/dev/null)" = "$3" ]; then
    printf 'You are %s. Read %s from the top: its START HERE block is your prompt.' "$(hh_orchestrator_name "$2")" "$(hh_handoff_path "$2" "$3")"
    # registered with --hub: the owner talks to it through the hub, which a /clear would otherwise forget
    local hub; hub=$(hh_self_entry "$2" | jq -r '.hub // empty' 2>/dev/null)
    if [ -n "$hub" ] && hh_is_session_name "$hub"; then
      printf ' The owner talks to you only through %s: send it your questions, plans, blockers and finished work with SendMessage, and take its OWNER replies as the owner'"'"'s words.' "$hub"
    fi
    # the owner's output style, when installed, is read again after every clear (a /clear wipes it with the rest)
    local style; style=$(hh_adhd_skill 2>/dev/null) || return 0
    if hh_is_typed_path "$style"; then printf ' Read %s and follow it for every message to the owner.' "$style"
    else echo "$HH_PREFIX: the i-have-adhd path is not one hivehouse will type, so the pickup line leaves it out: $style" >&2; fi
    return
  fi
  printf 'You are %s-%s. Read %s from the top: its START HERE block is your prompt, and %s/%s/team/%s/ holds your role and the rules. Report to %s. Wait for its first message before any work.' \
    "$1" "$3" "$(hh_handoff_path "$2" "$3")" "$2" "$HH_STATE_DIR" "$3" "$(hh_orchestrator_name "$2")"
}
hub_pickup_line() {  # hub_pickup_line <hub root> <hub name>
  local f text own pl
  pl=$(hh_plugin_name) || return 1
  own="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)/rules/hub-pickup.md"
  if hh_away_for_hub "$1"; then
    f=$own; echo "$HH_PREFIX: $(hh_away_words): custom/ is not read for the hub's pickup line; the plugin's own is used" >&2
  else f=$(hh_custom_file rules/hub-pickup.md 2>/dev/null) || f=$own; fi
  text=$(cat "$f" 2>/dev/null)
  case "$text" in ''|*[[:cntrl:]]*) echo "$HH_PREFIX: ignoring $f: the pickup line is one line of plain text" >&2; text=$(cat "$own") ;; esac
  [ "${#text}" -le 1000 ] || { echo "$HH_PREFIX: ignoring $f: the pickup line is at most 1000 characters" >&2; text=$(cat "$own"); }
  local h="$1/$HH_HUB_DIR/memory/hub-handoff.md" n="$2" lead
  text=${text//\{plugin\}/$pl}; text=${text//\{name\}/$n}; text=${text//\{handoff\}/$h}
  # An allowlist: what is typed into the hub's own prompt box starts with a letter or digit (a message), or with exactly /<plugin>: (this
  # plugin's skill). A "!" starts bash mode, and "/login", "/plugin" and the rest are commands; a custom/ file an away agent rewrote must
  # not reach them.
  lead=${text#"${text%%[![:space:]]*}"}
  case "$lead" in
    [A-Za-z0-9]*) ;;
    *) [ "${text#"/$pl:"}" != "$text" ] || { echo "$HH_PREFIX: ignoring $f: the pickup line starts with a letter or digit, or with /$pl:" >&2; text=$(cat "$own"); text=${text//\{plugin\}/$pl}; text=${text//\{name\}/$n}; text=${text//\{handoff\}/$h}; } ;;
  esac
  printf '%s' "$text"
}
# What an agent resumed with its own session (hh-spawn --respawn --resume) is typed instead of the pickup line: its session
# already holds the work, so it is told only why it was restarted and where its handoff is.
hh_resume_line() {  # hh_resume_line <project root> <agent>
  printf 'You were restarted by hivehouse after your session stopped responding. Carry on where you were; your handoff is %s.' "$(hh_handoff_path "$1" "$2")"
}

# The ASCII letters and digits, listed and never written as a range: under bash 3.2 a bracket range follows the locale's
# collation, and in en_US.UTF-8 `[a-z]` takes capitals, é, ß and fullwidth letters too. Every check of a name builds its
# bracket expression from these, unquoted inside the brackets (the lists hold no pattern character).
HH_LOWER='abcdefghijklmnopqrstuvwxyz'
HH_UPPER='ABCDEFGHIJKLMNOPQRSTUVWXYZ'
HH_DIGITS='0123456789'

# A session name hivehouse will type into a pane (it goes through send-keys): one line of letters, digits, space, '-', '_',
# '.', '(' and ')', at most 64 characters.
HH_SESSION_NAME_CHARS="${HH_LOWER}${HH_UPPER}${HH_DIGITS} ._()-"
hh_is_session_name() {  # hh_is_session_name <name>: 0 when it is one
  case "$1" in ''|*[!$HH_SESSION_NAME_CHARS]*) return 1 ;; esac
  [ "${#1}" -le 64 ]
}
# Claude Code's own record of a running session, <config dir>/sessions/<pid>.json (undocumented, checked against
# 2.1.286): prints the field when the record is that pid's, else nothing. A missing file or field, another pid or a file
# that is not JSON is no answer, never an error.
hh_session_record() {  # hh_session_record <pid> <jq path>
  case "$1" in ''|*[!0-9]*) return 0 ;; esac
  "${HH_JQ:-jq}" -j --arg p "$1" "select((.pid | tostring) == \$p) | $2 // empty" "$(hh_claude_dir)/sessions/$1.json" 2>/dev/null
}
# The record's fields hh-watch judges a session by, and the address its messages come from. Claude Code's own, undocumented (read from
# 2.1.354 and 2.1.355): status is idle, busy or shell; messagingSocketPath is what a received message names as its sender, and belongs
# to the process, so it survives a /clear and not a restart.
hh_session_state() {  # hh_session_state <pid>: "<session id><US><status><US><kind><US><socket><US><name>", or nothing without a record
  hh_session_record "$1" '([.sessionId, .status, .kind, .messagingSocketPath, .name] | map(. // "" | tostring) | join("\u001f"))'
}
# What a transcript says of what a session owes (Claude Code's own shapes, read from 2.1.354 and 2.1.355): a received message is a user
# entry with origin.kind "peer", or, taken in mid-turn, a queued_command attachment with that origin; origin.from is "uds:<sender's
# socket>" and origin.body the sender's own text; a sent one is a SendMessage tool call whose "to" is a name, "uds:<socket>" or
# "name [ref]", succeeded per toolUseResult.success. Entries of its own work are user, assistant and queued messages; the rest is
# bookkeeping. Prints one JSON object of facts, times as epoch seconds; fails when the file cannot be read.
# .heard is the last message of the person at the pane or of another session (origin human or peer, queued ones too; a queued one with no
# origin is the person's), the person's answers to the session's own pickers included (question and answer together). The hub's own start is nobody's: <pickup line> whole, the bare <command>, or <command> with that line's words
# up to its first ": " where that part names the handoff (an older wording of the plugin's line still counts as it). .said, in time order, is
# the last 4 of the person's messages and the last 8 of other sessions', kept apart so that a busy team cannot push the person's out:
# {t, who, text}, on one line, at most 4000 characters of the person's and 1000 of a session's, a cut one saying so with its whole length;
# a message of another session is its sender's own words (origin.body) when it has them.
#   hh_transcript_facts <file> <orchestrator's socket, or empty> <orchestrator's name, or empty> <JSON list of live sockets> [<pickup line> <command>]
hh_transcript_facts() {
  "${HH_JQ:-jq}" -Rnc --arg sock "${2:+uds:$2}" --arg name "$3" --argjson live "${4:-[]}" --arg pick "${5:-}" --arg cmd "${6:-}" --arg words "(^|[^A-Za-z])($HH_VERDICT_WORDS)([^A-Za-z]|\$)" '
    def epoch: if type == "string" then (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601? // null) else null end;
    def verdict: (. // "") | tostring | split("\n")[0] // "" | test($words);
    def own_start: . as $m | ($pick | if startswith($cmd + " ") then ltrimstr($cmd + " ") else "" end) as $pa
      | $cmd != "" and ($m == $pick or $m == $cmd or (($m | contains("<command-name>" + $cmd + "</command-name>"))
          and (($m | capture("<command-args>(?<a>[\\s\\S]*)</command-args>").a // "") as $a
            | ($pa | split(": ")[0] // "") as $head
            | $a == "" or ($pa != "" and ($a == $pa or (($head | contains("hub-handoff.md")) and ($a | startswith($head))))))));
    def cut($n): if length > $n then .[0:$n] + "... [cut, \(length) characters]" else . end;
    def to_orch: . as $t | ($sock != "" and $t == $sock) or ($name != "" and ($t == $name or ($t | startswith($name + " ["))));
    reduce (inputs as $line | ($line | select(length > 0)) | {raw: ., e: (try fromjson catch null)}) as $x
      ({lines: 0, parsed: 0, last: null, api: null, assistant: false, cleared: null, go: null, answered: false, worked: false,
        reported: false, verdict: false, stranger: false, sworked: false, sreported: false, sends: {}, heard: null, mine: [], theirs: []};
      .lines += 1
      | ($x.e) as $e
      | if ($e | type) != "object" then . else .parsed += 1
        | ($e.type == "attachment" and $e.attachment.type == "queued_command") as $queued
        | (if $queued then $e.attachment.origin else $e.origin end) as $o
        | ($e.timestamp | epoch) as $t
        | if ($e.type == "user" or $e.type == "assistant" or $queued) then .last = ($t // .last)
            | .api = (if $e.isApiErrorMessage == true then {error: ($e.error // "unknown"), resets: ($e.quotaLimits.resetsAt // null)} else null end)
          else . end
        | (if $queued then $o.kind? // "human" elif $e.type == "user" then $o.kind? else null end) as $who
        | if ($who == "peer" or $who == "human") and $e.isSidechain != true and $t != null then
            ((if $queued then $e.attachment.prompt else $e.message.content end)
              | if type == "string" then . else ([.[]? | .text? // empty] | join("")) end) as $m
            | if $who == "human" and ($m | own_start) then . else .heard = ([.heard, $t] | max)
                | (($o.body? // $m) | gsub("\\s+"; " ")) as $text
                | if $who == "human" then .mine = ((.mine + [{t: $t, who: $who, text: ($text | cut(4000))}]) | .[-4:])
                  else .theirs = ((.theirs + [{t: $t, who: $who, text: ($text | cut(1000))}]) | .[-8:]) end end
          else . end
        # an answer to a picker was also given by the person: a tool result with no origin, the questions and answers beside it. Most other
        # tool results are a string or a list, so each type is asked first; a multi-select answer is a list, printed as one.
        | if $e.type == "user" and $e.isSidechain != true and $t != null and ($e.toolUseResult | type) == "object"
              and ($e.toolUseResult.questions | type) == "array" and ($e.toolUseResult.answers | type) == "object" and $e.toolUseResult.answers != {} then
            ($e.toolUseResult.answers | to_entries
              | map("asked \"\(.key)\", answered: \(.value)")
              | join("; ") | gsub("\\s+"; " ")) as $text
            | .heard = ([.heard, $t] | max) | .mine = ((.mine + [{t: $t, who: "human", text: ($text | cut(4000))}]) | .[-4:])
          else . end
        | if ($o.kind? == "peer") and ($e.type == "user" or $queued) then
            (if ($o.body | verdict) then .verdict = true else . end)
            | if $sock != "" and $o.from == $sock then .go = $t | .answered = false | .worked = false | .reported = false
              elif ([$o.from] | inside($live)) then . else .stranger = true | .sworked = false | .sreported = false end
          elif $e.type == "assistant" and $e.isApiErrorMessage != true then
            .assistant = true | (if .go != null then .answered = true else . end)
            | reduce ($e.message.content | arrays | .[] | select(.type? == "tool_use")) as $c (.;
                if $c.name == "SendMessage" then .sends[$c.id] = {to: ($c.input.to // ""), verdict: ($c.input.message | if type == "string" then verdict else false end)}
                else .worked = true | .sworked = true end)
          elif $e.type == "user" then
            (if ($e.message.content | type) == "string" and ($e.message.content | contains("<command-name>/clear</command-name>")) then .cleared = (.cleared // $t) else . end)
            | reduce ($e.message.content | arrays | .[] | select(.type? == "tool_result")) as $r (.;
                .sends[$r.tool_use_id // ""] as $s
                | if $s != null and $e.toolUseResult.success? == true then
                    .verdict = false | (if ($s.verdict and ($s.to | to_orch)) then .reported = true | .sreported = true else . end)
                  else . end)
          else . end
        end)
    | .said = (.mine + .theirs | sort_by(.t)) | del(.sends, .mine, .theirs) | .unreadable = (.lines > 0 and .parsed == 0)' "$1" 2>/dev/null
}
# A live Claude process already holding a conversation, from Claude Code's own session records: prints its pid, or fails when none
# is. Records of dead processes, of processes that are not Claude, and files that are not JSON are no answer.
hh_session_holder() {  # hh_session_holder <session id>
  local f p
  for f in "$(hh_claude_dir)"/sessions/*.json; do
    [ -f "$f" ] || continue
    p=$(jq -r --arg s "$1" 'select(.sessionId == $s) | .pid // empty' "$f" 2>/dev/null) || continue
    hh_is_claude "$p" && { printf '%s\n' "$p"; return 0; }
  done
  return 1
}
hh_session_transcript() {  # hh_session_transcript <session id>: the one <id>.jsonl under <config dir>/projects/*/, else fails
  local m n
  case "$1" in ''|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}-]*) return 1 ;; esac
  m=$(find "$(hh_claude_dir)/projects" -mindepth 2 -maxdepth 2 -type f -name "$1.jsonl" 2>/dev/null)
  n=$(printf '%s' "$m" | grep -c .)
  [ "$n" -eq 1 ] && printf '%s\n' "$m"
}
# A conversation that ended without registering: Claude Code's transcripts, <config dir>/projects/<key>/<session id>.jsonl (the format is Claude
# Code's and undocumented; this is the one place it is read for this). <key> is the folder with / . _ & and space each turned into '-', so
# a/b, a_b and a-b share one: the key alone proves nothing, and the records' own cwd must be the team root, exactly and alone. A root whose key
# folder is not there (Claude Code shortens a long path in a way not measured) is skipped, never guessed. Of the newest 20 transcripts per root,
# the newest whose last custom-title record is <title> and whose every cwd is the root wins. Sets HH_RESUME_SID and HH_RESUME_ROOT, else fails.
HH_RESUME_SID=""; HH_RESUME_ROOT=""
hh_mtime() {  # hh_mtime <path>: modification time, epoch seconds
  if /usr/bin/stat --version >/dev/null 2>&1; then /usr/bin/stat -c %Y -- "$1"; else /usr/bin/stat -f %m "$1"; fi
}
hh_dir_fingerprint() {  # hh_dir_fingerprint <file>...: a hash of each file's name, time and size
  if /usr/bin/stat --version >/dev/null 2>&1; then /usr/bin/stat -c '%n %Y %s' -- "$@" 2>/dev/null; else /usr/bin/stat -f '%N %m %z' "$@" 2>/dev/null; fi | /usr/bin/shasum | cut -d' ' -f1
}
# What a root's newest transcripts said is kept in <home>/cache/resume-<hash of the root and the title> with a fingerprint of those 20 files
# (name, time, size): the screen asks every 20 seconds, and reading a real folder of transcripts takes most of a second per project. The
# kept answer is used only while the fingerprint is the same; a file that grew, a new file or a removed one reads again.
hh_resume_root() {  # hh_resume_root <title> <root>: prints "<session id><TAB><mtime>" of the best match under that root, or nothing
  local title="$1" r="$2" key dir f id t last cwds n=0 files=() fp ck kept
  key=$(printf '%s' "$r" | tr '/._& ' '-----')
  dir="$(hh_claude_dir)/projects/$key"
  [ -d "$dir" ] || return 0
  while IFS= read -r f; do files+=("$f"); done < <(ls -t "$dir"/*.jsonl 2>/dev/null | head -20)
  [ ${#files[@]} -gt 0 ] || return 0
  fp=$(hh_dir_fingerprint "${files[@]}")
  ck="$(hh_home)/cache/resume-$(printf '%s|%s' "$r" "$title" | /usr/bin/shasum | cut -c1-24)"
  # a kept answer is trusted no further than a fresh one: the same id rule, and a numeric time ("-", no match, stays valid)
  if { IFS= read -r kept; } 2>/dev/null < "$ck" && [ "${kept%%$'\t'*}" = "$fp" ]; then
    kept=${kept#*$'\t'}; id=${kept%%$'\t'*}; t=${kept#*$'\t'}
    if [ "$kept" = - ]; then return 0; fi
    case "$id" in ''|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}-]*) ;; *)
      case "$t" in ''|*[!0-9]*) ;; *) printf '%s\n' "$kept"; return 0 ;; esac ;;
    esac
  fi
  kept=-
  for f in "${files[@]}"; do
    id=${f##*/}; id=${id%.jsonl}
    case "$id" in ''|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}-]*) continue ;; esac
    last=$(grep -a '"type":"custom-title"' "$f" 2>/dev/null | tail -1 | jq -r '.customTitle // empty' 2>/dev/null)
    [ "$last" = "$title" ] || continue
    cwds=$(jq -r '.cwd // empty' "$f" 2>/dev/null | sort -u)
    [ "$cwds" = "$r" ] || continue
    t=$(hh_mtime "$f") || continue
    kept="$id"$'\t'"$t"; break   # the newest match of this root
  done
  { mkdir -p "$(hh_home)/cache" && printf '%s\t%s\n' "$fp" "$kept" > "$ck.tmp$$" && mv "$ck.tmp$$" "$ck"; } 2>/dev/null || rm -f "$ck.tmp$$" 2>/dev/null
  [ "$kept" = - ] || printf '%s\n' "$kept"
}
hh_resume_candidate() {  # hh_resume_candidate <title> <team root>...
  local title="$1" r got id t best=0
  HH_RESUME_SID=""; HH_RESUME_ROOT=""; shift
  for r in "$@"; do
    got=$(hh_resume_root "$title" "$r"); [ -n "$got" ] || continue
    id=${got%%$'\t'*}; t=${got#*$'\t'}
    if [ "$t" -gt "$best" ]; then best=$t; HH_RESUME_SID=$id; HH_RESUME_ROOT=$r; fi
  done
  [ -n "$HH_RESUME_SID" ]
}
# The i-have-adhd output style (an optional companion plugin): its SKILL.md when Claude Code lists a plugin of that name,
# from any marketplace, as enabled and the file is there. Reads `claude plugin list --json` and tests the file, nothing
# else; never installs, enables or switches it on. When its always-on flag exists the plugin already applies itself to
# every session, so it is not loaded a second time. Prints the path, or fails.
hh_adhd_skill() {
  local flag="$(hh_claude_dir)/.i-have-adhd-always" d
  if [ -e "$flag" ]; then echo "$HH_PREFIX: i-have-adhd is always on ($flag) and applies itself; not loaded again" >&2; return 1; fi
  while IFS= read -r d; do
    [ -n "$d" ] && [ -f "$d/skills/i-have-adhd/SKILL.md" ] && { printf '%s\n' "$d/skills/i-have-adhd/SKILL.md"; return 0; }
  done < <(claude plugin list --json 2>/dev/null | jq -r '.[]? | select(((.id // "") | startswith("i-have-adhd@")) and .enabled == true) | .installPath // empty' 2>/dev/null)
  return 1
}
# A path hivehouse will type into a pane: one line of letters, digits, '/', '.', '_', '-' and space, at most 256 characters.
hh_is_typed_path() {  # hh_is_typed_path <path>: 0 when it is one
  local chars="${HH_LOWER}${HH_UPPER}${HH_DIGITS}/._ -"
  case "$1" in ''|*[!$chars]*) return 1 ;; esac
  [ "${#1}" -le 256 ]
}
hh_self_entry() {  # hh_self_entry <project root>: the team.json entry hh-spawn --self wrote (only it records a Claude process), or nothing
  "${HH_JQ:-jq}" -c '[.agents[]? | select((.claude_pid // "") != "")][0] // empty' "$1/$HH_STATE_DIR/team.json" 2>/dev/null
}
# The name agents report to: the --self orchestrator's session name as Claude Code has it now (a /rename after --self is
# followed), else the name recorded at --self, else <project>-orchestrator. One helper for every text that names it.
hh_orchestrator_name() {  # hh_orchestrator_name <project root>
  local o pid started live="" full n
  o=$(hh_self_entry "$1")
  pid=$(printf '%s' "$o" | jq -r '.claude_pid // empty' 2>/dev/null); started=$(printf '%s' "$o" | jq -r '.claude_started // empty' 2>/dev/null)
  full=$(printf '%s' "$o" | jq -r '.name_full // empty' 2>/dev/null)
  if [ -n "$pid" ] && hh_claude_is "$pid" "$started"; then
    live=$(hh_session_record "$pid" .name)
  fi
  for n in "$live" "$full"; do
    [ -n "$n" ] || continue
    hh_is_session_name "$n" && { printf '%s\n' "$n"; return 0; }
    echo "$HH_PREFIX: the orchestrator's session name is not one hivehouse will type; using another" >&2
  done
  printf '%s-orchestrator\n' "$(basename "$1")"
}

# A gate's step name, the one rule hh-gate's steps and hh-gate-verify's expected names and lines are read by: letters,
# digits, '_', '.' and '-', with no '..'. HH_STEP_NAME_CHARS is a bracket expression's contents, built from the lists
# above with '-' last, so no reader (grep -E, sed -E or a case) can take it as a range.
HH_STEP_NAME_CHARS="${HH_UPPER}${HH_LOWER}${HH_DIGITS}_.-"
HH_STEP_NAME_RULE="letters, digits, '_', '.' and '-' with no '..'"
hh_is_step_name() {  # hh_is_step_name <name>: 0 when it is one
  printf '%s' "$1" | grep -Eq "^[${HH_STEP_NAME_CHARS}]+\$" || return 1
  case "$1" in *..*) return 1 ;; esac
  return 0
}

# An agent's name, the one rule hh-spawn and the session hook read: lower-case letters, digits, '_' and '-', not starting
# with '_' or '-'.
hh_is_agent_name() {  # hh_is_agent_name <name>: 0 when it is one
  case "$1" in ''|*[!${HH_LOWER}${HH_DIGITS}_-]*|[-_]*) return 1 ;; esac
  return 0
}

# How strict a permission mode is, for "only ever stricter": plan and dontAsk are the same, bypassPermissions the loosest. Fails for
# anything else. (hh-settings wraps it and refuses bypassPermissions as a local value.)
hh_mode_rank() {  # hh_mode_rank <mode>
  case "$1" in plan|dontAsk) echo 0 ;; default) echo 1 ;; acceptEdits) echo 2 ;; auto) echo 3 ;; bypassPermissions) echo 4 ;; *) return 1 ;; esac
}

# A git branch as hivehouse takes one (hh-spawn's --branch and --base, the manifest's base): letters, digits, '.', '_',
# '/' and '-', not starting with '-', which git would read as an option.
hh_is_branch_name() {  # hh_is_branch_name <name>: 0 when it is one
  case "$1" in ''|-*|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}._/-]*) return 1 ;; esac
  return 0
}

# The branch_pattern option, off by default: empty, a new branch (hh-spawn, hh-remote-sync start-agent) is checked against no pattern. Set,
# it matches that bash extended regular expression, taken as written, in the C locale; a pattern bash cannot read is refused, never read as
# matching, and so is an option that cannot be read (a settings.json that is not valid JSON counts as not set, as for every option). --base and the branch an agent already has (--respawn, or a new agent on a work tree that
# is there) are not checked: existing branches are not renamed. The exception is a remote start-agent, which cannot see the host's work tree
# before it calls and so always checks.
hh_check_new_branch() {  # hh_check_new_branch <branch>: exits 4 when a pattern is set and it does not match
  local pat rc
  pat=$(hh_option_value branch_pattern) || hh_die 4 "cannot read the branch_pattern option"
  [ -n "$pat" ] || return 0
  (LC_ALL=C; [[ $1 =~ $pat ]]) 2>/dev/null; rc=$?
  case "$rc" in
    0) ;;
    1) hh_die 4 "the branch $1 does not match the branch_pattern option $pat (nothing was made)" ;;
    *) hh_die 4 "the branch_pattern option is not a valid regular expression: $pat (nothing was made)" ;;
  esac
}

# A remote host as hivehouse takes one (hh-remote-sync's host, the manifest's host): letters, digits, '.', '_', '@' and
# '-', not starting with '-', which ssh would read as an option.
hh_is_host_name() {  # hh_is_host_name <name>: 0 when it is one
  case "$1" in ''|-*|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}._@-]*) return 1 ;; esac
  return 0
}

# Did typed text reach the prompt box? Asked before every Enter that follows it (hh-hub type, closing). The screen redraws as the keys
# arrive, so it is looked at again until the box holds exactly the text, at most 6 seconds.
hh_pane_arrived() {  # hh_pane_arrived <pane> <socket, or empty> <text>: 0 the box holds exactly it, 1 it does not, 3 a dialog is up
  local want text box rc n=0
  want=$(printf '%s' "$3" | hh_prompt_squash)
  while :; do
    sleep 0.3; n=$((n + 1))
    text=$(hh_pane_text "$1" "$2")
    printf '%s\n' "$text" | hh_pane_idle_text; rc=$?
    box=$(printf '%s\n' "$text" | hh_pane_prompt_text)   # the whole input region (Claude Code wraps a long line inside its box), all whitespace removed
    [ "$rc" -ne 3 ] && [ "$box" != "$want" ] && [ "$n" -lt 20 ] || break
  done
  [ "$rc" -ne 3 ] || return 3
  [ "$box" = "$want" ]
}

# ---- reading a dialog (the hub shows it to the owner, who answers through hh-hub answer) ------------------------------
# TIED TO THE CLAUDE CODE TERMINAL UI (captured from 2.1.291 and 2.1.356; tests/fixtures/dialogs/). A dialog is a rule, its
# text, then options and a footer line, matched in either case; it replaces the prompt box or stands above it. Permission and
# AskUserQuestion dialogs number their options "1. Yes": on a single choice a digit selects and confirms, on one page of
# several it moves to the next, on a multi-select it only ticks a box. The folder-trust dialog has no digits: its rows are
# moved to with the arrow keys and confirmed with Enter, the "❯" marking the row the cursor is on. The region is found from
# the footer up to the topmost rule above it, stopping at what the conversation looks like (a tool line, the user's echoed
# prompt); lines are right-trimmed, so a screen's padding never changes its fingerprint. "esc not now" ends a prompt no
# capture exists of: it is seen as a dialog and nothing in it is read as an option.
HH_DIALOG_FOOTER='Esc to cancel|Enter to confirm|Enter to select|Press Enter to continue|esc not now'
# options the hub never offers: they need the owner's own text, or are keys rather than choices
HH_DIALOG_NOT_OFFERED='^(\[[^]]*\] )?(Type something( else)?\.?|Chat about this)$'
HH_DIALOG_PERL='use strict; use warnings; use utf8; use JSON::PP;
binmode(STDIN, '\'':utf8'\''); binmode(STDOUT, '\'':utf8'\'');
my ($footer_re, $not_offered_re) = @ARGV;
my @l = map { my $s = $_; $s =~ s/\s+$//; $s } <STDIN>;
my $last = $#l; $last-- while $last >= 0 && $l[$last] eq '\'''\'';
my $F = -1;
for my $i (reverse 0 .. $last) { if ($l[$i] =~ /(?:$footer_re)/i) { $F = $i; last } }
$F = $last if $F < 0;
exit 3 if $F < 0;
my ($start, $seen_rule) = (-1, 0);
for (my $i = $F - 1; $i >= 0; $i--) {
  my $s = $l[$i];
  if ($s =~ /^\s*[─▔]{4,}/) { $start = $i; $seen_rule = 1; next }
  last if $seen_rule && ($s =~ /^\s*(?:⏺|✻|✳|✽|⎿)/ || $s =~ /^❯ (?!\d\.\s)/);
}
$start = ($F - 12 > 0 ? $F - 12 : 0) if $start < 0;
my @r = @l[$start .. $F];
my (@runs, $run);
for my $i (0 .. $#r) {
  next unless $r[$i] =~ /^\s*(❯)?\s*(\d)\.\s+(\S.*)$/;
  my ($cur, $n, $label) = ($1, $2, $3);
  if ($n == 1) { $run = []; push @runs, $run }
  elsif (!$run || $n != $run->[-1]{n} + 1) { next }
  push @$run, { n => $n + 0, label => $label, line => $i, cursor => ($cur ? 1 : 0) };
}
my ($kind, @opts, $cursor) = ('\''none'\'');
if ($l[$F] =~ /esc not now/i) {
} elsif (@runs) {
  $kind = '\''numbered'\'';
  for my $o (@{ $runs[-1] }) {
    my @detail;
    for (my $k = $o->{line} + 1; $k <= $#r; $k++) {
      last if $r[$k] eq '\'''\'' || $r[$k] =~ /^\s*─{4,}/ || $r[$k] =~ /^\s*(?:❯\s*)?\d\.\s/ || $k == $#r;
      last unless $r[$k] =~ /^\s{4,}\S/;
      (my $t = $r[$k]) =~ s/^\s+//; push @detail, $t;
    }
    my $detail = join('\'' '\'', @detail);
    $cursor = $o->{n} if $o->{cursor};
    push @opts, { n => $o->{n}, label => $o->{label}, detail => $detail,
      offered => ($o->{label} =~ /$not_offered_re/i ? JSON::PP::false : JSON::PP::true),
      saves_rule => (("$o->{label} $detail" =~ /always allow|don'\''t ask again|switch to accept edits|switch to auto mode/i) ? JSON::PP::true : JSON::PP::false) };
  }
} else {
  my $ci = -1;
  for my $i (reverse 0 .. $#r) { if ($r[$i] =~ /^\s*❯\s+\S/) { $ci = $i; last } }
  if ($ci >= 0) {
    my ($a, $b) = ($ci, $ci);
    $a-- while $a > 0 && $r[$a - 1] =~ /^   \S/;
    $b++ while $b < $#r && $r[$b + 1] =~ /^   \S/;
    $kind = '\''menu'\'';
    for my $i ($a .. $b) {
      (my $t = $r[$i]) =~ s/^\s*(?:❯\s*)?//;
      push @opts, { n => $i - $a + 1, label => $t, detail => '\'''\'', offered => JSON::PP::true, saves_rule => JSON::PP::false };
      $cursor = $i - $a + 1 if $i == $ci;
    }
  }
}
my $esc = ($l[$F] =~ /Esc to cancel/i) ? JSON::PP::true : JSON::PP::false;
my $multi = ($l[$F] =~ /space to toggle/i || grep { $_->{label} =~ /^\[.\] / } @opts) ? JSON::PP::true : JSON::PP::false;
print JSON::PP->new->canonical->encode({ kind => $kind, text => join("\n", @r), options => \@opts,
  cursor => (defined $cursor ? $cursor + 0 : undef), esc => $esc, multi => $multi });
'
hh_dialog_parse() {  # a pane captured with -e on stdin: JSON {kind, text, options, cursor, esc, multi, fingerprint}; 3 when no dialog is up
  local text json fp n
  text=$(perl -pe 's/\e\][^\a\e]*(?:\a|\e\\)//g' | hh_pane_clean)
  printf '%s\n' "$text" | hh_pane_idle_text; [ $? -eq 3 ] || return 3
  # a dialog above the prompt box is read down to its own footer, not to the last line of the screen
  n=$(printf '%s\n' "$text" | hh_pane_dialog_up) && text=$(printf '%s\n' "$text" | head -n "$n")
  json=$(printf '%s\n' "$text" | perl -e "$HH_DIALOG_PERL" -- "$HH_DIALOG_FOOTER" "$HH_DIALOG_NOT_OFFERED") || return 3
  fp=$(printf '%s' "$json" | jq -r '.text' | shasum | cut -d' ' -f1)
  printf '%s' "$json" | jq -c --arg f "$fp" '. + {fingerprint:$f}'
}
hh_pane_dialog() {  # hh_pane_dialog <socket, or empty for hivehouse's own server> <pane>: hh_dialog_parse of that pane; 1 when it cannot be read
  local t
  t=$(hh_tmux_on "$1" capture-pane -p -e -J -t "$2" 2>/dev/null) || return 1
  printf '%s\n' "$t" | hh_dialog_parse
}

# ---- the away switch: a file only root can have written ----------------------------------------------------------------
# Delegate mode (the hub decides for the owner while they are away) is on exactly while this file is valid. It sits where
# a session running as the owner's user cannot have written it, and the owner makes it with sudo from lines `hh-hub away`
# prints (hivehouse never runs sudo). The predicate takes the path and the owner it requires; production passes only the
# fixed path and root (hh_delegate_now), and nothing in the environment or a setting changes the path, the owner or the
# content: a way to change them would be a way round the check. Valid means: the file, its folder and every folder above it
# are not links (lstat) and not writable by group or others; the file and its folder are owned by the required user, the
# folders above by the required user or root (with root required, root alone); the content is exactly
#   hivehouse-delegate <version> / hub=<absolute path> / until=<epoch seconds> / mcp=<comma-separated servers or tools, may be empty>
#   and, from version 2, hosts=<ssh hosts the away sessions may reach, may be empty> / allow=<scp, rsync or sftp, may be empty>
#   and, from version 3, tools=<extra tools the away sessions may use: Workflow, WebFetch, DesignSync, ArtifactCheck, PushNotification; may be empty>
#   and, from version 4, peers=<sessions on other machines the hub may message, may be empty>
#   and, from version 5, hook=on or hook=off (off: the away hook, bin/hh-away-hook, allows every call; versions 1 to 4 read as on)
#   and, from version 6, push=<branch patterns hh-push may push while the owner is away, each <name>/*, may be empty; versions 1 to 5 read as empty>
#   and, from version 7, board=<GitHub project numbers hh-board may write to while the owner is away, digits only, may be empty; versions 1 to 6 read as empty>
#   (version 1 is exactly the first four lines, version 2 exactly the first six, version 3 exactly seven, version 4 exactly eight, version 5 exactly nine, version 6 exactly ten, version 7 exactly eleven)
# with `until` in the future and at most 7 days ahead (a CronCreate heartbeat does not outlive that). HH_DELEGATE_WHY is set
# to the first check that failed.
# the process's real uid, read by /usr/bin/id: bash 3.2 takes UID and EUID from the environment, even under -p. One exact line, which a test rewrites.
hh_real_uid() { /usr/bin/id -u; }
# the folder of the delegate files, under /Library on macOS (/etc is a link there), /etc on Linux: macOS has /System, and $OSTYPE would come through the environment
hh_delegate_base() { if [ -d /System/Library ]; then echo "$HH_MAC_BASE"; else echo "$HH_LINUX_BASE"; fi; }
hh_delegate_path() {  # one file per user: <base>/delegate.d/<uid>; no path when the uid is not digits
  local u; u=$(hh_real_uid) || return 1
  case "$u" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s/delegate.d/%s\n' "$(hh_delegate_base)" "$u"
}
# Nothing here is found through PATH: every outside command is called by absolute path, and the rest is built-ins, so a fake
# `date` or a function from BASH_ENV or the environment cannot revive an expired file (the executables that ask start with
# #!/bin/bash -p for the same reason).
hh_stat3() {  # hh_stat3 <path>: "<uid> <octal mode> <type>" of the path itself (lstat, /usr/bin/stat in either form), or fails
  local out
  if /usr/bin/stat --version >/dev/null 2>&1; then out=$(/usr/bin/stat -c '%u %a %F' -- "$1" 2>/dev/null)
  else out=$(/usr/bin/stat -f '%u %Lp %HT' "$1" 2>/dev/null); fi
  [ -n "$out" ] || return 1
  printf '%s\n' "$out"
}
hh_path_trusted() {  # hh_path_trusted <path> <file|dir> <uid> <strict|loose>: not a link, the right kind, owned (loose: or by root), not group- or world-writable
  local st u m t g o
  st=$(hh_stat3 "$1") || { HH_DELEGATE_WHY="$1 cannot be read"; return 1; }
  read -r u m t <<< "$st"
  case "$t" in *[Ss]ymbolic*) HH_DELEGATE_WHY="$1 is a link"; return 1 ;; esac
  case "$2:$t" in file:*[Rr]egular*|dir:*[Dd]irectory*) ;; *) HH_DELEGATE_WHY="$1 is not a $2"; return 1 ;; esac
  if [ "$u" != "$3" ] && { [ "$4" != loose ] || [ "$u" != 0 ]; }; then HH_DELEGATE_WHY="$1 is owned by uid $u"; return 1; fi
  m=${m: -3}; g=${m:1:1}; o=${m:2:1}
  if [ $((g & 2)) -ne 0 ] || [ $((o & 2)) -ne 0 ]; then HH_DELEGATE_WHY="$1 is writable by group or others (mode $m)"; return 1; fi
  return 0
}
hh_stat4() {  # hh_stat4 <path>: the path's own mode as four octal digits (setgid and sticky kept), or fails. macOS %Lp drops them
  local m
  if /usr/bin/stat --version >/dev/null 2>&1; then m=$(/usr/bin/stat -c '%a' -- "$1" 2>/dev/null)
  else m=$(/usr/bin/stat -f '%Mp%Lp' "$1" 2>/dev/null); fi
  hh_pad4 "$m"
}
hh_pad4() {  # hh_pad4 <octal digits>: four digits (Linux %a prints 775, not 0775), or fails when it is no octal number
  local m="$1"
  case "$m" in ''|*[!0-7]*) return 1 ;; esac
  while [ "${#m}" -lt 4 ]; do m="0$m"; done
  printf '%s\n' "$m"
}
# hh_chain_trusted <folder> <uid>: the folder and every folder above it pass hh_path_trusted loose (owned by the uid or root, not a
# link, not writable by group or others); fails with the reason in HH_DELEGATE_WHY. One walk for the delegate file, the machine slot and jq.
hh_chain_trusted() {
  local p="$1" want="$2" i=0
  while :; do
    [ -n "$p" ] || p=/
    hh_path_trusted "$p" dir "$want" loose || return 1
    [ "$p" = / ] && return 0
    p=${p%/*}; i=$((i + 1)); [ "$i" -lt 64 ] || { HH_DELEGATE_WHY="the path is too deep"; return 1; }
  done
}
# ---- the machine's one slot (bin/hh-slot). One folder for every user, made once by an administrator (hh-slot setup prints
# the lines): slot/ and slot/queue/, owned by root, mode exactly 2775, under folders only root can write. Used only when all of
# that holds; HH_SLOT_LOCAL=1 opts out and nothing in the environment can name another folder. The two one-line functions are
# the tests' seams: a scratch copy of bin/ rewrites them to a fixture and to this user's uid.
hh_machine_slot_dir() { if [ -d /System/Library ]; then echo "$HH_MAC_BASE/slot"; else echo "$HH_LINUX_SLOT"; fi; }
hh_machine_slot_owner() { echo 0; }
# hh_machine_slot_ok <dir>: 0 when the folder may be used; otherwise 1 with the reason in HH_SLOT_WHY
hh_machine_slot_ok() {
  local d="$1" owner f st u m t
  owner=$(hh_machine_slot_owner)
  [ -d "$d" ] || { HH_SLOT_WHY="$d does not exist"; return 1; }
  for f in "$d" "$d/queue"; do
    st=$(hh_stat3 "$f") || { HH_SLOT_WHY="$f cannot be read"; return 1; }
    read -r u m t <<< "$st"
    case "$t" in *[Ss]ymbolic*) HH_SLOT_WHY="$f is a link"; return 1 ;; esac
    case "$t" in *[Dd]irectory*) ;; *) HH_SLOT_WHY="$f is not a folder"; return 1 ;; esac
    [ "$u" = "$owner" ] || { HH_SLOT_WHY="$f is owned by uid $u, not $owner"; return 1; }
    m=$(hh_stat4 "$f") || { HH_SLOT_WHY="$f cannot be read"; return 1; }
    [ "$m" = 2775 ] || { HH_SLOT_WHY="$f has mode $m, not 2775"; return 1; }
  done
  hh_chain_trusted "${d%/*}" "$owner" || { HH_SLOT_WHY="$HH_DELEGATE_WHY"; return 1; }
}
# The jq every check that grants away powers uses. A bare `jq` comes from PATH, which a session's own Bash command sets, so a fake one could
# answer for a hub it is not or a project that is not listed. This is the first of three fixed paths that is root's along its whole path (the
# file and every folder above it owned by root, not links, not writable by group or others): a Homebrew jq belongs to the user, so it never
# passes, and the user's own account is exactly the away session being guarded. macOS has /usr/bin/jq since 15.
hh_jq_candidates() { echo '/usr/bin/jq /usr/local/bin/jq /opt/homebrew/bin/jq'; }
hh_jq_fixed() {  # prints the path of the first root-owned jq, or fails
  local c
  for c in $(hh_jq_candidates); do
    hh_path_trusted "$c" file 0 loose || continue
    hh_chain_trusted "${c%/*}" 0 || continue
    printf '%s\n' "$c"; return 0
  done
  return 1
}
# HH_JQ and HH_JQ_DONE are set here, when the library loads, whatever the environment held (bash -p still imports variables): empty and not done.
# hh_jq_resolve then fills HH_JQ on first need. A check that grants away powers calls it first and refuses while HH_JQ is empty.
HH_JQ=""; HH_JQ_DONE=0
hh_jq_resolve() {  # sets HH_JQ once per process, on first need (the stats cost ~20 ms, which most scripts never need); call it in the caller's shell, since a $(...) would keep its answer to itself
  [ "$HH_JQ_DONE" = 1 ] && return 0
  HH_JQ=$(hh_jq_fixed) || HH_JQ=""; HH_JQ_DONE=1
}
# hh_delegate_check_list <hosts|allow|tools|peers|push|board> <list>: 0 when the list is valid, else 1 with HH_DELEGATE_WHY saying why. hosts: every comma-separated entry
# is [A-Za-z0-9._-]+ with at most one user@ in front, and no entry starts with - (ssh would read it as an option). allow: RESERVED in 0.5.1, so it
# must be empty. A listed scp, rsync or sftp would reach any host, read ~/.ssh/config like ssh, and offers routes that run a program (--rsync-path,
# sftp -b, scp -O); the push, sync and deploy words would be a standing grant of up to 7 days against "a word given for one run does not carry to
# the next". No command is allowable until a form that cannot do those things is designed.
hh_delegate_check_list() {
  local kind="$1" list="$2" e rest="$2"
  [ -n "$list" ] || return 0
  [ "$kind" != allow ] || { HH_DELEGATE_WHY="allow= is reserved; no command is allowable in this version"; return 1; }
  while :; do
    e=${rest%%,*}
    case "$kind" in
      tools) case "$e" in ''|*[!${HH_LOWER}${HH_UPPER}]*) HH_DELEGATE_WHY="tools= has an entry that is not one of${HH_DELEGATE_TOOLS}: '$e'"; return 1 ;; esac   # letters only: a space or a glob would match the list below
             case "$HH_DELEGATE_TOOLS" in *" $e "*) ;; *) HH_DELEGATE_WHY="tools= has an entry that is not one of${HH_DELEGATE_TOOLS}: '$e'"; return 1 ;; esac ;;
      push) case "$e" in
              */\*) ;;
              *) HH_DELEGATE_WHY="push= has an entry that is not <name>/* (one name, one slash, a star at the end): '$e'"; return 1 ;;
            esac
            case "${e%/\*}" in ''|-*|*[!${HH_LOWER}${HH_DIGITS}._-]*) HH_DELEGATE_WHY="push= has an entry whose name is not lower-case letters, digits and . _ - (not starting with -): '$e'"; return 1 ;; esac ;;
      board) case "$e" in ''|*[!${HH_DIGITS}]*|0*) HH_DELEGATE_WHY="board= has an entry that is not a GitHub project number (digits only, not starting with 0): '$e'"; return 1 ;; esac ;;
      peers) case "$e" in ''|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}._-]*|-*) HH_DELEGATE_WHY="peers= has an entry that is not a plain session name (letters, digits, . _ -, no spaces, brackets, commas or wildcards): '$e'"; return 1 ;; esac ;;
      hosts) case "$e" in
               ''|@*|*@|*@*@*|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}._@-]*) HH_DELEGATE_WHY="hosts= has an entry that is not a host name or user@host: '$e'"; return 1 ;;
             esac
             case "${e#*@}" in -*|'') HH_DELEGATE_WHY="hosts= has an entry that is not a host name or user@host: '$e'"; return 1 ;; esac ;;
    esac
    case "$rest" in *,*) rest=${rest#*,} ;; *) break ;; esac
  done
}
hh_delegate_read() {  # hh_delegate_read <path> <uid> [<now>]: prints "<hub><TAB><until><TAB><mcp>" when the file is valid; 1 when it is not
  local f="$1" want="$2" now="${3:-}" hook d hub until mcp l1="" l2="" l3="" l4="" l5="" l6="" l7="" l8="" l9="" l10="" l11="" nl line dl ver hosts="" allow="" tools="" peers="" push="" board="" want_lines
  HH_DELEGATE_WHY=""; HH_DR_HUB=""; HH_DR_UNTIL=""; HH_DR_MCP=""; HH_DR_HOSTS=""; HH_DR_TOOLS=""; HH_DR_PEERS=""; HH_DR_HOOK=""; HH_DR_PUSH=""; HH_DR_BOARD=""; HH_DR_ABSENT=""
  [ -e "$f" ] || [ -L "$f" ] || HH_DR_ABSENT=1   # no file at all: not away, and nothing to explain
  [ -n "$now" ] || now=$(/bin/date +%s)
  case "$f" in /*) ;; *) HH_DELEGATE_WHY="the path is not absolute"; return 1 ;; esac
  hh_is_number "$want" && hh_is_number "$now" || { HH_DELEGATE_WHY="bad uid or time"; return 1; }
  hh_path_trusted "$f" file "$want" strict || return 1
  d=${f%/*}; [ -n "$d" ] || d=/
  hh_path_trusted "$d" dir "$want" strict || return 1
  hh_chain_trusted "${d%/*}" "$want" || return 1
  # up to 10 lines (one past the longest version), counted: a blank line is a line (comparing the text of the later lines to "" would let one through)
  dl=(); nl=0
  while [ "$nl" -lt 12 ] && { IFS= read -r line || [ -n "$line" ]; }; do dl[nl]=$line; nl=$((nl + 1)); line=""; done < "$f" 2>/dev/null
  l1=${dl[0]-}; l2=${dl[1]-}; l3=${dl[2]-}; l4=${dl[3]-}; l5=${dl[4]-}; l6=${dl[5]-}; l7=${dl[6]-}; l8=${dl[7]-}; l9=${dl[8]-}; l10=${dl[9]-}; l11=${dl[10]-}
  case "$l1$l2$l3$l4$l5$l6$l7$l8$l9$l10$l11" in *$'\r'*) HH_DELEGATE_WHY="the content has carriage returns"; return 1 ;; esac
  ver=${l1#"$HH_DELEGATE_TAG "}
  case "$l1" in "$HH_DELEGATE_TAG "?*) ;; *) ver="" ;; esac
  case "$HH_DELEGATE_VERSIONS" in *" $ver "*) ;; *) HH_DELEGATE_WHY="the first line is not '$HH_DELEGATE_TAG <version>' with a version in:$HH_DELEGATE_VERSIONS"; return 1 ;; esac
  case "$ver" in 1) want_lines=4 ;; 2) want_lines=6 ;; 3) want_lines=7 ;; 4) want_lines=8 ;; 5) want_lines=9 ;; 6) want_lines=10 ;; *) want_lines=11 ;; esac
  # the lines past the version's own count: none (a version 1 file has no fifth line, a version 2 file no seventh, a version 3 file no eighth, a version 4 file no ninth, a version 5 file no tenth, a version 6 file no eleventh, a version 7 file no twelfth)
  [ "$nl" -le "$want_lines" ] || { HH_DELEGATE_WHY="the content is more than $want_lines lines (a version $ver file has exactly $want_lines)"; return 1; }
  hub=$l2; until=$l3
  case "$hub" in hub=/*) hub=${hub#hub=} ;; *) HH_DELEGATE_WHY="line 2 is not hub=<absolute path>"; return 1 ;; esac
  hh_is_typed_path "$hub" || { HH_DELEGATE_WHY="the hub path is not one hivehouse will type"; return 1; }
  case "$until" in until=*) until=${until#until=} ;; *) HH_DELEGATE_WHY="line 3 is not until=<epoch>"; return 1 ;; esac
  hh_is_number "$until" || { HH_DELEGATE_WHY="until is not a number"; return 1; }
  case "$l4" in mcp=*) mcp=${l4#mcp=} ;; *) HH_DELEGATE_WHY="line 4 is not mcp=<list>"; return 1 ;; esac
  case "$mcp" in *[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}_,.:-]*) HH_DELEGATE_WHY="the mcp list has a character outside letters, digits and _ , . : -"; return 1 ;; esac
  if [ "$want_lines" -ge 6 ]; then
    case "$l5" in hosts=*) hosts=${l5#hosts=} ;; *) HH_DELEGATE_WHY="line 5 is not hosts=<list>"; return 1 ;; esac
    case "$l6" in allow=*) allow=${l6#allow=} ;; *) HH_DELEGATE_WHY="line 6 is not allow=<list>"; return 1 ;; esac
    hh_delegate_check_list hosts "$hosts" || return 1
    hh_delegate_check_list allow "$allow" || return 1
  fi
  if [ "$want_lines" -ge 7 ]; then
    case "$l7" in tools=*) tools=${l7#tools=} ;; *) HH_DELEGATE_WHY="line 7 is not tools=<list>"; return 1 ;; esac
    hh_delegate_check_list tools "$tools" || return 1
  fi
  if [ "$want_lines" -ge 8 ]; then
    case "$l8" in peers=*) peers=${l8#peers=} ;; *) HH_DELEGATE_WHY="line 8 is not peers=<list>"; return 1 ;; esac
    hh_delegate_check_list peers "$peers" || return 1
  fi
  hook=on   # versions 1 to 4 have no switch: the away hook stays on
  if [ "$want_lines" -ge 9 ]; then
    case "$l9" in hook=on|hook=off) hook=${l9#hook=} ;; *) HH_DELEGATE_WHY="line 9 is not hook=on or hook=off"; return 1 ;; esac
  fi
  if [ "$want_lines" -ge 10 ]; then
    case "$l10" in push=*) push=${l10#push=} ;; *) HH_DELEGATE_WHY="line 10 is not push=<list>"; return 1 ;; esac
    hh_delegate_check_list push "$push" || return 1
  fi
  if [ "$want_lines" -ge 11 ]; then
    case "$l11" in board=*) board=${l11#board=} ;; *) HH_DELEGATE_WHY="line 11 is not board=<list>"; return 1 ;; esac
    hh_delegate_check_list board "$board" || return 1
  fi
  [ "$until" -gt "$now" ] || { HH_DELEGATE_WHY="the file has expired"; return 1; }
  [ "$until" -le $((now + 604800)) ] || { HH_DELEGATE_WHY="until is more than 7 days ahead"; return 1; }
  HH_DR_HUB=$hub; HH_DR_UNTIL=$until; HH_DR_MCP=$mcp; HH_DR_HOSTS=$hosts; HH_DR_TOOLS=$tools; HH_DR_PEERS=$peers; HH_DR_HOOK=$hook; HH_DR_PUSH=$push; HH_DR_BOARD=$board
  printf '%s\t%s\t%s\n' "$hub" "$until" "$mcp"
}
hh_delegate_now() { hh_delegate_read "$(hh_delegate_path)" 0; }
# hh_delegate_mine: 0 when this user's delegate file is valid and the hub it names is this user's; sets HH_DG_HUB (resolved), HH_DG_UNTIL,
# HH_DG_MCP and HH_DG_UID, else HH_DELEGATE_WHY says which check failed. It runs in the caller's shell, never inside $(...): the output of
# hh_delegate_now is dropped and its HH_DR_* variables are read instead. It is the only caller of hh_delegate_now. The hub, its
# .hivehouse-hub/, projects.json (which decides the homes that get bypass) and hub.json (the identity away_hub_caller checks) must belong to
# the caller and not be a link or writable by group or others: a user who could write them could name their own project, or the hub.
# hh_hub_records_trusted <hub root> <uid>: 0 when the hub folder, .hivehouse-hub/, projects.json and hub.json all belong to that user (hh_path_trusted
# strict); else 1, with HH_DELEGATE_WHY the first reason and HH_BAD_LIST every failing path as "<path><TAB><reason>" lines. The one list of what
# decides a hub, shared by hh_delegate_mine and the check `hh-hub away` runs before it prints anything.
HH_BAD_LIST=""
hh_hub_records_trusted() {
  local h="$1" u="$2" kind p first=""
  HH_BAD_LIST=""
  for kind in "dir:$h" "dir:$h/$HH_HUB_DIR" "file:$h/$HH_HUB_DIR/projects.json" "file:$h/$HH_HUB_DIR/hub.json"; do
    p=${kind#*:}
    hh_path_trusted "$p" "${kind%%:*}" "$u" strict && continue
    [ -n "$first" ] || first=$HH_DELEGATE_WHY
    HH_BAD_LIST="$HH_BAD_LIST$p"$'\t'"$HH_DELEGATE_WHY"$'\n'
  done
  [ -z "$HH_BAD_LIST" ] && return 0
  HH_DELEGATE_WHY=$first; return 1
}
HH_DG_UID=""
hh_delegate_mine() {
  HH_DG_HUB=""; HH_DG_UNTIL=""; HH_DG_MCP=""; HH_DG_HOSTS=""; HH_DG_TOOLS=""; HH_DG_PEERS=""; HH_DG_HOOK=""; HH_DG_PUSH=""; HH_DG_BOARD=""; HH_DG_UID=$(hh_real_uid) || HH_DG_UID=""
  case "$HH_DG_UID" in ''|*[!0-9]*) HH_DG_UID=""; HH_DELEGATE_WHY="this user's id cannot be read"; return 1 ;; esac
  hh_jq_resolve
  [ -n "$HH_JQ" ] || { HH_DELEGATE_WHY="no root-owned jq was found (/usr/bin/jq, /usr/local/bin/jq or /opt/homebrew/bin/jq), so the hub's records cannot be read safely"; return 1; }
  hh_delegate_now >/dev/null || return 1
  HH_DG_HUB=$(cd "$HH_DR_HUB" 2>/dev/null && pwd -P) || { HH_DG_HUB=""; HH_DELEGATE_WHY="the hub folder $HH_DR_HUB cannot be entered"; return 1; }
  hh_hub_records_trusted "$HH_DG_HUB" "$HH_DG_UID" || { HH_DG_HUB=""; return 1; }
  HH_DG_UNTIL=$HH_DR_UNTIL; HH_DG_MCP=$HH_DR_MCP; HH_DG_HOSTS=$HH_DR_HOSTS; HH_DG_TOOLS=$HH_DR_TOOLS; HH_DG_PEERS=$HH_DR_PEERS; HH_DG_HOOK=$HH_DR_HOOK; HH_DG_PUSH=$HH_DR_PUSH; HH_DG_BOARD=$HH_DR_BOARD
}
# hh_hub_root_here: 0 when the caller's project is a hub's root, setting HH_HUB_ROOT_HERE to it: HH_PROJECT when set, else the git root, else the cwd (never a
# parent folder: the projects of a hub live inside its folder). A hub's root is a folder holding a real (not linked) $HH_HUB_DIR/.
HH_HUB_ROOT_HERE=""
hh_hub_root_here() {
  local r
  HH_HUB_ROOT_HERE=""
  if [ -n "${HH_PROJECT:-}" ]; then r=$(cd -P "$HH_PROJECT" 2>/dev/null && pwd -P) || return 1
  else r=$(hh_project_root 2>/dev/null) || r=$(pwd -P); fi
  [ -d "$r/$HH_HUB_DIR" ] && [ ! -L "$r/$HH_HUB_DIR" ] || return 1
  HH_HUB_ROOT_HERE=$r
}
# hh_away_for_hub <hub root>: 0 when the owner is away for that hub: a valid delegate file that names it, or a delegate file that exists and is refused and
# names it or names no hub (fail closed: an unreadable file is not a licence to read custom/). No file at all, or a valid one naming another hub: 1.
hh_away_for_hub() {
  local hub
  hub=$(cd -P "$1" 2>/dev/null && pwd -P) || return 1
  HH_DR_ABSENT=""; HH_DR_HUB=""
  hh_jq_resolve; [ -n "$HH_JQ" ] || return 1   # no root-owned jq: away mode cannot have been switched on here, and the delegate file cannot be read
  if hh_delegate_mine; then [ "$HH_DG_HUB" = "$hub" ]; return; fi   # hh_delegate_mine is the one reader of the file (it sets HH_DR_ABSENT and HH_DR_HUB)
  [ "${HH_DR_ABSENT:-}" != 1 ] || return 1
  [ -z "${HH_DR_HUB:-}" ] || [ "$(cd "$HH_DR_HUB" 2>/dev/null && pwd -P)" = "$hub" ]
}
# What to say after hh_away_for_hub said yes: a refused file counts as away (by design), and then the message says the file is there,
# why it is refused and what removes it, never that the owner is away.
hh_away_words() {
  if [ -n "${HH_DG_HUB:-}" ]; then echo "the owner is away"
  else echo "a delegate file is there but refused (${HH_DELEGATE_WHY:-unreadable}), which counts as away until the owner removes it (hh-hub back prints how)"; fi
}
# hh_env_has <pid> <NAME=value>: 0 the process was launched with it; 1 its environment is visible and lacks it; 2 no
# environment is visible at all (the caller says so and does not pretend to have checked). Linux reads /proc/<pid>/environ,
# which is exact. macOS `ps -E` prints the arguments and the environment on one line: the process's own arguments are
# taken off the front first (so a marker spelled in an argument does not count), and the rest is matched as whole words. The
# variables are joined with spaces, so a marker spelled inside another variable's value (FOO="x HH_AWAY_BYPASS=1 y") counts:
# macOS cannot tell them apart. Linux /proc/<pid>/environ is exact.
# macOS shows no environment for Apple platform binaries (bash, sleep), so a non-platform process is needed to read one:
# Claude Code is one.
hh_env_has() {
  local pid="$1" want="$2" line args rest
  if [ -r "/proc/$pid/environ" ]; then
    while IFS= read -r -d '' line; do [ "$line" = "$want" ] && return 0; done < "/proc/$pid/environ"
    return 1
  fi
  line=$(/bin/ps -E -ww -p "$pid" -o command= 2>/dev/null); args=$(/bin/ps -ww -p "$pid" -o command= 2>/dev/null)
  [ -n "$args" ] || return 2
  case "$line" in "$args"*) rest=${line#"$args"} ;; *) return 2 ;; esac
  case " $rest " in *" PATH="*|*" HOME="*|*" USER="*|*" SHELL="*) ;; *) return 2 ;; esac
  case " $rest " in *" $want "*) return 0 ;; esac
  return 1
}

# ---- folder trust: what Claude Code asks before it works in a folder -------------------------------------------------------------
# hh_claude_trusts <dir>: 0 when Claude Code will not show its folder-trust dialog there; sets HH_TRUST_KEY to the folder whose entry in
# <config dir>/.claude.json (.projects[<folder>].hasTrustDialogAccepted) decides it. Measured on Claude Code 2.1.291: a plain folder is
# trusted when it or any folder above it is; a git repository does NOT inherit from a folder above it, and a worktree is judged by its
# MAIN repository's entry (accepting the dialog in a worktree writes that key, not the worktree's).
hh_claude_dir() { printf '%s\n' "${CLAUDE_CONFIG_DIR:-${HOME:-/}/.claude}"; }   # Claude Code's config folder: the one place it is resolved (the hook keeps its own, being a separate script)
hh_claude_json() { printf '%s\n' "${CLAUDE_CONFIG_DIR:-${HOME:-/}}/.claude.json"; }   # the user-level state file: inside the config folder when CLAUDE_CONFIG_DIR is set, else in the home folder
hh_claude_trusts() {
  local d common t cj; cj=$(hh_claude_json)
  d=$(cd "$1" 2>/dev/null && pwd -P) || d=$1
  HH_TRUST_KEY=$d
  if common=$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && [ -n "$common" ]; then
    case "$common" in */.git) HH_TRUST_KEY=${common%/.git} ;; *) HH_TRUST_KEY=$(git -C "$d" rev-parse --show-toplevel 2>/dev/null) || HH_TRUST_KEY=$d ;; esac
    [ "$(jq -r --arg p "$HH_TRUST_KEY" '.projects[$p].hasTrustDialogAccepted // false' "$cj" 2>/dev/null)" = true ]
    return
  fi
  t=$d
  while :; do
    [ "$(jq -r --arg p "$t" '.projects[$p].hasTrustDialogAccepted // false' "$cj" 2>/dev/null)" = true ] && return 0
    [ "$t" = / ] && return 1; t=${t%/*}; [ -n "$t" ] || t=/
  done
}

# ---- bypass: granted only while the owner is away -----------------------------------------------------------------------
# bypassPermissions is started by hivehouse only when ALL of these hold: the owner's root-owned delegate file is valid, the project's
# home is listed in the hub that file names, and the caller's own Claude carries the away marker in its launch environment
# (hh_away_caller). The owner's own unmarked sessions and a plain shell never get it. Nothing here is read from an argument or a
# setting the caller can write.
HH_DG_HUB=""; HH_DG_UNTIL=""; HH_DG_MCP=""; HH_DG_PROJECT=""; HH_DG_HOOK=""; HH_DR_HOOK=""; HH_DG_PUSH=""; HH_DR_PUSH=""; HH_DG_BOARD=""; HH_DR_BOARD=""   # set here as the library loads, whatever the environment held: the hook switch comes only from the file
hh_delegate_for_project() {  # hh_delegate_for_project <project root>: 0 when delegate is valid and that root is a listed home or one of its team roots; sets HH_DG_*
  local hub r name home abs t
  HH_DG_PROJECT=""
  hh_delegate_mine || return 1
  hub=$HH_DG_HUB
  r=$(cd "$1" 2>/dev/null && pwd -P) || { HH_DG_HUB=""; HH_DG_UNTIL=""; HH_DG_MCP=""; HH_DG_HOOK=""; HH_DG_PUSH=""; HH_DG_BOARD=""; return 1; }
  while IFS=$'\t' read -r name home; do
    case "$home" in /*) abs=$home ;; *) abs="$hub/$home" ;; esac
    abs=$(cd "$abs" 2>/dev/null && pwd -P) || continue
    while IFS= read -r t; do
      [ "$t" = "$r" ] || continue
      # the home and the team root must be the caller's: bypass sessions run as this user, and in another user's folder (or one the group can
      # write) they would load that folder's CLAUDE.md, .claude/settings.json hooks and .mcp.json. A worktree can sit anywhere.
      hh_path_trusted "$abs" dir "$HH_DG_UID" strict && hh_path_trusted "$t" dir "$HH_DG_UID" strict || break 2
      HH_DG_PROJECT=$name; return 0
    done < <(hh_team_roots "$abs")
  done < <("$HH_JQ" -r '.projects[]? | [.name, .home] | @tsv' "$hub/$HH_HUB_DIR/projects.json" 2>/dev/null)
  HH_DG_HUB=""; HH_DG_UNTIL=""; HH_DG_MCP=""; HH_DG_HOOK=""; HH_DG_PUSH=""; HH_DG_BOARD=""
  return 1
}
hh_away_caller() {  # 0 the caller's Claude carries the away marker; 1 it does not (or there is no Claude: a plain shell); 2 its environment cannot be read
  local pid; pid=$(hh_claude_ancestor) || return 1
  hh_env_has "$pid" HH_AWAY_BYPASS=1
}
# hh_away_marked: 0 when this call is from a marked (away) session: the process's own HH_AWAY_BYPASS=1, OR the launch environment of its Claude (what a
# Bash command cannot change: `unset HH_AWAY_BYPASS`, `HH_AWAY_BYPASS=0` and `env -u` reach only the process's own copy); 1 when neither says so; 2 when the Claude's
# launch environment cannot be read while the owner's delegate file exists (the caller refuses: no proof either way is no licence).
# An executable that is let through by the hook because of an owner's allowance calls this, and never trusts the process's variables alone.
hh_away_marked() {
  [ "${HH_AWAY_BYPASS:-}" != 1 ] || return 0
  hh_away_caller; case $? in
    0) return 0 ;;
    2) HH_DR_ABSENT=""; hh_jq_resolve; [ -z "$HH_JQ" ] || hh_delegate_mine >/dev/null 2>&1
       [ "${HH_DR_ABSENT:-}" = 1 ] && return 1
       return 2 ;;
  esac
  return 1
}
# hh_env_refuse <prefix>...: 1 (with HH_ENV_WHY naming it) when a variable of the caller's environment that starts with one of the prefixes is set. git and gh read
# the repository, the config, the remote and the credentials from such variables (GIT_DIR, GIT_CONFIG_COUNT/KEY/VALUE, GH_HOST, GH_TOKEN, ...), and the caller's own
# Bash command sets them for one call. GIT_EDITOR is the one variable a stock Claude Code session's Bash tool sets by itself (its own launch environment has no
# GIT_, GH_ or GITHUB_ variable; measured with ps -E); hh-push runs git with a cleared environment, so it is dropped, not trusted.
HH_ENV_WHY=""
hh_env_refuse() {
  local v p
  HH_ENV_WHY=""
  for v in $(compgen -v); do
    [ "$v" != GIT_EDITOR ] || continue
    for p in "$@"; do
      case "$v" in "$p"*) HH_ENV_WHY="the environment variable $v is set: git would read it instead of the repository's own settings"; return 1 ;; esac
    done
  done
  return 0
}
# hh_push_guarded: 0 when hh-push must apply the away checks to this caller: this user's delegate file is present (valid, expired or not) (whoever calls, a detached
# process with no Claude above it included, and the owner's own call), or the call is marked; 2 when it cannot be told; 1 otherwise (nothing changes).
hh_push_guarded() {
  local m f
  # the file's PRESENCE guards, valid or not: a push queued while the file was valid and run after it expired is still away's, and an unreadable file is no licence
  hh_jq_resolve
  if [ -n "$HH_JQ" ]; then
    HH_DR_ABSENT=""; hh_delegate_mine >/dev/null 2>&1
    [ "${HH_DR_ABSENT:-}" = 1 ] || return 0   # hh_delegate_read sets it only when there is no file at all; any failure before the read leaves it empty: guarded
  else f=$(hh_delegate_path) && { [ -e "$f" ] || [ -L "$f" ]; } && return 0; fi
  hh_away_marked; m=$?
  return "$m"
}
# hh_safe_git_setup: sets HH_GIT to the git command line for a guarded caller: /usr/bin/git (root's, not a PATH lookup), a cleared environment with the account's
# own home from the account database (never $HOME), a fixed PATH and C locale, no hooks and no fsmonitor. Fails (HH_PUSH_WHY) when /usr/bin/git is not
# root's executable or the account's home cannot be read.
hh_safe_git_setup() {
  local u h
  HH_GIT=()
  [ -x /usr/bin/git ] && hh_path_trusted /usr/bin/git file 0 strict || { HH_PUSH_WHY="/usr/bin/git is missing, not executable or not root's (${HH_DELEGATE_WHY:-})"; return 1; }
  u=$(/usr/bin/id -un 2>/dev/null) || u=""
  case "$u" in ''|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}._-]*|-*) HH_PUSH_WHY="this account's name cannot be read"; return 1 ;; esac
  if [ -x /usr/bin/dscl ]; then h=$(/usr/bin/dscl . -read "/Users/$u" NFSHomeDirectory 2>/dev/null | /usr/bin/awk 'NR==1{print $2}')
  else h=$(/usr/bin/getent passwd "$u" 2>/dev/null | /usr/bin/cut -d: -f6); fi
  case "$h" in /*) ;; *) HH_PUSH_WHY="this account's home folder cannot be read from the account database"; return 1 ;; esac
  HH_GIT=(/usr/bin/env -i "HOME=$h" PATH=/usr/bin:/bin LC_ALL=C /usr/bin/git -c core.hooksPath=/dev/null -c core.fsmonitor=false)
}
# hh_board_gh: prints the gh hh-board runs: the first executable of a fixed list, never a PATH lookup (a fake gh first on PATH is the caller's to put there).
# The one line a test rewrites to name a fixture.
hh_board_gh_candidates() { echo '/opt/homebrew/bin/gh /usr/local/bin/gh /usr/bin/gh'; }
hh_board_gh() { local c; for c in $(hh_board_gh_candidates); do [ -x "$c" ] && { printf '%s\n' "$c"; return 0; }; done; return 1; }
# hh_board_repo_ok <owner/name>: 0 when that GitHub repository is the origin remote of one of the repositories of the caller's project in the hub's
# projects.json (the home and its repos; the caller's project is the entry whose home is the repository home of the working folder, or a worktree of it).
# HH_BOARD_WHY says why not. Run after hh_delegate_mine and hh_safe_git_setup.
HH_BOARD_WHY=""
hh_board_repo_ok() {
  local want top home name h abs r url o
  HH_BOARD_WHY=""
  want=$(printf '%s' "$1" | /usr/bin/tr 'A-Z' 'a-z')
  top=$(pwd -P) || { HH_BOARD_WHY="the working folder cannot be read"; return 1; }
  while [ ! -e "$top/.git" ]; do [ "$top" != / ] && [ -n "$top" ] || { HH_BOARD_WHY="not inside a repository"; return 1; }; top=${top%/*}; done
  home=$(hh_repo_home "${top:-/}") || { HH_BOARD_WHY="this repository's home cannot be proved"; return 1; }
  hh_safe_git_setup || { HH_BOARD_WHY=$HH_PUSH_WHY; return 1; }
  while IFS=$'\t' read -r name h; do
    case "$h" in /*) abs=$h ;; *) abs="$HH_DG_HUB/$h" ;; esac
    abs=$(cd -P "$abs" 2>/dev/null && pwd -P) || continue
    [ "$abs" = "$home" ] || continue
    while IFS= read -r r; do
      case "$r" in /*) ;; *) r="$HH_DG_HUB/$r" ;; esac
      r=$(cd -P "$r" 2>/dev/null && pwd -P) || continue
      url=$("${HH_GIT[@]}" -C "$r" remote get-url origin 2>/dev/null) || continue
      o=${url%.git}; o=${o#git@github.com:}; o=${o#ssh://git@github.com/}; o=${o#https://github.com/}; o=${o#http://github.com/}
      o=$(printf '%s' "$o" | /usr/bin/tr 'A-Z' 'a-z')
      [ "$o" = "$want" ] && return 0
    done < <(printf '%s\n' "$abs"; "$HH_JQ" -r --arg n "$name" '.projects[]? | select(.name == $n) | .repos[]?' "$HH_DG_HUB/$HH_HUB_DIR/projects.json" 2>/dev/null)
    HH_BOARD_WHY="none of this project's repositories has origin $1"; return 1
  done < <("$HH_JQ" -r '.projects[]? | .name as $n | ([.home] + [.repos[]?])[] | [$n, .] | @tsv' "$HH_DG_HUB/$HH_HUB_DIR/projects.json" 2>/dev/null)
  HH_BOARD_WHY="this repository ($home) is neither the home nor a repository of a project in the hub's projects.json"; return 1
}
hh_push_never() {  # hh_push_never <branch>: 0 when the branch is one hh-push never pushes while the owner is away (HH_PUSH_NEVER, any case)
  local lc; lc=$(printf '%s' "$1" | /usr/bin/tr 'A-Z' 'a-z')
  case "$HH_PUSH_NEVER" in *" $lc "*) return 0 ;; esac
  return 1
}
# hh_push_away_check <branch>: 0 when an away session (the marker is set) may push that branch with hh-push; else 1 with HH_PUSH_WHY saying
# the first thing that failed. Everything is read from the owner's root-owned delegate file and the hub's records, never from the session's
# own say-so, and a check that cannot be made refuses. All of these hold: the delegate file is valid, is this user's and names the hub the session
# was launched under (HH_AWAY_HUB); its push= has a <name>/* that matches the branch; the branch is not on HH_PUSH_NEVER (any case); and the
# repository the caller stands in is a project home listed in that hub's projects.json, or a worktree of one (hh_repo_home reads both of git's
# pointers, so a worktree that only claims a home is refused). The remote name and the hash, fast-forward and no-force rules are hh-push's own.
# Built-ins only, so a git on the session's PATH is not consulted for who the caller is.
hh_push_away_check() {
  local branch="$1" lc e seg hub d top home name h abs hit=""
  HH_PUSH_WHY=""
  hh_delegate_mine || { HH_PUSH_WHY="the owner's away file is expired or not valid ($HH_DELEGATE_WHY): every push is refused until the owner runs hh-hub back, or renews it with hh-hub away"; return 1; }
  [ -n "${HH_AWAY_HUB:-}" ] && hub=$(cd -P "$HH_AWAY_HUB" 2>/dev/null && pwd -P) || { HH_PUSH_WHY="the session's hub (HH_AWAY_HUB) cannot be read"; return 1; }
  [ "$hub" = "$HH_DG_HUB" ] || { HH_PUSH_WHY="the delegate file names another hub than this session's"; return 1; }
  [ -n "$HH_DG_PUSH" ] || { HH_PUSH_WHY="the owner's delegate file allows no push (push= is empty)"; return 1; }
  hh_push_never "$branch" && { HH_PUSH_WHY="$branch is never pushed while the owner is away"; return 1; }
  e=$HH_DG_PUSH
  while :; do
    seg=${e%%,*}; seg=${seg%/\*}
    case "$branch" in "$seg"/?*) hit=1; break ;; esac
    case "$e" in *,*) e=${e#*,} ;; *) break ;; esac
  done
  [ -n "$hit" ] || { HH_PUSH_WHY="$branch matches none of the owner's push= patterns ($HH_DG_PUSH)"; return 1; }
  d=$(pwd -P) || { HH_PUSH_WHY="the working folder cannot be read"; return 1; }
  top=$d
  while [ ! -e "$top/.git" ]; do [ "$top" != / ] && [ -n "$top" ] || { HH_PUSH_WHY="not inside a repository"; return 1; }; top=${top%/*}; done
  home=$(hh_repo_home "${top:-/}") || { HH_PUSH_WHY="this repository's home cannot be proved (a home, or a worktree both of whose pointers agree, is required)"; return 1; }
  while IFS=$'\t' read -r name h; do
    case "$h" in /*) abs=$h ;; *) abs="$HH_DG_HUB/$h" ;; esac
    abs=$(cd -P "$abs" 2>/dev/null && pwd -P) || continue
    [ "$abs" = "$home" ] || continue
    hh_path_trusted "$abs" dir "$HH_DG_UID" strict || { HH_PUSH_WHY="the project home is not this user's: $HH_DELEGATE_WHY"; return 1; }
    return 0
  done < <("$HH_JQ" -r '.projects[]? | [.name, .home] | @tsv' "$HH_DG_HUB/$HH_HUB_DIR/projects.json" 2>/dev/null)
  HH_PUSH_WHY="this repository ($home) is not a project home listed in the hub's projects.json"; return 1
}
# A permission mode hivehouse starts a session in (hh-spawn's and hh-hub's --mode). bypassPermissions only as above, and so only with the
# project's root.
HH_PERMISSION_MODES="plan dontAsk default acceptEdits auto"
hh_check_mode() {  # hh_check_mode <mode> <who> [<project root>]: exits 4 unless hivehouse may start a session in that mode
  local mode="$1" who="$2" root="${3:-}"
  if [ "$mode" = bypassPermissions ]; then
    [ -n "$root" ] || hh_die 4 "bypassPermissions is never started by $who without a project to check it for"
    hh_delegate_for_project "$root" || hh_die 4 "bypassPermissions is started only while the owner's delegate file is valid for this project (hh-hub away prints how to make it)"
    hh_away_caller
    case $? in
      0) return 0 ;;
      2) hh_die 4 "this session's launch environment cannot be read, so the away marker cannot be checked: $who refuses bypassPermissions" ;;
      *) hh_die 4 "bypassPermissions is started only for a session carrying the away marker (HH_AWAY_BYPASS), which hh-hub away's start line sets" ;;
    esac
  fi
  case " $HH_PERMISSION_MODES " in *" $mode "*) return 0 ;; esac
  hh_die 4 "unknown permission mode: $mode"
}
# What a session started in bypass gets: the marker and the hook's three variables, and no Chrome. It starts with every MCP server
# Claude Code is configured with (user, project, plugin and claude.ai connectors): the hook, when it is on, refuses the ones the owner's
# mcp= list does not name. Never for any other mode.
HH_BP_ENVS=(); HH_BP_ARGS=()
# Chrome: off for every away launch (--no-chrome) unless the owner turned it on (Chrome in the delegate file's tools=) AND a session that holds the
# grant passes it down (hh-hub start --chrome or wake --chrome by the hub, hh-spawn --chrome by a session that carries HH_AWAY_CHROME=1). A granted launch gets
# HH_AWAY_CHROME=1 in its launch environment and no --no-chrome. The hub's own start never has it.
hh_delegate_chrome_on() { case ",$HH_DG_TOOLS," in *,Chrome,*) return 0 ;; esac; return 1; }   # after hh_delegate_for_project: the owner's switch
hh_chrome_caller() {  # 0 the caller's Claude carries the Chrome grant (HH_AWAY_CHROME=1); 1 it does not (or no Claude); 2 its environment cannot be read
  local pid; pid=$(hh_claude_ancestor) || return 1
  hh_env_has "$pid" HH_AWAY_CHROME=1
}
hh_bypass_launch() {  # hh_bypass_launch <project root> [chrome: 1 grants it]: HH_BP_ENVS (tmux -e) and HH_BP_ARGS (claude flags) for a bypass launch; call only after hh_check_mode
  hh_delegate_for_project "$1" || return 1
  HH_BP_ENVS=(-e "HH_AWAY_BYPASS=1" -e "HH_AWAY_HUB=$HH_DG_HUB" -e "HH_AWAY_MCP_ALLOW=$HH_DG_MCP")
  HH_BP_ARGS=(--no-chrome)
  if [ "${2:-0}" = 1 ]; then
    hh_delegate_chrome_on || { HH_DELEGATE_WHY="the owner's delegate file does not turn Chrome on (hh-hub away --chrome)"; return 1; }
    HH_BP_ENVS+=(-e "HH_AWAY_CHROME=1"); HH_BP_ARGS=()
  fi
}
# The hub's own away start, as items: "env NAME=value" for each launch variable, then "arg <item>" for each claude argument, in order.
# The one place the start line hh-hub away prints and hh-hub away-args are built from, so the two cannot drift.
hh_away_hub_items() {  # hh_away_hub_items <hub root> <hub name> <mcp allow list> <session id or empty> <plugin name>
  printf 'env HH_AWAY_BYPASS=1\nenv HH_PROJECT=%s\nenv HH_AWAY_HUB=%s\nenv HH_AWAY_MCP_ALLOW=%s\n' "$1" "$1" "$3"
  if [ -n "$4" ]; then printf 'arg --permission-mode\narg bypassPermissions\narg --no-chrome\narg --resume\narg %s\n' "$4"; hh_remote_control_items "$2"
  else printf 'arg --name\narg %s\n' "$2"; hh_remote_control_items "$2"; printf 'arg --permission-mode\narg bypassPermissions\narg --no-chrome\narg /%s:hub\n' "$5"; fi
}
hh_is_number() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; }   # hh_is_number <value>: digits only
# A model or an effort as hivehouse passes one to claude: letters, digits, '.', '_', '[', ']' and '-', not starting with '-'.
hh_is_model_name() {  # hh_is_model_name <value>: 0 when it is one
  case "$1" in ''|-*|*[!${HH_LOWER}${HH_UPPER}${HH_DIGITS}._\[\]-]*) return 1 ;; esac
  return 0
}
# hh_open_window <tmux session> <window name> <cwd> <command> [-e VAR=value]...: a window in that session, which is made when
# it does not exist; prints the new pane. The one place hh-spawn and hh-hub open a pane.
hh_away_envs_complete() {  # after hh_bypass_launch (or none): every away variable the launch did not set is passed empty (-e VAR=), so a tmux session environment can never supply one
  local v
  for v in $HH_AWAY_VARS; do case " ${HH_BP_ENVS[*]-} " in *" $v="*) ;; *) HH_BP_ENVS+=(-e "$v=") ;; esac; done
}
hh_open_window() {
  local s="$1" n="$2" c="$3" cmd="$4" pane a prev="" v; shift 4
  # A tmux server started by a marked caller copies that caller's whole environment into its GLOBAL environment, and every later pane
  # of any mode would inherit it: the server is started without the three away variables, a server already holding them is cleaned,
  # and a bypass agent gets its own through -e.
  for v in $HH_AWAY_VARS; do hh_tmux set-environment -g -u "$v" 2>/dev/null; done
  if hh_tmux has-session -t "=$s" 2>/dev/null; then
    # the target session's own environment too: a session that set one of them (tmux set-environment) would hand it to every window opened in it
    for v in $HH_AWAY_VARS; do hh_tmux set-environment -t "=$s" -u "$v" 2>/dev/null; done
    hh_tmux new-window -d -P -F '#{pane_id}' -t "=$s:" -n "$n" -c "$c" "$@" "$cmd"
  else
    pane=$(hh_tmux_unmarked new-session -d -P -F '#{pane_id}' -s "$s" -n "$n" -c "$c" "$@" "$cmd") || return $?
    # -e on new-session sets the SESSION's environment, which every later window of it would inherit: the away marker of a bypass agent,
    # say, reaching an agent that is not in bypass. These variables belong to this one process, which already has them.
    for a in "$@"; do [ "$prev" = -e ] && hh_tmux set-environment -t "=$s" -u "${a%%=*}" 2>/dev/null; prev=$a; done
    printf '%s\n' "$pane"
  fi
}
hh_pane_question() {  # hh_pane_question <socket, or empty for hivehouse's own server> <pane>: 0 when a dialog waits on its screen
  local t
  [ -n "$2" ] || return 1
  t=$(hh_tmux_on "$1" capture-pane -p -e -J -t "$2" 2>/dev/null) || return 1
  printf '%s\n' "$t" | hh_pane_idle_text; [ $? -eq 3 ]
}
# ---- the delete guard's one predicate: bin/guard/{rm,find,rsync} and the rm hook both ask these two ---------------------------------------
# hh_rm_canon names a path one way: absolute, ~ and $HOME expanded, dot segments collapsed, every link resolved except the last, which is
# resolved only when the operand ends in / (what rm and the shell do). An empty path stays empty. HH_GUARD_ROOT (a test seam) makes
# hh_rm_protected judge paths as if that folder were /, and is honoured only when it lies inside a system temp location; nothing else reads it.
hh_rm_canon() {  # hh_rm_canon <path> <cwd>
  local p="$1" cur=/ queue seg next tgt trail="" n=0 last
  [ -n "$p" ] || { printf '\n'; return 0; }
  case "$p" in "~") p=$HOME ;; "~/"*) p="$HOME/${p#\~/}" ;; esac
  p=${p//\$\{HOME\}/$HOME}; p=${p//\$HOME/$HOME}
  case "$p" in /*) ;; *) p="${2:-/}/$p" ;; esac
  case "$p" in */) trail=1 ;; esac
  queue=${p#/}
  while [ -n "$queue" ]; do
    seg=${queue%%/*}
    case "$queue" in */*) queue=${queue#*/} ;; *) queue="" ;; esac
    case "$seg" in ''|.) continue ;; ..) cur=${cur%/*}; cur=${cur:-/}; continue ;; esac
    next="${cur%/}/$seg"
    last=0; case "$queue" in *[!/]*) ;; *) last=1 ;; esac
    if [ -L "$next" ] && { [ "$last" = 0 ] || [ -n "$trail" ]; } && [ "$n" -lt 40 ]; then
      n=$((n + 1)); tgt=$(readlink "$next")
      case "$tgt" in /*) cur=/ ;; esac
      queue="$tgt${queue:+/$queue}"; queue=${queue#/}
      continue
    fi
    cur=$next
  done
  printf '%s\n' "$cur"
}
hh_rm_system_temp() {  # hh_rm_system_temp <canonical path>: 0 when it is, or lies inside, a system temp location
  case "$1" in /private/var/folders/?*|/private/tmp|/private/tmp/*|/var/tmp|/var/tmp/*|/private/var/tmp|/private/var/tmp/*|/tmp|/tmp/*) return 0 ;; esac
  return 1
}
hh_rm_map() {  # hh_rm_map <canonical path>: the name it has when HH_GUARD_ROOT is taken as /; the seam counts only inside a system temp location
  local r p="$1"; [ -n "${HH_GUARD_ROOT:-}" ] || { printf '%s\n' "$p"; return 0; }
  r=$(hh_rm_canon "$HH_GUARD_ROOT" /)
  hh_rm_system_temp "$r" || { printf '%s\n' "$p"; return 0; }
  case "$p" in "$r") printf '/\n' ;; "$r"/*) printf '%s\n' "${p#"$r"}" ;; *) printf '%s\n' "$p" ;; esac
}
hh_rm_protected() {  # hh_rm_protected <canonical path>: 0 and the reason on stdout when a delete may not touch it; 1 when it may
  local p="$1" q z c h r s pr tz d b
  [ -n "$p" ] || { echo "an empty operand"; return 0; }
  q=$(hh_rm_map "$p")
  [ "$q" != / ] || { echo "the root folder"; return 0; }
  # the temp zones: a temp root is refused, anything inside one passes (tests make and delete temp repositories there)
  tz=""; [ -z "${TMPDIR:-}" ] || tz=$(hh_rm_map "$(hh_rm_canon "$TMPDIR" /)")
  # $TMPDIR is the environment's word, so it is a zone only when it lies inside a system temp location (a wrong TMPDIR must not undo the guard)
  hh_rm_system_temp "$tz" || tz=""
  for z in "$tz" /private/tmp /tmp /var/tmp /private/var/tmp; do
    [ -n "$z" ] || continue
    for c in "$z" "$(hh_rm_canon "$z" /)"; do
      [ "$q" != "$c" ] || { echo "a temporary folder itself ($c)"; return 0; }
    done
  done
  for z in "$tz" /private/tmp /tmp /var/tmp /private/var/tmp; do
    [ -n "$z" ] || continue
    for c in "$z" "$(hh_rm_canon "$z" /)"; do
      case "$q" in "$c"/*) return 1 ;; esac
    done
  done
  s=${q//[!\/]/}
  [ "${#s}" -ge 3 ] || { echo "a folder fewer than 3 levels deep ($q)"; return 0; }
  h=$(hh_rm_map "$(hh_rm_canon "$HOME" /)")
  case "$h/" in "$q"/*) echo "the home folder, or a folder that holds it ($q)"; return 0 ;; esac
  # the roots of synced cloud folders (standard macOS and Dropbox places): deleting one syncs the deletion to the cloud; what is inside stays deletable
  d=${q%/*}; b=${q##*/}
  if [ "$q" = "$h/Library/CloudStorage" ] || [ "$d" = "$h/Library/CloudStorage" ] || [ "$q" = "$h/Library/Mobile Documents" ] \
    || [ "$q" = "$h/Library/Mobile Documents/com~apple~CloudDocs" ]; then echo "the root of a synced cloud folder ($q)"; return 0; fi
  if [ "$d" = "$h" ]; then case "$b" in Dropbox|"Dropbox ("*) echo "the root of a synced cloud folder ($q)"; return 0 ;; esac; fi
  for r in "$h/.claude" "$(hh_rm_map "$(hh_rm_canon "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" /)")"; do
    [ "$q" != "$r" ] || { echo "Claude Code's own folder ($q)"; return 0; }
  done
  pr=$(hh_rm_map "$(hh_rm_canon "$(dirname "${BASH_SOURCE[0]}")/.." /)")
  case "$pr/" in "$q"/*) echo "the plugin root, or a folder that holds it ($q)"; return 0 ;; esac
  [ ! -L "$p" ] || return 1   # a link is judged as itself, not as what it points at
  if [ -d "$p/.git" ]; then echo "a git repository root ($q)"; return 0; fi
  if [ -d "$p/$HH_HUB_DIR" ]; then echo "a hub folder ($q)"; return 0; fi
  if [ -d "$p/$HH_STATE_DIR" ]; then echo "a project home ($q)"; return 0; fi
  return 1
}
# ---- the delete guard's shared steps (bin/guard/rm, find and rsync) --------------------------------------------------------------------------
# hh_guard_judge <tool> <operand>...: 0 when every operand may be touched; otherwise says which one may not, on stderr, and returns 1, so that
# the whole call is refused and nothing is deleted. HH_GUARD_REAL (a test seam) is the program the guard hands a call to instead of the real one.
hh_guard_judge() {
  local tool="$1" op c why; shift
  for op in "$@"; do
    c=$(hh_rm_canon "$op" "$PWD")
    if why=$(hh_rm_protected "$c"); then
      printf "%s: %s refused: '%s' is %s; nothing was deleted. Name what you mean to delete, with its full path; if this really is the target, the owner runs it.\n" "$HH_PREFIX" "$tool" "$op" "$why" >&2
      return 1
    fi
  done
  return 0
}
hh_guard_launch() {  # hh_guard_launch: a shell prefix, `export PATH=<guard>:"$PATH"; `, for a pane's command: it runs after the user's shell startup files, which may rewrite PATH
  local g; g=$(cd "$(dirname "${BASH_SOURCE[0]}")/guard" 2>/dev/null && pwd -P) || return 0
  printf 'export PATH=%q:"$PATH"; ' "$g"
}
hh_guard_enter() {  # hh_guard_enter <tool>: the loop stop. A guard counts the guards of its own tool the call has passed through (in the environment, which its exec
  # hands on); the fifth refuses, so that two guards that hand the call to each other end in an error instead of running for ever
  local v="HH_GUARD_DEPTH_$1" n
  n=${!v:-0}; case "$n" in ''|*[!0-9]*) n=99 ;; esac
  if [ "$n" -ge 5 ]; then
    echo "$HH_PREFIX: $1 refused: the call has passed through $n guards in a row (more than one copy of bin/guard is on PATH, and one hands the call to another); nothing was run" >&2
    return 1
  fi
  export "$v=$((n + 1))"
}
hh_guard_real() {  # hh_guard_real <tool> <the guard's own folder>: the program to run, the first on PATH that is in no guard folder (every copy of
  # bin/guard holds the marker file .hh-guard, so a second copy on PATH, from another install or an older version, is passed over too)
  local t="$1" gd="$2" d dd IFS=:
  if [ -n "${HH_GUARD_REAL:-}" ]; then printf '%s\n' "$HH_GUARD_REAL"; return 0; fi
  for d in $PATH; do
    [ -n "$d" ] || continue
    dd=$(cd "$d" 2>/dev/null && pwd -P) || continue
    [ "$dd" != "$gd" ] && [ ! -e "$dd/.hh-guard" ] || continue
    [ -f "$dd/$t" ] && [ -x "$dd/$t" ] && { printf '%s\n' "$dd/$t"; return 0; }
  done
  echo "$HH_PREFIX: $t is not on PATH beyond the guard" >&2; return 1
}

#!/usr/bin/env bash
# docs/what-it-runs.md says in full what hivehouse runs and sends, the README keeps a short summary that links to it, and the plugin's
# description is the same text in plugin.json and in both places of marketplace.json.
. "$(dirname "$0")/lib.sh"
t_setup
R="$HH_REPO_ROOT/README.md"
PAGE="$HH_REPO_ROOT/docs/what-it-runs.md"
sum=$(awk '/^## What hivehouse runs and sends$/{f=1;next} /^## /{f=0} f' "$R")
for w in "(docs/what-it-runs.md)" "(docs/rm-guard.md)" "type into the panes" "Hooks." "hooks/hub.tsx" "hub_auto_start" "takes one model turn" "Nothing is sent to us" "talk to Anthropic" "a push you ask for" "project board you name" "over ssh to a remote host" "Claude memory files" "one secret file you name" "delegate mode" "OpenAI" "Permission prompts"; do
  assert_contains "the README's summary says: $w" "$sum" "$w"
done
sec=$(cat "$PAGE")
for w in "makes no network calls of its own" "sends nothing to us" "types into their panes" "Git worktrees and cleanup" "Bypass, only in delegate mode" "7 days at most" "(rm-guard.md)" "Pushes only on your word" "never forced" "ssh, scp and rsync to your own machines" "remote_hosts" "Local files" "hooks/hub.tsx" "hub_auto_start" "is on by default" "takes one model turn" "The listed files replace what is there" "is never overwritten" "permission_mode_local" "the keys for the option you chose" "away-mcp.json" "copies no MCP config" "\`--no-hook\`" "Chrome is off in them" "While that hook is on" "copies four things" "as a git bundle" "Claude memory files" "one secret file you name" "start-agent" "~/.claude.json" "~/.claude/settings.json" "launch environment of other Claude processes" "What \`hooks/hub.tsx\` runs" "\`status\` and \`tasks\` every 20 seconds," "\`wake\` and \`continue\`" "\`answer\`" "\`name\` and \`naming\`" "\`/rename\`" "\`/$T_PLUGIN:hub\`" "has had no turn yet" "sends nothing off the machine" "refuse Edit, Write and NotebookEdit" "common git commands that change a repository" "\`command.run\` for \`/hub-screen\`"; do
  assert_contains "the page says: $w" "$sec" "$w"
done
[ -f "$HH_REPO_ROOT/docs/rm-guard.md" ] && ok "the delete guard's page exists" || bad "docs/rm-guard.md is missing"
EM=$(printf '\xe2\x80\x94'); EN=$(printf '\xe2\x80\x93')   # written as bytes so that this file holds neither character
case "$sum$sec" in *"$EM"*|*"$EN"*) bad "the summary or the page has an em or en dash" ;; *) ok "the summary and the page have no em or en dash" ;; esac
D=$(jq -r .description "$HH_REPO_ROOT/.claude-plugin/plugin.json")
assert_eq "plugin.json's description" "$D" "An agent hub for Claude Code: one hub session passes each task to that project's team of Claude sessions in tmux, which plan, build, review and test on their own and leave pushes and spending to you."
assert_eq "marketplace.json's description is the same" "$(jq -r .description "$HH_REPO_ROOT/.claude-plugin/marketplace.json")" "$D"
assert_eq "...and so is its plugin entry's" "$(jq -r '.plugins[0].description' "$HH_REPO_ROOT/.claude-plugin/marketplace.json")" "$D"
cd /; t_teardown; t_done

#!/usr/bin/env bash
# One version number in three places: plugin.json, the marketplace's entry for this plugin and the newest numbered changelog heading.
# Claude Code offers an update by the marketplace's number and installs under plugin.json's, so a release that moves only one is not one.
. "$(dirname "$0")/lib.sh"
t_setup
p=$(jq -r .version "$HH_REPO_ROOT/.claude-plugin/plugin.json")
m=$(jq -r --arg n "$T_PLUGIN" '.plugins[] | select(.name == $n) | .version' "$HH_REPO_ROOT/.claude-plugin/marketplace.json")
h=$(grep -m1 -E '^## [0-9]' "$HH_REPO_ROOT/CHANGELOG.md")
case "$p" in [0-9]*.[0-9]*.[0-9]*) ok "plugin.json holds a version" ;; *) bad "plugin.json holds no version: [$p]" ;; esac
assert_eq "the marketplace's entry says the same" "$m" "$p"
assert_eq "...and so does the newest changelog heading" "$h" "## $p"
t_done

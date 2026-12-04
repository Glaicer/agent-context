#!/usr/bin/env bash
# Exercises bin/agent-ctx against throwaway repositories and a throwaway store.
set -euo pipefail

bin=$(cd "$(dirname "$0")/.." && pwd)/bin/agent-ctx
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export AGENT_CONTEXT_HOME=$tmp/store
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
failures=0

check() {
  local name=$1
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; failures=$((failures + 1)); fi
}
contains() { [[ $1 == *"$2"* ]]; }
lacks() { [[ $1 != *"$2"* ]]; }
fails() { ! "$@" >/dev/null 2>&1; }

git init -q "$tmp/myrepo"
git -C "$tmp/myrepo" commit -q --allow-empty -m init
git -C "$tmp/myrepo" worktree add -q "$tmp/workspaces/myrepo/feature" -b feature
wt=$tmp/workspaces/myrepo/feature
mkdir -p "$tmp/plain"

check "no context: dir fails" fails "$bin" dir "$wt"
check "no context: render is empty" test -z "$("$bin" render "$wt")"
check "no context: hook prints nothing" test -z "$(printf '{"cwd":"%s"}' "$wt" | "$bin" hook-claude)"
check "outside git: dir fails" fails "$bin" dir "$tmp/plain"

store=$AGENT_CONTEXT_HOME/projects/myrepo
check "init from a worktree uses the main repo name" test "$("$bin" init "$wt")" = "$store"
check "init creates AGENTS.md and docs/" test -f "$store/AGENTS.md" -a -d "$store/docs"
echo "Region PELICAN-42." >"$store/AGENTS.md"
"$bin" init "$wt" >/dev/null
check "init keeps an existing AGENTS.md" grep -qx "Region PELICAN-42." "$store/AGENTS.md"
check "dir from the main checkout" test "$("$bin" dir "$tmp/myrepo")" = "$store"

mkdir -p "$store/.scratch" "$store/notes/deep" "$store/.claude/skills/deploy" "$store/.git"
touch "$store/.scratch/idea.md" "$store/notes/deep/a.md" "$store/.claude/skills/deploy/SKILL.md" "$store/.git/HEAD"
out=$("$bin" render "$wt")
check "render includes AGENTS.md" contains "$out" "Region PELICAN-42."
check "render lists hidden files" contains "$out" "- $store/.scratch/idea.md"
check "render lists nested files" contains "$out" "- $store/notes/deep/a.md"
check "render leaves out skills" lacks "$out" "SKILL.md"
check "render leaves out .git" lacks "$out" "/.git/"
check "render does not list AGENTS.md" lacks "$out" "- $store/AGENTS.md"

mkdir -p "$store/drafts" "$store/notes/private"
touch "$store/drafts/x.md" "$store/drafts/keep.md" "$store/notes/private/p.md" "$store/old.log" "$store/notes/today.log"
printf 'drafts/*
!drafts/keep.md
/*.log
' >"$store/.agentignore"
printf 'private/
' >"$store/notes/.agentignore"
out=$("$bin" render "$wt")
check "agentignore hides matching files" lacks "$out" "$store/drafts/x.md"
check "agentignore negation keeps a file" contains "$out" "- $store/drafts/keep.md"
check "agentignore anchored pattern hides root file" lacks "$out" "$store/old.log"
check "agentignore anchored pattern keeps nested file" contains "$out" "- $store/notes/today.log"
check "nested agentignore hides its folder" lacks "$out" "$store/notes/private/"
check "render does not list .agentignore" lacks "$out" ".agentignore"
check "render still lists other files" contains "$out" "- $store/notes/deep/a.md"

hook=$(printf '{"cwd":"%s"}' "$wt" | "$bin" hook-claude)
check "hook emits SessionStart additionalContext" test "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$hook")" = SessionStart
check "hook carries the rendered text" test "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$hook")" = "$out"

mkdir -p "$tmp/with space"
git init -q "$tmp/with space/other"
git -C "$tmp/with space/other" remote add origin git@github.com:acme/Real-Repo.git
check "unmapped repo has no context" fails "$bin" dir "$tmp/with space/other"
printf '# comment\n\nacme/Real-Repo myrepo\n' >"$AGENT_CONTEXT_HOME/projects.map"
check "map by org/repo" test "$("$bin" dir "$tmp/with space/other")" = "$store"
git -C "$tmp/with space/other" remote remove origin
printf '%s   myrepo\n' "$tmp/with space/other" >"$AGENT_CONTEXT_HOME/projects.map"
check "map by path with spaces" test "$("$bin" dir "$tmp/with space/other")" = "$store"

((failures == 0)) || { echo "$failures failed"; exit 1; }

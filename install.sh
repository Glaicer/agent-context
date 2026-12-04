#!/usr/bin/env bash
# Installs agent-context from this checkout and wires it into the chosen agents.
# Idempotent: a rerun leaves the same state.
set -euo pipefail
cd "$(dirname "$0")"

config=${XDG_CONFIG_HOME:-$HOME/.config}
share=${XDG_DATA_HOME:-$HOME/.local/share}/agent-context

usage() {
  echo "usage: install.sh [--claude] [--pi] [--opencode] [--all]   (no flags: --claude)"
}
have() { command -v "$1" >/dev/null 2>&1; }

agents=()
add() {
  local agent
  for agent in "$@"; do
    [[ " ${agents[*]-} " == *" $agent "* ]] || agents+=("$agent")
  done
}
for arg in "$@"; do
  case $arg in
    --claude | --pi | --opencode) add "${arg#--}" ;;
    --all) add claude pi opencode ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
((${#agents[@]})) || agents=(claude)
with_claude=false
[[ " ${agents[*]} " == *" claude "* ]] && with_claude=true

missing=()
have python3 || missing+=(python3)
if have git; then
  version=$(git --version | awk '{ print $3 }')
  IFS=. read -r major minor _ <<<"$version"
  # why: agent-ctx relies on git rev-parse --path-format=absolute, added in git 2.31
  ((major > 2 || (major == 2 && minor >= 31))) || missing+=("git 2.31 or newer (found $version)")
else
  missing+=(git)
fi
for agent in "${agents[@]}"; do
  case $agent in
    claude)
      have claude || missing+=("claude (Claude Code)")
      have jq || missing+=(jq)
      ;;
    pi) have pi || missing+=(pi) ;;
    opencode)
      if have opencode; then
        version=$(opencode --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)
        [[ $version == 2.* ]] || missing+=("opencode 2.x (found ${version:-an unknown version})")
      else
        missing+=("opencode 2.x")
      fi
      ;;
  esac
done
if ((${#missing[@]})); then
  printf 'agent-context: missing %s\n' "${missing[@]}" >&2
  exit 1
fi

put() {
  mkdir -p "$(dirname "$3")"
  install -m "$1" "$2" "$3"
}
put 755 bin/agent-ctx "$HOME/.local/bin/agent-ctx"
mkdir -p "$HOME/.agent-context/projects"
for agent in "${agents[@]}"; do
  case $agent in
    claude) put 644 shell/claude.sh "$share/claude.sh" ;;
    pi) put 644 pi/agent-context.ts "$HOME/.pi/agent/extensions/agent-context.ts" ;;
    opencode) put 644 opencode/agent-context/index.js "$config/opencode/plugins/agent-context/index.js" ;;
  esac
done
python3 -I scripts/patch-configs.py "${agents[@]}"

if $with_claude && ! have nonoclaude; then
  echo "agent-context: to run Claude Code in a sandbox, see https://github.com/Glaicer/nonoclaude, then rerun this script"
fi

#!/usr/bin/env bash
# Runs install.sh against a throwaway HOME and stub agents, then checks configs and the claude() wrapper.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0

check() {
  local name=$1
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; failures=$((failures + 1)); fi
}
has() { grep -qF -- "$2" "$1"; }
hasnt() { ! grep -qF -- "$2" "$1" 2>/dev/null; }
fails() { ! "$@" >/dev/null 2>&1; }
contains() { [[ $1 == *"$2"* ]]; }
lacks() { [[ $1 != *"$2"* ]]; }
same() { [[ $1 == "$2" ]]; }
valid_json() { python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$1"; }

# Stub agents print their arguments; the real ones are dropped from PATH.
base_path=
IFS=: read -ra dirs <<<"$PATH"
for d in "${dirs[@]}"; do
  for t in claude pi opencode nonoclaude; do [[ -x $d/$t ]] && continue 2; done
  base_path+=:$d
done
stubs() {
  local dir=$tmp/stubs-$1
  shift
  mkdir -p "$dir"
  for t in "$@"; do
    case $t in
      opencode1) printf '#!/bin/sh\necho "opencode v1.9.0"\n' >"$dir/opencode" && chmod +x "$dir/opencode" ;;
      opencode) printf '#!/bin/sh\necho "opencode v2.4.4"\n' >"$dir/opencode" && chmod +x "$dir/opencode" ;;
      *) printf '#!/bin/sh\necho "%s:$*"\n' "$t" >"$dir/$t" && chmod +x "$dir/$t" ;;
    esac
  done
  printf '%s\n' "$dir$base_path"
}
all_stubs=$(stubs all claude pi opencode)

# Fresh fake HOME with every config install.sh may patch; prints its path.
fake_home() {
  local h=$tmp/$1
  mkdir -p "$h/.claude" "$h/.config/opencode" "$h/.config/nono"
  printf '{}\n' >"$h/.claude/settings.json"
  printf '{\n  "plugins": [\n    "other"\n  ]\n}\n' >"$h/.config/opencode/opencode.jsonc"
  for name in claude opencode pi; do
    printf '{\n  "write": [\n    "/tmp"\n  ]\n}\n' >"$h/.config/nono/$name-dev.json"
  done
  touch "$h/.zshrc" "$h/.bashrc"
  printf '%s\n' "$h"
}

run() { HOME=$1 SHELL=/bin/zsh PATH=$all_stubs XDG_CONFIG_HOME='' XDG_DATA_HOME='' ZDOTDIR='' "$repo/install.sh" "${@:2}"; }

claude_on() {
  check "$2: agent-ctx" test -x "$1/.local/bin/agent-ctx"
  check "$2: claude hook" has "$1/.claude/settings.json" "agent-ctx"
  check "$2: claude nono grant" has "$1/.config/nono/claude-dev.json" ".agent-context/projects"
  check "$2: shell integration" has "$1/.zshrc" "# agent-ctx"
}
claude_off() {
  check "$2: no claude hook" hasnt "$1/.claude/settings.json" "agent-ctx"
  check "$2: no claude nono grant" hasnt "$1/.config/nono/claude-dev.json" ".agent-context/projects"
  check "$2: no shell integration" hasnt "$1/.zshrc" "agent-ctx"
}
pi_on() {
  check "$2: pi extension" test -f "$1/.pi/agent/extensions/agent-context.ts"
  check "$2: pi nono grant" has "$1/.config/nono/pi-dev.json" ".agent-context/projects"
}
pi_off() {
  check "$2: no pi extension" test ! -e "$1/.pi"
  check "$2: no pi nono grant" hasnt "$1/.config/nono/pi-dev.json" ".agent-context/projects"
}
opencode_on() {
  check "$2: opencode plugin" test -f "$1/.config/opencode/plugins/agent-context/index.js"
  check "$2: opencode config" has "$1/.config/opencode/opencode.jsonc" "./plugins/agent-context"
  check "$2: opencode nono grant" has "$1/.config/nono/opencode-dev.json" ".agent-context/projects"
}
opencode_off() {
  check "$2: no opencode plugin" test ! -e "$1/.config/opencode/plugins"
  check "$2: no opencode config" hasnt "$1/.config/opencode/opencode.jsonc" "agent-context"
  check "$2: no opencode nono grant" hasnt "$1/.config/nono/opencode-dev.json" ".agent-context/projects"
}

echo "# agent selection"
h=$(fake_home default)
run "$h" >/dev/null
claude_on "$h" default
pi_off "$h" default
opencode_off "$h" default

h=$(fake_home pi)
run "$h" --pi >/dev/null
check "pi: agent-ctx" test -x "$h/.local/bin/agent-ctx"
pi_on "$h" pi
claude_off "$h" pi
opencode_off "$h" pi

h=$(fake_home opencode)
run "$h" --opencode >/dev/null
opencode_on "$h" opencode
claude_off "$h" opencode
pi_off "$h" opencode

h=$(fake_home combined)
run "$h" --claude --pi >/dev/null
claude_on "$h" combined
pi_on "$h" combined
opencode_off "$h" combined

h=$(fake_home all)
run "$h" --all >/dev/null
claude_on "$h" all
pi_on "$h" all
opencode_on "$h" all
cp -R "$h" "$tmp/all-before"
run "$h" --all --claude >/dev/null
check "all: rerun changes nothing" diff -r "$tmp/all-before" "$h"

h=$(fake_home bad)
check "unknown flag fails" fails run "$h" --nope
check "unknown flag installs nothing" test ! -e "$h/.local"

echo "# missing or unusual configs"
h=$tmp/bare
mkdir -p "$h"
check "bare HOME: --all succeeds" run "$h" --all
check "bare HOME: settings.json created" has "$h/.claude/settings.json" "agent-ctx"
check "bare HOME: opencode.jsonc created" has "$h/.config/opencode/opencode.jsonc" "./plugins/agent-context"
check "bare HOME: opencode.jsonc is valid" valid_json "$h/.config/opencode/opencode.jsonc"
check "bare HOME: no nono profiles created" test ! -e "$h/.config/nono"
check "bare HOME: .zshrc created" has "$h/.zshrc" "# agent-ctx"

h=$(fake_home layouts)
printf '{"write": ["/tmp"], "read": []}\n' >"$h/.config/nono/claude-dev.json"
printf '{ "write": [] }\n' >"$h/.config/nono/pi-dev.json"
printf '{\n  "read": ["/"]\n}\n' >"$h/.config/nono/opencode-dev.json"
rm "$h/.config/opencode/opencode.jsonc"
cat >"$h/.config/opencode/opencode.json" <<'EOF'
{
  "$schema": "https://opencode.ai/config.json"
}
EOF
run "$h" --all >/dev/null
for name in claude pi opencode; do
  check "$name-dev.json: grant added" has "$h/.config/nono/$name-dev.json" ".agent-context/projects"
  check "$name-dev.json: still valid JSON" valid_json "$h/.config/nono/$name-dev.json"
done
check "single-line array keeps its entry" has "$h/.config/nono/claude-dev.json" '"/tmp"'
check "opencode.json patched when it is the only config" has "$h/.config/opencode/opencode.json" "./plugins/agent-context"
check "opencode.json still valid" valid_json "$h/.config/opencode/opencode.json"
check "no opencode.jsonc next to opencode.json" test ! -e "$h/.config/opencode/opencode.jsonc"

h=$tmp/xdg
mkdir -p "$h/cfg/nono"
printf '{"write": []}\n' >"$h/cfg/nono/claude-dev.json"
HOME=$h SHELL=/bin/bash PATH=$all_stubs XDG_CONFIG_HOME=$h/cfg XDG_DATA_HOME=$h/data "$repo/install.sh" --all >/dev/null
check "XDG: nono profile in XDG_CONFIG_HOME" has "$h/cfg/nono/claude-dev.json" ".agent-context/projects"
check "XDG: opencode plugin in XDG_CONFIG_HOME" test -f "$h/cfg/opencode/plugins/agent-context/index.js"
check "XDG: shell script in XDG_DATA_HOME" test -f "$h/data/agent-context/claude.sh"
check "XDG: bash user gets .bashrc" has "$h/.bashrc" "$h/data/agent-context/claude.sh"

echo "# dependencies"
h=$(fake_home deps)
out=$(HOME=$h SHELL=/bin/zsh PATH=$(stubs nopi claude opencode) "$repo/install.sh" --pi 2>&1) && status=0 || status=$?
check "--pi without pi fails" test "$status" -ne 0
check "--pi without pi names it" contains "$out" "missing pi"
check "--pi without pi installs nothing" test ! -e "$h/.local"
h=$(fake_home deps2)
check "--claude without claude fails" fails env HOME="$h" PATH="$(stubs noclaude pi opencode)" "$repo/install.sh"
check "--opencode with opencode 1.x fails" fails env HOME="$h" PATH="$(stubs oc1 opencode1)" "$repo/install.sh" --opencode
check "failed checks install nothing" test ! -e "$h/.local"
check "default install does not need pi or opencode" env HOME="$h" SHELL=/bin/zsh PATH="$(stubs onlyclaude claude)" "$repo/install.sh"
out=$(run "$(fake_home tip)")
check "no nonoclaude: suggests it" contains "$out" "github.com/Glaicer/nonoclaude"
out=$(HOME=$(fake_home notip) SHELL=/bin/zsh PATH=$(stubs nono claude nonoclaude) "$repo/install.sh")
check "nonoclaude installed: no suggestion" lacks "$out" "nonoclaude"

echo "# claude() wrapper"
# A nonoclaude-style integration: its own claude() sourced from rc, routing by the first word.
h=$(fake_home shell)
cat >"$h/nono.sh" <<'EOF'
claude() {
  if [ "${1-}" = --no-sandbox ]; then shift; command claude "$@"; return; fi
  echo sandboxed
  command claude "$@"
}
EOF
git init -q "$tmp/proj"
mkdir -p "$tmp/plain"
run "$h" >/dev/null
printf '[ -f "%s/nono.sh" ] && . "%s/nono.sh"  # nonoclaude\n' "$h" "$h" >>"$h/.zshrc"
run "$h" >/dev/null
check "rerun moves our line below nonoclaude's" same "$(tail -n 1 "$h/.zshrc")" "$(grep -F '# agent-ctx' "$h/.zshrc")"
check "rerun keeps one copy of our line" test "$(grep -cF '# agent-ctx' "$h/.zshrc")" -eq 1
cp "$h/.zshrc" "$h/.bashrc"
ctx=$(HOME=$h PATH=$all_stubs "$h/.local/bin/agent-ctx" init "$tmp/proj")
# Sources the shell's rc twice, as a reloaded shell would, then runs claude in the given folder.
cat >"$tmp/drive" <<'EOF'
. "$HOME/.$1rc"
. "$HOME/.$1rc"
cd "$2"
shift 2
claude "$@"
EOF
in_shell() { HOME=$h PATH=$all_stubs "$1" "$tmp/drive" "$@"; }
for sh in bash zsh; do
  check "$sh: adds --add-dir" same "$(in_shell "$sh" "$tmp/proj" -c)" "sandboxed
claude:--add-dir=$ctx -c"
  check "$sh: keeps --no-sandbox first" same "$(in_shell "$sh" "$tmp/proj" --no-sandbox -c)" "claude:--add-dir=$ctx -c"
  check "$sh: subcommands untouched" same "$(in_shell "$sh" "$tmp/proj" auth login)" "sandboxed
claude:auth login"
  check "$sh: no context, no flag" same "$(in_shell "$sh" "$tmp/plain" -c)" "sandboxed
claude:-c"
done
h2=$(fake_home shell-plain)
run "$h2" >/dev/null
cp "$h2/.zshrc" "$h2/.bashrc"
for sh in bash zsh; do
  out=$(HOME=$h2 PATH=$all_stubs "$sh" "$tmp/drive" "$sh" "$tmp/proj" -p hi)
  check "$sh without nonoclaude: calls claude directly" same "$out" "claude:-p hi"
done
h3=$(fake_home legacy)
cat >"$h3/.zshrc" <<'EOF'
claude() { command claude "--add-dir=$(agent-ctx dir)" "$@"; }
EOF
run "$h3" >/dev/null
check "rc that already calls agent-ctx is left alone" hasnt "$h3/.zshrc" "# agent-ctx"

((failures == 0)) || { echo "$failures failed"; exit 1; }

# Sourced from ~/.bashrc or ~/.zshrc by the agent-context installer; works in bash and zsh.
# Claude Code loads .claude/skills only from folders passed with --add-dir, so claude() adds the
# project's private context folder. It wraps the claude() defined before it (nonoclaude's, for one).
unalias claude 2>/dev/null || true
if typeset -f claude >/dev/null && ! typeset -f claude | grep -q __agent_ctx_inner; then
  if [ -n "${ZSH_VERSION-}" ]; then
    functions -c claude __agent_ctx_inner
  else
    eval "__agent_ctx_inner() $(typeset -f claude | tail -n +2)"
  fi
fi

claude() {
  local dir
  # why: subcommands take no --add-dir, and nonoclaude routes them by the first word
  case "${1-}" in
    agents | attach | auth | auto-mode | doctor | gateway | import | install | logs | mcp | plugin | plugins | purge | respawn | rm | setup-token | stop | kill | ultrareview | update | upgrade | -h | --help | -v | --version) ;;
    *)
      if dir=$("$HOME/.local/bin/agent-ctx" dir 2>/dev/null); then
        if [ "${1-}" = --no-sandbox ]; then
          shift
          set -- --no-sandbox "--add-dir=$dir" "$@"
        else
          set -- "--add-dir=$dir" "$@"
        fi
      fi
      ;;
  esac
  if typeset -f __agent_ctx_inner >/dev/null; then
    __agent_ctx_inner "$@"
  else
    command claude "$@"
  fi
}

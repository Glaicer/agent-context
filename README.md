# agent-context

Notes for coding agents that I don't want in the team's repository.

On a work project I often want to tell the agent things the rest of the team doesn't need: how I run the service locally, which modules I shouldn't touch, a rough plan for next week. Putting that in the repo's `AGENTS.md` means a pull request and a discussion. Adding it to `.gitignore` still changes a shared file. Keeping it in my head means typing it again every session.

agent-context keeps these notes in my home folder, one folder per project, and hands them to the agent when a session starts. The repository never sees them. It works with Claude Code, pi and opencode, in git worktrees, and inside the nono sandbox.

## What it looks like

```
~/.agent-context/
  projects.map              optional: which repo goes to which folder
  projects/
    billing-api/
      AGENTS.md             the agent reads this in full
      docs/local-setup.md   the agent sees the path and opens it when it needs to
      .agentignore          hides files from that list (gitignore syntax)
      .claude/skills/
        deploy-staging/SKILL.md
```

Start an agent anywhere inside `billing-api`, or in any of its worktrees, and it gets:

- a short note that these files are private and must stay out of the repo;
- the whole `AGENTS.md`;
- absolute paths of the other files, so it can read the ones that matter for the task.

Skills in `.claude/skills` show up next to the agent's usual skills.

To see exactly what the agent will get, run `agent-ctx render` inside the repo.

## Usage

| Command | What it does |
|---|---|
| `agent-ctx init [dir]` | Creates the folder for the repo that contains `dir` (default: current folder) |
| `agent-ctx dir [dir]` | Prints the folder's path; exits with 1 if there is none |
| `agent-ctx render [dir]` | Prints the context exactly as agents get it |
| `agent-ctx hook-claude` | Claude Code's `SessionStart` hook; you won't call it by hand |

## Setup

You need git 2.31 or newer and python3. Then pick your agents:

```sh
./install.sh              # Claude Code only
./install.sh --pi         # pi only
./install.sh --opencode   # opencode only
./install.sh --all        # all three
```

Flags combine, so `./install.sh --claude --pi` sets up those two. Before touching anything, the script checks that the chosen agents are installed: `claude` and `jq` for Claude Code, `pi` for pi, `opencode` 2.x for opencode. If something is missing it says what and stops. I've tested it with Claude Code 2.1, pi 1.8 and opencode 2.4.

Every run copies `agent-ctx` to `~/.local/bin`. Then, for each agent:

- Claude Code gets a `SessionStart` hook in `~/.claude/settings.json` and a `claude` shell function, sourced from `~/.zshrc` or `~/.bashrc` depending on your `$SHELL`. The function exists because Claude Code loads skills only from folders passed with `--add-dir`, so it adds the project's folder for you. Without it Claude still gets `AGENTS.md` and the file list, just not the skills.
- pi gets an extension in `~/.pi/agent/extensions`.
- opencode gets a plugin and a line in `opencode.jsonc`.

Missing config files are created. Running the script again changes nothing.

### Sandboxing

I run my agents inside [nonoclaude](https://github.com/Glaicer/nonoclaude), which starts Claude Code in a nono sandbox, and I'd suggest you do too. agent-context works with or without it, but if you install nonoclaude, here's how the two fit together:

- `install.sh` lets the sandbox write to `~/.agent-context/projects`, so an agent can update its own notes. It does this for every `~/.config/nono/<agent>-dev.json` it finds and skips the rest.
- The `claude` function wraps nonoclaude's function instead of replacing it, so sandboxing, `--no-sandbox` and the rest keep working.

Installed nonoclaude after agent-context? Run `./install.sh` again. It moves its line in your shell config below nonoclaude's, since the function defined last wins.

## Your first project

```sh
cd ~/code/billing-api
agent-ctx init
```

This creates `~/.agent-context/projects/billing-api/` with an `AGENTS.md` that holds just a title, and a `docs/` folder. Write in `AGENTS.md` the way you would in a project's own one. Put anything longer in `docs/` or anywhere else in the folder.

Agents read the context once per session, so edits show up in the next one.

## How a repo finds its folder

The folder is named after the repository's main checkout. A worktree resolves to its main checkout, so `~/code/billing-api` and `~/orca/workspaces/billing-api/fix-invoices` share one folder.

When two repos have the same name, or you'd like a different one, add a line to `~/.agent-context/projects.map`:

```
# repo path or org/repo of origin    folder name
~/code/api                           billing-api
acme/web                             acme-web
```

The folder name is the last word on the line, so paths with spaces are fine.

## One thing not to break

`agent-ctx` lives in `~/.local/bin`, outside `~/.agent-context`, on purpose. The same goes for the shell function in `~/.local/share/agent-context`. Sandboxed agents may write to `~/.agent-context/projects` so they can update their own notes. But the Claude hook and the opencode background service run `agent-ctx` outside the sandbox. Your shell sources the function the same way. If either file sat somewhere an agent could write, the agent could edit it and get its code run unsandboxed the next time you start a session or open a terminal. If you move things around, keep both out of reach.
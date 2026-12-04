"""Adds the agent-context entries to agent, sandbox and shell configs, leaving everything else as it is."""

import json
import os
import re
import sys
from pathlib import Path

HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
SHARE = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share") / "agent-context"
GRANT = '"$HOME/.agent-context/projects"'
HOOK = {
    "matcher": "startup|resume|clear|compact",
    "hooks": [
        {
            "type": "command",
            "command": '"$HOME/.local/bin/agent-ctx" hook-claude',
            "timeout": 10,
        }
    ],
}


def claude_hook():
    path = HOME / ".claude/settings.json"
    settings = json.loads(path.read_text()) if path.exists() else {}
    entries = settings.setdefault("hooks", {}).setdefault("SessionStart", [])
    if any(
        "agent-ctx" in hook.get("command", "")
        for entry in entries
        for hook in entry.get("hooks", [])
    ):
        return None
    entries.append(HOOK)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(settings, indent=2, ensure_ascii=False) + "\n")
    return path


def add_to_array(path, key, entry):
    # why: JSONC and hand-formatted JSON; a text insert keeps comments and layout intact
    text = path.read_text() if path.exists() else "{}\n"
    if entry in text:
        return None
    match = re.search(rf'"{key}"\s*:\s*\[(\s*)', text)
    if match:
        rest = text[match.end() :]
        insert = entry if rest.startswith("]") else f"{entry},{match.group(1) or ' '}"
        text = text[: match.end()] + insert + rest
    else:
        brace = text.find("{")
        if brace < 0:
            raise SystemExit(f"{path}: no JSON object; add {entry} to {key!r} by hand")
        empty = re.match(r"\s*}", text[brace + 1 :])
        member = f'\n  "{key}": [{entry}]' + ("\n" if empty else ",")
        text = text[: brace + 1] + member + text[brace + 1 :]
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


def opencode_config():
    jsonc = CONFIG / "opencode/opencode.jsonc"
    json_ = CONFIG / "opencode/opencode.json"
    return json_ if json_.exists() and not jsonc.exists() else jsonc


def nono_grant(agent):
    path = CONFIG / f"nono/{agent}-dev.json"
    if not path.exists():
        print(f"agent-context: no {path}; skipping the sandbox grant")
        return None
    return add_to_array(path, "write", GRANT)


def shell_integration():
    shell = Path(os.environ.get("SHELL", "")).name
    rc = (
        Path(os.environ.get("ZDOTDIR") or HOME) / ".zshrc"
        if shell == "zsh"
        else HOME / ".bashrc"
    )
    script = SHARE / "claude.sh"
    line = f'[ -f "{script}" ] && . "{script}"  # agent-ctx'
    lines = rc.read_text().splitlines() if rc.exists() else []
    if line in lines:
        after = lines[lines.index(line) + 1 :]
        # why: nonoclaude's claude(), sourced after ours, would replace the wrapper
        if not any(other.rstrip().endswith("# nonoclaude") for other in after):
            return None
        lines.remove(line)
    elif any("agent-ctx" in other for other in lines):
        print(f"agent-context: {rc} already calls agent-ctx; leaving it as it is")
        return None
    rc.write_text("\n".join([*lines, line]) + "\n")
    return rc


def patch(agent):
    if agent == "claude":
        yield claude_hook()
        yield shell_integration()
    if agent == "opencode":
        yield add_to_array(opencode_config(), "plugins", '"./plugins/agent-context"')
    yield nono_grant(agent)


def main():
    for agent in sys.argv[1:]:
        for path in filter(None, patch(agent)):
            print(f"agent-context: updated {path}")


if __name__ == "__main__":
    main()

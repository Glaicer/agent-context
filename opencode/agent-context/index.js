import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const bin = join(homedir(), ".local/bin/agent-ctx");

function agentCtx(...args) {
  const result = spawnSync(bin, args, { encoding: "utf8", timeout: 5000 });
  if (result.error) throw result.error;
  return result.status === 0 ? result.stdout.trim() : "";
}

function readSkills(root) {
  if (!existsSync(root)) return [];
  return readdirSync(root, { withFileTypes: true }).flatMap((entry) => {
    const path = join(root, entry.name, "SKILL.md");
    if (!entry.isDirectory() || !existsSync(path)) return [];
    const match = readFileSync(path, "utf8").match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n?([\s\S]*)$/);
    const meta = match ? Bun.YAML.parse(match[1]) ?? {} : {};
    const name = String(meta.name ?? entry.name);
    return [{ id: name, name, description: meta.description, path, content: match ? match[2] : "" }];
  });
}

export default {
  id: "agent-context",
  async setup(ctx) {
    const directory = ctx.location.directory;
    const bySession = new Map();
    await ctx.skill.transform((editor) => {
      const dir = agentCtx("dir", directory);
      if (!dir) return;
      for (const skill of readSkills(join(dir, ".claude/skills"))) editor.add(skill);
    });
    await ctx.session.hook("context", (event) => {
      if (!bySession.has(event.sessionID)) bySession.set(event.sessionID, agentCtx("render", directory));
      const text = bySession.get(event.sessionID);
      if (text) event.system.push({ type: "text", text });
    });
  },
};

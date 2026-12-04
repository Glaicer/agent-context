import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const bin = join(homedir(), ".local/bin/agent-ctx");

function agentCtx(...args: string[]): string {
	const result = spawnSync(bin, args, { encoding: "utf8", timeout: 5000 });
	if (result.error) throw result.error;
	return result.status === 0 ? result.stdout.trim() : "";
}

export default function (pi: ExtensionAPI) {
	let cached: { cwd: string; text: string } | undefined;

	pi.on("session_start", () => {
		cached = undefined;
	});

	pi.on("resources_discover", (event, ctx) => {
		try {
			const dir = agentCtx("dir", event.cwd);
			const skills = dir && join(dir, ".claude/skills");
			return { skillPaths: skills && existsSync(skills) ? [skills] : [] };
		} catch (error) {
			ctx.ui.notify(`agent-context: ${(error as Error).message}`, "warning");
		}
	});

	pi.on("before_agent_start", (event, ctx) => {
		if (cached?.cwd !== ctx.cwd) {
			let text = "";
			try {
				text = agentCtx("render", ctx.cwd);
			} catch (error) {
				ctx.ui.notify(`agent-context: ${(error as Error).message}`, "warning");
			}
			cached = { cwd: ctx.cwd, text };
		}
		if (cached.text) event.systemPromptOptions.sections["private-project-context"] = cached.text;
	});
}

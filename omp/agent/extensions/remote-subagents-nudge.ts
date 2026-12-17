// Laptop only: when the main agent starts local subagents with the task tool while a Datadog
// Workspace is reachable in Herdr, remind it that subagents run there by default (the
// remote-subagents skill). A nudge, never a block: quick local work stays possible.
import { platform } from "node:os";
import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

// Subagents that need the laptop: Saje's Obsidian vaults.
const LOCAL_AGENTS: Record<string, true> = { "slack-scribe": true };
const LOCAL_TEXT = /Obsidian|\bvault\b/i;
const CACHE_MS = 60_000;

const NUDGE =
	"Saje's default is subagents on her Datadog Workspaces, and one is reachable now. Unless these " +
	"subagents need the laptop (Obsidian vaults, prod, laptop-only logins), start them with the " +
	"remote-subagents skill (`remote-task.sh spawn`) instead of the local task tool from here on.";

interface TaskItem {
	agent?: string;
	task?: string;
}

export default function (pi: ExtensionAPI) {
	if (platform() !== "darwin" || !process.env.HC_TERMINAL_ID) return;

	let checkedAt = 0;
	let reachable = false;
	async function workspaceReachable(): Promise<boolean> {
		if (Date.now() - checkedAt < CACHE_MS) return reachable;
		checkedAt = Date.now();
		try {
			const r = await pi.exec("hc", ["machine", "ls", "--json"], { timeout: 5_000 });
			const machines: { name?: string; state?: string }[] = r.code === 0 ? (JSON.parse(r.stdout).machines ?? []) : [];
			reachable = machines.some((m) => /^ws\d*$/.test(m.name ?? "") && m.state === "connected");
		} catch {
			reachable = false;
		}
		return reachable;
	}

	pi.on("tool_call", async (event, ctx) => {
		if (event.toolName !== "task" || ctx.agent.kind !== "main") return undefined;
		const tasks = (event.input.tasks as TaskItem[] | undefined) ?? [];
		const context = (event.input.context as string | undefined) ?? "";
		// Nudge when any item could run remotely; an item needs the laptop by its agent or its own text.
		const remoteable = tasks.some((t) => !LOCAL_AGENTS[t.agent ?? ""] && !LOCAL_TEXT.test(t.task ?? ""));
		const shared = tasks.length === 0 && !LOCAL_TEXT.test(context);
		if (!(remoteable || shared) || !(await workspaceReachable())) return undefined;
		return { additionalContext: NUDGE };
	});
}

// Shared with pi: runs ~/.pi/agent/extensions/research-web-unattended.ts, which only sets
// environment variables, so it needs no extension API and no pi-compat shim.
import ext from "../../../.pi/agent/extensions/research-web-unattended.ts";

export default function (): void {
	ext();
}

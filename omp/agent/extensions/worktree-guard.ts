// Shared with pi: loads ~/.pi/agent/extensions/worktree-guard.ts through the pi-compat shim.
import ext from "../../../.pi/agent/extensions/worktree-guard.ts";
import { piCompat } from "../lib/pi-compat.ts";

export default function (pi: any) {
	return ext(piCompat(pi));
}

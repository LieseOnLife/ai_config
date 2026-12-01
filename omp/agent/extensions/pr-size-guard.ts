// Shared with pi: loads ~/.pi/agent/extensions/pr-size-guard.ts through the pi-compat shim.
import ext from "../../../.pi/agent/extensions/pr-size-guard.ts";
import { piCompat } from "../lib/pi-compat.ts";

export default function (pi: any) {
	return ext(piCompat(pi));
}

// Shared with pi: loads ~/.pi/agent/extensions/auto-format.ts through the pi-compat shim.
import ext from "../../../.pi/agent/extensions/auto-format.ts";
import { piCompat } from "../lib/pi-compat.ts";

export default function (pi: any) {
	return ext(piCompat(pi));
}

import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { anthropicMessagesApi, type AnthropicOptions, type Model } from "@oh-my-pi/pi-ai";
import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

/**
 * Registers pi's model providers in omp, read from pi's models.json on each omp start.
 *
 * Replaces a ~/.omp/agent/models.yml symlink to the same file: omp checks models.yml
 * `compat` blocks against its own schema and warns on pi-only keys
 * (forceAdaptiveThinking, supportsToolSearch, ...), while runtime registrations are
 * not checked. Values pass through verbatim, so `!command` apiKeys resolve exactly
 * as they did from models.yml. pi edits (e.g. /refresh-models) apply on the next start.
 */
const PI_MODELS_PATH = join(homedir(), ".pi", "agent", "models.json");

type ProviderConfig = Parameters<ExtensionAPI["registerProvider"]>[1];

interface PiModelsFile {
	providers?: Record<string, ProviderConfig>;
}

function extractAnthropicBetas(headers?: Record<string, string>): {
	betas: string[];
	headers?: Record<string, string>;
} {
	if (!headers) return { betas: [], headers };
	const betas: string[] = [];
	const rest: Record<string, string> = {};
	let found = false;
	for (const [key, value] of Object.entries(headers)) {
		if (key.toLowerCase() === "anthropic-beta") {
			found = true;
			for (const entry of value.split(",")) {
				const trimmed = entry.trim();
				if (trimmed && !betas.includes(trimmed)) betas.push(trimmed);
			}
			continue;
		}
		rest[key] = value;
	}
	return { betas, headers: found ? rest : headers };
}

function mergeBetas(base: string[], existing?: string | string[]): string[] {
	const merged = [...base];
	const extra = !existing ? [] : Array.isArray(existing) ? existing : existing.split(",");
	for (const entry of extra) {
		const trimmed = entry.trim();
		if (trimmed && !merged.includes(trimmed)) merged.push(trimmed);
	}
	return merged;
}

export default function piModels(pi: ExtensionAPI) {
	let raw: string;
	try {
		raw = readFileSync(PI_MODELS_PATH, "utf-8");
	} catch (error) {
		if ((error as NodeJS.ErrnoException).code === "ENOENT") return;
		throw error;
	}
	const { providers = {} } = JSON.parse(raw) as PiModelsFile;
	for (const [name, config] of Object.entries(providers)) {
		// omp's registerProvider omits `auth`, so anthropic-messages providers default to
		// isOAuth=true and send Claude Code OAuth betas AI Gateway rejects with 400.
		const models = config.models ?? [];
		const allAnthropic =
			models.length > 0
				? models.every(m => (m.api ?? config.api) === "anthropic-messages")
				: config.api === "anthropic-messages";
		if (allAnthropic && !config.oauth && !config.stream) {
			const { betas, headers } = extractAnthropicBetas(config.headers);
			pi.registerProvider(name, {
				...config,
				headers,
				stream: (model, context, options) => {
					const anthropicOptions = options as AnthropicOptions | undefined;
					const mergedBetas =
						betas.length > 0 ? mergeBetas(betas, anthropicOptions?.betas) : anthropicOptions?.betas;
					return anthropicMessagesApi().stream(model as Model<"anthropic-messages">, context, {
						...anthropicOptions,
						isOAuth: false,
						...(mergedBetas !== undefined ? { betas: mergedBetas } : {}),
					});
				},
			});
			continue;
		}
		pi.registerProvider(name, config);
	}
}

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
const PUBLIC_GATEWAY = "https://ai-gateway.datadoghq.com/";

type PiModel = {
	id: string;
	api?: string;
	reasoning?: boolean;
	thinking?: unknown;
	thinkingLevelMap?: Record<string, string | null>;
	[key: string]: unknown;
};

type ProviderConfig = Parameters<ExtensionAPI["registerProvider"]>[1] & {
	api?: string;
	baseUrl?: string;
	models?: PiModel[];
};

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

// pi semantics: low/medium/high are on unless mapped to null; minimal/xhigh only when mapped.
const DEFAULT_ON: Record<string, true> = { low: true, medium: true, high: true };
const GOOGLE_EFFORTS = ["minimal", "low", "medium", "high", "xhigh"];

/** Gemini 3+ rejects thinkingBudget; omp sends thinkingLevel only for `google-level` models. */
function googleLevelThinking(model: PiModel, bareId: string) {
	// Gemini 1.x/2.x take thinkingBudget and reject thinkingLevel.
	if (!model.reasoning || model.thinking || /^gemini-[12]\./.test(bareId)) return model.thinking;
	const map = model.thinkingLevelMap ?? {};
	const efforts = GOOGLE_EFFORTS.filter(level => (level in map ? map[level] !== null : DEFAULT_ON[level] === true));
	return { mode: "google-level", efforts };
}

/**
 * omp's `google-vertex` transport ignores `baseUrl` and always calls
 * aiplatform.googleapis.com, so gateway-hosted Vertex models 404. omp's
 * `google-generative-ai` transport sends the same request body to
 * `${baseUrl}/models/${id}:streamGenerateContent`, so split each
 * `<prefix>/models/<name>` id into a baseUrl suffix and a bare model id.
 * The baseUrl is provider-wide, so this only rewrites a provider whose models
 * all share one Vertex prefix; anything else is registered unchanged.
 */
function adaptVertexGateway(name: string, config: ProviderConfig): ProviderConfig {
	const baseUrl = config.baseUrl?.trim().replace(/\/+$/, "");
	if (!baseUrl || !config.models?.length) return config;
	const providerIsVertex = config.api === "google-vertex";
	const matches = config.models.map(model =>
		(model.api ?? config.api) === "google-vertex" ? /^(.*)\/models\/([^/]+)$/.exec(model.id) : null,
	);
	if (matches.every(match => !match)) return config;
	const prefix = matches[0]?.[1];
	if (!prefix || matches.some(match => match?.[1] !== prefix)) {
		console.warn(`pi-models: ${name} mixes Vertex prefixes or non-Vertex models; registered unchanged`);
		return config;
	}
	return {
		...config,
		api: providerIsVertex ? "google-generative-ai" : config.api,
		baseUrl: `${baseUrl}/${prefix}`,
		models: config.models.map((model, i) => {
			const bareId = matches[i]![2];
			return { ...model, id: bareId, api: "google-generative-ai", thinking: googleLevelThinking(model, bareId) };
		}),
	};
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
	for (const [name, piConfig] of Object.entries(providers)) {
		const config = adaptVertexGateway(name, piConfig);
		// omp's registerProvider omits `auth`, so anthropic-messages providers default to
		// isOAuth=true and send Claude Code OAuth betas AI Gateway rejects with 400.
		const models = config.models ?? [];
		const allAnthropic =
			models.length > 0
				? models.every(m => (m.api ?? config.api) === "anthropic-messages")
				: config.api === "anthropic-messages";
		if (allAnthropic && !config.oauth && !config.stream) {
			const { betas, headers } = extractAnthropicBetas(config.headers);
			// Sessions save their model id and omp won't restore one whose model is gone, so keep the
			// internal gateway's `anthropic/<id>` names registered; requestModelId sends the bare id.
			const ids = new Set(models.map(m => m.id));
			const legacy = new Map(
				config.baseUrl?.startsWith(PUBLIC_GATEWAY)
					? models.map(m => [`anthropic/${m.id}`, m] as const).filter(([id]) => !ids.has(id))
					: [],
			);
			const registered = [...models, ...Array.from(legacy, ([id, m]) => ({ ...m, id }))];
			pi.registerProvider(name, {
				...config,
				headers,
				// On non-Anthropic URLs omp defaults replayUnsignedThinking to true, which the gateway rejects.
				...(config.models
					? { models: registered.map(m => ({ ...m, compat: { replayUnsignedThinking: false, ...m.compat } })) }
					: {}),
				stream: (model, context, options) => {
					const anthropicOptions = options as AnthropicOptions | undefined;
					const mergedBetas =
						betas.length > 0 ? mergeBetas(betas, anthropicOptions?.betas) : anthropicOptions?.betas;
					const requestModelId = legacy.get(model.id)?.id;
					return anthropicMessagesApi().stream(model as Model<"anthropic-messages">, context, {
						...anthropicOptions,
						isOAuth: false,
						...(requestModelId ? { requestModelId } : {}),
						...(mergedBetas !== undefined ? { betas: mergedBetas } : {}),
					});
				},
			});
			continue;
		}
		pi.registerProvider(name, config);
	}
}

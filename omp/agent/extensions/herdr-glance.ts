// Publishes this OMP session's latest message as a herdr-core terminal label, so the Herdr
// app's workstreams sidebar can show it under the agent:
//   workstreams.glance = first meaningful line of the last assistant reply (or the open question)
//   omp.session        = the session file
// Runs only in the root interactive session of a terminal Herdr's core started (HC_TERMINAL_ID).
import { execFile } from "node:child_process";
import path from "node:path";

const terminal = process.env.HC_TERMINAL_ID;
const nested = process.env.OMPCODE === "1";
const hc = process.env.HC_BIN || "hc";
const MAX = 160;

type Handler = (event: unknown, ctx: unknown) => void;
interface ExtensionApi { on(event: string, handler: Handler): void }

const field = (value: unknown, key: string): unknown =>
  value && typeof value === "object" && key in value ? (value as Record<string, unknown>)[key] : undefined;

function cleanLine(raw: string): string {
  return raw
    .replace(/^\s*(?:#{1,6}\s+|>\s*(?:\[![^\]]*\]\s*)?|[-*+]\s+|\d+[.)]\s+|\|)/, "")
    .replace(/\*\*|__|`/g, "")
    .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
    .replace(/\s+/g, " ")
    .trim();
}

export function glanceLine(text: unknown): string {
  if (typeof text !== "string") return "";
  let fenced = false;
  for (const raw of text.split(/\r?\n/)) {
    if (/^\s*(```|~~~)/.test(raw)) { fenced = !fenced; continue; }
    if (fenced) continue;
    const line = cleanLine(raw);
    if (!line || /^[-|:\s]+$/.test(line) || line.startsWith("<")) continue;
    if (line.length > MAX) {
      const suffix = line.match(/(?:\s*·\s*|\s+)(needs you:\s*\d+)\s*$/i);
      const ending = suffix && `… · ${suffix[1]}`;
      if (suffix && ending && ending.length <= MAX) return line.slice(0, Math.min(suffix.index ?? 0, MAX - ending.length)).trimEnd() + ending;
      return `${line.slice(0, MAX - 1)}…`;
    }
    return line;
  }
  return "";
}

const questionEnd = /\?[\s)*_'"‘’“”]*(?:(?:[#*0-9]\uFE0F?\u20E3|[\p{Extended_Pictographic}\p{Emoji_Presentation}\u200D\uFE0E\uFE0F\u{1F3FB}-\u{1F3FF}])[\s)*_'"‘’“”]*)*$/u;
const asksHeading = /\b(?:needs? you\b|waiting on you\b|decisions?\b.*\byou\b|questions? for you\b|your (?:call|input|decision)\b)/i;
const waitingPhrase = /\b(?:once|when|after|if) you (?:confirm|approve|give the go|say go|decide|reply)\b|\bwaiting (?:on|for) (?:you|your)\b|\b(?:i )?needs? your (?:call|decision|input|approval|go-ahead)\b/i;
const sentenceStart = /^.*(?<!\b(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e))(?<!\b[A-Z])[.!?][)"'‘’“”*_]*\s+(?=[a-z])/iu;

function questionSentence(line: string): string | undefined {
  const match = line.match(/^(.*\?)([\s)*_'"‘’“”]*(?:(?:[#*0-9]\uFE0F?\u20E3|[\p{Extended_Pictographic}\p{Emoji_Presentation}\u200D\uFE0E\uFE0F\u{1F3FB}-\u{1F3FF}])[\s)*_'"‘’“”]*)*)$/u);
  if (!match) return undefined;
  let question = "";
  for (const part of new Intl.Segmenter("en", { granularity: "sentence" }).segment(match[1])) {
    question = /(?:\b(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e)|\b[A-Z])\.\s*$/i.test(question)
      ? question + part.segment : part.segment;
  }
  return question.replace(sentenceStart, "").trim() + match[2];
}

export function replyGlance(text: unknown): string {
  if (typeof text !== "string") return "";
  const lines = text.split(/\r?\n/);
  let fenced = false;
  let table = false;
  let inAsks = false;
  let first = "";
  let last = "";
  let waiting = "";
  let askCount = 0;
  let firstAsk = "";
  let firstQuestion = "";
  const addAsk = (raw: string) => {
    const item = cleanLine(raw);
    if (!item || /^(?:nothing|none|n\/a)\b/i.test(item)) return;
    askCount += 1;
    if (!firstAsk) firstAsk = item;
    if (!firstQuestion && questionEnd.test(item)) firstQuestion = item;
  };
  for (let i = 0; i < lines.length; i += 1) {
    const raw = lines[i];
    if (/^\s*(```|~~~)/.test(raw)) { fenced = !fenced; table = false; continue; }
    if (fenced) continue;
    const line = cleanLine(raw);
    const bullet = /^\s*(?:[-*+]\s+|\d+[.)]\s+)/.test(raw);
    const inline = !bullet && raw.match(/^\s*\*\*(.+?:)\*\*\s*(\S.*)$/);
    const heading = !bullet && (raw.match(/^\s*#{1,6}\s+(.+?)\s*#*\s*$/) || raw.match(/^\s*\*\*(.+?)\*\*\s*$/) || raw.match(/^\s*([^|]+:)\s*$/));
    if (inline || heading) {
      const name = inline ? inline[1] : heading && heading[1];
      inAsks = !!name && asksHeading.test(cleanLine(name));
      if (inline) { if (inAsks) addAsk(inline[2]); inAsks = false; }
    } else if (inAsks && bullet) addAsk(raw);
    if (!waiting && waitingPhrase.test(line)) {
      for (const part of new Intl.Segmenter("en", { granularity: "sentence" }).segment(line)) {
        if (waitingPhrase.test(part.segment)) { waiting = part.segment.replace(sentenceStart, "").trim(); break; }
      }
    }
    if (table && raw.includes("|")) continue;
    table = false;
    if (raw.includes("|") && /^\s*\|?(?:\s*:?-+:?\s*\|)+(?:\s*:?-+:?\s*)?\|?\s*$/.test(lines[i + 1] ?? "")) {
      table = true;
      continue;
    }
    if (/^\s*\|/.test(raw) || !line || /^[-|:\s]+$/.test(line) || line.startsWith("<")) continue;
    if (!first) first = line;
    last = line;
  }
  const question = questionSentence(last);
  if (question) return glanceLine("❓ " + question);
  if (/\bneeds you:\s*\d+\b/i.test(first)) return glanceLine(first);
  if (askCount) return glanceLine("❓ " + (askCount > 1 ? askCount + " asks: " : "") + (firstQuestion || firstAsk));
  if (waiting) return glanceLine("❓ " + waiting);
  return glanceLine(text);
}

export function lastReplyText(messages: unknown): string {
  if (!Array.isArray(messages)) return "";
  for (let i = messages.length - 1; i >= 0; i -= 1) {
    const message: unknown = messages[i];
    if (field(message, "role") !== "assistant") continue;
    const content = field(message, "content");
    if (typeof content === "string") return content;
    if (!Array.isArray(content)) continue;
    const texts = content
      .filter((block: unknown) => field(block, "type") === "text" && typeof field(block, "text") === "string")
      .map((block: unknown) => field(block, "text") as string);
    if (texts.length) return texts.join("\n");
  }
  return "";
}

export function askLine(args: unknown): string {
  const questions = field(args, "questions");
  const first = Array.isArray(questions)
    ? questions.map((q: unknown) => field(q, "question")).find((q): q is string => typeof q === "string")
    : undefined;
  return glanceLine(`❓ ${first ?? "waiting for input"}`);
}

export default function (pi: ExtensionApi) {
  if (!terminal || nested) return;
  let root = false;
  let last: string | undefined;
  let sessionFile: string | undefined;

  // Latest-wins, one hc call in flight: a slow core never piles up writes or stalls a turn.
  let pending = new Map<string, string>();
  let inFlight = false;
  const drain = () => {
    if (pending.size === 0) { inFlight = false; return; }
    const pairs = [...pending].map(([key, value]) => `${key}=${value}`);
    pending = new Map();
    inFlight = true;
    execFile(hc, ["label", terminal, ...pairs], { timeout: 5000 }, drain);
  };
  const label = (key: string, value: string) => {
    pending.set(key, value);
    if (!inFlight) drain();
  };

  const activate = (ctx: unknown): boolean => {
    if (field(ctx, "hasUI") !== true) return false;
    root = true;
    const manager = field(ctx, "sessionManager");
    const getFile = field(manager, "getSessionFile");
    const file: unknown = typeof getFile === "function" ? getFile.call(manager) : undefined;
    const next = typeof file === "string" && path.isAbsolute(file) ? file : undefined;
    if (next !== sessionFile) {
      sessionFile = next;
      label("omp.session", next ?? "");
    }
    return true;
  };

  const publish = (line: string) => {
    if (line === last) return;
    last = line;
    label("workstreams.glance", line);
  };

  pi.on("session_start", (_event, ctx) => {
    if (!activate(ctx)) return;
    last = undefined;
    publish("");
  });
  pi.on("session_switch", (_event, ctx) => {
    if (!activate(ctx)) return;
    last = undefined;
    publish("");
  });
  pi.on("agent_start", (_event, ctx) => { if (root || activate(ctx)) publish(""); });
  pi.on("tool_execution_start", (event, ctx) => {
    if (field(event, "toolName") !== "ask" || (!root && !activate(ctx))) return;
    publish(askLine(field(event, "args")));
  });
  pi.on("tool_execution_end", (event) => {
    if (root && field(event, "toolName") === "ask") publish("");
  });
  pi.on("agent_end", (event, ctx) => {
    if ((!root && !activate(ctx)) || field(event, "willContinue") === true) return;
    publish(replyGlance(lastReplyText(field(event, "messages"))));
  });
}

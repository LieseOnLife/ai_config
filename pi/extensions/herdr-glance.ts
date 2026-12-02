// Publish the root interactive pi session's last reply or open question to Herdr.
import { execFile, execFileSync } from "node:child_process";

const terminal = process.env.HC_TERMINAL_ID;
const hc = process.env.HC_BIN || "hc";
const MAX = 160;

type Handler = (event: unknown, ctx: unknown) => void | Promise<void>;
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
    return line.length > MAX ? `${line.slice(0, MAX - 1)}…` : line;
  }
  return "";
}

export function replyGlance(text: unknown): string {
  if (typeof text !== "string") return "";
  const lines = text.split(/\r?\n/);
  let fenced = false;
  let table = false;
  let last = "";
  for (let i = 0; i < lines.length; i += 1) {
    const raw = lines[i];
    if (/^\s*(```|~~~)/.test(raw)) { fenced = !fenced; table = false; continue; }
    if (fenced) continue;
    if (table && raw.includes("|")) continue;
    table = false;
    if (raw.includes("|") && /^\s*\|?(?:\s*:?-+:?\s*\|)+(?:\s*:?-+:?\s*)?\|?\s*$/.test(lines[i + 1] ?? "")) {
      table = true;
      continue;
    }
    if (/^\s*\|/.test(raw)) continue;
    const line = cleanLine(raw);
    if (!line || /^[-|:\s]+$/.test(line) || line.startsWith("<")) continue;
    last = line;
  }
  const match = last.match(/^(.*\?)([\s)*_'"‘’“”]*(?:(?:[#*0-9]\uFE0F?\u20E3|[\p{Extended_Pictographic}\p{Emoji_Presentation}\u200D\uFE0E\uFE0F\u{1F3FB}-\u{1F3FF}])[\s)*_'"‘’“”]*)*)$/u);
  if (!match) return glanceLine(text);
  let question = "";
  for (const part of new Intl.Segmenter("en", { granularity: "sentence" }).segment(match[1])) {
    question = /(?:\b(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e)|\b[A-Z])\.\s*$/i.test(question)
      ? question + part.segment : part.segment;
  }
  question = question.replace(/^.*(?<!\b(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e))(?<!\b[A-Z])[.!?][)"'‘’“”*_]*\s+(?=[a-z])/iu, "");
  return glanceLine(`❓ ${question.trim()}${match[2]}`);
}

export function lastReplyText(messages: unknown): string {
  if (!Array.isArray(messages)) return "";
  for (let i = messages.length - 1; i >= 0; i -= 1) {
    const message = messages[i];
    if (field(message, "role") !== "assistant") continue;
    const content = field(message, "content");
    if (typeof content === "string") return content;
    if (!Array.isArray(content)) continue;
    const texts = content.filter((block) => field(block, "type") === "text" && typeof field(block, "text") === "string")
      .map((block) => field(block, "text") as string);
    if (texts.length) return texts.join("\n");
  }
  return "";
}

export function askLine(args: unknown): string {
  const questions = field(args, "questions");
  const first = Array.isArray(questions)
    ? questions.map((q) => field(q, "question")).find((q): q is string => typeof q === "string")
    : field(args, "question");
  return glanceLine(`❓ ${typeof first === "string" ? first : "waiting for input"}`);
}

// A second interactive agent launched inside this terminal must not claim its label.
function nested(): boolean {
  if (process.env.OMPCODE === "1" || process.env.CLAUDECODE || process.env.CODEX_THREAD_ID) return true;
  try {
    const rows = execFileSync("ps", ["-axo", "pid=,ppid=,command="], { encoding: "utf8", timeout: 2000 });
    const processes = new Map<number, { parent: number; command: string }>();
    for (const row of rows.split("\n")) {
      const match = row.match(/^\s*(\d+)\s+(\d+)\s+(.*)$/);
      if (match) processes.set(Number(match[1]), { parent: Number(match[2]), command: match[3] });
    }
    let pid = processes.get(process.pid)?.parent;
    while (pid && processes.has(pid)) {
      const process = processes.get(pid)!;
      const [executable, script] = process.command.trim().split(/\s+/, 2).map((part) => part.split("/").pop() ?? "");
      if (/^(pi|omp|claude|codex)$/.test(executable) ||
          (/^(node|nodejs|bun)$/.test(executable) && /^(pi|omp|claude|codex)(?:\.js|\.mjs|\.cjs)?$/.test(script ?? ""))) return true;
      pid = process.parent;
    }
  } catch { return true; }
  return false;
}

export default function (pi: ExtensionApi) {
  if (process.env.HERDR_ENV !== "1" || !terminal || nested()) return;
  let root = false;
  let last: string | undefined;
  let pending: string | undefined;
  let inFlight = false;
  const drain = () => {
    if (pending === undefined) { inFlight = false; return; }
    const line = pending;
    pending = undefined;
    inFlight = true;
    execFile(hc, ["label", terminal, `workstreams.glance=${line}`], { timeout: 5000 }, drain);
  };
  const publish = (line: string) => {
    if (line === last) return;
    last = line;
    pending = line;
    if (!inFlight) drain();
  };
  pi.on("session_start", (_event, ctx) => {
    root = field(ctx, "mode") === "tui";
    if (root) { last = undefined; publish(""); }
  });
  pi.on("agent_start", () => { if (root) publish(""); });
  pi.on("tool_execution_start", (event) => {
    const name = field(event, "toolName");
    if (root && (name === "ask" || name === "ask_question" || name === "ask_user_question")) publish(askLine(field(event, "args")));
  });
  pi.on("tool_execution_end", (event) => {
    const name = field(event, "toolName");
    if (root && (name === "ask" || name === "ask_question" || name === "ask_user_question")) publish("");
  });
  pi.on("agent_end", (event) => {
    if (root && field(event, "willContinue") !== true) publish(replyGlance(lastReplyText(field(event, "messages"))));
  });
}

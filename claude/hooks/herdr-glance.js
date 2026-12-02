#!/usr/bin/env node
// Twin copies: ~/.claude/hooks/herdr-glance.js and ~/.codex/hooks/herdr-glance.js; keep them identical.
const { execFileSync } = require("node:child_process");
const fs = require("node:fs");

function cleanLine(raw) {
  return raw
    .replace(/^\s*(?:#{1,6}\s+|>\s*(?:\[![^\]]*\]\s*)?|[-*+]\s+|\d+[.)]\s+|\|)/, "")
    .replace(/\*\*|__|`/g, "")
    .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
    .replace(/\s+/g, " ")
    .trim();
}

function glanceLine(text) {
  if (typeof text !== "string") return "";
  let fenced = false;
  for (const raw of text.split(/\r?\n/)) {
    if (/^\s*(```|~~~)/.test(raw)) { fenced = !fenced; continue; }
    if (fenced) continue;
    const line = cleanLine(raw);
    if (!line || /^[-|:\s]+$/.test(line) || line.startsWith("<")) continue;
    if (line.length > 160) {
      const suffix = line.match(/(?:\s*·\s*|\s+)(needs you:\s*\d+)\s*$/i);
      const ending = suffix && `… · ${suffix[1]}`;
      if (suffix && ending && ending.length <= 160) return line.slice(0, Math.min(suffix.index ?? 0, 160 - ending.length)).trimEnd() + ending;
      return `${line.slice(0, 159)}…`;
    }
    return line;
  }
  return "";
}

const questionEnd = /\?[\s)*_'"‘’“”]*(?:(?:[#*0-9]\uFE0F?\u20E3|[\p{Extended_Pictographic}\p{Emoji_Presentation}\u200D\uFE0E\uFE0F\u{1F3FB}-\u{1F3FF}])[\s)*_'"‘’“”]*)*$/u;
const asksHeading = /\b(?:needs? you\b|waiting on you\b|decisions?\b.*\byou\b|questions? for you\b|your (?:call|input|decision)\b)/i;
const waitingPhrase = /\b(?:once|when|after|if) you (?:confirm|approve|give the go|say go|decide|reply)\b|\bwaiting (?:on|for) (?:you|your)\b|\b(?:i )?needs? your (?:call|decision|input|approval|go-ahead)\b/i;
const sentenceStart = /^.*(?<!\b(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e))(?<!\b[A-Z])[.!?][)"'‘’“”*_]*\s+(?=[a-z])/iu;

function questionSentence(line) {
  const match = line.match(/^(.*\?)([\s)*_'"‘’“”]*(?:(?:[#*0-9]\uFE0F?\u20E3|[\p{Extended_Pictographic}\p{Emoji_Presentation}\u200D\uFE0E\uFE0F\u{1F3FB}-\u{1F3FF}])[\s)*_'"‘’“”]*)*)$/u);
  if (!match) return undefined;
  let question = "";
  for (const part of new Intl.Segmenter("en", { granularity: "sentence" }).segment(match[1])) {
    question = /(?:\b(?:mr|mrs|ms|dr|prof|sr|jr|st|vs|etc|e\.g|i\.e)|\b[A-Z])\.\s*$/i.test(question)
      ? question + part.segment : part.segment;
  }
  return question.replace(sentenceStart, "").trim() + match[2];
}

function replyGlance(text) {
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
  const addAsk = (raw) => {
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

function lastTranscriptReply(path) {
  if (typeof path !== "string" || !path) return "";
  let fd;
  try {
    fd = fs.openSync(path, "r");
    let position = fs.fstatSync(fd).size;
    let remaining = 2 * 1024 * 1024;
    let tail = Buffer.alloc(0);
    const reply = (line) => {
      let record;
      try { record = JSON.parse(line.toString("utf8")); } catch { return null; }
      if (!record || typeof record !== "object") return null;
      const content = record.message?.content;
      if (record.type === "user" && !record.isSidechain &&
          (typeof content === "string" || (Array.isArray(content) && content.some((block) => block?.type === "text")))) return "";
      if (record.type !== "assistant" || record.isSidechain || record.message?.role !== "assistant") return null;
      if (typeof content === "string") return content;
      if (Array.isArray(content)) {
        const text = content.filter((block) => block?.type === "text" && typeof block.text === "string")
          .map((block) => block.text).join("\n");
        if (text) return text;
      }
      return null;
    };
    while (position > 0 && remaining > 0) {
      const size = Math.min(position, remaining, 64 * 1024);
      position -= size;
      remaining -= size;
      const chunk = Buffer.allocUnsafe(size);
      const read = fs.readSync(fd, chunk, 0, size, position);
      const data = Buffer.concat([chunk.subarray(0, read), tail]);
      let end = data.length;
      while (end > 0) {
        const newline = data.lastIndexOf(10, end - 1);
        if (newline === -1) break;
        const text = reply(data.subarray(newline + 1, end));
        if (text !== null) return text;
        end = newline;
      }
      tail = data.subarray(0, end);
    }
    if (position === 0) return reply(tail) ?? "";
  } catch { /* Missing or unreadable transcript. */ }
  finally { if (fd !== undefined) fs.closeSync(fd); }
  return "";
}

function nested(event) {
  if (event.agent_id || process.env.OMPCODE === "1") return true;
  if (process.env.CODEX_THREAD_ID && process.env.CODEX_THREAD_ID !== event.session_id) return true;
  try {
    const rows = execFileSync("ps", ["-axo", "pid=,ppid=,command="], { encoding: "utf8", timeout: 2000 });
    const processes = new Map();
    for (const row of rows.split("\n")) {
      const match = row.match(/^\s*(\d+)\s+(\d+)\s+(.*)$/);
      if (match) processes.set(Number(match[1]), { parent: Number(match[2]), command: match[3] });
    }
    let pid = processes.get(process.pid)?.parent;
    let agents = 0;
    while (pid && processes.has(pid)) {
      const process = processes.get(pid);
      const [executable, script] = process.command.trim().split(/\s+/, 2).map((part) => part.split("/").pop() ?? "");
      if ((/^(pi|omp|claude|codex)$/.test(executable) ||
           (/^(node|nodejs|bun)$/.test(executable) && /^(pi|omp|claude|codex)(?:\.js|\.mjs|\.cjs)?$/.test(script ?? ""))) && ++agents > 1) return true;
      pid = process.parent;
    }
  } catch { return true; }
  return false;
}

function run() {
  const terminal = process.env.HC_TERMINAL_ID;
  if (process.env.HERDR_ENV !== "1" || !terminal) return;
  let event;
  try { event = JSON.parse(fs.readFileSync(0, "utf8")); } catch { return; }
  if (!event || typeof event !== "object" || Array.isArray(event)) return;
  if (nested(event)) return;

  let line;
  switch (event.hook_event_name) {
    case "SessionStart":
    case "UserPromptSubmit":
      line = "";
      break;
    case "PostToolUse":
    case "PostToolUseFailure":
      if (!["AskUserQuestion", "request_user_input"].includes(event.tool_name)) return;
      line = "";
      break;
    case "PreToolUse": {
      if (!["AskUserQuestion", "request_user_input"].includes(event.tool_name)) return;
      const questions = event.tool_input?.questions;
      const question = Array.isArray(questions) ? questions.find((q) => typeof q?.question === "string")?.question : undefined;
      line = glanceLine(`❓ ${question ?? "waiting for input"}`);
      break;
    }
    case "Stop":
      line = replyGlance(event.last_assistant_message || lastTranscriptReply(event.transcript_path));
      break;
    default:
      return;
  }
  try {
    execFileSync(process.env.HC_BIN || "hc", ["label", terminal, `workstreams.glance=${line}`], {
      timeout: 5000, stdio: "ignore",
    });
  } catch { /* Outside a reachable core there is nothing to publish. */ }
}

if (require.main === module) {
  try { run(); } catch { /* Glance must never interrupt the agent. */ }
}
module.exports = { glanceLine, replyGlance, lastTranscriptReply };

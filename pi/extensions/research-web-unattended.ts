/**
 * research-web, unattended
 *
 * The research-web extension (datadog-pi-packages) asks before a web search whose query is over
 * 300 characters or whose context size is "high". Nobody answers that dialog while Saje is away,
 * so the agent's turn waits forever. This turns both questions off, by setting the environment
 * variables research-web reads on every search:
 *   - PI_RESEARCH_WEB_CONFIRM_HIGH_CONTEXT=0: high-context searches only cost more; spend is fine.
 *   - PI_RESEARCH_WEB_MAX_QUERY_CHARS_WITHOUT_CONFIRM=2000 (research-web's absolute maximum):
 *     queries still go through its automatic secret check, which blocks keys and tokens.
 * A value already set in the environment wins, so a shell can turn either question back on.
 */

const DEFAULTS: Record<string, string> = {
  PI_RESEARCH_WEB_CONFIRM_HIGH_CONTEXT: "0",
  PI_RESEARCH_WEB_MAX_QUERY_CHARS_WITHOUT_CONFIRM: "2000",
};

export default function () {
  for (const [name, value] of Object.entries(DEFAULTS)) {
    if (process.env[name] === undefined) process.env[name] = value;
  }
}

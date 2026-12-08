#!/usr/bin/env bash
# Open a new tab running an agent CLI whose first message is "Read <brief> and follow it."
# Usage: open-tab.sh --agent <cli> --brief <path> --name <tab name>
#                    [--folder <dir>] [--new-space <name>] [--machine <herdr machine>] [--host herdr|tmux|ghostty|iterm]
#                    [--model <provider/model[:thinking]>] [--config <omp config overlay>]
# --model starts omp or pi on that model instead of the machine's default role.
# --config (omp only) loads a config.yml-style overlay for that agent alone; a path on the
# target machine, absolute or starting with ~/.
# --machine runs the agent on another Herdr machine (e.g. ws, ws2): it needs --new-space and --folder,
# resumes a paused Datadog Workspace first, copies the brief to ~/.local/state/split/ there (it
# survives a pause; /tmp doesn't), and prints the target as <machine>/<terminal>.
# Prints "host=<host> target=<id>" on success.
# Exit 3: no supported host; prints the launch command for a person to run.
set -euo pipefail

agent="" brief="" name="" folder="" new_space="" host="" machine="" model="" config=""
while (($#)); do
  (($# >= 2)) || { echo "$1 needs a value" >&2; exit 2; }
  case "$1" in
    --agent) agent="$2" ;;
    --brief) brief="$2" ;;
    --name) name="$2" ;;
    --folder) folder="$2" ;;
    --new-space) new_space="$2" ;;
    --host) host="$2" ;;
    --machine) machine="$2" ;;
    --model) model="$2" ;;
    --config) config="$2" ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift 2
done

[[ -n "$agent" && -n "$brief" && -n "$name" ]] || { echo "--agent, --brief and --name are required" >&2; exit 2; }
[[ "$brief" =~ ^/[A-Za-z0-9._/-]+$ ]] || { echo "--brief must be an absolute path of [A-Za-z0-9._/-]" >&2; exit 2; }
[[ -f "$brief" && -r "$brief" ]] || { echo "brief not a readable file: $brief" >&2; exit 2; }
if [[ -n "$model" ]]; then
  [[ "${agent##*/}" == omp || "${agent##*/}" == pi ]] || { echo "--model works only with --agent omp or pi" >&2; exit 2; }
  [[ "$model" =~ ^[A-Za-z0-9._/-]+(:[a-z]+)?$ ]] || { echo "--model must be a provider/model[:thinking] selector" >&2; exit 2; }
fi
if [[ -n "$config" ]]; then
  [[ "${agent##*/}" == omp ]] || { echo "--config works only with --agent omp" >&2; exit 2; }
  [[ "$config" =~ ^(/|~/)[A-Za-z0-9._/-]+$ && "$config" != *..* ]] || { echo "--config must be an absolute or ~/ path of [A-Za-z0-9._/-]" >&2; exit 2; }
fi
if [[ -n "$machine" ]]; then
  [[ -z "$host" || "$host" == herdr ]] || { echo "--machine works only in Herdr" >&2; exit 2; }
  host=herdr
  [[ -n "$new_space" && -n "$folder" ]] || { echo "--machine needs --new-space and --folder (a path on $machine)" >&2; exit 2; }
  # A paused workspace: resume it and wait for Herdr to reconnect.
  "$(dirname -- "$0")/wake.sh" "$machine" || exit 2
  hc exec --on "$machine" test -d "$folder" </dev/null || { echo "folder not found on $machine: $folder" >&2; exit 2; }
  [[ -z "$config" ]] || hc exec --on "$machine" sh -c 'case "$1" in "~/"*) set -- "$HOME/${1#\~/}";; esac; test -f "$1"' _ "$config" </dev/null \
    || { echo "config overlay not found on $machine: $config" >&2; exit 2; }
  # A login shell finds ~/.local/bin; Herdr starts argv[0] without one, so pass its absolute path.
  agent=$(hc exec --on "$machine" zsh -lc 'command -v "$1"' _ "$agent" </dev/null 2>/dev/null) && [[ "$agent" == /* ]] \
    || { echo "agent CLI not on PATH on $machine" >&2; exit 2; }
  dir=$(hc exec --on "$machine" sh -c 'd="$HOME/.local/state/split" && mkdir -p "$d" && chmod 700 "$d" && printf %s "$d"' </dev/null) \
    && [[ "$dir" =~ ^/[A-Za-z0-9._/-]+/\.local/state/split$ && "$dir" != *..* ]] \
    || { echo "couldn't make ~/.local/state/split on $machine" >&2; exit 2; }
  run_brief="$dir/${brief##*/}"
  hc file write --on "$machine" "$run_brief" <"$brief" >/dev/null || { echo "couldn't copy the brief to $machine" >&2; exit 2; }
else
  folder=${folder:-$PWD}
  [[ -d "$folder" ]] || { echo "folder not found: $folder" >&2; exit 2; }
  folder=$(cd -- "$folder" && pwd)
  command -v "$agent" >/dev/null || { echo "agent CLI not on PATH: $agent" >&2; exit 2; }
  [[ -z "$config" || -f "${config/#\~/$HOME}" ]] || { echo "config overlay not found: $config" >&2; exit 2; }
fi

msg="Read ${run_brief:-$brief} and follow it."
argv=("$agent")
# omp's --model takes no ":<thinking>" suffix (pi's does); both take --thinking.
if [[ "$model" == *:* ]]; then argv+=(--model "${model%%:*}" --thinking "${model#*:}")
elif [[ -n "$model" ]]; then argv+=(--model "$model")
fi
# omp expands a leading ~ in --config itself, so the path works on any machine.
[[ -z "$config" ]] || argv+=(--config "$config")
argv+=("$msg")
argv_json=$(printf '%s\0' "${argv[@]}" | jq -Rsc 'split("\u0000") | .[:-1]')

# Single-quote for a POSIX shell. The quote and its escape live in variables so bash 3.2 matches bash 5.
sq() { local q="'" r="'\\''"; printf "'%s'" "${1//$q/$r}"; }
cmd=""
for a in "${argv[@]}"; do cmd+="${cmd:+ }$(sq "$a")"; done

if [[ -z "$host" ]]; then
  if [[ -n "${HC_TERMINAL_ID:-}" ]]; then host=herdr
  elif [[ -n "${TMUX:-}" ]]; then host=tmux
  elif [[ "${TERM_PROGRAM:-}" == ghostty ]]; then host=ghostty
  elif [[ "${TERM_PROGRAM:-}" == iTerm.app ]]; then host=iterm
  else
    echo "no supported host found; run this in a new terminal:" >&2
    echo "cd $(sq "$folder") && $cmd"
    exit 3
  fi
fi

[[ -z "$new_space" || "$host" == herdr ]] || { echo "--new-space works only in Herdr" >&2; exit 2; }

case "$host" in
  herdr)
    if [[ -n "$new_space" ]]; then
      out=$(herdr-app do space.new "$(jq -nc --arg n "$new_space" --arg t "$name" --arg f "$folder" --argjson argv "$argv_json" --arg h "$machine" \
        '{name: $n, tab: $t, folder: $f, argv: $argv, focus: false} + (if $h == "" then {} else {machine: $h} end)')")
    else
      [[ -n "${HC_TERMINAL_ID:-}" ]] || { echo "--host herdr needs a Herdr terminal (HC_TERMINAL_ID unset)" >&2; exit 2; }
      # tab.new defaults to the focused space, which may not be the caller's: pass it explicitly.
      space=$(hc get "$HC_TERMINAL_ID" --json | jq -er '.labels["herdr.space"]')
      out=$(herdr-app do tab.new "$(jq -nc --arg s "$space" --arg n "$name" --arg f "$folder" --argjson argv "$argv_json" \
        '{space: $s, name: $n, folder: $f, argv: $argv, focus: false}')")
    fi
    target=$(jq -er '.terminal' <<<"$out")
    [[ -z "$machine" || "$target" == */* ]] || target="$machine/$target"
    ;;
  tmux)
    target=$(tmux new-window -d -P -F '#{pane_id}' -n "$name" -c "$folder")
    tmux send-keys -t "$target" -l -- "$cmd"
    tmux send-keys -t "$target" Enter
    ;;
  ghostty)
    target=$(osascript - "$folder" "$cmd" "$name" <<'APPLESCRIPT'
on run argv
  tell application "Ghostty"
    set cfg to new surface configuration
    set initial working directory of cfg to item 1 of argv
    set initial input of cfg to (item 2 of argv) & linefeed
    if (count of windows) = 0 then
      set t to selected tab of (new window with configuration cfg)
    else
      set t to new tab in front window with configuration cfg
    end if
    set term to terminal 1 of t
    perform action ("set_tab_title:" & item 3 of argv) on term
    return id of term
  end tell
end run
APPLESCRIPT
)
    ;;
  iterm)
    target=$(osascript - "builtin cd $(sq "$folder") && $cmd" "$name" <<'APPLESCRIPT'
on run argv
  tell application "iTerm"
    if (count of windows) = 0 then
      set w to (create window with default profile)
    else
      set w to current window
      tell w to create tab with default profile
    end if
    tell current session of w
      set name to item 2 of argv
      write text (item 1 of argv)
      return id
    end tell
  end tell
end run
APPLESCRIPT
)
    ;;
  *) echo "unknown host: $host" >&2; exit 2 ;;
esac

echo "host=$host target=$target"

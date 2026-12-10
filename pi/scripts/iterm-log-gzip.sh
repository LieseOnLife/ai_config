#!/usr/bin/env bash
# iterm-log-gzip.sh — Compress finished iTerm session logs so they stop filling the disk.
#
# Usage: iterm-log-gzip.sh [--install | --uninstall]
#   No flag: gzip every *.log in ~/iterm_logs that is older than a day and that no process
#   still has open. --install: run that every Monday at 09:00 through launchd (a missed run
#   happens when the laptop next wakes). --uninstall: stop that.
#
# Compression is lossless: `gzcat`/`zless` read the .log.gz files. Terminal logs shrink about
# 50x, so a 14G agent session becomes a few hundred MB.

set -uo pipefail

LOGS="${ITERM_LOG_GZIP_DIR:-$HOME/iterm_logs}"
STATE="$HOME/.local/state/iterm-log-gzip"
LABEL="com.lieseonlife.iterm-log-gzip"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

case "${1:-}" in
  --install)
    script=$(cd "$(dirname "$0")" && pwd -P)/$(basename "$0")
    mkdir -p "$(dirname "$PLIST")" "$STATE"
    cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$script</string></array>
  <key>StartCalendarInterval</key><dict>
    <key>Weekday</key><integer>1</integer>
    <key>Hour</key><integer>9</integer>
    <key>Minute</key><integer>0</integer>
  </dict>
  <key>LowPriorityIO</key><true/>
  <key>Nice</key><integer>10</integer>
  <key>StandardOutPath</key><string>$STATE/last-run.log</string>
  <key>StandardErrorPath</key><string>$STATE/last-run.log</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "installed: runs Mondays at 09:00; log in $STATE/last-run.log"
    exit ;;
  --uninstall)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    rm -f "$PLIST" && echo "uninstalled"
    exit ;;
  -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  "") ;;
  *) echo "error: unknown argument: $1" >&2; exit 2 ;;
esac

[[ -d "$LOGS" ]] || { echo "error: no log folder at $LOGS" >&2; exit 1; }
mkdir -p "$STATE"

before=$(du -sk "$LOGS" | cut -f1)
done_count=0 skipped=0 failed=0
while IFS= read -r -d '' f; do
  # A log a running iTerm session still writes to must stay: gzip would unlink it and the
  # session's later output would be lost. Ask lsof about this exact file. It prints PIDs when
  # the file is open and exits 1 silently when it isn't; anything else means we can't tell,
  # so leave the file alone and report it.
  pids=$(lsof -t -- "$f" 2>"$STATE/lsof.err"); rc=$?
  if [[ -n "$pids" ]]; then skipped=$((skipped + 1)); continue; fi
  if (( rc != 1 )) || [[ -s "$STATE/lsof.err" ]]; then
    echo "  can't tell whether $f is open (lsof exit $rc): $(head -1 "$STATE/lsof.err")"
    failed=$((failed + 1)); continue
  fi
  if gzip -6 "$f"; then done_count=$((done_count + 1)); else failed=$((failed + 1)); fi
done < <(find "$LOGS" -maxdepth 1 -type f -name '*.log' -mtime +1 -print0)
after=$(du -sk "$LOGS" | cut -f1)

echo "$(date '+%F %T') gzipped $done_count, skipped $skipped open, $failed failed; $((before / 1024))M -> $((after / 1024))M"
(( failed == 0 ))

#!/usr/bin/env bash
# Sync Herdr configuration to backup repo
# Usage: ./scripts/sync-herdr.sh [--dry-run]
#
# Hand-edited config only: the app's settings, keys, notes and Saje's own layouts, and the
# TUI's config.toml. Mods are not synced; they live in their own repos (see herdr/plugins.env).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"
BACKUP_DIR="$REPO_DIR/herdr"
APP_DIR="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"
TUI_DIR="${HERDR_TUI_HOME:-$HOME/.config/herdr}"

APP_FILES=(
    "settings.json"
    "keys.json"
    "AGENTS.local.md"
)
# Herdr ships and rewrites main/terminals/win98; only layouts made here are backed up.
APP_LAYOUTS=(
    "workstreams.json"
)

DRY_RUN=""
if [[ "${1:-}" == "--dry-run" ]]; then
    DRY_RUN="--dry-run"
    echo "=== DRY RUN MODE ==="
elif [[ $# -gt 0 ]]; then
    echo "Usage: $0 [--dry-run]" >&2
    exit 2
fi

if [[ ! -f "$APP_DIR/.ai-config-managed" ]]; then
    echo "Herdr config is not managed by this repo yet; run ./scripts/install-herdr.sh first." >&2
    exit 1
fi

if [[ -z "$DRY_RUN" ]]; then mkdir -p "$BACKUP_DIR/app/layouts" "$BACKUP_DIR/tui"; fi

echo "Syncing Herdr config to: $BACKUP_DIR"
for file in "${APP_FILES[@]}"; do
    if [[ -f "$APP_DIR/$file" ]]; then rsync -av $DRY_RUN "$APP_DIR/$file" "$BACKUP_DIR/app/$file"; fi
done
for layout in "${APP_LAYOUTS[@]}"; do
    if [[ -f "$APP_DIR/layouts/$layout" ]]; then rsync -av $DRY_RUN "$APP_DIR/layouts/$layout" "$BACKUP_DIR/app/layouts/$layout"; fi
done
if [[ -f "$TUI_DIR/config.toml" ]]; then rsync -av $DRY_RUN "$TUI_DIR/config.toml" "$BACKUP_DIR/tui/config.toml"; fi

echo ""
echo "Sync complete!"

if [[ -z "$DRY_RUN" ]]; then
    echo ""
    echo "=== Git Status ==="
    git -C "$REPO_DIR" status --short
fi

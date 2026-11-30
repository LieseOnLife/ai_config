#!/bin/bash
# Sync all AI configurations to backup repo + DataDog experimental
# Usage: ./sync-all.sh [--dry-run]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "========================================"
echo "  AI Config Backup"
echo "========================================"
echo ""

# Sync Claude
if [[ -d "$HOME/.claude" ]]; then
    echo ">>> Syncing Claude Code..."
    "$SCRIPT_DIR/sync-claude.sh" "$@"
    echo ""
fi

# Sync Codex
if [[ -f "$HOME/.codex/.ai-config-managed" ]]; then
    echo ">>> Syncing Codex..."
    "$SCRIPT_DIR/sync-codex.sh" "$@"
    echo ""
fi

# Sync pi
if [[ -f "$HOME/.pi/agent/.ai-config-managed" ]]; then
    echo ">>> Syncing pi..."
    "$SCRIPT_DIR/sync-pi.sh" "$@"
    echo ""
fi

# Sync omp
if [[ -f "$HOME/.omp/agent/.ai-config-managed" ]]; then
    echo ">>> Syncing omp..."
    "$SCRIPT_DIR/sync-omp.sh" "$@"
    echo ""
fi

if [[ -f "$HOME/.config/grinch/.ai-config-managed" ]]; then
    echo ">>> Syncing Grinch..."
    "$SCRIPT_DIR/sync-grinch.sh" "$@"
    echo ""
fi

if [[ -f "$HOME/.config/zed/.ai-config-managed" ]]; then
    echo ">>> Syncing Zed..."
    "$SCRIPT_DIR/sync-zed.sh" "$@"
    echo ""
fi

if [[ -f "${HERDR_APP_HOME:-$HOME/.config/herdr-app}/.ai-config-managed" ]]; then
    echo ">>> Syncing Herdr..."
    "$SCRIPT_DIR/sync-herdr.sh" "$@"
    echo ""
fi

# Future: Add other AI tools here
# if [[ -d "$HOME/.cursor" ]]; then
#     echo ">>> Syncing Cursor..."
#     "$SCRIPT_DIR/sync-cursor.sh" "$@"
#     echo ""
# fi

echo "========================================"
echo "  All syncs complete!"
echo "========================================"
echo ""

# Push to DataDog experimental repo
if [[ -z "${1:-}" || "${1:-}" != "--dry-run" ]]; then
    "$SCRIPT_DIR/push-experimental.sh"
fi

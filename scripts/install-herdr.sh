#!/usr/bin/env bash
# Install Herdr configuration from backup repo
# Usage: ./scripts/install-herdr.sh [--dry-run]
#
# Herdr app (~/.config/herdr-app): overwrites settings.json, keys.json, AGENTS.local.md and
# the layouts backed up in herdr/app/layouts, then installs the mods pinned in
# herdr/plugins.env (upstream GitHub popup, herdr-workstreams sidebar).
# Herdr TUI (~/.config/herdr): overwrites config.toml.
# Herdr's shipped layouts/mods, its state files, and the TUI's plugins/sessions are left alone.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"
BACKUP_DIR="$REPO_DIR/herdr"
APP_DIR="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"
TUI_DIR="$HOME/.config/herdr"

APP_FILES=(
    "settings.json"
    "keys.json"
    "AGENTS.local.md"
)

DRY_RUN=""
if [[ "${1:-}" == "--dry-run" ]]; then
    DRY_RUN="--dry-run"
    echo "=== DRY RUN MODE ==="
elif [[ $# -gt 0 ]]; then
    echo "Usage: $0 [--dry-run]" >&2
    exit 2
fi

# shellcheck source=../herdr/plugins.env
source "$BACKUP_DIR/plugins.env"

if [[ -z "$DRY_RUN" ]]; then
    echo "This will install Herdr config from: $BACKUP_DIR"
    echo "To: $APP_DIR and $TUI_DIR"
    read -r -p "Continue? [y/N] " REPLY
    if [[ ! "$REPLY" =~ ^[Yy]$ ]]; then
        echo "Aborted."
        exit 1
    fi
    mkdir -p "$APP_DIR/layouts" "$APP_DIR/mods" "$TUI_DIR"
fi

copy() { # src dest
    echo "Installing ${2/#"$HOME"/\~}"
    if [[ -n "$DRY_RUN" && ! -d "$(dirname "$2")" ]]; then
        echo "Would create $2"
    else
        rsync -a $DRY_RUN "$1" "$2"
    fi
}

for file in "${APP_FILES[@]}"; do
    if [[ -f "$BACKUP_DIR/app/$file" ]]; then copy "$BACKUP_DIR/app/$file" "$APP_DIR/$file"; fi
done
for layout in "$BACKUP_DIR"/app/layouts/*.json; do
    if [[ -f "$layout" ]]; then copy "$layout" "$APP_DIR/layouts/$(basename "$layout")"; fi
done
if [[ -f "$BACKUP_DIR/tui/config.toml" ]]; then copy "$BACKUP_DIR/tui/config.toml" "$TUI_DIR/config.toml"; fi

# Upstream GitHub popup mod, pinned.
echo "Installing mods/github from $HERDR_GITHUB_REPO@$HERDR_GITHUB_REF"
if [[ -n "$DRY_RUN" ]]; then
    echo "Would download https://github.com/$HERDR_GITHUB_REPO/archive/refs/tags/$HERDR_GITHUB_REF.tar.gz"
else
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL "https://github.com/$HERDR_GITHUB_REPO/archive/refs/tags/$HERDR_GITHUB_REF.tar.gz" | tar -xz -C "$tmp"
    src="$(find "$tmp" -maxdepth 4 -type d -path '*/app/mods/github' | head -1)"
    [[ -n "$src" ]] || { echo "Error: app/mods/github not found in $HERDR_GITHUB_REPO@$HERDR_GITHUB_REF" >&2; exit 1; }
    rsync -a --delete "$src/" "$APP_DIR/mods/github/"
fi

# Workstreams sidebar: its own repo owns the mod and how it's linked.
if [[ -d "$HERDR_WORKSTREAMS_DIR/.git" ]]; then
    echo "Updating $HERDR_WORKSTREAMS_DIR"
    if [[ -z "$DRY_RUN" ]]; then git -C "$HERDR_WORKSTREAMS_DIR" pull --ff-only -q || echo "Warning: pull failed; installing the checkout as is" >&2; fi
else
    echo "Cloning $HERDR_WORKSTREAMS_REPO"
    if [[ -z "$DRY_RUN" ]]; then git clone -q "$HERDR_WORKSTREAMS_REPO" "$HERDR_WORKSTREAMS_DIR"; fi
fi
if [[ -z "$DRY_RUN" ]]; then
    HERDR_APP_HOME="$APP_DIR" "$HERDR_WORKSTREAMS_DIR/install.sh"
    touch "$APP_DIR/.ai-config-managed"
    command -v herdr-app >/dev/null && herdr-app check "$APP_DIR/mods/workstreams"
fi

echo ""
echo "Install complete! The Herdr app reloads these files live; for the TUI run: herdr server reload-config"
echo "Not installed here: Herdr itself (https://herdr.dev/docs/install/) and its OMP/pi/Claude"
echo "integrations (herdr integration install <agent>; omp's is backed up under omp/agent/extensions)."

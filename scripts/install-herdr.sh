#!/usr/bin/env bash
# Install Herdr configuration from backup repo
# Usage: ./scripts/install-herdr.sh [--dry-run]
#
# Herdr app (~/.config/herdr-app): overwrites settings.json, keys.json, AGENTS.local.md and
# the layouts backed up in herdr/app/layouts, then installs the mods and themes pinned in
# herdr/plugins.env (GitHub popup, agent-link, herdr-workstreams sidebar, herdr-themes).
# Herdr TUI (~/.config/herdr): overwrites config.toml.
# Herdr's shipped layouts/mods, its state files, and the TUI's plugins/sessions are left alone.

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

# Upstream GitHub popup mod, pinned to a commit and checked against its archive digest.
archive_url="https://github.com/$HERDR_GITHUB_REPO/archive/$HERDR_GITHUB_COMMIT.tar.gz"
echo "Installing mods/github from $HERDR_GITHUB_REPO@$HERDR_GITHUB_REF ($HERDR_GITHUB_COMMIT)"
if [[ -n "$DRY_RUN" ]]; then
    echo "Would download $archive_url and check sha256 $HERDR_GITHUB_SHA256"
else
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl --proto '=https' --tlsv1.2 -fsSL -o "$tmp/archive.tar.gz" "$archive_url"
    if ! echo "$HERDR_GITHUB_SHA256  $tmp/archive.tar.gz" | shasum -a 256 -c --status; then
        echo "Error: $archive_url does not match HERDR_GITHUB_SHA256 in herdr/plugins.env" >&2
        exit 1
    fi
    tar -xzf "$tmp/archive.tar.gz" -C "$tmp"
    src="$tmp/$(basename "$HERDR_GITHUB_REPO")-$HERDR_GITHUB_COMMIT/app/mods/github"
    [[ -d "$src" ]] || { echo "Error: app/mods/github not found in $HERDR_GITHUB_REPO@$HERDR_GITHUB_COMMIT" >&2; exit 1; }
    if [[ -L "$APP_DIR/mods/github" ]]; then
        echo "Error: $APP_DIR/mods/github is a symlink; remove it and re-run" >&2
        exit 1
    fi
    # Herdr writes its type files into every mod folder; keep them.
    rsync -rt --no-links --delete --exclude=/gpui-kit.d.ts --exclude=/herdr.d.ts --exclude=/jsconfig.json \
        "$src/" "$APP_DIR/mods/github/"
fi

# Private agent-link mod, pinned and checked like the GitHub popup.
echo "Installing mods/agent-link from $HERDR_AGENT_LINK_REPO ($HERDR_AGENT_LINK_COMMIT)"
if [[ -n "$DRY_RUN" ]]; then
    echo "Would download $HERDR_AGENT_LINK_REPO@$HERDR_AGENT_LINK_COMMIT and check sha256 $HERDR_AGENT_LINK_SHA256"
else
    GH_TOKEN="$(gh auth token --user LieseOnLife)" gh api "repos/$HERDR_AGENT_LINK_REPO/tarball/$HERDR_AGENT_LINK_COMMIT" > "$tmp/agent-link.tar.gz"
    if ! echo "$HERDR_AGENT_LINK_SHA256  $tmp/agent-link.tar.gz" | shasum -a 256 -c --status; then
        echo "Error: agent-link archive does not match HERDR_AGENT_LINK_SHA256 in herdr/plugins.env" >&2
        exit 1
    fi
    mkdir "$tmp/agent-link"
    tar -xzf "$tmp/agent-link.tar.gz" --strip-components=1 -C "$tmp/agent-link"
    if [[ -L "$APP_DIR/mods/agent-link" ]]; then
        echo "Error: $APP_DIR/mods/agent-link is a symlink; remove it and re-run" >&2
        exit 1
    fi
    rsync -rt --no-links --delete --exclude=/gpui-kit.d.ts --exclude=/herdr.d.ts --exclude=/jsconfig.json \
        "$tmp/agent-link/" "$APP_DIR/mods/agent-link/"
fi

# Workstreams sidebar: its own repo owns the mod and how it's linked.
if [[ -d "$HERDR_WORKSTREAMS_DIR/.git" ]]; then
    echo "Updating $HERDR_WORKSTREAMS_DIR"
    if [[ -z "$DRY_RUN" ]]; then git -C "$HERDR_WORKSTREAMS_DIR" pull --ff-only -q || echo "Warning: pull failed; installing the checkout as is" >&2; fi
else
    echo "Cloning $HERDR_WORKSTREAMS_REPO"
    if [[ -z "$DRY_RUN" ]]; then git clone -q -- "$HERDR_WORKSTREAMS_REPO" "$HERDR_WORKSTREAMS_DIR"; fi
fi
if [[ -z "$DRY_RUN" ]]; then
    HERDR_APP_HOME="$APP_DIR" "$HERDR_WORKSTREAMS_DIR/install.sh"
    touch "$APP_DIR/.ai-config-managed"
    if command -v herdr-app >/dev/null; then
        for mod in workstreams workstreams-menu; do herdr-app check "$APP_DIR/mods/$mod"; done
    fi
fi

# Themes: their own repo owns the files and how they're copied.
if [[ -d "$HERDR_THEMES_DIR/.git" ]]; then
    echo "Updating $HERDR_THEMES_DIR"
    if [[ -z "$DRY_RUN" ]]; then git -C "$HERDR_THEMES_DIR" pull --ff-only -q || echo "Warning: pull failed; installing the checkout as is" >&2; fi
else
    echo "Cloning $HERDR_THEMES_REPO"
    if [[ -z "$DRY_RUN" ]]; then git clone -q -- "$HERDR_THEMES_REPO" "$HERDR_THEMES_DIR"; fi
fi
if [[ -z "$DRY_RUN" ]]; then HERDR_APP_HOME="$APP_DIR" "$HERDR_THEMES_DIR/install.sh"; fi

echo ""
echo "Install complete! The Herdr app reloads these files live; for the TUI run: herdr server reload-config"
echo "Not installed here: Herdr itself (https://herdr.dev/docs/install/) and its OMP/pi/Claude"
echo "integrations (herdr integration install <agent>; omp's is backed up under omp/agent/extensions)."

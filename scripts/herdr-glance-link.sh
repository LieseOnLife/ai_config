#!/usr/bin/env bash
# Sourced by the agent installers; the Herdr repo owns these files.
link_herdr_glance() {
    local agent="$1" extension="$2" directory="$3" dry_run="$4"
    local source="$HOME/repos/herdr-workstreams/publishers/$agent/herdr-glance.$extension"
    local dest="$directory/herdr-glance.$extension"

    if [[ ! -f "$source" ]]; then
        echo "Glance publisher missing: $source; run ./scripts/install-herdr.sh and retry." >&2
        return
    fi
    if [[ -L "$dest" && "$(readlink "$dest")" == "$source" ]]; then
        echo "Already linked: $dest"
        return
    fi
    if [[ -e "$dest" || -L "$dest" ]]; then
        if [[ -L "$dest" || ! -f "$dest" ]] || ! cmp -s "$source" "$dest"; then
            echo "Glance publisher not linked; a different file or link exists at $dest" >&2
            return
        fi
    fi
    if [[ -n "$dry_run" ]]; then
        echo "Would link: $dest -> $source"
    else
        mkdir -p "$directory"
        if [[ -f "$dest" ]]; then rm "$dest"; fi
        ln -s "$source" "$dest"
        echo "Linked: $dest -> $source"
    fi
}

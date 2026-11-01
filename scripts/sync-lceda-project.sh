#!/usr/bin/env bash
# Copy an EasyEDA Pro folder project (.eprj3) from the LCEDA project store into
# this repo. Run after saving in LCEDA Pro, then review and commit the diff.
#
#   scripts/sync-lceda-project.sh 室内天气站
#
# The copy under hardware/<name>/ is a snapshot; the LCEDA project store stays
# the working copy. Set LCEDA_PROJECTS to override the store search path.
set -euo pipefail

name="${1:?usage: $0 <project-name>}"
repo="$(git rev-parse --show-toplevel)"
dst="$repo/hardware/$name"

src=""
for d in "${LCEDA_PROJECTS:-}" "$HOME/文档/LCEDA-Pro/projects" "$HOME/Dev/LCEDA-Pro/projects"; do
    if [[ -n "$d" && -f "$d/$name/$name.eprj3" ]]; then
        src="$d/$name"
        break
    fi
done
if [[ -z "$src" ]]; then
    echo "project not found: $name (looked in LCEDA_PROJECTS, ~/文档/LCEDA-Pro/projects, ~/Dev/LCEDA-Pro/projects)" >&2
    exit 1
fi

mkdir -p "$(dirname "$dst")"
rsync -a --delete "$src/" "$dst/"
echo "synced: $src -> $dst"
git -C "$repo" status --short -- "hardware/$name"

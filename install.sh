#!/usr/bin/env bash
#
# Install this Hammerspoon config onto the current machine by symlinking
# the tracked files into ~/.hammerspoon.
#
# - Symlinks (not copies) so `git pull` in this repo updates the live config.
# - Never touches ~/.hammerspoon/data (your personal, machine-local usage data).
# - Backs up any existing real files/dirs it would replace.
#
# Usage:
#   ./install.sh
#
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HS_DIR="$HOME/.hammerspoon"
STAMP="$(date +%Y%m%d-%H%M%S)"

# Build before touching the live installation. Uses Apple's local Swift compiler.
bash "$REPO_DIR/config/ui/native/build.sh"

# Top-level entries in this repo to link into ~/.hammerspoon.
ITEMS=("init.lua" "config")

mkdir -p "$HS_DIR"

for item in "${ITEMS[@]}"; do
  src="$REPO_DIR/$item"
  dst="$HS_DIR/$item"

  if [ ! -e "$src" ]; then
    echo "skip: $item (not found in repo)"
    continue
  fi

  # If the destination is already the correct symlink, leave it alone.
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    echo "ok:   $item already linked"
    continue
  fi

  # Back up an existing real file/dir (or a stale symlink) before replacing it.
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    backup="$dst.backup-$STAMP"
    echo "back: $dst -> $backup"
    mv "$dst" "$backup"
  fi

  ln -s "$src" "$dst"
  echo "link: $item -> $src"
done

echo
echo "Done. Reload Hammerspoon (menu bar -> Reload Config, or Hyper+R)."

#!/bin/bash
set -euo pipefail
SOURCE_DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$SOURCE_DIR/bin"
BUILD_OUTPUT="$(mktemp "$SOURCE_DIR/bin/.time-form.XXXXXX")"
trap 'rm -f "$BUILD_OUTPUT"' EXIT
xcrun swiftc -O -framework AppKit -module-cache-path "${TMPDIR:-/tmp}/atelier-swift-module-cache" \
  "$SOURCE_DIR/TimeForm.swift" -o "$BUILD_OUTPUT"
chmod +x "$BUILD_OUTPUT"
mv "$BUILD_OUTPUT" "$SOURCE_DIR/bin/time-form"
echo "Built $SOURCE_DIR/bin/time-form"

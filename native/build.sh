#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_BIN="$ROOT_DIR/assets/iphone-apps-helper"

mkdir -p "$ROOT_DIR/assets"

CLANG_MODULE_CACHE_PATH=/tmp/swift-module-cache swiftc -O \
  -module-cache-path /tmp/swift-module-cache \
  -framework AppKit \
  -framework ApplicationServices \
  -framework CoreGraphics \
  -framework Foundation \
  "$SCRIPT_DIR/iphone-apps-helper.swift" \
  -o "$OUT_BIN"

chmod +x "$OUT_BIN"
echo "Built $OUT_BIN"

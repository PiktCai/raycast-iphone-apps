#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

# Load the same Swift functions as the executable without running its CLI.
sed '/^\/\/ MARK: - CLI Entrypoint/,$d' "$SCRIPT_DIR/../iphone-apps-helper.swift" > "$TEST_DIR/main.swift"
cat "$SCRIPT_DIR/app-names.swift" >> "$TEST_DIR/main.swift"
swift -module-cache-path /tmp/swift-module-cache "$TEST_DIR/main.swift"

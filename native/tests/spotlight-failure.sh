#!/usr/bin/env bash
# Interactive macOS integration test. Run explicitly on an idle desktop.
set -euo pipefail
cd "$(dirname "$0")/../.."
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
sed '/^\/\/ MARK: - CLI Entrypoint/,$d' native/iphone-apps-helper.swift > "$test_dir/main.swift"
cat >> "$test_dir/main.swift" <<'SWIFT'
guard AXIsProcessTrusted(), spotlightPanel() == nil else {
    fatalError("Start with Accessibility access and Spotlight closed")
}
let result = launchViaSpotlight(primaryName: UUID().uuidString, altNames: [], delayMs: 150)
guard result == 1, spotlightPanel() == nil else {
    fputs("Expected a failed lookup with Spotlight closed\n", stderr)
    exit(1)
}
SWIFT
swift -module-cache-path /tmp/swift-module-cache "$test_dir/main.swift"

#!/bin/bash
# F5, silently, with the real microphone. Needs an idle microphone; switches it off for a few seconds at a time.
# test/mute.sh pair: two apps that share the key. test/mute.sh update: replaced while muted. Both can run beside the real one.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
swiftc -swift-version 5 src/Mute.swift src/Mic.swift test/mute/main.swift -o "$dir/f5check"
"$dir/f5check" "$@"

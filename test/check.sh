#!/bin/bash
# The lock behind `check "…"`: what it lets through and what it doesn't, tried for real in a made-up home folder. Silent, no permissions needed.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
swiftc -swift-version 5 src/{Rules,Words,Voices,Sounds,Diary,Brain,Gate,Check,Desktop}.swift test/FakeVoice.swift test/check/main.swift -o "$out/check"
swiftc -O helper/ps.swift -o "$out/ps"
"$out/check"

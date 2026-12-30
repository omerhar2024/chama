#!/bin/bash
# The whole app with a pretend room, Mac and Claude: how it asks for your yes, and how fast a "no" stops it. Silent, about six minutes.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"; home="$out/chama-app-test"; mkdir -p "$home/Library/Application Support"
swiftc -swift-version 5 src/{main,Rules,Words,Voices,Sounds,Diary,Brain,Gate,Ears,Floor,Bar}.swift test/FakeDesktop.swift test/Talker.swift test/app/*.swift -o "$out/app"
CFFIXED_USER_HOME="$home" "$out/app"

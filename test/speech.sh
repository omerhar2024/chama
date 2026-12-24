#!/bin/bash
# Checks an answer of three points against noise, an "OK", a real question and "stop". Silent. Build the app first (build.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
work="${CHAMA_BUILD_DIR:-$HOME/Library/Caches/chama-build}"; b="$work/release"; out="$(mktemp -d)"
maps=(); while IFS= read -r f; do maps+=(-Xcc "-fmodule-map-file=$f" -Xcc "-I$(dirname "$f")"); done < <(find "$work/checkouts/FluidAudio/Sources" -name module.modulemap)
find -L "$b" -name '*.o' ! -path '*/Chama.build/*' ! -path '*Tests*' | sed 's/.*/"&"/' > "$out/objects"
lib=$(find "$work/artifacts" -path '*macos*' -name '*.a' | head -1)
swiftc -O -swift-version 5 -I "$b/Modules" "${maps[@]}" src/{Rules,Voice,Voices,Sounds,Caramel,Mic,Floor}.swift test/speech/main.swift @"$out/objects" "$lib" -lc++ -o "$out/speech"
"$out/speech"

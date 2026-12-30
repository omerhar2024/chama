#!/bin/bash
# Checks whose words reach Claude while the news is on, and how soon and how complete they are there. Silent. Build the app first (build.sh); it needs the voice model.
set -euo pipefail
cd "$(dirname "$0")/.."
work="${CHAMA_BUILD_DIR:-$HOME/Library/Caches/chama-build}"; b="$work/release"; out="$(mktemp -d)"
maps=(); while IFS= read -r f; do maps+=(-Xcc "-fmodule-map-file=$f" -Xcc "-I$(dirname "$f")"); done < <(find "$work/checkouts/FluidAudio/Sources" -name module.modulemap)
find -L "$b" -name '*.o' ! -path '*/Chama.build/*' ! -path '*Tests*' | sed 's/.*/"&"/' > "$out/objects"
lib=$(find "$work/artifacts" -path '*macos*' -name '*.a' | head -1)
swiftc -O -swift-version 5 -I "$b/Modules" "${maps[@]}" src/{Rules,Words,Voices,Sounds,Diary,Gate,Owner,Second,Ears}.swift test/ears/main.swift @"$out/objects" "$lib" -lc++ -o "$out/ears"
"$out/ears"

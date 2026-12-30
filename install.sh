#!/bin/bash
# Installs Chama in your own Applications folder, so Spotlight and other apps find it by name. Updates it the same way.
# Builds first: only a version that builds takes the place of the one you have.
# There is no signing key, so macOS sees every new build as a new app: it asks for the permissions again.
set -euo pipefail
cd "$(dirname "$0")"
app="$HOME/Applications/Chama.app"
work="${CHAMA_BUILD_DIR:-$HOME/Library/Caches/chama-build}"
# An app of the same name that wasn't built from here stays untouched.
if [ -d "$app" ] && [ "$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null)" != local.chama.mac ]; then
  echo "There is already another app called Chama in $HOME/Applications. Nothing was changed. Rename or move that one first."; exit 1
fi
swift build -c release --scratch-path "$work" || { echo "It doesn't build, so nothing was changed."; exit 1; }
./build.sh
codesign --verify --strict Chama.app
pkill -x Chama && sleep 1 || true
mkdir -p "$HOME/Applications"
if [ -d "$app" ]; then
  # The version before stays in "previous", to go back to; without ".app", so nothing opens it by mistake.
  rm -rf previous && mkdir previous && mv "$app" previous/Chama-before
  tccutil reset All local.chama.mac >/dev/null 2>&1 || true  # clears the old build's switches, which no longer count
fi
mv Chama.app "$app"
open "$app"
echo "Chama is in $app and open. Now switch on the permissions macOS asks for."
[ -d "$HOME/Library/Application Support/FluidAudio/Models/parakeet-ultra-coreml" ] || echo "It hears better with a second listener (632 MB): ./tools/listener.sh"

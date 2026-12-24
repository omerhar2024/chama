#!/bin/bash
# The natural voice: Caramel-2 by Cloudy (Apache License 2.0), 2.4 GB from Hugging Face, plus 0.3 GB of Python parts.
# Always the same version, and every file is checked. Run it again if a download stops: it goes on where it was.
set -euo pipefail
home="${CARAMEL_DIR:-$HOME/Library/Application Support/Chama/caramel}"
from="https://huggingface.co/naklecha/caramel-2/resolve/c9d3330b16626cbbf49339387c67386326aed792"
python=/opt/homebrew/opt/python@3.12/bin/python3.12  # tools/caramel.sb lets only this one run
[ -x "$python" ] || { echo "First install Python 3.12: brew install python@3.12   (Homebrew: https://brew.sh)"; exit 1; }
mkdir -p "$home/weights"
get() {  # file, where to, checksum
    local to="$home/$2"
    if [ -f "$to" ] && [ "$(shasum -a 256 < "$to" | cut -d' ' -f1)" = "$3" ]; then echo "$1: there already"; return; fi
    echo "$1: downloading"; curl -fL --progress-bar -C - -o "$to.part" "$from/$1"
    [ "$(shasum -a 256 < "$to.part" | cut -d' ' -f1)" = "$3" ] || { rm -f "$to.part"; echo "$1 is not the file it was meant to be, so I threw it away. Run this again."; exit 1; }
    mv "$to.part" "$to"
}
get LICENSE LICENSE cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30
get NOTICE NOTICE fbcaaf333db910e44f017df16ef68cc35e75f0e822a4a09b4f06dd9e67404ce1
get caramel.py caramel.py d9950fcaf615df64dcf381fb87fc3a3ec9d662c6e0141121a87ee43009bae47b
get config.json weights/config.json 8e1d5c0363d9cc824d7ac4030c7e67234c4a518566d9ad15b9275b634d2b937e
get tokenizer.json weights/tokenizer.json f8984687e4a92a3503d521396d454b7d68e9fdaab2a0288eb3536c7c1aa4bc20
get voices.safetensors weights/voices.safetensors d7d9b56e15e1a2be6a4200cfae415a86f3c91ef6122a85a1a35ff747dd6f76f1
get vocoder.safetensors weights/vocoder.safetensors ca9f684d651c06ce388a091300afac81675102c10a11b39f4454adc721fe1e73
[ -x "$home/venv/bin/python" ] || "$python" -m venv "$home/venv"
"$home/venv/bin/python" -m pip install --quiet --disable-pip-version-check mlx==0.32.5 numpy==2.2.6 tokenizers==0.22.2
get model.safetensors weights/model.safetensors 8b450164f911c252e4bf3c6814acc4baf7c1c77d9c991fa0c129da07a87ff08a  # last: Chama uses the voice once this is there
echo "The voice is ready. Restart Chama to hear it."

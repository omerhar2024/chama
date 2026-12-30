#!/bin/bash
# The better listener: Parakeet Ultra by NVIDIA and Moondream (CC BY 4.0), in the Core ML form by Fluid Inference. 632 MB from Hugging Face.
# Always the same version, and every file is checked. Run it again if a download stops: it goes on where it was.
set -euo pipefail
home="${LISTENER_DIR:-$HOME/Library/Application Support/FluidAudio/Models/parakeet-ultra-coreml}"
from="${LISTENER_FROM:-https://huggingface.co/FluidInference/parakeet-ultra-coreml/resolve/95eaa59a39d4394f047a4dc5cce480388a60d1b6}"
new="$home.part"
files() { cat <<'F'
fe92b6cfaa012abd5248c0bc877832f19807015abffc60d87b8ccc8ccb48b3b5 Decoder.mlmodelc/analytics/coremldata.bin
3b06e66768f0df7e21795f50e2b29300e33eeb1a2579dc42c695279c2d308497 Decoder.mlmodelc/coremldata.bin
956f600207f88396017ca5c96cfa3acd5bfee60835a5b44b762e033a8fb28955 Decoder.mlmodelc/model.mil
02a0d219f281b9665bc10c8768649403b2eebbbf4b44c627041d948e0de11bb4 Decoder.mlmodelc/weights/weight.bin
d87101d824d6723cf95304da33755c3c60e762663b9ef2b0c4bd0aa166a09a0d Encoder.mlmodelc/analytics/coremldata.bin
397a84a4062f563cbc5f56077c674f09a61d85be5090f61d2f1932afb92ac0fe Encoder.mlmodelc/coremldata.bin
f5d601568a4171d99a314c0fe3f6bc67715da2623732a3fb566e050ea83e5848 Encoder.mlmodelc/model.mil
315ba01f33cadbf601d43ac7f5c86208b7aa75fdaa34705c9869d5abe3521c9b Encoder.mlmodelc/weights/weight.bin
68d38ca646aebafa7a9329e2efda50f5767c49e89fdb5f77f212072bb66f97c4 JointDecisionv3.mlmodelc/analytics/coremldata.bin
5e3af5a4ce686f6c237cadbd9284e10d333bc0e1546633cd0e430e6194044bc4 JointDecisionv3.mlmodelc/coremldata.bin
791b3c3cf3eb2079c84623fc880f6bba008d1366e5f8b03e9a8ed8bd4d7194a0 JointDecisionv3.mlmodelc/model.mil
3f310b85b82341c53ec383025ab094a4e462ee1c592e1ad7c6bfe39cff66ca25 JointDecisionv3.mlmodelc/weights/weight.bin
c9beeb989c8d66f8be11df59bc6df277ec76cee404f6865b46243835ef562f6d Preprocessor.mlmodelc/analytics/coremldata.bin
dbde3f2300842c1fd51ef3ff948a0bcffe65ffd2dca10707f2509f32c1d65b1d Preprocessor.mlmodelc/coremldata.bin
2a98699e22d279dd37fa1d238aeb1c6db1df0d6fad687775324157689d8f3acf Preprocessor.mlmodelc/metadata.json
4b8518a956450fec57f06c2a21bdffc26973f7f1fa6842fb38fe917f896b6b93 Preprocessor.mlmodelc/model.mil
129b76e3aeafa8afa3ea76d995b964b145fe83700d579f6ff42c4c38fa0968ea Preprocessor.mlmodelc/weights/weight.bin
9e9e26b6da628a0dc34b9c55f2029e486fc02304ccd7f83825333572ae11c158 README.md
965c69bf500c7be18958df6438dc1ba897721690ae412937ca7c91e28cec1870 config.json
7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735 parakeet_v3_vocab.json
7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735 parakeet_vocab.json
F
}
good() { [ -f "$1" ] && [ "$(shasum -a 256 < "$1" | cut -d' ' -f1)" = "$2" ]; }
all() { while read -r sum f; do good "$1/$f" "$sum" || return 1; done < <(files); }
if all "$home"; then echo "The better listener is there already."; exit 0; fi
while read -r sum f; do
    good "$new/$f" "$sum" && continue
    mkdir -p "$(dirname "$new/$f")"
    echo "$f: downloading"; curl -fL --progress-bar -C - -o "$new/$f" "$from/$f"
    good "$new/$f" "$sum" || { rm -f "$new/$f"; echo "$f is not the file it was meant to be, so I threw it away. Run this again."; exit 1; }
done < <(files)
rm -rf "$home" && mv "$new" "$home"  # Chama uses it once this is there
echo "The better listener is there. Restart Chama to use it. The first start after that takes about half a minute longer."

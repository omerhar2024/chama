"""Speaks for Chama. In, one line each: {"id": 7, "voice": "caramel-2-male", "text": "..."}, or {"stop": 7} to drop
everything up to 7. Out: id, number of bytes, sound (48 kHz, 16 bit, mono); no bytes means the end of that id. Id 0: ready."""
import json, os, queue, struct, sys, threading, types

# caramel.py wants these only to polish finished recordings, which live speech doesn't do.
for name in ("scipy", "soundfile", "pyloudnorm"):
    sys.modules[name] = types.ModuleType(name)
sys.modules["scipy"].ndimage = sys.modules["scipy"].signal = None
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
out = os.fdopen(os.dup(1), "wb")
os.dup2(2, 1)  # nothing else gets in between the sound

import mlx.core as mx
import numpy as np
import caramel

lines, stopped = queue.Queue(), 0


def listen():
    global stopped
    for line in sys.stdin:
        d = json.loads(line)
        if "stop" in d:
            stopped = max(stopped, d["stop"])
        else:
            lines.put(d)
    os._exit(0)  # Chama is gone


def send(i, sound=b""):
    out.write(struct.pack("<II", i, len(sound)) + sound)
    out.flush()


engine = caramel.CaramelEngine()


def speak(text, voice):
    """The sound that was chosen by ear: take 697, 16 steps, normal, whole answers.
    It is engine.stream with the 16 steps of its best recordings instead of 7: more human, and still twice as fast as it plays."""
    state, pending, need = {}, [], 1  # the first piece at once, then in twos
    for patch in engine._patches(text, voice, 697, 16, "normal", "cosine125_180"):
        pending.append(patch)
        if len(pending) == need:
            need = 2
            yield engine.vocoder.decode(mx.concatenate(pending, axis=1), state)
            pending.clear()
    if pending:
        yield engine.vocoder.decode(pending[0], state)


for v in caramel.VOICES:
    for t in ("Ready.", "The first sentence takes longer, so this one is said to nobody, before you say anything at all to me today."):
        for _ in speak(t, v):
            pass
threading.Thread(target=listen, daemon=True).start()
send(0)
while True:
    d = lines.get()
    try:
        begun = False
        for a in speak(d["text"], d["voice"]) if d["id"] > stopped else ():
            if d["id"] <= stopped:
                break
            if not begun:  # up to 0.28 s of silence comes first: skip it
                loud = np.flatnonzero(np.abs(a) > 0.02)
                if not len(loud):
                    continue
                a, begun = a[max(0, loud[0] - 1440):], True
            send(d["id"], (np.clip(a, -1, 1) * 32767).astype("<i2").tobytes())
    except Exception as e:
        print("caramel:", e, file=sys.stderr)
    send(d["id"])

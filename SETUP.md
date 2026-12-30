# Setup, step by step

For Claude Code, setting this up for someone who may not be technical. People can follow it too.

**Rules.** One step at a time, in plain words. Say what a download is and how big it is, and wait for a yes. Never ask for or type a password, code or key. Never click a macOS permission for them, and never use `sudo`, `tccutil`, `spctl` or `xattr` to get around one. If a check fails, stop and solve it before the next step.

## 1. Check the Mac (changes nothing)

```bash
uname -m; sw_vers -productVersion; df -h ~ | tail -1; swift --version 2>/dev/null | head -1; sysctl -n hw.memsize
```
```bash
claude --version; ls /opt/homebrew/bin/python3.12 2>/dev/null
```

- `arm64` is required. `x86_64` is an Intel Mac: stop and say it won't work.
- macOS 15.6 or newer, Claude Code 2.1.354 or newer (`claude update`).
- Chama looks for `claude` in `/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin` and `~/.claude/local`. If it is only inside the desktop app, install the command line version: `curl -fsSL https://claude.ai/install.sh | bash`. Then let them run `claude` once in Terminal and sign in.

Then tell them in one message what is missing, with sizes:

| Part | Size | Needed for |
|---|---|---|
| Apple's command line tools (Swift 6.2 or newer) | about 2 GB | building |
| Build files (`~/Library/Caches/chama-build`) | about 1.1 GB | building |
| The better listener, Parakeet Ultra | 632 MB | recommended: whole sentences and names come out right more often |
| Its voice, Kokoro ("Heart") | 1.3 GB | speaking; downloads itself at the first start |
| Second voice, Caramel-2 | 2.4 GB + 0.3 GB | only if they want it; needs Homebrew, Python 3.12 and more than 8 GB of memory |

## 2. Apple's tools

Only if `swift --version` shows nothing or less than 6.2: `xcode-select --install`, or Software Update for a newer one. A window opens; they click Install.

## 3. Listener and voice

Recommended, after a yes to 632 MB:

```bash
./tools/listener.sh
```

It fetches the better listener and checks every file. If the download stops, run it again. Without it Chama hears with Apple's speech recognition alone, and everything else works the same. They can also do this later and then restart Chama.

Its voice needs nothing: Chama downloads Kokoro (1.3 GB) at its first start. Tell them that now, and get their yes.

Only if they ask for Caramel-2 as well, after a yes to 2.7 GB:

```bash
./tools/voice.sh
```

It says so if Python 3.12 is missing: `brew install python@3.12`, after a yes. If Homebrew is missing, send them to https://brew.sh: its installer asks for their Mac password, so they run it themselves. Once Caramel-2 is there, Chama uses it until they say "use Heart".

## 4. Build, install and open

```bash
./install.sh
```

It builds Chama, puts it in `~/Applications` and opens it. The first build takes three to twelve minutes on a fast Mac, depending on your internet, longer on others. The first start then fetches the voice and needs about a minute more to get it ready.

## 5. Permissions

Go through the table in README.md one by one. They click, you wait. The text at the bottom of the screen names what is still missing. After Screen Recording, Chama has to be quit from the menu bar and opened again.

Nothing in this setup asks for their Mac password; only System Settings may want it, or Touch ID, when they flip a switch there. If a password box appears anywhere else, stop, press Deny, and find out what asked.

It runs when this shows a `started` line of today:

```bash
grep '"kind":"started"' ~/Library/Application\ Support/Chama/diary/$(date +%F).jsonl | tail -1
```

Read nothing else in the diary without asking: it is private.

## 6. First test

Do "Your first test" in README.md together. Ask after each step what they saw and heard. End with what worked and what didn't.

# Chama

[![Watch the Chama film, 66 seconds with sound](images/film.jpg)](https://github.com/omerhar2024/chama/releases/latest/download/chama-film.mp4)

*The Chama film, 66 seconds, sound on ([download it](https://github.com/omerhar2024/chama/releases/latest/download/chama-film.mp4)). It is a staged film, not a screen recording, and both voices are made by a computer. The real Chama asks before it deletes files, not after.*

**Already have a Claude Code subscription? Connect it to Chama and start talking to your Mac.**

[What you get](#what-you-get-out-of-it) · [What you need](#what-you-need) · [Download](#download-and-set-it-up) · [First test](#your-first-test) · [Problems](#common-problems)

Chama is a voice assistant that operates your Mac for you. You say what you want; it opens the apps, clicks, types, reads the screen and tells you when it is done. The thinking is done by Claude Opus 5.6, through the Claude Code you already have on your Mac. No API key, no new account, no second subscription.

The name is Portuguese for *flame*. Say "SHA-ma".

## It works with you, not just for you

- **It remembers.** Chama keeps a diary of what you asked, what it did and how it ended. Ask "what did I say about the website yesterday?" and it looks it up. The diary is a file on your own Mac, and it stays until you delete it.
- **It thinks along before it starts.** Say "I'm thinking about a little website for the bakery" and it doesn't run off. It tells you what it thinks, proposes a first step and asks. You change it, add to it, or say "yes", and only then it begins.
- **It answers out loud,** in a natural voice that is made on your Mac. It keeps answers short, and starts to speak while the rest is still being written. Talk over it and it stops and listens, answers you, and then tells you the part you missed. An "OK" or a cough doesn't cut it off. If it says a name wrong, tell it how it sounds and it remembers.

## What you get out of it

You hop from one screen to the next without typing a word or touching the mouse. You just talk:

> - "Open my mail. What does the last one want from me?"
> - "Write back that Thursday works, and send it."
> - "Now go to Claude and start a new session: check my site for broken links."
> - "How far is it?"

- **Your hands are free.** Lean back, hold a coffee. One double tap on a key starts it, and then it keeps listening until you say stop.
- **Whole jobs, not single clicks.** Give it the goal; it goes through the screens itself and says when it's finished.
- **You can talk while it works.** Ask how far it is, or change your mind.
- **Simple things happen at once.** "Scroll down", "next tab", "volume up", "pause": these run on your Mac without asking Claude.
- **It works with the apps you already use.** Nothing has to be connected first.
- **It asks when it matters.** Before it installs something, runs a command, changes a setting, deletes files or makes a payment you didn't mention, it asks you. The ordinary steps of your request it just does. One yes covers the whole plan you agreed to; deleting files, paying, downloads and commands keep their own question.
- **It's yours.** Open source, on your Mac, and you can change it by asking Claude Code.

## The icon shows what it is doing

A small glowing drop floats at the bottom of your screen. It changes color by itself, so one glance is enough:

![The icon in its six colors: blue, violet, coral, gold, dark grey and red](images/icon-colors.png)

| Color | Meaning | How you get there |
|---|---|---|
| Blue | It hears you; your voice moves it | Double-tap right Shift |
| Violet, turning | It is thinking or working | Ask for something |
| Coral waves | It is talking | It answers |
| Gold with a ring | It needs your yes or no | It asks a question |
| Dark grey | Muted: it ignores you | Say "mute"; "I'm back" ends it |
| Red, crossed-out microphone | The microphone is off for every app | Press F5; F5 again ends it |

You don't pick a color; the colors are the signal. Want other ones? Ask Claude Code: see [IMPROVING.md](IMPROVING.md).

## Credits

Chama began with [OpenUltron](https://github.com/codeWithNitish01/OpenUltron) by Nitish and its contributors, which builds on [OpenJarvis](https://github.com/open-jarvis/OpenJarvis) from Stanford. The part that reads the screen and clicks is ported from OpenUltron's Mac test branch; the rest was rewritten or added, with Claude Code. All of it is under the Apache License 2.0: see [LICENSE](LICENSE) and [NOTICE](NOTICE). This project is not affiliated with or endorsed by OpenUltron, Stanford or Anthropic.

> **Early version.** So far it has run on one Mac: Apple Silicon, macOS 27. It clicks and types for you, so begin with small, harmless requests.

## What you need

| You need | Details |
|---|---|
| A Mac with Apple Silicon | M1 or newer. Intel Macs won't do |
| macOS 15.6 or newer | The app runs from 15.0, but Apple's build tools it needs (Swift 6.2) ask for [15.6](https://developer.apple.com/support/xcode/) |
| A Claude plan with Claude Code | Pro ([$20 a month, or $17 paid yearly](https://claude.com/pricing)), Max, Ultra, Team or Enterprise, or an Anthropic Console account. The free plan [doesn't include Claude Code](https://code.claude.com/docs/en/setup) |
| Claude Code, signed in | Version 2.1.354 or newer for the models below. `claude update` gets the newest |
| Apple's command line tools | Free, about 2 GB. The setup asks macOS to install them |
| Free disk space | About 6 GB; about 10 GB if you add the second voice |
| Internet | For Claude. Your voice itself is handled on your Mac |

**Which Claude model?** Claude Opus 5.6 is recommended, and it is the default. Claude Sonnet 5.6 works too. On 2026-12-24 both passed the same 29 groups of checks (814 checks) on a pretend Mac. We then repeated the trickier groups five times each: Opus passed every time. Sonnet often left an unusual name for the voice to guess, and sometimes lost its place when it was interrupted. Expect a slip now and then; if Chama says it doesn't know something you told it, say "look it up". Everyday use so far was on Opus. Switch any time by saying "use Sonnet" or "use Opus".

**No local language model is needed.** Claude does all the thinking. Only hearing and speaking happen with models on your Mac.

**What it costs.** Chama is free. It uses your Claude plan, and every request takes a bit of that plan's limits. If you talk to it all day, keep an eye on your usage; smaller plans run out sooner.

**How your plan is used.** Chama starts the Claude Code you installed and signed in to yourself. It never sees or asks for your Claude login.

## The speech and voice models

| What | Exact name | Size | Where it comes from | How you get it |
|---|---|---|---|---|
| Hearing you | Apple's own speech recognition, English (US), on the Mac only | Part of macOS | Apple | Nothing to download from us. Not tested yet on a brand-new Mac: if it hears nothing there, try switching on Dictation in System Settings, Keyboard |
| Its voice (recommended) | **Kokoro-82M**, voice `af_heart` ("Heart"), and eight others such as `bm_george` | 1.3 GB | [FluidInference/kokoro-82m-coreml](https://huggingface.co/FluidInference/kokoro-82m-coreml) on Hugging Face | By itself, at the first start |
| Second voice, if you like | **Caramel-2**, voices `caramel-2-female` and `caramel-2-male` | 2.4 GB, plus 0.3 GB of Python parts | [naklecha/caramel-2](https://huggingface.co/naklecha/caramel-2) on Hugging Face | `./tools/voice.sh` |

Start with Heart: nothing to install, and the voice we ended up with after trying both. Caramel-2 is worth a listen if you have memory to spare; its makers measured up to 5.3 GB while it speaks. Change voices by asking: "use the British man", "use Heart", "talk a bit slower". Both are free under the Apache License 2.0. Chama speaks and understands English only.

## What to expect

- **Setting up:** a few downloads (about 4.5 GB in all if you start from nothing) and a build of three to twelve minutes on a fast Mac, depending on your internet. Then you switch on four permissions yourself.
- **The first start** is slow: it fetches its voice (1.3 GB) and needs about a minute to get it ready. After that it is there right away.
- **Speed:** in everyday use on Opus, a plain answer typically starts about two seconds after your last word (32 answers on 2026-12-24). Some take clearly longer. A harmless step, like opening an app or scrolling, can start while you are still finishing your sentence, but so far that was rare: about 2 in 100 steps. Long jobs take minutes, and it tells you so.
- **Mistakes happen.** It can mishear a name or miss a button. Esc twice stops it at once.
- **You start it with a key,** not by calling its name: double-tap right Shift.

## Download and set it up

### The easy way: let Claude Code do it

1. Install Claude Code and sign in: [quickstart](https://code.claude.com/docs/en/quickstart). The desktop app works too.
2. Open Claude Code and paste this:

```text
Set up Chama on this Mac for me. I'm not technical, so do the work yourself and explain each step in one plain sentence.

1. Get https://github.com/omerhar2024/chama into a folder called Chama in my home folder. If git isn't there, macOS will offer to install its command line tools: tell me what to click and wait for me.
2. Read README.md and SETUP.md in that folder and follow SETUP.md from top to bottom.
3. Before you download or install anything, tell me what it is and how big it is, and wait for my yes.
4. Never ask me for a password, a code or a key, and never click a macOS permission for me: tell me which switch it is and why, then wait.
5. If something fails, find out why and fix it. Don't switch off any protection to get past it.
6. At the end, walk me through the first test in README.md and tell me what worked and what didn't.
```

Most of the time goes into downloads, so it depends on your internet.

**Rather download it yourself?** On the GitHub page click the green **Code** button, then **Download ZIP**, and double-click the file. Open that folder in Claude Code and paste the text above; it will use the folder you have.

### By hand

```bash
xcode-select --install
```
```bash
git clone https://github.com/omerhar2024/chama ~/Chama && cd ~/Chama
```
```bash
./install.sh
```

The app is built on your Mac, put in the Applications folder of your own account, and signed without a key, so nothing asks for your password. The price: when you build a new version, macOS asks for the permissions again. The voice downloads itself at the first start. For Caramel-2 as well: `brew install python@3.12` (needs [Homebrew](https://brew.sh)), then `./tools/voice.sh`.

## Permissions

macOS asks for these. You switch them on yourself, in System Settings, Privacy & Security.

| Permission | Why | Without it |
|---|---|---|
| Microphone | To hear you, after a double tap on right Shift | It doesn't start |
| Speech Recognition | To turn your voice into text, on your Mac | It doesn't start |
| Accessibility | To read the window in front, click and type, and to notice the right Shift key | It doesn't start |
| Screen Recording | To take a picture of the window in front when words aren't enough | Everything else works; it can't look at photos or at apps that don't describe their buttons |

After Screen Recording, quit Chama from the menu bar and open it again.

## Your first test

1. Double-tap the **right Shift** key. The drop appears at the bottom of the screen, in blue, and a sound plays.
2. Say: "Open Calculator and add 12 and 30." It opens Calculator, types, and answers.
3. Say: "What's on my screen?"
4. Say: "Open Notes and write a shopping list with milk and bread." Watch it type.
5. Say: "I'm thinking about a birthday party for my sister." It should think along and ask, not start. Say "No, not now."
6. Say: "What did I ask you to do in Calculator?" It remembers.
7. Say: "Stop listening." The drop disappears.

If all seven work, you're set.

## Every day

- **Stop it at once:** press Esc twice. To cut off only its voice, tap right Shift once or say "stop". Just talking works too; then it comes back to what you didn't hear.
- **F5** switches the microphone off for every app on your Mac, and on again. While Chama runs, F5 belongs to it. If another program had F5 first, Chama says so and takes it as soon as it is free; until then, right-click its icon and choose Microphone off.
- **Its log:** say "open the log", or right-click the icon in the menu bar and choose Open my log. It reads like a chat: what it heard, said and did, and how it took your answers.
- "Be quiet" ends only what it is saying; a job goes on. "Mute" makes it ignore you until you say "I'm back". "Listen first" makes it wait until you say "go".
- Opening an app, going to a chat, scrolling and looking sometimes start in a short pause while you talk. Everything else waits until you have finished talking.
- A new idea is talked over first. It ends with a question, and starts when you say "yes" or "go".
- These work at once, without Claude: "scroll down", "a bit more", "to the top", "go back", "refresh", "new tab", "next tab", "close this tab", "bring the tab back", "volume up", "sound off", "pause", "play", "next song", "open Mail", and "go to…" with the full name of a chat in the list in front.
- "Remember that…" keeps a fact for good. "Forget…" drops it.
- Your request is the permission for the ordinary steps in it, sending a message included. It asks you first before running commands, changing settings, installing, deleting files, and before payments or account access you didn't mention. Say "careful" or "ask me first" and it asks about more.
- It stays out of password managers and macOS's own permission windows, and never types into a password or key box.
- To start it with your Mac, add it under System Settings, General, Login Items.

## How it differs from Skydive and Opensky

Two well-known tools do something similar: [Skydive](https://openai.com/index/meet-skydive/) from OpenAI and the open-source [Opensky](https://github.com/saadkamal/opensky). We compared them on 2026-12-24 from their own pages and, for Opensky, its code. We did not run them side by side, and all three change quickly.

| | Chama | OpenAI Skydive | Opensky |
|---|---|---|---|
| Runs on | Mac with Apple Silicon, macOS 15.6 or newer | [macOS 26 or newer, Windows 10 and 11](https://learn.chatgpt.com/docs/features/skydive) | [Mac, Windows and Linux](https://github.com/saadkamal/opensky#download) |
| Who does the thinking | Claude Opus 5.6 or Sonnet 5.6, through your own Claude Code | OpenAI's models in ChatGPT | You choose: your ChatGPT plan, a key from several companies, or a model on your computer |
| What you need | A Claude plan with Claude Code, from Pro | [ChatGPT Pro, or a Business Premium seat; Pro not in the EEA, UK and Switzerland](https://learn.chatgpt.com/docs/features/skydive) | Nothing for its built-in commands; otherwise one of the above |
| Works without internet | No, Claude does the thinking | No, your screen and voice go to OpenAI | **Yes**, on Mac and Windows after one 1.9 GB download |
| Talk or type to it | Talk | Both | Both |
| How it answers | Out loud, in a voice made on your Mac | On-screen text and drawings; its pages don't say if it also speaks | Text in its bar |
| Remembers earlier requests | A diary on your Mac that it can search, kept until you delete it | Has a memory you can reset; its pages don't say what it keeps | The conversation while it is connected; we found nothing kept after that, apart from workflows you save yourself |
| Talks a new idea through first | Yes: what it thinks, a first step, then it waits for your yes | Not described; it is made to start while you are still talking | We found nothing like it; its AI is told to answer or act immediately |
| Asks before risky steps | Yes: installs, commands, settings, deleting files, payments you didn't mention. A message you told it to send, it sends | Yes, also before sending a message | Yes, also before sending; you can let it ask before every click |
| Ready to install | No, you build it with Claude Code's help | **Yes** | **Yes**, signed, and it updates itself |
| Languages | English | Not described | The app in four, guides in 74 |
| Source code | Open, Apache 2.0 | We found none | Open, MIT |

**Take Opensky** if you want Windows or Linux, need it offline, prefer typing, or want something ready to install. **Take Skydive** if you already pay for ChatGPT Pro and want it to follow your screen live. **Take Chama** if you already have Claude Code, want to talk instead of type, and want a partner that remembers and thinks along.

## What goes to Claude, and what stays

**Goes to Anthropic, through your Claude Code,** with every request:

- the words you said, as text, and also half a sentence when you pause in the middle;
- the window in front: app, title, web address, the names and contents of its buttons and boxes, and the text it shows;
- a picture of that window, only when it is needed: for photos, layout, or apps that don't describe their buttons;
- names and facts you asked it to remember, how your last 25 requests ended, and what it looks up in its diary for you.

**Stays on your Mac:** the sound of your voice, the voice it speaks with, and the diary itself.

Passwords, keys, card numbers and codes are blanked out by pattern before anything is sent or written down. Patterns can miss things, so close windows with secrets in them before you ask for something. What Anthropic keeps and whether it may train on it depends on your account: see [data usage](https://code.claude.com/docs/en/data-usage) and [your privacy settings](https://claude.ai/settings/data-privacy-controls).

**The diary.** Chama writes down every request, step and answer, including text it types for you, in `~/Library/Application Support/Chama/diary`. It is kept until you delete it. The page you read it on, `Log.html`, lies next to it and holds the last seven days. Never put either in a public place or attach it to a bug report.

## Common problems

| What you see | What to do |
|---|---|
| "Switch on Chama in System Settings…" stays | Switch on what it names. Already on? Switch it off and on again, then restart Chama |
| Permissions are gone after an update | That is normal: macOS sees every new build as a new app. Update with `./install.sh`, then switch them on again |
| "I can't find Claude Code on this Mac" | Install Claude Code, then restart Chama |
| "Claude says: …" | Open Claude Code itself. If it asks you to sign in or says you reached a limit, that is the reason |
| "Speech recognition isn't working right now" | Try switching on Dictation in System Settings, Keyboard, with English (US). Not tested yet: tell us if it helps |
| Where is it? | In the Applications folder of your own account. Open it with Spotlight: press Command and Space, type "Chama". While it runs it has an icon in the menu bar, none in the Dock |
| It doesn't answer aloud | The voice is still loading. The first start takes as long as the 1.3 GB download, plus about a minute |
| It hears nothing | Is there a red crossed-out microphone? Press F5 |
| It hears a name wrong | Say "I said Zorbix, not sore bricks. Remember how that is written" |
| It says a name wrong | Say "You say Neza wrong, it's NEE-zah" |
| The build stops with an error | Paste the error into Claude Code, in this folder |

## Remove it

Quit it from the menu bar, then:

```bash
rm -rf ~/Applications/Chama.app ~/Chama ~/Library/Caches/chama-build ~/.cache/fluidaudio/Models/kokoro ~/.cache/fluidaudio/Models/kokoro-82m-coreml
```
```bash
rm -rf ~/Library/Application\ Support/Chama
```
```bash
defaults delete local.chama.mac; tccutil reset All local.chama.mac
```

The second line deletes the diary, everything it remembers and Caramel-2, for good. Claude Code, Homebrew and Apple's tools stay; other programs may use them.

## Make it better

Chama is meant to be changed, by you and Claude Code together. [IMPROVING.md](IMPROVING.md) shows how.

## License

Apache License 2.0. The voices, FluidAudio and Claude Code have their own terms: see [NOTICE](NOTICE).

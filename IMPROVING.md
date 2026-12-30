# Keep making it better

This is how Chama got good: use it, let Claude Code read back what went wrong, fix the cause, prove it, install, and look again a day later. You don't need to write code. You need to say what bothered you, and to say yes or no.

Open Claude Code in this folder. It reads [CLAUDE.md](CLAUDE.md) and knows the rules.

## The loop

**1. Use it for a day.** The diary writes down what it heard, did and said, and how long it took.

**2. Ask what went wrong.**

```text
Go through my Chama diary of the last days. Start with tools/day.py. Give me a short list in plain language, most important first: what went wrong, a real example, and the fix you suggest. Don't change anything yet.
```

**3. Choose, then let it build.**

```text
Build number 1 and 3 from your list. For each: find the real cause in the diary and the code, write a check in test/ that fails now, fix it, and show me that the check passes. Then run all checks. Use made-up names in the checks, never mine.
```

**4. Install and prove it.**

```text
Install it with install.sh. macOS then asks for the permissions again: tell me which switches, and wait. Then tell me two or three harmless things to say to Chama so we see the fix work for real, and read the result from the diary.
```

**5. Look back.**

```text
Add a line to tools/improvements.md: date, version, the problem, the change, and what to watch. Then check the lines of last week: did the numbers move?
```

## Good first projects

- Another language: `en-US` in `src/Ears.swift`, `.english` in `src/Second.swift` and `src/Words.swift`, and a voice that speaks it.
- How long it waits for you, and which listener it believes: `src/Rules.swift` (`pause`), `src/Ears.swift` and `src/Words.swift`. `tools/day.py` shows where the two listeners heard something different.
- Names it says wrong: the list at the top of `src/Sounds.swift`.
- When it asks and when it doesn't: `src/Rules.swift`. Checks for this are in `test/main.swift`, part `rules`.
- How it talks and thinks: the instructions at the top of `src/Brain.swift`.
- The look of the glowing drop: `src/Bar.swift`. Its six colors are the list `colors`, one row for each state. Ask for three looks side by side in a web page and pick one before anything is installed.
- Keeping it cheap: `tools/day.py` shows what each day used.

## What we learned

- Fix the cause, not the one sentence that failed. The diary usually shows the same cause in several places.
- "It should work" is not a result. Hear it, see it, or read it in the diary.
- Choose voices by ear and looks by eye before they are installed.
- Tests must be silent and must not type into real windows. The checks use a pretend Mac.
- One change at a time in `install.sh`; the version before stays in `previous/`.

## Share a fix

1. Copy the project on GitHub (Fork) and let Claude Code make a branch and a pull request.
2. Say what went wrong, what you changed and which check proves it.
3. Leave out your diary, names, screenshots and keys. Before you send it:

```text
Read every line of this pull request as a stranger would. Is there anything about me in it: names, projects, addresses, sentences I said, file paths with my user name? Replace it with something made up.
```

By sharing a fix you put it under the Apache License 2.0, like the rest.

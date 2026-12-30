#!/bin/bash
# Builds the checks once, then runs their independent parts side by side.
set -uo pipefail
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
swiftc -swift-version 5 src/Rules.swift src/Words.swift src/Voices.swift src/Sounds.swift src/Diary.swift src/Brain.swift src/Gate.swift test/*.swift -o "$dir/check" || exit 1
pids=()
model="${1:-sonnet}"  # or: test/run.sh opus
for part in rules calculator mail chat courier dustly longtask ideas plans plain points talk sounds instant company phone download settings facts names goingon keybox terminal sendnow sessions memory pauses trails pictures early whom asking no guess meanwhile fine self; do "$dir/check" "$model" $part > "$dir/$part.txt" 2>&1 & pids+=($!); sleep 0.7; done  # all in the same second, half of the Claudes can't read the login
bad=0
for p in "${pids[@]}"; do wait "$p" || bad=1; done
cat "$dir"/{rules,calculator,mail,chat,courier,dustly,longtask,ideas,plans,plain,points,talk,sounds,instant,company,phone,download,settings,facts,names,goingon,keybox,terminal,sendnow,sessions,memory,pauses,trails,pictures,early,whom,asking,no,guess,meanwhile,fine,self}.txt
exit $bad

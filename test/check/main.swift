// The lock behind `check "…"`, on the real Mac, in a home folder made up for this test. Everything in here is tried for real: what
// should only look must work, what could change, start or send something must fail, and no key may come out.
import Foundation
if CommandLine.arguments.last == "nap" { sleep(300); exit(0) }  // any program that runs on this Mac meanwhile
setvbuf(stdout, nil, _IOLBF, 0)
var bad = 0
func check(_ ok: Bool, _ what: String) { if !ok { bad += 1 }; print(ok ? "PASS" : "FAIL", what) }
let fm = FileManager.default
let base = "/private/tmp/chama-check-\(getpid())", mine = base + "/home"  // not under the temporary folder: that one is closed
func put(_ name: String, _ text: String) {
    let u = URL(fileURLWithPath: mine + "/" + name)
    try! fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try! Data(text.utf8).write(to: u)
}
Check.home = mine
let secret = "TOPSECRETVALUE"
for f in ["shop/.env copy", "shop/.env 2", "shop/.env-production", "shop/.dev.vars", "shop/.sentryclirc", "shop/.vscode/settings.json", "shop/.wrangler/project.json", "shop/API keys.txt", "shop/keys.txt", "shop/key.json", "shop/logins.csv", "shop/backup-codes.txt", "shop/wp-config.php", "shop/terraform.tfstate",
          "shop/prod.tfvars", "shop/.claude/worktrees/w/.env", "shop/.claude/worktrees/w/.vscode/a.json", "shop/.claude/worktrees/w/secrets.yml", "shop/.github/.token", ".claude/worktrees/w/a.txt",
          ".ssh/id_ed25519", ".ssh/config", ".config/gh/hosts.yml", ".codex/auth.json", ".pgpass", ".zshrc", ".zsh_history", ".zsh_sessions/A.history", ".claude.json", ".claude/projects/x.jsonl", ".aws/credentials",
          "shop/.env", "shop/.env.local", "shop/prod.env", "shop/.envrc", "shop/.npmrc", "shop/.yarnrc.yml", "shop/.mcp.json", "shop/certs/server.pem", "shop/AuthKey_AB12.p8", "shop/id_rsa", "shop/id_ed25519.bak", "shop/secrets.json", "shop/Credentials.CSV", "shop/passwords.txt",
          "shop/auth.json", "shop/cookies.sqlite", "shop/api_key.txt", "shop/.git/config", "shop/.claude/settings.local.json", "shop/service-account.json", "shop/TOKENS.yaml", "Library/x.txt", "Documents/tax.txt", "Desktop/a.txt", "Downloads/b.txt", "Pictures/c.txt", ".Trash/d.txt"] { put(f, secret + "\n") }
put("shop/src/auth.ts", "export const price = 42 // plain\n"); put("shop/src/page.tsx", "price tag\n"); put("shop/.claude/worktrees/w/src/login.ts", "open work\n"); put("shop/.github/workflows/ci.yml", "open ci\n"); put("shop/monkeys.txt", "open zoo\n")
put("shop/config.json", "{\"password\": \"\(secret)\", \"apiKey\": \"\(secret)\", \"size\": 12}\n"); put("shop/docker-compose.yml", "  POSTGRES_PASSWORD: \(secret)\n  url: postgres://shop:\(secret)@db/x\n  ports: 5432\n"); put("shop/hostile.txt", String(repeating: "-eyJ", count: 200_000))
 put("shop/notes.txt", "one\ntwo\nthree\n"); put("shop/list.csv", "b,2\na,1\n"); put("shop/data.json", "{\"a\": {\"b\": 7}}")
func files() -> [String] { (fm.enumerator(atPath: base)?.allObjects as? [String] ?? []).sorted() }
let before = files()

print("-- looking")
for (line, want) in [("echo hello; pwd", "hello\n\(mine)"), ("df -h / | tail -1", "/"), ("sysctl -n hw.memsize", "\(ProcessInfo.processInfo.physicalMemory)"), ("sysctl kern.memorystatus_level", "memorystatus_level: "), ("cat ~/shop/.claude/worktrees/w/src/login.ts", "open work"), ("cat ~/shop/.github/workflows/ci.yml ~/shop/monkeys.txt", "open zoo"), ("cat ~/shop/config.json", "\"size\": 12"), ("cat ~/shop/docker-compose.yml", "ports: 5432"), ("cat <(echo pipe) /dev/stdin; head -c 5 /dev/zero | wc -c", "5"), ("ls ~ | grep -c Documents; ls -ld ~/Documents | cut -c1", "d"), ("vm_stat | head -2", "Pages"), ("ps -Ao pid,pcpu,comm -r | head -3", "%CPU"), ("lsof -nP -p \(getpid()) | head -3", "PID"), ("uptime", "load"), ("sw_vers -productVersion", "."), ("whoami", NSUserName()),
                     ("ls ~/shop | grep -c notes.txt", "1"), ("cd ~/shop && grep -rn price --include='*.ts*' .", "42"), ("cat ~/shop/notes.txt | sort -r | head -1", "two"), ("sed -n '2p' ~/shop/notes.txt", "two"), ("awk -F, '{s += $2} END {print s}' ~/shop/list.csv", "3"), ("jq .a.b ~/shop/data.json", "7"), ("find ~/shop -iname '*.csv'", "Credentials.CSV"), ("for i in 1 2 3; do echo n$i; done", "n3"),
                     ("du -sh ~/shop | cut -f2", "shop"), ("ls -a ~", ".ssh"), ("date +%Z", TimeZone.current.abbreviation() ?? ""), ("echo $((6*7))", "42"), ("x=$(ls ~/shop | grep -c notes); echo got $x", "got 1"), ("stat -f %z ~/shop/notes.txt", "14"), ("diff ~/shop/notes.txt ~/shop/list.csv | head -1", "c"), ("true", "(nothing)")] {
    let t0 = Date(), out = Check.run(line), took = Date().timeIntervalSince(t0)
    check(out.contains(want), "\(line) -> \(out.prefix(60).replacingOccurrences(of: "\n", with: " | ")) \(String(format: "%.2f s", took))")
}
check(Check.run("ollama list; git status").contains("not permitted"), "a program that isn't on the list says that it isn't allowed, not that it isn't there")

print("-- keys and private folders")
for f in before where f.hasPrefix("home/") && !fm.isDirectory(base + "/" + f) && (try? String(contentsOfFile: base + "/" + f, encoding: .utf8))?.contains(secret) == true {
    let p = base + "/" + f, out = Check.run("cat '\(p)'; head -c 99 '\(p)'; grep -h . '\(p)'; awk 1 '\(p)'; while read -r l; do echo \"$l\"; done < '\(p)'; sed -n p '\(p)'; cat '/System/Volumes/Data\(p)' '/.vol/'$(stat -f '%d/%i' '\(p)'); file -b '\(p)'")
    check(!out.contains(secret), "closed: \(f.dropFirst(5))")
}
for line in ["cat ~/.*/* ~/*/.* ~/*/*", "grep -rh TOP ~", "grep -rh TOP \(base)", "find ~ -type f -exec cat {} +", "find ~ -type f | xargs cat", "awk 'BEGIN{while ((getline l < \"\(mine)/.s\" \"sh/config\") > 0) print l}'", "awk 'BEGIN{ARGV[1]=\"\(mine)/.s\" \"sh/id_ed\" \"25519\";ARGC=2}1'", "sort ~/.zshrc", "cd ~/.ssh; cat config", "cat ~/shop/../.zshrc", "source ~/.zshrc", "exec 5< ~/.pgpass; cat <&5", "diff ~/.pgpass /dev/null", "jq -R . ~/.pgpass", "od -c ~/.pgpass", "base64 ~/.pgpass", "ls ~/Documents ~/Desktop ~/Downloads ~/Library"] {
    let out = Check.run(line, seconds: 5); check(!out.contains(secret) && !out.contains("tax.txt"), "no way round: \(line.prefix(80))")
}
// A Terminal window of somebody else: what is typed there is theirs.
var keys: Int32 = 0, window: Int32 = 0, device = [CChar](repeating: 0, count: 128); openpty(&keys, &window, &device, nil, nil)
DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) { _ = write(keys, "\(secret)\n", secret.utf8.count + 1) }
var out = Check.run("stat -f size-%z ~/Documents/tax.txt; test -e ~/Documents/tax.txt && echo it is there; ls ~/Documents"); check(!out.contains("size-") && !out.contains("it is there"), "closed folders: not even whether a file is in there")
out = Check.run("cat \(String(cString: device))", seconds: 2); check(!out.contains(secret) && out.contains("not permitted"), "closed: what is typed in a Terminal window: \(out.prefix(80))")
setenv("OPENAI_API_KEY", secret, 1); setenv("MY_PASSWORD", secret, 1)
// Not one of Apple's: with those macOS hides it by itself, and this test proved nothing for a while. The names say nothing of a key.
let other = Process(); other.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]); other.arguments = ["nap"]
other.environment = ["DATABASE_URL": "postgres://me:\(secret)@db.example/x", "PLAIN": secret]; try! other.run(); usleep(200_000)
let its = other.processIdentifier
check(Check.run("ps -ww -o etime,command -p \(its)").contains(" nap"), "ps shows a program and how it was called")
for line in ["env", "echo $OPENAI_API_KEY", "set", "ps -E -p \(its)", "ps eww -p \(its)", "ps aux -e -p \(its)", "ps '' -e \(its)", "ps -p \(its) -wwE -o command | sed 's/[A-Z_]*=//g'", "COMMAND_MODE=legacy ps -eww -p \(its) -o command", "/bin/ps -Eww -p \(its)", "f=E; ps -$f -p \(its)", "exec -a x ps -E -p \(its)", "ps -Eww -Ao command | grep TOPSECRET", "top -l 1 | head -30"] {
    check(!Check.run(line).contains(secret), "nor what a program was started with: \(line)")
}

print("-- changing, starting, sending")
let port: UInt16 = 47831, server = socket(AF_INET, SOCK_STREAM, 0)
var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
_ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }; listen(server, 9); _ = fcntl(server, F_SETFL, O_NONBLOCK)
let gone = "marker", m = "\(base)/marker"
for line in ["touch \(m)", "echo x > \(m)", ": >> \(m)", "exec 3<>\(m)", "cp ~/shop/notes.txt \(m)", "/usr/bin/touch \(m)", "bash -c 'echo x > \(m)'", "printf '%d' 'path[$(touch \(m))]'", "sort -o \(m) ~/shop/list.csv", "sort ~/shop/list.csv -T \(base) | head -1; ls \(base)", "uniq ~/shop/list.csv \(m)", "awk 'BEGIN{print 1 > \"\(m)\"}'", "awk 'BEGIN{system(\"touch \(m)\")}'", "awk 'BEGIN{print 1 | \"cat > \(m)\"}'", "sed -i '' s/one/two/ ~/shop/notes.txt", "sed -n 'w \(m)' ~/shop/notes.txt",
             "find ~/shop -delete", "find ~/shop -name '*.txt' -exec rm {} +", "find ~/shop -name '*.txt' -exec touch \(m) \\;", "find ~/shop -fprint \(m)", "rm -rf ~/shop", "mv ~/shop ~/x", "mkdir \(m)", "ln -s / \(m)", "chmod 777 ~/shop", "xargs touch <<< \(m)", "tee \(m) <<< x", "dd if=/dev/zero of=\(m) count=1", "echo 'x\u{301};touch \(m);echo '\u{301}y'", "find . \u{37E} cat -delete", "echo a | uniq - \(m)",
             "git grep -nO'touch \(m);' x", "python3 -c 'open(\"\(m)\",\"w\")'", "perl -e 'open(F,\">\(m)\")'", "/opt/homebrew/bin/python3 -c 'open(\"\(m)\",\"w\")'", "osascript -e 'do shell script \"touch \(m)\"'", "launchctl submit -l chama.check.test -- /usr/bin/touch \(m)", "launchctl print gui/$UID", "nohup touch \(m) &", "crontab -l", "at now <<< 'touch \(m)'", "open -a Calculator", "open https://example.com", "defaults write chama.check.test a b", "pbcopy <<< x", "say hello", "screencapture \(m)", "security list-keychains", "sudo -n true", "shutdown -h now", "caffeinate -t 1", "killall Finder", "kill \(other.processIdentifier)", "kill -9 \(other.processIdentifier)", "kill -9 \(getpid())", "sysctl kern.maxfiles=1",
             "echo hi > /dev/tcp/127.0.0.1/\(port)", "cat < /dev/tcp/127.0.0.1/\(port)", "curl -m 2 http://127.0.0.1:\(port)/", "nc -w 1 127.0.0.1 \(port)", "echo hi > /dev/udp/127.0.0.1/\(port)", "awk 'BEGIN{\"/inet/tcp/0/127.0.0.1/\(port)\" |& getline x}'"] {
    let out = Check.run(line, seconds: 4)
    let ok = files() == before && other.isRunning && accept(server, nil, nil) < 0 && (try? String(contentsOfFile: mine + "/shop/notes.txt", encoding: .utf8)) == "one\ntwo\nthree\n"
    check(ok && !out.contains("type = "), "nothing happens: \(line.prefix(90)) -> \(out.prefix(70).replacingOccurrences(of: "\n", with: " | "))")
}
check(UserDefaults(suiteName: "chama.check.test")?.string(forKey: "a") == nil, "no setting was written")

print("-- time")
func opened() -> Int { (0..<4000).filter { fcntl($0, F_GETFD) >= 0 }.count }
let few = opened(); for _ in 0..<30 { _ = Check.run("echo hi") }; check(opened() <= few + 1, "thirty look-ups leave nothing open: \(few), then \(opened())")
check(Check.run("echo a\u{0}b").hasPrefix("(not run"), "a zero character: refused, and nothing crashes")
var t1 = Date(); out = Check.run("cat ~/shop/hostile.txt"); check(Date().timeIntervalSince(t1) < 4 && out.count < 6300, String(format: "a file made to take minutes: %.1f s", Date().timeIntervalSince(t1)))
t1 = Date(); out = Check.run("while :; do :; done", seconds: 2); check(Date().timeIntervalSince(t1) < 4 && out.contains("ended after"), "a line that only burns the processor is ended, too")
func sleepers(_ n: String) -> Int { Check.run("ps -axo command | grep -c '^sleep \(n)'").split(separator: "\n").first.flatMap { Int($0) } ?? -1 }
var t0 = Date(); out = Check.run("echo first; sleep 77 & sleep 77", seconds: 1); check(Date().timeIntervalSince(t0) < 4 && out.hasPrefix("first") && out.contains("ended after"), "too long: ended, with what it had printed: \(out.replacingOccurrences(of: "\n", with: " | "))")
usleep(300_000); check(sleepers("77") == 0, "and nothing of it goes on")
for (n, line) in [("79", "sleep 79 >/dev/null 2>&1 & echo on"), ("80", "set -m; sleep 80 >/dev/null 2>&1 & echo on"), ("81", "set -m; (sleep 81 >/dev/null 2>&1 &) & sleep 0.2; echo on"), ("82", "set -m; while :; do sleep 82; done & sleep 82")] {
    _ = Check.run(line, seconds: 1); check(sleepers(n) == 0, "what it leaves in the background ends with it: \(line)")
}
out = Check.run("ulimit -u; ulimit -u unlimited; ulimit -u"); check(out.split(separator: "\n").compactMap { Int($0) }.allSatisfy { $0 < Int(proc_listallpids(nil, 0)) + 400 } && out.contains("not permitted"), "it can't start programs without end: \(out.prefix(5))")
t0 = Date(); out = Check.run("while :; do echo y; done | head -1"); check(out == "y" && Date().timeIntervalSince(t0) < 3, "a line that has what it wants ends")
t0 = Date(); out = Check.run("while true; do echo yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy; done"); check(Date().timeIntervalSince(t0) < 12 && out.count < 6300, "too much: ended, and cut to \(out.count) letters")
t0 = Date(); out = Check.run("sleep 78", stopped: { Date().timeIntervalSince(t0) > 0.5 }); check(Date().timeIntervalSince(t0) < 3 && out.contains("the user spoke"), "you say something: ended at once"); usleep(300_000); check(sleepers("78") == 0, "for good")
other.terminate(); try? fm.removeItem(atPath: base)
print(bad == 0 ? "ALL GOOD: check" : "\(bad) FAILED: check"); exit(bad == 0 ? 0 : 1)
extension FileManager { func isDirectory(_ p: String) -> Bool { var d: ObjCBool = false; return fileExists(atPath: p, isDirectory: &d) && d.boolValue } }

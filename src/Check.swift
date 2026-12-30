// Looking something up on this Mac: a shell line that can only read. macOS itself keeps it from changing, starting, stopping or sending
// anything, so nobody has to judge the line, and you aren't asked. The first idea was a list of harmless commands for Terminal; a second
// reader got around that in a dozen ways within an hour.
import Foundation

enum Check {
    static var home = NSHomeDirectory()

    /// Only these may run. launchctl and osascript, for two, reach programs outside the lock.
    private static let programs = [("/bin/", "bash cat date df echo expr ls pwd sleep test"), ("/usr/sbin/", "lsof sysctl"), ("/sbin/", "md5"),
        ("/usr/bin/", "awk basename cal cmp column comm cut diff dirname du egrep fgrep file find grep head id jq join nl paste rev sed seq sort stat sw_vers tail tr uname uniq uptime vm_stat wc whoami xargs")]
    /// The way to ps, which can't be locked in itself: helper/ps.swift, next to this program or in the app.
    private static let ps = realpath((Bundle.main.resourcePath ?? "") + "/ps", nil).map { r in defer { free(r) }; return String(cString: r) } ?? "/nowhere/ps"
    /// Where macOS would ask you first, or where other apps keep what is yours. Not even the names in there.
    private static let closed = ["Library", "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music", "Public", ".Trash"]
    /// The lock knows no "either case", and it misreads a class like [^/.].
    private static func any(_ w: String) -> String { w.map { $0.isLetter ? "[\($0.lowercased())\($0.uppercased())]" : String($0) }.joined() }
    /// What often holds a login, unless it is a program's text: "auth.json", not "auth.ts".
    private static let maybe = ["(\(any("token|cookie|auth|session|login")))[^/]*$", "(/| |_|-)\(any("keys?"))(\\.[^/]*)?$"], code = ["\\.(ts|tsx|js|jsx|mjs|cjs|py|swift|css|scss|html|vue|svelte|go|rs|rb|php|java|kt|c|h|cpp|m)$"]
    /// Hidden, in any folder. The two that are left open hold only the work itself.
    private static let hidden = "/\\.", open = "/\\.(claude/worktrees|github)/"
    /// What may hold a key or a password: files by these names, anywhere. The names can be seen.
    private static var secret: [String] {
        ["^\(home.map { $0.isLetter || $0.isNumber || $0 == "/" ? String($0) : "\\\($0)" }.joined())/\\.", open + "(.*/)?\\.", "(\(any("history")))$", "/[^/]*\\.\(any("env"))(\\.[^/]*|rc)?$",
         "\\.(\(any("pem|key|p8|p12|pfx|jks|keystore|kdbx|ppk|gpg|asc|ovpn|keychain|keychain-db|crt|cer|der")))$", "/\(any("id_"))(\(any("rsa|dsa|ecdsa|ed25519")))[^/]*$", "(\(any("backup")))[^/]*(\(any("code")))[^/]*$",
         "(\(any("secret|credential|passw|apikey|api_key|api-key|private_key|private-key|privatekey|service-account|serviceaccount|recovery|wp-config|tfstate|tfvars")))[^/]*$"]
    }
    static var profile: String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        func named(_ r: [String]) -> String { "(require-any \(r.map { "(regex #\"\($0)\")" }.joined(separator: " ")))" }
        func folders(_ how: String, _ all: [String]) -> String { all.map { "(\(how) \(q($0)))" }.joined(separator: " ") }
        let shut = ["/Volumes", "/Network"] + closed.map { home + "/" + $0 }
        return """
        (version 1)
        (deny default)
        (allow process-fork)
        (allow process-exec \(programs.flatMap { p in p.1.split(separator: " ").map { "(literal \"\(p.0)\($0)\")" } }.joined(separator: " ")))
        (allow process-exec (with no-sandbox) (literal \(q(ps))))
        (allow sysctl-read)
        (allow process-info*)
        (allow mach-lookup (global-name "com.apple.system.opendirectoryd.libinfo"))
        (allow file-write-data (literal "/dev/null"))
        (allow file-read*)
        (deny file-read-data (require-all (vnode-type REGULAR-FILE) (require-any \(named(secret))
            (require-all \(named(maybe)) (require-not \(named(code)))) (require-all \(named([hidden])) (require-not \(named([open])))))))
        (deny file-read-data \(folders("subpath", ["/private/var/folders", "/private/var/db", "/Library/Keychains", "/dev"])))
        (allow file-read-data (subpath "/private/var/db/timezone") (subpath "/dev/fd") \(folders("literal", ["null", "zero", "random", "urandom", "stdin"].map { "/dev/" + $0 })))
        (deny file-read* \(folders("subpath", shut)))
        (allow file-read-metadata \(folders("literal", shut)))
        """
    }

    /// Starts the line in a session of its own, so that all it starts can be found again, also what it left running in the background. It can't
    /// start more than 200 at a time, and should this app end before it, twenty seconds of work are all it has.
    private static func start(_ line: String) -> (pid_t, Int32)? {
        var pid: pid_t = 0, ends: [Int32] = [0, 0], how: posix_spawnattr_t?, files: posix_spawn_file_actions_t?, none = sigset_t(), every = sigset_t()
        guard pipe(&ends) == 0 else { return nil }
        posix_spawnattr_init(&how); posix_spawn_file_actions_init(&files); sigemptyset(&none); sigfillset(&every)
        posix_spawnattr_setflags(&how, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        posix_spawnattr_setsigmask(&how, &none); posix_spawnattr_setsigdefault(&how, &every)
        posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0)
        for f in [1, 2] as [Int32] { posix_spawn_file_actions_adddup2(&files, ends[1], f) }
        func c(_ all: [String]) -> [UnsafeMutablePointer<CChar>?] { all.map { strdup($0) } + [nil] }
        let few = "ulimit -t 20; ulimit -u \(proc_listallpids(nil, 0) + 200); cd; exec /bin/bash -c \"$0\""
        let args = c(["sandbox-exec", "-p", profile, "/bin/bash", "-c", few, line])
        let path = (ps as NSString).deletingLastPathComponent + ":/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"  // the last two: found, but not allowed
        let env = c(["HOME=\(home)", "PATH=\(path)", "LANG=en_US.UTF-8", "TZ=\(TimeZone.current.identifier)"])
        let ok = posix_spawn(&pid, "/usr/bin/sandbox-exec", &files, &how, args, env) == 0
        (args + env).forEach { free($0) }
        posix_spawnattr_destroy(&how); posix_spawn_file_actions_destroy(&files)
        close(ends[1])
        if !ok { close(ends[0]) }
        return ok ? (pid, ends[0]) : nil
    }
    /// Ends whatever is left of it.
    private static func finish(_ session: pid_t) {
        for _ in 0..<100 {  // one of them may just be starting another
            var all = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 500)
            _ = proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.size))
            let left = all.filter { $0 > 0 && getsid($0) == session }
            if left.isEmpty { break }
            left.forEach { kill($0, SIGKILL) }
            usleep(1000)
        }
        waitpid(session, nil, 0)
    }

    /// What the line prints, keys and passwords blacked out. It has *seconds*, then it is ended.
    static func run(_ line: String, seconds: Double = 15, stopped: () -> Bool = { false }) -> String {
        guard !line.utf8.contains(0) else { return "(not run: there is a zero character in it)" }
        let end = Date(timeIntervalSinceNow: seconds)
        guard let (p, from) = start(line) else { return "(it could not be started)" }
        defer { close(from); finish(p) }
        _ = fcntl(from, F_SETFL, O_NONBLOCK)
        var all = Data(), part = [UInt8](repeating: 0, count: 65536), why = ""
        while true {
            let n = read(from, &part, part.count)
            if n > 0 { all.append(contentsOf: part[..<n]) }
            if n == 0 { break }  // everything that could print has finished
            if all.count > 1_000_000 { why = "it printed too much and was ended"; break }
            if stopped() { why = "ended, the user spoke"; break }
            if Date() > end { why = "ended after \(Int(seconds)) seconds"; break }
            if n < 0 { usleep(5000) }
        }
        return [shown(String(decoding: all, as: UTF8.self)), why.isEmpty ? nil : "(\(why))"].compactMap { $0 }.joined(separator: "\n")
    }
    /// Keys are blacked out before it is cut, or half of one could stay. But that takes time, and a file can be made so that it takes minutes:
    /// so what is far from both ends goes first.
    static func shown(_ all: String, most: Int = 6000) -> String {
        let all = Rules.withoutPrivateKeys(all), few = all.count <= most * 5 ? all : "\(all.prefix(most * 3))\n\(all.suffix(most * 2))"
        let text = Rules.redact(few, file: true).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "(nothing)" }
        return text.count <= most ? text : "\(text.prefix(most * 2 / 3))\n[… about \(all.count - most) characters left out …]\n\(text.suffix(most / 3))"
    }
}

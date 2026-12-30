// ps for the lock in src/Check.swift. macOS runs ps only outside of a lock, so this stands in the door. It lets everything through but
// what programs were started with: keys are in there. That is -E, and also e if the first word has no - (ps aux -e).
import Darwin

let args = Array(CommandLine.arguments.dropFirst()), old = args.first.map { !$0.hasPrefix("-") } ?? false
for (i, a) in args.enumerated() where i == 0 || a.hasPrefix("-") {
    guard a.prefix(while: { $0 != "o" && $0 != "O" }).contains(where: { $0 == "E" || old && $0 == "e" }) else { continue }  // behind an o come the columns, like etime
    fputs("ps: what programs were started with is closed\n", stderr)
    exit(1)
}
var all = (["ps"] + args).map { strdup($0) } + [nil], none: [UnsafeMutablePointer<CChar>?] = [nil]  // nothing of the line's own settings: COMMAND_MODE=legacy makes -e an -E
execve("/bin/ps", &all, &none)
exit(127)

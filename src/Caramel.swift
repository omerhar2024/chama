// Caramel-2 (Cloudy, Apache 2.0): a voice like a person's, made on this Mac by a separate process that has no
// internet, no files of yours and no microphone (tools/caramel.sb). It hands over sound while it is still making it.
import AVFoundation

final class Caramel {
    final class Line {
        let id: UInt32, text: String
        var sound: [AVAudioPCMBuffer] = [], seconds = 0.0, began = Date(), ended = false, loud: [Float] = [], sum: Float = 0, n = 0, changed: () -> Void = {}
        init(_ id: UInt32, _ text: String) { (self.id, self.text) = (id, text) }
        /// Enough to begin: the rest comes in time.
        var enough: Bool { !sound.isEmpty && (ended || Voices.enough(made: seconds, took: Date().timeIntervalSince(began), text: text)) }
    }
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Chama/caramel")
    static let installed = FileManager.default.fileExists(atPath: folder.appendingPathComponent("weights/model.safetensors").path)
    static let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    private(set) var ready = false
    /// It won't start, not even after four tries.
    var broken: Bool { !Self.installed || (process == nil && starts >= 4) }
    private var process: Process?, input: FileHandle?, lines: [Line] = [], last: UInt32 = 0, starts = 0

    func start() {
        guard Self.installed, starts < 4, let files = Bundle.main.resourceURL?.path else { return }
        starts += 1
        let p = Process(), i = Pipe(), o = Pipe(), home = Self.folder.path
        var cache = [CChar](repeating: 0, count: 1024), real = cache
        confstr(_CS_DARWIN_USER_CACHE_DIR, &cache, cache.count)
        realpath(cache, &real)
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        p.arguments = ["-D", "HOME_DIR=\(home)", "-D", "SCRIPT=\(files)/caramel_server.py", "-D", "CACHE=\(String(cString: real))", "-f", "\(files)/caramel.sb",
                       "\(home)/venv/bin/python", "-I", "\(files)/caramel_server.py", home]
        p.environment = ["TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin"]
        p.currentDirectoryURL = URL(fileURLWithPath: "/")
        (p.standardInput, p.standardOutput, p.standardError) = (i, o, FileHandle.nullDevice)
        p.qualityOfService = .userInteractive  // you are waiting for it to speak
        guard (try? p.run()) != nil else { starts = 4; return }
        (process, input) = (p, i.fileHandleForWriting)
        Thread.detachNewThread { [weak self] in
            func take(_ n: Int) -> Data? {
                var d = Data()
                while d.count < n { guard let more = try? o.fileHandleForReading.read(upToCount: n - d.count), !more.isEmpty else { return nil }; d += more }
                return d
            }
            while let head = take(8) {
                let id = head.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }, n = head.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }
                guard n < 10_000_000, let sound = n == 0 ? Data() : take(Int(n)) else { break }
                DispatchQueue.main.async { self?.got(id, sound) }
            }
            if p.isRunning { p.terminate() }
            DispatchQueue.main.async { self?.gone() }
        }
    }

    /// Begins to make the sound. Several are made one after the other, so the second is ready when the first ends.
    func say(_ text: String, _ voice: String) -> Line? {
        guard ready, let d = try? JSONSerialization.data(withJSONObject: ["id": Int(last) + 1, "voice": voice, "text": text]) else { return nil }
        last += 1
        let l = Line(last, text)
        lines.append(l)
        return write(d) ? l : nil
    }

    /// It hangs: a fresh one takes a few seconds.
    func restart() { if let p = process { kill(p.processIdentifier, SIGKILL) } }

    func stop() {
        guard !lines.isEmpty else { return }
        lines = []
        _ = write(Data("{\"stop\": \(last)}".utf8))
    }

    private func write(_ d: Data) -> Bool { input.map { (try? $0.write(contentsOf: d + Data("\n".utf8))) != nil } ?? false }

    private func got(_ id: UInt32, _ d: Data) {
        if id == 0 { (ready, starts) = (true, 1); return }
        guard let k = lines.firstIndex(where: { $0.id == id }) else { return }
        let l = lines[k]
        if d.isEmpty {
            l.ended = true
            lines.remove(at: k)
            lines.first?.began = Date()
        } else if let b = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(d.count / 2)) {
            b.frameLength = b.frameCapacity
            d.withUnsafeBytes { s in for i in 0..<Int(b.frameLength) {
                let x = Float(s.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) / 32768
                b.floatChannelData![0][i] = x
                l.sum += x * x
                l.n += 1
                if l.n == 960 { l.loud.append(Mic.loudness(l.sum / 960)); (l.sum, l.n) = (0, 0) }  // every 20 ms, for the live icon
            } }
            l.sound.append(b)
            l.seconds += Double(b.frameLength) / 48000
        }
        l.changed()
    }

    private func gone() {
        (ready, input, process) = (false, nil, nil)
        let left = lines
        lines = []
        for l in left { l.ended = true; l.changed() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.start() }
    }
}

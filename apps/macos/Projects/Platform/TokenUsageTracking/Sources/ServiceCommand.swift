import Foundation

extension AgentActivityReader {
    /// Commands that run until someone stops them — dev servers, log followers, an app launched directly — are left
    /// running rather than worked on, so they do not keep the pet dancing (2026-11-27 decision).
    /// shortcut: matched by command text; a server started inside a script is caught by `ServiceProcessProbe` instead.
    static func isServiceCommand(_ text: String) -> Bool {
        servicePatterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    private static let servicePatterns = [
        // Package-manager dev servers: `pnpm dev:only`, `npm run dev`, `yarn start`, `bun run preview`.
        #"\b(npm|pnpm|yarn|bun)\s+(run\s+)?(dev|start|serve|preview)(:[\w:-]+)?\b"#,
        #"\bvite\b(?![.\w-]|\s+build)"#, #"\b(next|nuxt)\s+(dev|start)\b"#, #"\bwebpack(-dev-server|\s+serve)\b"#,
        #"\bbootRun\b"#, #"spring-boot:run"#, #"\b(uvicorn|gunicorn|nodemon)\b"#, #"\bflask\s+run\b"#,
        #"\brunserver\b"#, #"http\.server"#, #"\brails\s+s(erver)?\b"#,
        // A port in the environment marks a server: `SERVER_PORT=14570 ./gradlew …`, `PORT=3000 java -jar …`.
        #"\b[A-Z_]*PORT=\d+"#,
        #"docker[- ]compose\s+up\b(?![^;&|\n]*\s(-d|--detach)\b)"#,
        // Followers: `tail -f`, `docker logs -f`, `kubectl logs --follow`, `--watch`, `watch -n 5 …`.
        #"\btail\b[^;&|\n]*\s-[a-zA-Z]*[fF]\b"#, #"\blogs\b[^;&|\n]*\s(-f|--follow)\b"#, #"--watch\b"#, #"(^|[;&|(]\s*)watch\s"#,
        // An app bundle's executable run directly stays up until it is quit.
        #"\.app/Contents/MacOS/"#,
    ]
}

/// Tells a background command's process that is serving apart from one that is working (2026-11-27 decision).
/// A server waits for connections: some process in its tree listens on a TCP port and the tree uses almost no CPU.
/// A test suite that starts a server on the way keeps using CPU, so it stays work. Each command process is judged
/// on its own command line, so a Codex call that starts a server next to a build still counts the build.
final class ServiceProcessProbe: @unchecked Sendable {
    /// A listener this quiet for this long is waiting for requests. Long enough that a paused test run is not mistaken.
    static let quietLimit: TimeInterval = 3 * 60
    /// CPU time per second of wall time below which a tree is quiet.
    static let quietShare = 0.01

    private let arguments: (Int) -> String?
    private let isListening: (Int) -> Bool
    private let cpuSeconds: (Int) -> TimeInterval
    /// Per command process: its tree's CPU time when it was last busy, and since when it has been quiet.
    private var quiet: [Int: (cpu: TimeInterval, since: Date)] = [:]

    init(arguments: @escaping (Int) -> String? = ServiceProcessProbe.arguments(of:),
         isListening: @escaping (Int) -> Bool = ServiceProcessProbe.isListening(_:),
         cpuSeconds: @escaping (Int) -> TimeInterval = ServiceProcessProbe.cpuSeconds(of:)) {
        self.arguments = arguments
        self.isListening = isListening
        self.cpuSeconds = cpuSeconds
    }

    func isService(_ command: ChildProcess, among processes: [ChildProcess], now: Date) -> Bool {
        guard command.pid > 0 else { return false }
        if let line = arguments(command.pid), AgentActivityReader.isServiceCommand(line) { return true }
        let tree = Self.tree(of: command.pid, in: processes)
        guard tree.contains(where: isListening) else {
            quiet[command.pid] = nil
            return false
        }
        let cpu = tree.reduce(0) { $0 + cpuSeconds($1) }
        if let last = quiet[command.pid], cpu - last.cpu <= Self.quietShare * now.timeIntervalSince(last.since) {
            return now.timeIntervalSince(last.since) >= Self.quietLimit
        }
        quiet[command.pid] = (cpu, now)
        return false
    }

    /// The process and all of its live descendants.
    static func tree(of root: Int, in processes: [ChildProcess]) -> [Int] {
        var tree = [root], next = 0
        while next < tree.count {
            let parent = tree[next]
            tree += processes.filter { $0.parentPID == parent && $0.pid > 0 }.map(\.pid)
            next += 1
        }
        return tree
    }

    /// The executable path and arguments, as `ps` shows them; `nil` when the process cannot be read.
    static func arguments(of pid: Int) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, Int32(pid)]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        let count = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        // argc, the executable path, padding, then the arguments; the environment after them is left unread.
        let parts = buffer[MemoryLayout<Int32>.size..<size].split(separator: 0)
        return parts.prefix(Int(count) + 1).map { String(decoding: $0, as: UTF8.self) }.joined(separator: " ")
    }

    /// Whether the process has a TCP socket waiting for connections.
    static func isListening(_ pid: Int) -> Bool {
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        return AgentActivityReader.openDescriptors(pid)?.contains { fd in
            guard fd.proc_fdtype == PROX_FDTYPE_SOCKET else { return false }
            var info = socket_fdinfo()
            guard proc_pidfdinfo(Int32(pid), fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size else { return false }
            return Int(info.psi.soi_kind) == Int(SOCKINFO_TCP) && Int(info.psi.soi_proto.pri_tcp.tcpsi_state) == Int(TSI_S_LISTEN)
        } == true
    }

    /// User and system CPU time the process has used, in seconds.
    static func cpuSeconds(of pid: Int) -> TimeInterval {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(Int32(pid), PROC_PIDTASKINFO, 0, &info, size) == size else { return 0 }
        // Task times are Mach ticks (nanoseconds on Intel, not on Apple silicon).
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let ticks = Double(info.pti_total_user + info.pti_total_system)
        return ticks * Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }
}

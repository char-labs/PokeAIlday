import Darwin
import Foundation

/// Agent home folders chosen at launch: an alias (`CODEX_HOME=… codex`), an Orca account or Claude profile, or a
/// cmux agent profile. Codex writes `$CODEX_HOME/sessions`, Claude Code `$CLAUDE_CONFIG_DIR/projects`, Copilot CLI
/// `$COPILOT_HOME/session-state`.
struct AgentHomes: Equatable, Sendable {
    var codex: Set<URL> = []
    var claude: Set<URL> = []
    var copilot: Set<URL> = []

    static let variables = ["CODEX_HOME", "CLAUDE_CONFIG_DIR", "COPILOT_HOME"]

    mutating func formUnion(_ other: AgentHomes) {
        codex.formUnion(other.codex)
        claude.formUnion(other.claude)
        copilot.formUnion(other.copilot)
    }

    /// One process that may be an agent CLI. A reused pid has another start time, and `exec` changes the name.
    struct Candidate: Hashable {
        let pid: pid_t
        let startedAt: TimeInterval
        let name: String
    }

    /// Reads the homes of the user's running agents, and each settled process's arguments only once.
    static func reader() -> () -> AgentHomes {
        var known: [Candidate: AgentHomes] = [:]
        return { running(known: &known) }
    }

    /// The homes of the user's running `claude`/`codex`/`copilot` processes. Only the home variables are kept.
    /// A process under 10 seconds old is read again next time: just after a fork it still shows its parent's arguments.
    static func running(known: inout [Candidate: AgentHomes], now: Date = Date(), candidates: () -> [Candidate] = candidates,
                        arguments: (pid_t) -> [UInt8]? = processArguments) -> AgentHomes {
        var homes = AgentHomes(), settled: [Candidate: AgentHomes] = [:]
        for process in candidates() {
            guard let found = known[process] ?? arguments(process.pid).map({ Self.homes(name: process.name, processArguments: $0) })
            else { continue }
            homes.formUnion(found)
            if now.timeIntervalSince1970 - process.startedAt >= 10 { settled[process] = found }
        }
        known = settled
        return homes
    }

    private static func candidates() -> [Candidate] {
        let capacity = proc_listallpids(nil, 0)
        guard capacity > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(capacity) + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [] }
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return pids.prefix(Int(count)).compactMap { pid in
            var info = proc_bsdinfo()
            guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == getuid() else { return nil }
            let name = withUnsafeBytes(of: info.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            guard isCandidate(name) else { return nil }
            return Candidate(pid: pid, startedAt: TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000,
                             name: name)
        }
    }

    /// The native Claude Code binary is named for its version (`~/.local/share/claude/versions/2.1.322`), so the
    /// kernel lists it as `2.1.322`; `ps` shows `claude` because that is its `argv[0]`.
    static func isCandidate(_ name: String) -> Bool {
        ["claude", "codex", "copilot", "node"].contains(name) || (!name.isEmpty && name.allSatisfy { $0.isNumber || $0 == "." })
    }

    /// Homes named in one process's `KERN_PROCARGS2` buffer, if it is a Claude Code, Codex or Copilot CLI process.
    /// A `node` process counts only when it runs the npm-installed CLI.
    static func homes(name: String, processArguments buffer: [UInt8]) -> AgentHomes {
        guard let (executable, arguments, environment) = parse(buffer) else { return AgentHomes() }
        let command = ((arguments.first ?? "") as NSString).lastPathComponent
        var isClaude = command == "claude" || executable.contains("/claude/versions/")
        var isCodex = command == "codex"
        var isCopilot = command == "copilot"
        if name == "node" || command == "node" {
            // A shebang launch passes the linked bin path (`/usr/local/bin/claude`), not the package path.
            let script = arguments.dropFirst().first ?? ""
            let command = (script as NSString).lastPathComponent
            isClaude = command == "claude" || script.contains("@anthropic-ai/claude-code/")
            isCodex = command == "codex" || script.contains("@openai/codex/")
            isCopilot = command == "copilot" || script.contains("@github/copilot/")
        }
        var homes = AgentHomes()
        // An empty or relative value names no folder this app can find.
        func url(_ key: String) -> URL? {
            environment[key].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
        }
        if isCodex, let home = url("CODEX_HOME") { homes.codex.insert(home) }
        if isClaude, let home = url("CLAUDE_CONFIG_DIR") { homes.claude.insert(home) }
        if isCopilot, let home = url("COPILOT_HOME") { homes.copilot.insert(home) }
        return homes
    }

    /// `argc`, the executable path, its padding, `argc` arguments, then environment strings until an empty one.
    /// Environment entries other than the home variables are dropped here.
    static func parse(_ buffer: [UInt8]) -> (executable: String, arguments: [String], environment: [String: String])? {
        guard buffer.count > 4 else { return nil }
        let argc = buffer.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        var index = 4
        func string() -> String? {
            guard index < buffer.count else { return nil }
            let end = buffer[index...].firstIndex(of: 0) ?? buffer.count
            defer { index = end + 1 }
            return String(decoding: buffer[index..<end], as: UTF8.self)
        }
        guard argc >= 0, let executable = string() else { return nil }
        while index < buffer.count, buffer[index] == 0 { index += 1 }
        var arguments: [String] = []
        for _ in 0..<argc {
            guard let argument = string() else { return nil }
            arguments.append(argument)
        }
        var environment: [String: String] = [:]
        while let entry = string(), !entry.isEmpty {
            guard let equals = entry.firstIndex(of: "=") else { continue }
            let key = String(entry[..<equals])
            if variables.contains(key) { environment[key] = String(entry[entry.index(after: equals)...]) }
        }
        return (executable, arguments, environment)
    }

    private static func processArguments(_ pid: pid_t) -> [UInt8]? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        return Array(buffer.prefix(size))
    }
}

/// Remembers every home seen, so a session's folder stays read after its process exits. A short run
/// (`codex exec` ends in seconds) can start and finish between two looks; a remembered folder still catches it,
/// so the folders (paths only) are kept across launches and one that no longer exists is dropped.
final class AgentHomeDiscovery: @unchecked Sendable {
    static let defaultsKey = "agentHomeFolders"
    private let interval: TimeInterval
    private let defaults: UserDefaults?
    private let lock = NSLock()
    private let read: () -> AgentHomes
    private var known = AgentHomes()
    private var nextRead = Date.distantPast

    init(interval: TimeInterval = 3, defaults: UserDefaults? = nil, read: @escaping () -> AgentHomes = AgentHomes.reader()) {
        self.interval = interval
        self.defaults = defaults
        self.read = read
        let saved = defaults?.dictionary(forKey: Self.defaultsKey) as? [String: [String]] ?? [:]
        func folders(_ key: String) -> Set<URL> {
            Set((saved[key] ?? []).filter { path in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
            }.map { URL(fileURLWithPath: $0, isDirectory: true) })
        }
        known = AgentHomes(codex: folders("codex"), claude: folders("claude"), copilot: folders("copilot"))
    }

    func homes(now: Date = Date()) -> AgentHomes {
        lock.withLock {
            if now >= nextRead {
                let previous = known
                known.formUnion(read())
                nextRead = now.addingTimeInterval(interval)
                if known != previous { save() }
            }
            return known
        }
    }

    private func save() {
        defaults?.set(["codex": known.codex.map(\.path).sorted(), "claude": known.claude.map(\.path).sorted(),
                       "copilot": known.copilot.map(\.path).sorted()],
                      forKey: Self.defaultsKey)
    }
}

extension URL {
    /// The folder's real path, so a linked copy of an already-read folder is read once.
    var realFolderPath: String { resolvingSymlinksInPath().standardizedFileURL.path }

    /// Device and inode, so a hardlinked or linked transcript is counted once.
    var fileIdentity: FileIdentity? {
        var info = stat()
        return stat(path, &info) == 0 ? FileIdentity(device: UInt64(bitPattern: Int64(info.st_dev)), inode: info.st_ino) : nil
    }
}

struct FileIdentity: Hashable, Sendable {
    let device: UInt64
    let inode: UInt64
}

/// Roots in order, dropping any whose real path was already listed.
func uniqueFolders(_ folders: [URL]) -> [URL] {
    var seen = Set<String>()
    return folders.filter { seen.insert($0.realFolderPath).inserted }
}

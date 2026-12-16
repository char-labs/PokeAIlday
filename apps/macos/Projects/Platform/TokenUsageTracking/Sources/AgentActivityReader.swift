import Darwin
import Foundation

public struct AgentActivityObservation: Sendable {
    public let isActive: Bool
    /// Eligible tokens observed since this reader was created.
    public let confirmedTokens: Int
}

/// Reads recent turn events independently of the potentially large usage scan.
final class AgentActivityReader {
    private static let silenceLimit: TimeInterval = 60
    /// Tool calls can go quiet until their result is written.
    private static let toolCallLimit: TimeInterval = 11 * 60
    private static let finalUsageGrace: TimeInterval = 5
    private static let maximumRead = 512 * 1024
    /// A row longer than one read (a prompt with pasted images) is still read whole up to this size, so the turn it
    /// starts is seen; a longer row is skipped.
    private static let maximumRow = 64 * 1024 * 1024
    private static let codexEventMarker = Data("\"event_msg\"".utf8)
    private static let codexCallMarker = Data("\"function_call".utf8)
    private static let codexCustomCallMarker = Data("\"custom_tool_call".utf8)
    /// Walking every transcript folder is the poll's main cost; between walks only already-recent transcripts are checked.
    static let folderRescanInterval: TimeInterval = 3
    private static let resumedTurn = "resumed"
    private static let foregroundTurn = "foreground"
    /// Calls that wait for the user's answer (a question or plan approval), not for work.
    private static let claudeUserWaitTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]
    private static let codexUserWaitTool = "request_user_input"
    enum Provider { case codex, claude }

    private let provider: Provider
    private let roots: [URL]
    /// Claude Code's per-process status files (`~/.claude/sessions/<pid>.json`).
    private let sessionStatusRoot: URL?
    /// Orca's Claude profiles (`<profile>/home/sessions` each hold that profile's status files).
    private let claudeProfilesRoot: URL?
    private let claudeWorkRoot: URL?
    /// Transcript and status folders found from running agents' home variables (`AgentHomeDiscovery`).
    private let discoveredRoots: () -> [URL]
    private let discoveredStatusRoots: () -> [URL]
    private let collectionStartedAt: Date
    private let rateDamper: TokenRateDamper
    private let lock = NSLock()
    private var confirmedTokens = 0
    private var claudeUsage: [URL: [String: Int]] = [:]
    private var cumulativeUsage: [URL: Int] = [:]
    private var promptTokens: [URL: Int] = [:]
    private var files: [URL: Session] = [:]
    private var sessionStatuses: [URL: SessionStatus] = [:]
    private var lastFolderRescan = Date.distantPast
    private var nextFolderRescan = Date.distantPast
    private let preciseTimestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let timestamp = ISO8601DateFormatter()

    private struct StatusVersion: Equatable {
        let size: Int?
        let modifiedAt: Date?
    }

    private struct SessionStatus {
        let version: StatusVersion
        let session: (id: String, pid: Int, isWaiting: Bool)?
    }

    /// A command still running after its call returned.
    struct BackgroundCommand {
        /// The call's span, within which the command's process started.
        let span: ClosedRange<Date>
        /// The file a Claude background command writes its output to; its process holds it open.
        var outputPath: String?
    }

    private struct Session {
        let fileNumber: UInt64
        let size: Int
        let modifiedAt: Date
        var offset: Int
        var discardingLine = false
        var hasUnreadBytes = false
        var turns: [String: Date] = [:]
        var completed: [String: Date] = [:]
        /// A prompt row was read after launch, so this transcript's turns are fully known.
        var sawPrompt = false
        /// Claude tool calls of a live turn still waiting for their result, by tool_use id.
        var pendingTools: [String: Date] = [:]
        var computerUseCalls: [String: (turn: String, date: Date)] = [:]
        /// Calls of a live turn waiting for the user's answer: the turn is kept but is not working.
        var awaitingUser: [String: Date] = [:]
        /// Tool calls that may start a background command, by call id: when the call started.
        var commandCalls: [String: Date] = [:]
        /// Commands still running after their call returned (Codex exec session id, Claude background task id):
        /// the call's span, within which the command's process started.
        var backgroundCommands: [String: BackgroundCommand] = [:]
        /// A Codex turn started before launch and still open: it can hold commands but never earns.
        var codexResumedTurn: String?

        var hasOpenCodexTurn: Bool { !turns.isEmpty || codexResumedTurn != nil }

        private func recentComputerUse(at now: Date) -> Bool {
            awaitingUser.isEmpty && computerUseCalls.values.contains {
                $0.date > now.addingTimeInterval(-AgentActivityReader.toolCallLimit)
            }
        }

        /// `isRunning` reports whether a command's process is still alive.
        /// A running command keeps the session working without a time limit; it stops when the process does.
        /// A Codex command counts only while a turn is open; Claude ends the turn and is notified when one finishes.
        func isActive(at now: Date, commandsNeedOpenTurn: Bool = false,
                      isRunning: (BackgroundCommand) -> Bool = { _ in false }) -> Bool {
            if awaitingUser.isEmpty, !commandsNeedOpenTurn || hasOpenCodexTurn,
               backgroundCommands.values.contains(where: isRunning) { return true }
            guard !turns.isEmpty else { return false }
            return (awaitingUser.isEmpty && turns.values.contains { $0 > now.addingTimeInterval(-AgentActivityReader.silenceLimit) })
                || pendingTools.values.contains { $0 > now.addingTimeInterval(-AgentActivityReader.toolCallLimit) }
                || recentComputerUse(at: now)
        }
    }

    /// Live processes and their parents, to find the processes of background commands.
    private let childProcesses: () -> [ChildProcess]
    /// Whether a process holds a file open (`nil`: its open files cannot be listed).
    private let hasOpenFile: (String, Int) -> Bool?
    /// Drops command processes that serve (a dev server, a follower) rather than work.
    private let serviceProbe: ServiceProcessProbe
    /// Transcripts found only by the first walk (written before launch), read deeper than a usual tail.
    private var catchUpReads: Set<URL> = []
    private static let catchUpTail = 64 * maximumRead
    private static let catchUpChunk = 4 * maximumRead
    /// The agent CLI's executable name, the parent of its commands when no session pid is known.
    private var agentName: String { provider == .codex ? "codex" : "claude" }
    /// Rollouts written this long before launch are read once for commands still running.
    private static let launchLookback: TimeInterval = 24 * 60 * 60

    init(provider: Provider, roots: [URL], collectionStartedAt: Date, sessionStatusRoot: URL? = nil,
         claudeProfilesRoot: URL? = nil, claudeWorkRoot: URL? = nil,
         discoveredRoots: @escaping () -> [URL] = { [] }, discoveredStatusRoots: @escaping () -> [URL] = { [] },
         childProcesses: @escaping () -> [ChildProcess] = AgentActivityReader.runningChildProcesses,
         hasOpenFile: @escaping (String, Int) -> Bool? = AgentActivityReader.hasOpenFile,
         serviceProbe: ServiceProcessProbe = ServiceProcessProbe(), rateDamper: TokenRateDamper = TokenRateDamper()) {
        self.rateDamper = rateDamper
        self.provider = provider
        self.roots = roots
        self.sessionStatusRoot = sessionStatusRoot
        self.claudeProfilesRoot = claudeProfilesRoot
        self.claudeWorkRoot = claudeWorkRoot
        self.discoveredRoots = discoveredRoots
        self.discoveredStatusRoots = discoveredStatusRoots
        self.collectionStartedAt = collectionStartedAt
        self.childProcesses = childProcesses
        self.hasOpenFile = hasOpenFile
        self.serviceProbe = serviceProbe
    }

    func read(now: Date = Date()) -> AgentActivityObservation {
        lock.withLock {
            let cutoff = max(collectionStartedAt, now.addingTimeInterval(-Self.toolCallLimit))
            let statuses = readSessionStatuses()
            let candidates: [URL]
            let rescanning = now >= nextFolderRescan || now < lastFolderRescan
            if rescanning {
                // The first walk also finds commands started before launch: Claude's live sessions, recent Codex rollouts.
                let isFirstWalk = lastFolderRescan == .distantPast
                candidates = recentTranscripts(since: isFirstWalk && provider == .codex ? now.addingTimeInterval(-Self.launchLookback) : cutoff,
                                               orNamed: isFirstWalk ? Set(statuses.pids.keys) : [])
                if isFirstWalk {
                    catchUpReads = Set(candidates.filter { Self.fileValues($0)?.contentModificationDate.map { $0 < cutoff } == true })
                }
                lastFolderRescan = now
                nextFolderRescan = now.addingTimeInterval(Self.folderRescanInterval)
            } else {
                candidates = files.compactMap { $0.value.modifiedAt >= cutoff ? $0.key : nil }
            }
            // A transcript running a command, or still being caught up, stays checked however long it has been quiet.
            let running = Set(files.compactMap { url, session in
                !session.backgroundCommands.isEmpty || session.hasUnreadBytes ? url : nil
            })
            // Preserve the cursor and open turn across sleep without polling dormant files.
            // The directory walk includes these files while they still exist.
            var recent = rescanning ? [:] : files.filter {
                provider == .codex && !$0.value.turns.isEmpty && $0.value.modifiedAt < cutoff
            }
            for url in running.union(candidates) {
                recent[url] = readSession(url, now: now, modifiedSince: rescanning || running.contains(url) ? nil : cutoff)
            }
            // Listing processes is only needed for a session running a command, and at most once per poll.
            var children: [ChildProcess]?
            func isRunning(_ command: BackgroundCommand, of url: URL) -> Bool {
                // Claude Work runs commands in a VM the process list cannot see: trust the transcript for a while.
                if isWorkTranscript(url) { return now < command.span.upperBound.addingTimeInterval(Self.toolCallLimit) }
                if children == nil { children = childProcesses() }
                guard let processes = children else { return false }
                // A Claude session's own process is its commands' parent; otherwise any agent CLI process may be.
                let parent = provider == .claude ? statuses.pids[url.deletingPathExtension().lastPathComponent] : nil
                // Process start times are whole seconds.
                let window = command.span.lowerBound.addingTimeInterval(-1)...command.span.upperBound.addingTimeInterval(1)
                return processes.contains { child in
                    guard window.contains(child.startedAt),
                          parent.map({ child.parentPID == $0 }) ?? (child.parentName == agentName) else { return false }
                    return isCommandProcess(child, of: url, command: command)
                        && !serviceProbe.isService(child, among: processes, now: now)
                }
            }
            let isActive = recent.contains { url, session in
                !statuses.waiting.contains(url.deletingPathExtension().lastPathComponent)
                    && session.isActive(at: now, commandsNeedOpenTurn: provider == .codex) { isRunning($0, of: url) }
            }
            // A command whose process has ended stays ended; forget it so its transcript is no longer kept.
            for (url, session) in recent where !session.backgroundCommands.isEmpty && (children != nil || isWorkTranscript(url)) {
                recent[url]?.backgroundCommands = session.backgroundCommands.filter { isRunning($0.value, of: url) }
            }
            files = recent
            return AgentActivityObservation(isActive: isActive, confirmedTokens: confirmedTokens)
        }
    }

    /// Confirms a candidate is the command itself when possible; otherwise the start-time match stands.
    /// A Claude background command holds its output file open. A Codex command's output is a terminal, so it has no
    /// such file; its `CODEX_THREAD_ID` environment value is not read here (`AgentHomes` reads only the home variables).
    private func isCommandProcess(_ child: ChildProcess, of url: URL, command: BackgroundCommand) -> Bool {
        guard let path = command.outputPath, let isOpen = hasOpenFile(path, child.pid) else { return true }
        return isOpen
    }

    private func isWorkTranscript(_ url: URL) -> Bool {
        claudeWorkRoot.map { url.standardizedFileURL.path.hasPrefix($0.standardizedFileURL.path + "/") } == true
    }

    private func recentTranscripts(since cutoff: Date, orNamed names: Set<String> = []) -> [URL] {
        var urls: [URL] = []
        // An old transcript can be resumed without changing its parent directory's modification time.
        // Inspect file timestamps on every discovery pass, but only build URLs for eligible transcripts.
        var retainedNames = names
        if provider == .codex {
            for (url, session) in files where !session.turns.isEmpty {
                retainedNames.insert(url.deletingPathExtension().lastPathComponent)
            }
        }
        // A hardlinked or linked copy of a transcript (Orca mirrors `~/.codex/sessions`) is read once.
        var identities = Set<FileIdentity>()
        for root in uniqueFolders(roots + discoveredRoots()) + workTranscriptRoots() {
            Self.visitTranscripts(in: root.followingRootLink, since: cutoff, orNamed: retainedNames) { url, recent, identity in
                guard identities.insert(identity).inserted else { return }
                if recent || names.contains(url.deletingPathExtension().lastPathComponent)
                    || (provider == .codex && files[url]?.turns.isEmpty == false) {
                    urls.append(url)
                }
            }
        }
        return urls
    }

    /// A physical walk returns the type, timestamp and Finder hidden flag together. Never follow nested symlinks.
    private static func visitTranscripts(in root: URL, since cutoff: Date, orNamed names: Set<String>,
                                         visit: (URL, Bool, FileIdentity) -> Void) {
        root.withUnsafeFileSystemRepresentation { path in
            guard let path else { return }
            var paths = [UnsafeMutablePointer(mutating: path), nil]
            guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return }
            defer { fts_close(tree) }
            while let entry = fts_read(tree) {
                let node = entry.pointee
                guard node.fts_level > 0, node.fts_info == FTS_F || node.fts_info == FTS_D,
                      let info = node.fts_statp else { continue }
                let name = node.fts_path.advanced(by: Int(node.fts_pathlen) - Int(node.fts_namelen))
                if name.pointee == 0x2E || info.pointee.st_flags & UInt32(UF_HIDDEN) != 0 {
                    if node.fts_info == FTS_D { fts_set(tree, entry, FTS_SKIP) }
                    continue
                }
                guard node.fts_info == FTS_F else { continue }
                let stamp = info.pointee.st_mtimespec
                let modified = Double(stamp.tv_sec) + Double(stamp.tv_nsec) / 1_000_000_000
                let recent = modified >= cutoff.timeIntervalSince1970
                guard recent || !names.isEmpty else { continue }
                let filename = String(cString: name)
                guard filename.hasSuffix(".jsonl"), filename.utf8.count > 6,
                      recent || names.contains(String(filename.dropLast(6))) else { continue }
                visit(URL(fileURLWithFileSystemRepresentation: node.fts_path, isDirectory: false, relativeTo: nil), recent,
                      FileIdentity(device: UInt64(bitPattern: Int64(info.pointee.st_dev)), inode: info.pointee.st_ino))
            }
        }
    }

    private static func directories(in folder: URL) -> [URL] {
        let key = URLResourceKey.isDirectoryKey
        let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [key],
                                                                    options: [.skipsHiddenFiles])
        return (entries ?? []).filter { (try? $0.resourceValues(forKeys: [key]).isDirectory) == true }
    }

    private func workTranscriptRoots() -> [URL] {
        guard let claudeWorkRoot else { return [] }
        let directories = Self.directories(in:)
        // Work stores one hidden Claude project directory per local session under account/workspace.
        return directories(claudeWorkRoot).flatMap(directories).flatMap(directories)
            .filter { $0.lastPathComponent.hasPrefix("local_") }
            .map { $0.appending(path: ".claude/projects") }
    }

    /// Live Claude Code sessions: their process ids, and the ids of those blocked on the user (a permission
    /// prompt, a question or another dialog). The transcript shows such a wait only as a running tool call.
    private func readSessionStatuses() -> (waiting: Set<String>, pids: [String: Int]) {
        let profileRoots = claudeProfilesRoot.map { Self.directories(in: $0).map { $0.appending(path: "home/sessions") } } ?? []
        let files = uniqueFolders([sessionStatusRoot].compactMap { $0 } + profileRoots + discoveredStatusRoots()).flatMap {
            (try? FileManager.default.contentsOfDirectory(at: $0,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
        }
        var waiting: Set<String> = []
        var pids: [String: Int] = [:]
        var statuses: [URL: SessionStatus] = [:]
        for file in files where file.pathExtension == "json" {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
            let version = StatusVersion(size: values.fileSize, modifiedAt: values.contentModificationDate)
            // Status files change only when a session changes state; re-parsing them every poll was a large part of its cost.
            let status = sessionStatuses[file].flatMap { $0.version == version ? $0 : nil }
                ?? SessionStatus(version: version, session: Self.statusSession(in: file))
            statuses[file] = status
            // A crashed process leaves its file behind; a resumed session must not stay muted by it.
            guard let session = status.session, let pid = pid_t(exactly: session.pid), pid > 0,
                  kill(pid, 0) == 0 || errno == EPERM else { continue }
            pids[session.id] = session.pid
            if session.isWaiting { waiting.insert(session.id) }
        }
        sessionStatuses = statuses
        return (waiting, pids)
    }

    private static func statusSession(in file: URL) -> (id: String, pid: Int, isWaiting: Bool)? {
        guard let data = try? Data(contentsOf: file),
              let status = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = status["sessionId"] as? String, let pid = status["pid"] as? Int else { return nil }
        return (id, pid, status["status"] as? String == "waiting")
    }

    /// Fresh values without extended attributes, which `attributesOfItem` reads and made each poll costly.
    private static func fileValues(_ url: URL) -> URLResourceValues? {
        var url = url
        url.removeAllCachedResourceValues()
        return try? url.resourceValues(forKeys: [.fileIdentifierKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey])
    }

    private func readSession(_ url: URL, now: Date, modifiedSince cutoff: Date?) -> Session? {
        guard let values = Self.fileValues(url), let number = values.fileIdentifier, let size = values.fileSize,
              let modifiedAt = values.contentModificationDate else { return nil }
        if let cutoff, modifiedAt < cutoff { return nil }
        let cached = files[url]
        if let cached, cached.fileNumber == number, cached.size == size, cached.modifiedAt == modifiedAt,
           !cached.hasUnreadBytes {
            return cached
        }
        let previous = cached.flatMap { $0.fileNumber == number && size >= $0.size
            && (size > $0.size || modifiedAt == $0.modifiedAt) ? $0 : nil }
        let createdAt = values.creationDate
        let recentFile = provider == .claude && createdAt.map { $0 >= collectionStartedAt } == true
        let initialTail = provider == .claude ? 4 * Self.maximumRead : Self.maximumRead
        let catchingUp = catchUpReads.contains(url)
        let offset = previous?.offset ?? (recentFile ? 0 : max(0, size - (catchingUp ? Self.catchUpTail : initialTail)))
        var session = Session(fileNumber: number, size: size, modifiedAt: modifiedAt, offset: offset)
        guard size > offset, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let count = min(size - offset, catchingUp ? Self.catchUpChunk : Self.maximumRead)
        session.hasUnreadBytes = offset + count < size
        if !session.hasUnreadBytes { catchUpReads.remove(url) }
        guard (try? handle.seek(toOffset: UInt64(offset))) != nil,
              let data = try? handle.read(upToCount: count), data.count == count else { return nil }

        var start = data.startIndex
        session.turns = previous?.turns ?? [:]
        session.codexResumedTurn = previous?.codexResumedTurn
        session.completed = previous?.completed ?? [:]
        session.sawPrompt = previous?.sawPrompt ?? false
        session.pendingTools = previous?.pendingTools ?? [:]
        session.computerUseCalls = previous?.computerUseCalls ?? [:]
        session.awaitingUser = previous?.awaitingUser ?? [:]
        session.commandCalls = previous?.commandCalls ?? [:]
        session.backgroundCommands = previous?.backgroundCommands ?? [:]
        if previous?.discardingLine == true || (previous == nil && offset > 0) {
            guard let newline = data.nextLineFeed(from: start) else {
                session.offset += data.count
                session.discardingLine = true
                return session
            }
            start = data.index(after: newline)
        }
        func record(_ line: Data) {
            autoreleasepool {
                switch provider {
                case .codex:
                    if line.range(of: Self.codexEventMarker) != nil {
                        recordCodex(line, at: url, now: now, session: &session)
                    } else if line.range(of: Self.codexCallMarker) != nil
                                || line.range(of: Self.codexCustomCallMarker) != nil {
                        recordCodexFunctionCall(line, now: now, session: &session)
                    }
                case .claude:
                    if Self.claudeRowMarkers.contains(where: { line.range(of: $0) != nil }) {
                        recordClaude(line, at: url, now: now, session: &session)
                    }
                }
            }
        }
        while let newline = data.nextLineFeed(from: start) {
            record(data[start..<newline])
            start = data.index(after: newline)
        }
        // One row fills the whole read: read it to its end if it is complete and not too long.
        var wholeRow: Data?
        if start == data.startIndex, session.hasUnreadBytes {
            wholeRow = Self.row(in: handle, from: UInt64(offset), size: size)
            wholeRow.map(record)
        }
        session.completed = session.completed.filter { now.timeIntervalSince($0.value) <= Self.finalUsageGrace }
        session.pendingTools = session.pendingTools.filter { now.timeIntervalSince($0.value) < Self.toolCallLimit }
        if provider == .claude {
            session.awaitingUser = session.awaitingUser.filter { now.timeIntervalSince($0.value) < Self.toolCallLimit }
        }
        session.computerUseCalls = session.computerUseCalls.filter { now.timeIntervalSince($0.value.date) < Self.toolCallLimit }
        // Keep a quiet turn available for attribution without treating it as active.
        session.turns = session.turns.filter {
            provider == .codex || now.timeIntervalSince($0.value) < Self.silenceLimit
                || !session.pendingTools.isEmpty || !session.awaitingUser.isEmpty
                || (provider == .claude && $0.key == Self.foregroundTurn) || !session.backgroundCommands.isEmpty
        }
        if let wholeRow {
            session.offset += wholeRow.count + 1
            session.hasUnreadBytes = session.offset < size
        } else if start == data.startIndex, session.hasUnreadBytes, size - offset > Self.maximumRow {
            // Skip an oversized JSONL row in chunks without losing the preceding turn. A shorter row without its line
            // feed yet is still being written: read it again on the next poll.
            session.offset += count
            session.discardingLine = true
        } else {
            session.offset += start
            // An unfinished long row is read again once the file changes, not on every poll.
            if start == data.startIndex, session.hasUnreadBytes { session.hasUnreadBytes = false }
        }
        return session
    }

    private func recordCodex(_ line: Data, at url: URL, now: Date, session: inout Session) {
        guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              row["type"] as? String == "event_msg",
              let payload = row["payload"] as? [String: Any], let kind = payload["type"] as? String else { return }
        let id = (payload["turn_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let date = (row["timestamp"] as? String).flatMap {
            preciseTimestamp.date(from: $0) ?? timestamp.date(from: $0)
        }
        let completed = kind == "task_complete" || kind == "turn_complete"
        if completed || kind == "turn_aborted" {
            guard let endedTurn = id ?? session.turns.keys.first ?? session.codexResumedTurn,
                  session.turns[endedTurn] != nil || session.codexResumedTurn == endedTurn else { return }
            session.awaitingUser.removeAll()
            // A command still running is kept: the next turn may wait for it.
            session.commandCalls.removeAll()
            if session.codexResumedTurn == endedTurn {
                session.codexResumedTurn = nil
                session.turns.removeValue(forKey: Self.resumedTurn)
            }
            session.computerUseCalls = session.computerUseCalls.filter { $0.value.turn != endedTurn }
            if let last = session.turns.removeValue(forKey: endedTurn), completed,
               let date, date >= last, date.timeIntervalSince(last) < Self.toolCallLimit {
                session.completed[endedTurn] = date
            }
            return
        }

        if kind == "item_completed", let item = payload["item"] as? [String: Any],
           item["type"] as? String == "CommandExecution", let process = item["process_id"] as? String {
            session.backgroundCommands.removeValue(forKey: process)
        }

        if kind == "token_count", let info = payload["info"] as? [String: Any],
           let total = Self.usageTokens(info["total_token_usage"]),
           let call = Self.usageTokens(info["last_token_usage"]) {
            let previous = cumulativeUsage[url]
            cumulativeUsage[url] = max(previous ?? 0, total.input + min(total.output, Int.max - total.input))
            // A repeated usage row (the same running total) is not a new call.
            let isNewCall = previous.map { total.input + min(total.output, Int.max - total.input) > $0 } ?? true
            let previousPrompt = promptTokens[url]
            if isNewCall { promptTokens[url] = call.input }
            if isNewCall, let date, date >= collectionStartedAt, date.timeIntervalSince(now) <= 2,
               isEligibleUsage(at: date, turnID: id, session: session) {
                // What the call added to the conversation; unknown for the first call seen.
                let growth = previousPrompt.map { max(0, call.input - $0) } ?? 0
                let earned = rateDamper.credit(call.output + min(growth / Self.codexGrowthDivisor, Int.max - call.output), at: date)
                confirmedTokens += min(earned, Int.max - confirmedTokens)
            }
        }

        let started = kind == "task_started" || kind == "turn_started"
        if started, let id, let date, date < collectionStartedAt {
            session.codexResumedTurn = id
            return
        }
        guard let date, date >= collectionStartedAt, date.timeIntervalSince(now) <= 2 else { return }
        if started, let id {
            // A rollout represents one thread. Parallel threads have separate rollouts.
            session.codexResumedTurn = nil
            if session.turns[id] == nil {
                session.computerUseCalls.removeAll()
                session.awaitingUser.removeAll()
            }
            session.turns = [id: date]
        } else if let turnID = id ?? (session.turns.count == 1 ? session.turns.keys.first : nil),
                  let last = session.turns[turnID], date >= last,
                  date.timeIntervalSince(last) < Self.toolCallLimit || Self.codexWorkEvents.contains(kind) {
            session.turns[turnID] = date
        } else if let resumed = session.codexResumedTurn, (id ?? resumed) == resumed, Self.codexWorkEvents.contains(kind) {
            // Launched mid-turn, as Claude's resumed turn: it animates but never earns (isEligibleUsage skips this key).
            session.turns[Self.resumedTurn] = date
        }
    }

    // Only fresh work can revive a quiet turn. Usage snapshots and thread metadata alone cannot.
    private static let codexWorkEvents: Set<String> = [
        "agent_message", "agent_reasoning", "agent_reasoning_raw_content",
        "exec_command_begin", "exec_command_end", "item_started", "item_completed"
    ]

    private func recordCodexFunctionCall(_ line: Data, now: Date, session: inout Session) {
        guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              row["type"] as? String == "response_item",
              let payload = row["payload"] as? [String: Any], let kind = payload["type"] as? String,
              let id = payload["call_id"] as? String,
              let date = (row["timestamp"] as? String).flatMap({ preciseTimestamp.date(from: $0) ?? timestamp.date(from: $0) }),
              date.timeIntervalSince(now) <= 2 else { return }
        // Commands are tracked from rows written before launch too: their process says whether they still run.
        if kind == "function_call" || kind == "custom_tool_call", session.hasOpenCodexTurn {
            session.commandCalls[id] = date
        } else if kind == "function_call_output" || kind == "custom_tool_call_output" {
            let started = session.commandCalls.removeValue(forKey: id) ?? date
            for (process, isRunning) in Self.codexExecSessions(in: payload["output"]) {
                if !isRunning {
                    session.backgroundCommands.removeValue(forKey: process)
                } else if session.hasOpenCodexTurn, session.backgroundCommands[process] == nil {
                    session.backgroundCommands[process] = BackgroundCommand(span: min(started, date)...date)
                }
            }
        }
        guard date >= collectionStartedAt else { return }
        if kind == "function_call" || kind == "custom_tool_call",
           let (turn, last) = session.turns.first, date >= last {
            session.turns[turn] = date
        }
        if kind == "function_call" {
            let name = payload["name"] as? String
            if name == Self.codexUserWaitTool, !session.turns.isEmpty {
                session.awaitingUser[id] = date
            } else if name == "js", payload["namespace"] as? String == "mcp__cua_repl",
                      session.turns.count == 1, let (turn, last) = session.turns.first,
                      date >= last, date.timeIntervalSince(last) < Self.toolCallLimit {
                session.computerUseCalls[id] = (turn, date)
                session.turns[turn] = date
            }
        } else if kind == "function_call_output" {
            if let call = session.computerUseCalls.removeValue(forKey: id),
               date.timeIntervalSince(call.date) < Self.toolCallLimit,
               let last = session.turns[call.turn], date >= last {
                session.turns[call.turn] = date
            }
            if session.awaitingUser.removeValue(forKey: id) != nil {
                for (key, last) in session.turns where date >= last { session.turns[key] = date }
            }
        }
    }

    private static let runningProcessPattern = try! NSRegularExpression(pattern: #"Process running with session ID (\d+)"#)

    /// Exec sessions reported by a Codex tool output, and whether each is still running.
    /// Code mode returns JSON chunks (`session_id`, plus `exit_code` once it ends); plain calls return text.
    private static func codexExecSessions(in output: Any?) -> [(String, Bool)] {
        let texts = (output as? String).map { [$0] }
            ?? (output as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
        return texts.flatMap { text -> [(String, Bool)] in
            if text.first == "{", let chunk = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
                guard let id = (chunk["session_id"] as? Int).map(String.init) ?? chunk["session_id"] as? String else { return [] }
                return [(id, chunk["exit_code"] == nil)]
            }
            let range = NSRange(text.startIndex..., in: text)
            return runningProcessPattern.matches(in: text, range: range).compactMap {
                Range($0.range(at: 1), in: text).map { (String(text[$0]), true) }
            }
        }
    }

    private func isEligibleUsage(at date: Date, turnID: String?, session: Session) -> Bool {
        let usageWindow = provider == .codex ? Self.toolCallLimit : Self.silenceLimit
        if let turnID {
            if let started = session.turns[turnID], date >= started, date.timeIntervalSince(started) < usageWindow { return true }
            if let completed = session.completed[turnID], date >= completed {
                return date.timeIntervalSince(completed) <= Self.finalUsageGrace
            }
            return false
        }
        let active = session.turns.filter { $0.key != Self.resumedTurn }.values.filter { date >= $0 && date.timeIntervalSince($0) < usageWindow }
        if !active.isEmpty { return active.count == 1 }
        return session.completed.values.filter { date >= $0 && date.timeIntervalSince($0) <= Self.finalUsageGrace }.count == 1
    }

    /// The row starting at `offset`, without its line feed, or nil when it is unfinished or longer than `maximumRow`.
    private static func row(in handle: FileHandle, from offset: UInt64, size: Int) -> Data? {
        guard (try? handle.seek(toOffset: offset)) != nil else { return nil }
        var row = Data()
        while row.count <= maximumRow, Int(offset) + row.count < size {
            guard let chunk = try? handle.read(upToCount: maximumRead), !chunk.isEmpty else { return nil }
            if let newline = chunk.firstIndex(of: 0x0A) {
                row.append(chunk[chunk.startIndex..<newline])
                return row.count <= maximumRow ? row : nil
            }
            row.append(chunk)
        }
        return nil
    }

    private static let claudeRowMarkers = ["user", "assistant", "system", "api-request"].map {
        Data(("\"" + $0 + "\"").utf8)
    }

    private func recordClaude(_ line: Data, at url: URL, now: Date, session: inout Session) {
        guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let kind = row["type"] as? String,
              let text = row["timestamp"] as? String,
              let date = preciseTimestamp.date(from: text) ?? timestamp.date(from: text),
              date.timeIntervalSince(now) <= 2 else { return }
        recordClaudeBackground(row, kind: kind, date: date, session: &session)
        guard date >= collectionStartedAt else { return }

        // A Claude transcript has one foreground turn. Tool results are also
        // written as user rows, so require explicit prompt-origin metadata.
        let turn = Self.foregroundTurn
        // A background subagent (its own sidechain transcript) and the turn its report starts are
        // delegated work: they dance and earn like the prompt that delegated them.
        let delegated = row["isSidechain"] as? Bool == true
            || (row["origin"] as? [String: Any])?["handback"] as? Bool == true
        // `/loop`, scheduled wake-ups and a message from another session start a turn with a meta, system-sourced
        // prompt: work like a notification.
        let scheduled = ["scheduled", "peer"].contains(row["turnOrigin"] as? String ?? "")
        if kind == "user", row["isMeta"] as? Bool != true || delegated || scheduled,
           row["toolUseResult"] == nil, row["sourceToolAssistantUUID"] == nil,
           let promptID = row["promptId"] as? String, !promptID.isEmpty {
            session.sawPrompt = true
            session.pendingTools.removeAll()
            session.awaitingUser.removeAll()
            session.turns.removeValue(forKey: Self.resumedTurn)
            let origin = row["turnOrigin"] as? String
            let source = row["promptSource"] as? String
            session.commandCalls.removeAll()
            // A finished background command wakes Claude with a notification turn: it is work like a prompt.
            let notified = origin == "task_notification"
            if delegated || notified || scheduled
                || (source != "system" && (origin == "human" || origin == "sdk" || source == "typed" || source == "sdk")) {
                session.turns[turn] = date
                session.completed.removeValue(forKey: turn)
            }
            return
        }

        if kind == "user" {
            // A returned tool call is the turn's next sign of life after a silent run.
            let returned = Self.contentIDs(row, type: "tool_result", key: "tool_use_id")
                .filter { (session.pendingTools.removeValue(forKey: $0) != nil) || (session.awaitingUser.removeValue(forKey: $0) != nil) }
            if !returned.isEmpty {
                for (key, last) in session.turns where date >= last { session.turns[key] = date }
            }
            return
        }

        if kind == "system", let subtype = row["subtype"] as? String,
           subtype == "turn_duration" || (subtype == "stop_hook_summary" && row["preventedContinuation"] as? Bool != true) {
            completeClaudeTurn(at: date, session: &session)
            return
        }

        guard kind == "assistant" || kind == "api-request" else { return }
        if kind == "assistant", row["isApiErrorMessage"] as? Bool == true {
            session.turns.removeValue(forKey: turn)
            session.pendingTools.removeAll()
            session.awaitingUser.removeAll()
            return
        }

        if let message = row["message"] as? [String: Any], let id = message["id"] as? String,
           !id.isEmpty, let usage = message["usage"] as? [String: Any] {
            // Output only: with the cache off, `input_tokens` holds the whole prompt on every call.
            let total = max(0, usage["output_tokens"] as? Int ?? 0)
            let previous = claudeUsage[url]?[id] ?? 0
            claudeUsage[url, default: [:]][id] = max(previous, total)
            if isEligibleUsage(at: date, turnID: turn, session: session) {
                let earned = rateDamper.credit(max(0, total - previous), at: date)
                confirmedTokens += min(earned, Int.max - confirmedTokens)
            }
            if let reason = message["stop_reason"] as? String,
               ["end_turn", "stop_sequence", "max_tokens", "refusal"].contains(reason) {
                completeClaudeTurn(at: date, session: &session)
                return
            }
        }

        if let last = session.turns[turn], date >= last {
            session.turns[turn] = date
        } else if kind == "assistant", !session.sawPrompt, session.turns[turn] == nil {
            // Launched mid-turn: the prompt predates this reader, so the turn only animates and never
            // earns (isEligibleUsage looks at the foreground key alone).
            session.turns[Self.resumedTurn] = date
        }
        // Only a call made by a live turn may hold it open while the tool runs.
        if kind == "assistant", session.turns.values.contains(date) {
            for block in Self.contentBlocks(row) where block["type"] as? String == "tool_use" {
                guard let id = block["id"] as? String else { continue }
                if Self.claudeUserWaitTools.contains(block["name"] as? String ?? "") {
                    session.awaitingUser[id] = date
                } else {
                    session.pendingTools[id] = date
                }
            }
        }
    }

    private static let outputPathPattern = try! NSRegularExpression(pattern: #"Output is being written to: (\S+?\.output)"#)

    /// The output file a background Bash result names.
    private static func outputPath(in row: [String: Any], toolUseID: String) -> String? {
        let result = contentBlocks(row).first { $0["type"] as? String == "tool_result" && $0["tool_use_id"] as? String == toolUseID }
        let content = result?["content"]
        let text = (content as? String) ?? (content as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
        let range = NSRange(text.startIndex..., in: text)
        guard let match = outputPathPattern.firstMatch(in: text, range: range),
              let path = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[path])
    }

    private static let taskIDPattern = try! NSRegularExpression(pattern: "<task-id>([^<]+)</task-id>")

    /// Background task ids a Claude task notification reports as finished.
    private static func notifiedTaskIDs(_ row: [String: Any]) -> [String] {
        let content = (row["message"] as? [String: Any])?["content"]
        let texts = (content as? String).map { [$0] } ?? (content as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
        return texts.flatMap { text in
            taskIDPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
                Range($0.range(at: 1), in: text).map { String(text[$0]) }
            }
        }
    }

    private static func contentIDs(_ row: [String: Any], type: String, key: String) -> [String] {
        contentBlocks(row).compactMap { $0["type"] as? String == type ? $0[key] as? String : nil }
    }

    private static func contentBlocks(_ row: [String: Any]) -> [[String: Any]] {
        (row["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
    }

    /// Background Bash commands are tracked from every row, including ones written before launch:
    /// the command's process, not the transcript's age, says whether it still runs.
    private func recordClaudeBackground(_ row: [String: Any], kind: String, date: Date, session: inout Session) {
        if kind == "assistant" {
            // Any Bash call may end in the background: `run_in_background`, or a foreground call Claude Code moves
            // there after its timeout (or a subagent's 180 s cap). Only the result's task id says which.
            for block in Self.contentBlocks(row) where block["type"] as? String == "tool_use" && block["name"] as? String == "Bash" {
                // A dev server or log follower is left running, not worked on.
                if let command = (block["input"] as? [String: Any])?["command"] as? String, Self.isServiceCommand(command) { continue }
                if let id = block["id"] as? String { session.commandCalls[id] = date }
            }
        } else if kind == "user", row["toolUseResult"] != nil {
            let task = (row["toolUseResult"] as? [String: Any])?["backgroundTaskId"] as? String
            for id in Self.contentIDs(row, type: "tool_result", key: "tool_use_id") {
                if let started = session.commandCalls.removeValue(forKey: id), let task {
                    session.backgroundCommands[task] = BackgroundCommand(span: started...max(started, date),
                                                                         outputPath: Self.outputPath(in: row, toolUseID: id))
                }
            }
        } else if kind == "user", row["turnOrigin"] as? String == "task_notification" {
            for task in Self.notifiedTaskIDs(row) { session.backgroundCommands.removeValue(forKey: task) }
        }
    }

    private func completeClaudeTurn(at date: Date, session: inout Session) {
        let turn = Self.foregroundTurn
        session.pendingTools.removeAll()
        session.awaitingUser.removeAll()
        session.turns.removeValue(forKey: Self.resumedTurn)
        if let last = session.turns[turn], date >= last {
            session.turns.removeValue(forKey: turn)
            if date.timeIntervalSince(last) < Self.silenceLimit { session.completed[turn] = date }
        }
    }

    /// Earning must not depend on the user's cache settings, which only move input between fields: Claude earns its
    /// output, Codex its output plus a third of what each call added to the conversation, measured from the whole
    /// prompt (`input_tokens`, cached or not). A third keeps a minute of either agent about even (spec 2026-12-15).
    static let codexGrowthDivisor = 3

    private static func usageTokens(_ value: Any?) -> (input: Int, output: Int)? {
        guard let usage = value as? [String: Any],
              let input = usage["input_tokens"] as? Int, input >= 0,
              let output = usage["output_tokens"] as? Int, output >= 0 else { return nil }
        return (input, output)
    }
}

extension URL {
    /// `FileManager.enumerator` does not descend into a root that is itself a symbolic link (a linked
    /// `~/.claude/projects`), so such a root is enumerated at its destination.
    var followingRootLink: URL {
        (try? resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true ? resolvingSymlinksInPath() : self
    }
}

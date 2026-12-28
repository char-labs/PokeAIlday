import Foundation
import SQLite3

/// Reads the turns of Antigravity, Gemini CLI, Copilot CLI, OpenCode and Cursor from the records they keep on this Mac
/// (spec 2026-12-28-more-agent-usage-sources). Text is only measured, never kept.
final class OtherAgentActivityReader {
    private static let silenceLimit: TimeInterval = 60
    private static let toolCallLimit: TimeInterval = 11 * 60
    private static let folderRescanInterval: TimeInterval = 3
    private static let databaseInterval: TimeInterval = 1
    private static let maximumRead = 64 * 1024 * 1024
    /// Calls that wait for the user's answer, not for work.
    private static let userWaitTools: Set<String> = ["ask_user", "exit_plan_mode", "ask_question"]

    private struct Turn {
        var last: Date
        var isOpen = true
        /// False for a turn whose prompt predates this reader: it animates but never earns.
        var earns: Bool
        var pendingTools = 0
        var credited: [String: Int] = [:]
        /// Cursor: how each answer was last seen, "loading", "ended" or "".
        var states: [String: String] = [:]
    }

    private enum Format { case gemini, antigravity, copilot }

    private struct Transcript {
        let format: Format
        var offset: Int
        var size: Int
        var modifiedAt: Date
        /// Created after launch, so every row in it is new.
        let isNew: Bool
    }

    private struct Database {
        enum Kind { case openCode, cursor }
        let kind: Kind
        var version: [FileVersion] = []
        var nextRead = Date.distantPast
        /// OpenCode: the version of each row already read, by message id.
        var rows: [String: Int64] = [:]
        /// Cursor: the last row read; nil until the first look, which only marks where the history ends.
        var lastRow: Int64?
        /// Cursor: answers read lately. One can be rewritten in place while it streams.
        var recentAnswers: [String: Date] = [:]
    }

    private struct FileVersion: Equatable {
        let size: Int
        let modifiedAt: Date
    }

    private let home: URL
    private let startedAt: Date
    private let rateDamper: TokenRateDamper
    /// Copilot CLI folders moved with `COPILOT_HOME` (`AgentHomeDiscovery`).
    private let copilotHomes: () -> [URL]
    private let lock = NSLock()
    private var turns: [String: Turn] = [:]
    private var transcripts: [URL: Transcript] = [:]
    private var databases: [URL: Database] = [:]
    private var lastFolderRescan: Date?
    private var confirmedTokens = 0
    private let preciseTimestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let timestamp = ISO8601DateFormatter()

    init(home: URL, collectionStartedAt: Date, rateDamper: TokenRateDamper = TokenRateDamper(),
         copilotHomes: @escaping () -> [URL] = { [] }) {
        self.home = home
        self.copilotHomes = copilotHomes
        // Antigravity rows carry whole seconds.
        startedAt = Date(timeIntervalSince1970: collectionStartedAt.timeIntervalSince1970.rounded(.down))
        self.rateDamper = rateDamper
    }

    func read(now: Date = Date()) -> AgentActivityObservation {
        lock.withLock {
            if lastFolderRescan.map({ now >= $0.addingTimeInterval(Self.folderRescanInterval) || now < $0 }) ?? true {
                rescan()
                lastFolderRescan = now
            }
            for (url, transcript) in transcripts where transcript.modifiedAt > now.addingTimeInterval(-Self.toolCallLimit) {
                readTranscript(url, now: now)
            }
            for url in databases.keys { readDatabase(url, now: now) }
            let isActive = turns.values.contains {
                $0.isOpen && now.timeIntervalSince($0.last) < ($0.pendingTools > 0 ? Self.toolCallLimit : Self.silenceLimit)
            }
            return AgentActivityObservation(isActive: isActive, confirmedTokens: confirmedTokens)
        }
    }

    // MARK: - Finding records

    // ponytail: default folders only; read GEMINI_CLI_HOME or XDG_DATA_HOME through AgentHomes if someone moves them.
    private func rescan() {
        let isFirst = lastFolderRescan == nil
        var identities = Set<FileIdentity>()
        func add(_ url: URL, _ format: Format) {
            guard let identity = url.fileIdentity, identities.insert(identity).inserted,
                  let version = Self.version(url) else { return }
            if transcripts[url] == nil {
                // What is there at the first look is history.
                transcripts[url] = Transcript(format: format, offset: isFirst ? version.size : 0, size: isFirst ? version.size : -1,
                                              modifiedAt: version.modifiedAt, isNew: !isFirst)
            } else {
                transcripts[url]?.modifiedAt = version.modifiedAt
            }
        }
        for project in Self.entries(home.appending(path: ".gemini/tmp")) {
            for chat in Self.entries(project.appending(path: "chats")) {
                // A subagent's chat is in a folder named for its parent session.
                for file in chat.pathExtension == "jsonl" ? [chat] : Self.entries(chat) where file.pathExtension == "jsonl" {
                    add(file, .gemini)
                }
            }
        }
        let antigravity = ["", "-cli", "-ide", "-insiders", "-acp"].map { home.appending(path: ".gemini/antigravity" + $0) }
            + Self.entries(home.appending(path: "Library/Application Support/orca/agy-sessions"))
        for conversation in antigravity.flatMap({ Self.entries($0.appending(path: "brain")) }) {
            add(conversation.appending(path: ".system_generated/logs/transcript_full.jsonl"), .antigravity)
        }
        for session in ([home.appending(path: ".copilot")] + copilotHomes()).flatMap({ Self.entries($0.appending(path: "session-state")) }) {
            add(session.appending(path: "events.jsonl"), .copilot)
        }
        for file in Self.entries(home.appending(path: ".local/share/opencode"))
        where file.pathExtension == "db" && file.lastPathComponent.hasPrefix("opencode") && databases[file] == nil {
            databases[file] = Database(kind: .openCode)
        }
        let cursor = home.appending(path: "Library/Application Support/Cursor/User/globalStorage/state.vscdb")
        if databases[cursor] == nil, Self.version(cursor) != nil { databases[cursor] = Database(kind: .cursor) }
    }

    private static func entries(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { folder.appending(path: $0) }
    }

    private static func version(_ url: URL) -> FileVersion? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        let modified = TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000
        return FileVersion(size: Int(info.st_size), modifiedAt: Date(timeIntervalSince1970: modified))
    }

    // MARK: - Turns

    private func prompt(_ session: String, at date: Date) {
        var turn = turns[session] ?? Turn(last: date, earns: true)
        turn.last = max(turn.last, date)
        turn.isOpen = true
        turn.earns = true
        turn.pendingTools = 0
        turns[session] = turn
    }

    /// `tokens` is the answer's total so far; the same answer can be written again as it grows.
    private func answer(_ session: String, id: String, tokens: Int, pendingTools: Int, ends: Bool, isNew: Bool, at date: Date) {
        var turn = turns[session] ?? Turn(last: date, earns: isNew)
        let previous = turn.credited[id] ?? 0
        turn.credited[id] = max(previous, tokens)
        if turn.earns {
            confirmedTokens += min(rateDamper.credit(max(0, tokens - previous), at: date), Int.max - confirmedTokens)
        }
        turn.last = max(turn.last, date)
        turn.pendingTools = pendingTools
        turn.isOpen = !ends
        turns[session] = turn
    }

    /// About four bytes a token, for answers recorded without a count.
    private static func estimatedTokens(_ written: [Any?]) -> Int {
        let bytes = written.reduce(0) { total, value in
            if let text = value as? String { return total + text.utf8.count }
            guard let value, JSONSerialization.isValidJSONObject(value),
                  let data = try? JSONSerialization.data(withJSONObject: value) else { return total }
            return total + data.count
        }
        return (bytes + 3) / 4
    }

    /// Antigravity CLI 1.4.8 writes its counts as text.
    private static func count(_ value: Any?) -> Int {
        min(max(0, (value as? NSNumber)?.intValue ?? (value as? String).flatMap { Int($0) } ?? 0), 100_000_000)
    }

    /// ISO 8601 text or milliseconds since 1970.
    private func date(_ value: Any?) -> Date? {
        if let text = value as? String { return preciseTimestamp.date(from: text) ?? timestamp.date(from: text) }
        return (value as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1_000) }
    }

    // MARK: - JSON Lines (Gemini CLI, Antigravity, Copilot CLI)

    private func readTranscript(_ url: URL, now: Date) {
        guard var transcript = transcripts[url] else { return }
        guard let version = Self.version(url) else { transcripts[url] = nil; return }
        guard version.size != transcript.size || version.modifiedAt != transcript.modifiedAt else { return }
        // A rewritten file is read again; answers already counted keep their total.
        if version.size < transcript.offset { transcript.offset = 0 }
        transcript.size = version.size
        transcript.modifiedAt = version.modifiedAt
        defer { transcripts[url] = transcript }
        guard version.size > transcript.offset else { return }
        if version.size - transcript.offset > Self.maximumRead { transcript.offset = version.size - Self.maximumRead }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: UInt64(transcript.offset))) != nil,
              let data = try? handle.read(upToCount: version.size - transcript.offset) else { return }
        // A row can be written again long after its own time, so the file says when the work was last seen.
        let seen = min(version.modifiedAt, now)
        var start = data.startIndex
        while let newline = data.nextLineFeed(from: start) {
            autoreleasepool {
                if let row = try? JSONSerialization.jsonObject(with: data[start..<newline]) as? [String: Any] {
                    switch transcript.format {
                    case .gemini: recordGemini(row, session: url.path, isNew: transcript.isNew, at: seen)
                    case .antigravity: recordAntigravity(row, session: url.path, isNew: transcript.isNew, at: seen)
                    case .copilot: recordCopilot(row, file: url.path, isNew: transcript.isNew, at: seen)
                    }
                }
            }
            start = data.index(after: newline)
        }
        transcript.offset += start - data.startIndex
    }

    private func recordGemini(_ row: [String: Any], session: String, isNew: Bool, at seen: Date) {
        guard let id = row["id"] as? String, let written = date(row["timestamp"]), written >= startedAt else { return }
        switch row["type"] as? String {
        case "user":
            // Tool results are also written as user rows, and so is the context Gemini CLI adds when it opens.
            let parts = row["content"] as? [[String: Any]] ?? []
            if !parts.contains(where: { $0["functionResponse"] != nil || ($0["text"] as? String)?.hasPrefix("<session_context>") == true }) {
                prompt(session, at: seen)
            }
        case "gemini":
            let tokens = row["tokens"] as? [String: Any]
            let calls = row["toolCalls"] as? [[String: Any]] ?? []
            let running = calls.filter { !["success", "error", "cancelled"].contains($0["status"] as? String ?? "") }
            answer(session, id: id, tokens: Self.count(tokens?["output"]) + Self.count(tokens?["thoughts"]), pendingTools: running.count,
                   ends: calls.isEmpty ? tokens != nil : Self.waitsForUser(running), isNew: isNew, at: seen)
        case "error":
            turns[session]?.isOpen = false
        default:
            break
        }
    }

    private func recordAntigravity(_ row: [String: Any], session: String, isNew: Bool, at seen: Date) {
        guard let step = row["step_index"] as? Int, let written = date(row["created_at"]), written >= startedAt else { return }
        let status = row["status"] as? String
        switch row["type"] as? String {
        case "USER_INPUT":
            prompt(session, at: seen)
        case "PLANNER_RESPONSE":
            let calls = row["tool_calls"] as? [[String: Any]] ?? []
            // Versions before October 2026 leave the count out.
            let tokens = row["output_tokens"] == nil ? Self.estimatedTokens([row["content"], row["thinking"], row["tool_calls"]])
                : Self.count(row["output_tokens"])
            answer(session, id: "\(step)", tokens: tokens, pendingTools: calls.count,
                   ends: status == "CANCELED" || (status != "RUNNING" && (calls.isEmpty || Self.waitsForUser(calls))), isNew: isNew, at: seen)
        default:
            // One row for each finished tool call; SYSTEM rows are the tool's own notices.
            guard row["source"] as? String == "MODEL", status != "RUNNING", var turn = turns[session] else { return }
            turn.pendingTools = max(0, turn.pendingTools - 1)
            turn.isOpen = true
            turn.last = max(turn.last, seen)
            turns[session] = turn
        }
    }

    private func recordCopilot(_ row: [String: Any], file: String, isNew: Bool, at seen: Date) {
        guard let data = row["data"] as? [String: Any], let written = date(row["timestamp"]) else { return }
        // A subagent has its own turns in the same file.
        let session = file + ((row["agentId"] as? String).map { "#" + $0 } ?? "")
        guard written >= startedAt else {
            // A moved folder can be found late, with a turn from before launch in it: that turn never earns.
            if turns[session] == nil { turns[session] = Turn(last: written, isOpen: false, earns: false) }
            return
        }
        switch row["type"] as? String {
        case "user.message":
            prompt(session, at: seen)
        case "session.usage_record":
            let usage = data["usage"] as? [String: Any]
            guard let id = usage?["apiCallId"] as? String ?? (usage?["accounting"] as? [String: Any])?["usageId"] as? String else { return }
            // Thinking is part of the output count.
            answer(session, id: id, tokens: Self.count(usage?["outputTokens"]), pendingTools: turns[session]?.pendingTools ?? 0,
                   ends: turns[session]?.isOpen == false, isNew: isNew, at: seen)
        case "assistant.message":
            let calls = data["toolRequests"] as? [[String: Any]] ?? []
            // The count is here when there is no usage record; both name the same call, so it is counted once.
            guard let id = data["apiCallId"] as? String ?? data["messageId"] as? String else { return }
            answer(session, id: id, tokens: Self.count(data["outputTokens"]), pendingTools: calls.count,
                   ends: calls.isEmpty || Self.waitsForUser(calls), isNew: isNew, at: seen)
        case "permission.requested":
            turns[session]?.isOpen = false
        case "permission.completed", "tool.execution_complete":
            // Both can follow an abort, which leaves nothing pending.
            guard var turn = turns[session], turn.pendingTools > 0 else { return }
            if row["type"] as? String == "tool.execution_complete" { turn.pendingTools -= 1 }
            turn.isOpen = true
            turn.last = max(turn.last, seen)
            turns[session] = turn
        case "abort", "session.error", "session.shutdown":
            for key in turns.keys where key == session || key.hasPrefix(session + "#") {
                turns[key]?.isOpen = false
                turns[key]?.pendingTools = 0
            }
        default:
            break
        }
    }

    private static func waitsForUser(_ calls: [[String: Any]]) -> Bool {
        calls.contains { userWaitTools.contains($0["name"] as? String ?? "") }
    }

    // MARK: - SQLite (OpenCode, Cursor)

    private func readDatabase(_ url: URL, now: Date) {
        guard var database = databases[url], now >= database.nextRead || now < database.nextRead.addingTimeInterval(-Self.databaseInterval)
        else { return }
        // Writes go to the log beside the database first.
        let version = [url, URL(fileURLWithPath: url.path + "-wal")].compactMap(Self.version)
        guard !version.isEmpty else { databases[url] = nil; return }
        guard version != database.version else { return }
        database.nextRead = now.addingTimeInterval(Self.databaseInterval)
        defer { databases[url] = database }

        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let handle else { return }
        // Never make the agent wait; a busy database is read at the next look.
        sqlite3_busy_timeout(handle, 50)
        let isRead = switch database.kind {
        case .openCode: readOpenCode(handle, url: url, database: &database, now: now)
        case .cursor: readCursor(handle, url: url, database: &database, now: now)
        }
        if isRead { database.version = version }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Calls `row` for each row; false when the query could not run to its end.
    private static func query(_ handle: OpaquePointer, _ sql: String, number: Int64? = nil, text: String? = nil,
                              row: (OpaquePointer) -> Void) -> Bool {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return false }
        if let number { sqlite3_bind_int64(statement, 1, number) }
        if let text { sqlite3_bind_text(statement, 1, text, -1, transient) }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: autoreleasepool { row(statement) }
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }

    private static func text(_ statement: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
    }

    private static func json(_ statement: OpaquePointer, _ column: Int32) -> [String: Any]? {
        guard let bytes = sqlite3_column_blob(statement, column) else { return nil }
        let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func readOpenCode(_ handle: OpaquePointer, url: URL, database: inout Database, now: Date) -> Bool {
        var isRead = false
        // Version 2 keeps its messages in another table; a database can have both.
        for (table, role) in [("message", "''"), ("session_message", "type")] {
            // Rows are added in order, so a live message is among the last ones.
            // ponytail: only the last 200 rows; add an index-backed query if someone runs more messages than that at once.
            let sql = """
                SELECT * FROM (SELECT rowid AS position, id, session_id, \(role) AS role, time_updated, data FROM \(table)
                ORDER BY rowid DESC LIMIT 200) WHERE time_updated >= ?1 ORDER BY position
                """
            let done = Self.query(handle, sql, number: Int64(startedAt.timeIntervalSince1970 * 1_000)) { row in
                let id = Self.text(row, 1), updated = sqlite3_column_int64(row, 4)
                let previous = database.rows[id]
                guard previous != updated, let message = Self.json(row, 5) else { return }
                database.rows[id] = updated
                let time = message["time"] as? [String: Any]
                guard let created = date(time?["created"]), created >= startedAt else { return }
                let session = url.path + "|" + Self.text(row, 2)
                let seen = min(Date(timeIntervalSince1970: Double(updated) / 1_000), now)
                switch message["role"] as? String ?? Self.text(row, 3) {
                case "user":
                    // Its summary is written into the prompt after the turn has ended.
                    if previous == nil { prompt(session, at: seen) }
                case "assistant":
                    let tokens = message["tokens"] as? [String: Any]
                    let finish = message["finish"] as? String
                    let isRunning = time?["completed"] == nil && message["error"] == nil
                    // Text streams and tools run inside an unfinished message, which stays silent meanwhile.
                    answer(session, id: id, tokens: Self.count(tokens?["output"]) + Self.count(tokens?["reasoning"]),
                           pendingTools: isRunning ? 1 : 0,
                           ends: !isRunning && (message["error"] != nil || (finish != nil && finish != "tool-calls")), isNew: false, at: seen)
                default:
                    break
                }
            }
            isRead = isRead || done
        }
        return isRead
    }

    private func readCursor(_ handle: OpaquePointer, url: URL, database: inout Database, now: Date) -> Bool {
        var newest: Int64 = 0
        guard Self.query(handle, "SELECT max(rowid) FROM cursorDiskKV", row: { newest = sqlite3_column_int64($0, 0) }) else { return false }
        // The first look, or a compacted database with renumbered rows: everything there is history.
        guard let last = database.lastRow, last <= newest else {
            database.lastRow = newest
            return true
        }
        var recent = database.recentAnswers.filter { now.timeIntervalSince($0.value) < Self.toolCallLimit }
        var ended: Set<String> = []
        func record(_ key: String, _ bubble: [String: Any]) {
            // bubbleId:<conversation>:<bubble>; an answer's own id can hold colons ("<prompt>/t:<call>", "<prompt>/s:1").
            let parts = key.split(separator: ":", maxSplits: 2)
            guard parts.count == 3, let created = date(bubble["createdAt"]), created >= startedAt else { return }
            let session = url.path + "|" + parts[1], id = String(parts[2])
            let isKnown = turns[session]?.credited[id] != nil
            switch bubble["type"] as? Int {
            case 1:
                guard !isKnown else { return }
                prompt(session, at: min(created, now))
                turns[session]?.credited[id] = 0
            case 2:
                let call = bubble["toolFormerData"] as? [String: Any]
                let thinking = (bubble["thinking"] as? [String: Any])?["text"] ?? bubble["thinking"]
                let counted = Self.count((bubble["tokenCount"] as? [String: Any])?["outputTokens"])
                let rawArguments = call?["rawArgs"] as? String ?? ""
                // Cursor writes zero here in current versions.
                let tokens = counted > 0 ? counted
                    : Self.estimatedTokens([bubble["text"], thinking as? String, rawArguments.isEmpty ? call?["params"] : rawArguments])
                recent[key] = recent[key] ?? now
                // Opening an old conversation can write its bubbles again unchanged.
                // Stopping the turn cancels its running call, or its prompt ("None"), and writes no duration.
                let status = call?["status"] as? String, asks = call?["additionalData"] as? [String: Any]
                let review = (asks?["reviewData"] as? [String: Any])?["status"] as? String
                let state = if bubble["turnDurationMs"] is NSNumber || status == "cancelled" || (status != "loading" && review == "None") {
                    "ended"
                } else if status == "loading" {
                    review == "Requested" || asks?["status"] as? String == "pending" ? "waiting" : "loading"
                } else {
                    ""
                }
                guard !isKnown || tokens > turns[session]?.credited[id] ?? 0 || state != turns[session]?.states[id] else { return }
                recent[key] = now
                answer(session, id: id, tokens: tokens, pendingTools: 0, ends: false, isNew: false, at: isKnown ? now : min(created, now))
                turns[session]?.states[id] = state
                let running = turns[session]?.states.values.filter { $0 == "loading" }.count ?? 0
                turns[session]?.pendingTools = running
                if state == "ended" { ended.insert(session) }
            default:
                break
            }
        }
        guard Self.query(handle, "SELECT key, value FROM cursorDiskKV WHERE rowid > ?1 AND key LIKE 'bubbleId:%' ORDER BY rowid",
                         number: last, row: { row in Self.json(row, 1).map { record(Self.text(row, 0), $0) } }) else { return false }
        for key in database.recentAnswers.keys where recent[key] != nil {
            _ = Self.query(handle, "SELECT value FROM cursorDiskKV WHERE key = ?1", text: key) { row in
                Self.json(row, 0).map { record(key, $0) }
            }
        }
        // Last, because answers are read again in no particular order. A turn stopped between calls has no such mark and goes silent.
        for (session, turn) in turns
            where ended.contains(session) || (turn.pendingTools == 0 && turn.states.values.contains("waiting")) {
            turns[session]?.isOpen = false
        }
        database.lastRow = newest
        database.recentAnswers = recent
        return true
    }
}

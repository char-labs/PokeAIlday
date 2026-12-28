import Foundation
import CryptoKit
import PetDomain

extension Data {
    /// Find a JSONL delimiter in the contiguous read buffer, including when this Data is a slice.
    func nextLineFeed(from start: Index) -> Index? {
        guard start < endIndex else { return nil }
        return withUnsafeBytes { bytes in
            let first = bytes.baseAddress!.advanced(by: start - startIndex)
            guard let match = memchr(first, 10, endIndex - start) else { return nil }
            return start + first.distance(to: match)
        }
    }
}

public struct TokenUsageObservation: Equatable, Sendable {
    public let snapshot: TokenUsageSnapshot
    public let newlyObservedTokens: Int
    public let activitySources: [ActivitySourceSnapshot]

    public init(snapshot: TokenUsageSnapshot, newlyObservedTokens: Int, activitySources: [ActivitySourceSnapshot] = []) {
        self.snapshot = snapshot
        self.newlyObservedTokens = newlyObservedTokens
        self.activitySources = activitySources
    }
}

public final class LocalTokenUsageReader: @unchecked Sendable {
    private let claudeRoot: URL
    private let codexRoots: [URL]
    private let codexActivity: AgentActivityReader
    private let claudeActivity: AgentActivityReader
    /// Antigravity, Gemini CLI, Copilot CLI, OpenCode and Cursor; only with the default folders, as tests bring their own.
    private let otherActivity: OtherAgentActivityReader?
    private let homeDiscovery: AgentHomeDiscovery?
    /// Folders already read once; one first read after the initial scan is history, not new usage.
    private var scannedRoots = Set<String>()
    private var lateClaudeBaseline = 0
    private var lateCodexBaseline = 0
    private let lock = NSLock()
    private var cachedFiles: [URL: CachedFile] = [:]
    private var totalBytesRead = 0
    private var baselineSourceKeys = Set<String>()
    private let collectionStartedAt: Date
    private var hasCompletedInitialScan = false
    private var initialSourceKeys = Set<String>()
    private let preciseTimestampParser: ISO8601DateFormatter = {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser
    }()
    private let timestampParser = ISO8601DateFormatter()

    var bytesRead: Int { lock.withLock { totalBytesRead } }

    private struct CachedFile {
        var fileNumber: UInt64
        var offset: Int
        var modifiedAt: Date
        var tokens: Int = 0
        var incompleteLine = Data()
        var incompleteLineTokens = 0
        var codexCumulativeTokens = 0
        var claudeMessageTokens: [String: Int] = [:]
        var activitySessionId: String?
        var activityAgentId: String?
        var activitySources: [String: SourceTotals] = [:]
    }

    private struct SourceTotals {
        var cumulativeTokens = 0
        var individualTokens: [String: Int] = [:]
        var firstActivityAt: Date?
        var hasUndatedActivity = false

        mutating func merge(_ other: SourceTotals) {
            cumulativeTokens = max(cumulativeTokens, other.cumulativeTokens)
            for (identity, total) in other.individualTokens {
                individualTokens[identity] = max(individualTokens[identity] ?? 0, total)
            }
            if let date = other.firstActivityAt { firstActivityAt = min(firstActivityAt ?? date, date) }
            hasUndatedActivity = hasUndatedActivity || other.hasUndatedActivity
        }

        var totalCredits: Int64 {
            let total = cumulativeTokens > 0 ? Int64(cumulativeTokens) : individualTokens.values.reduce(Int64(0)) { partial, next in
                let (sum, overflow) = partial.addingReportingOverflow(Int64(max(0, next)))
                return overflow ? Int64.max : sum
            }
            return Int64(total) / 100
        }
    }

    public convenience init(
        claudeRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects"),
        codexRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions"),
        collectionStartedAt: Date = Date()
    ) {
        self.init(claudeRoot: claudeRoot, codexRoot: codexRoot, collectionStartedAt: collectionStartedAt, homeDiscovery: nil)
    }

    init(claudeRoot: URL, codexRoot: URL, collectionStartedAt: Date, homeDiscovery: AgentHomeDiscovery?, otherAgentsHome: URL? = nil) {
        self.claudeRoot = claudeRoot
        let home = FileManager.default.homeDirectoryForCurrentUser
        let defaultRoot = home.appending(path: ".codex/sessions")
        let isDefaultCodexRoot = codexRoot.standardizedFileURL == defaultRoot.standardizedFileURL
        var roots = [codexRoot]
        if isDefaultCodexRoot {
            roots.append(home.appending(path: "Library/Application Support/orca/codex-runtime-home/home/sessions"))
        }
        self.codexRoots = roots
        let defaultClaudeRoot = home.appending(path: ".claude/projects")
        let isDefaultClaudeRoot = claudeRoot.standardizedFileURL == defaultClaudeRoot.standardizedFileURL
        // Homes set at launch (an alias, an Orca account or profile, a cmux profile) are read from running agents.
        let discovery = homeDiscovery ?? (isDefaultCodexRoot && isDefaultClaudeRoot ? AgentHomeDiscovery(defaults: .standard) : nil)
        self.homeDiscovery = discovery
        // All agents share one per-minute allowance.
        let rateDamper = TokenRateDamper()
        self.otherActivity = (otherAgentsHome ?? (isDefaultCodexRoot && isDefaultClaudeRoot ? home : nil)).map {
            OtherAgentActivityReader(home: $0, collectionStartedAt: collectionStartedAt, rateDamper: rateDamper,
                                     copilotHomes: { Array(discovery?.homes().copilot ?? []) })
        }
        self.codexActivity = AgentActivityReader(provider: .codex, roots: roots, collectionStartedAt: collectionStartedAt,
            discoveredRoots: { Self.folders(discovery?.homes().codex, "sessions") }, rateDamper: rateDamper)
        let workRoot = isDefaultClaudeRoot
            ? home.appending(path: "Library/Application Support/Claude/local-agent-mode-sessions")
            : nil
        // Orca profiles link their transcripts to ~/.claude/projects but keep their own status files.
        let profilesRoot = isDefaultClaudeRoot ? home.appending(path: "Library/Application Support/orca/claude-profiles") : nil
        self.claudeActivity = AgentActivityReader(provider: .claude, roots: [claudeRoot], collectionStartedAt: collectionStartedAt,
            sessionStatusRoot: claudeRoot.deletingLastPathComponent().appending(path: "sessions"),
            claudeProfilesRoot: profilesRoot, claudeWorkRoot: workRoot,
            discoveredRoots: { Self.folders(discovery?.homes().claude, "projects") },
            discoveredStatusRoots: { Self.folders(discovery?.homes().claude, "sessions") }, rateDamper: rateDamper)
        self.collectionStartedAt = collectionStartedAt
    }

    public func readAgentActivity() -> AgentActivityObservation {
        let observations = [codexActivity.read(), claudeActivity.read()] + (otherActivity.map { [$0.read()] } ?? [])
        return AgentActivityObservation(isActive: observations.contains { $0.isActive },
            confirmedTokens: observations.reduce(0) { $0 + min($1.confirmedTokens, Int.max - $0) })
    }

    public func readSnapshot() -> TokenUsageSnapshot {
        readObservation().snapshot
    }

    public func readObservation() -> TokenUsageObservation {
        lock.withLock {
            baselineSourceKeys.removeAll(keepingCapacity: true)
            var seen = Set<URL>()
            var identities = Set<FileIdentity>()
            let homes = homeDiscovery?.homes()
            func read(_ roots: [URL], provider: String, extractor: ([String: Any]) -> Int, lateBaseline: inout Int) -> FileRead {
                var total = 0, newlyObserved = 0
                for root in uniqueFolders(roots) {
                    let usage = tokens(in: root, seen: &seen, identities: &identities, provider: provider, extractor: extractor)
                    total += usage.totalTokens
                    // A folder first found after the initial scan (a newly seen agent home) brings its history as a baseline.
                    if scannedRoots.insert(root.realFolderPath).inserted, hasCompletedInitialScan {
                        lateBaseline += usage.totalTokens
                    } else {
                        newlyObserved += usage.newlyObservedTokens
                    }
                }
                return FileRead(totalTokens: max(0, total - lateBaseline), newlyObservedTokens: newlyObserved)
            }
            let claude = read([claudeRoot] + Self.folders(homes?.claude, "projects"), provider: "claude",
                              extractor: claudeTokens(from:), lateBaseline: &lateClaudeBaseline)
            let codex = read(codexRoots + Self.folders(homes?.codex, "sessions"), provider: "codex",
                             extractor: codexTokens(from:), lateBaseline: &lateCodexBaseline)
            let snapshot = TokenUsageSnapshot(
                claudeTokens: claude.totalTokens,
                codexTokens: codex.totalTokens
            )
            cachedFiles = cachedFiles.filter { seen.contains($0.key) }
            var sources: [String: SourceTotals] = [:]
            for file in cachedFiles.values {
                for (key, source) in file.activitySources {
                    sources[key, default: SourceTotals()].merge(source)
                }
            }
            if !hasCompletedInitialScan { initialSourceKeys.formUnion(sources.keys) }
            let activities = sources.keys.sorted().map { key in
                let source = sources[key]!
                let isFresh = hasCompletedInitialScan && !initialSourceKeys.contains(key) && !source.hasUndatedActivity
                    && source.firstActivityAt.map { $0 >= collectionStartedAt } == true
                return ActivitySourceSnapshot(sourceKey: key, totalCredits: source.totalCredits,
                                              requiresBaseline: baselineSourceKeys.contains(key), allowsInitialCredits: isFresh)
            }
            hasCompletedInitialScan = true
            return TokenUsageObservation(
                snapshot: snapshot,
                newlyObservedTokens: claude.newlyObservedTokens + codex.newlyObservedTokens,
                activitySources: activities
            )
        }
    }

    private struct FileRead {
        let totalTokens: Int
        let newlyObservedTokens: Int
    }

    private static func folders(_ homes: Set<URL>?, _ name: String) -> [URL] {
        (homes ?? []).sorted { $0.path < $1.path }.map { $0.appending(path: name) }
    }

    private func tokens(in root: URL, seen: inout Set<URL>, identities: inout Set<FileIdentity>, provider: String,
                        extractor: ([String: Any]) -> Int) -> FileRead {
        guard let enumerator = FileManager.default.enumerator(
            at: root.followingRootLink,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return FileRead(totalTokens: 0, newlyObservedTokens: 0)
        }

        var total = 0
        var newlyObserved = 0
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            // Orca hardlinks `~/.codex/sessions` rollouts into its runtime home: one file, two paths.
            if let identity = fileURL.fileIdentity, !identities.insert(identity).inserted { continue }
            seen.insert(fileURL)
            let file = tokens(inFile: fileURL, provider: provider, extractor: extractor)
            total += file.totalTokens
            newlyObserved += file.newlyObservedTokens
        }
        return FileRead(totalTokens: total, newlyObservedTokens: newlyObserved)
    }

    private func tokens(inFile fileURL: URL, provider: String, extractor: ([String: Any]) -> Int) -> FileRead {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = (attributes[.size] as? NSNumber)?.intValue,
              let fileNumber = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
              let modifiedAt = attributes[.modificationDate] as? Date else {
            return FileRead(totalTokens: 0, newlyObservedTokens: 0)
        }

        let cachedFile = cachedFiles[fileURL]
        var file = cachedFile ?? CachedFile(fileNumber: fileNumber, offset: 0, modifiedAt: modifiedAt)
        var wasReplacedOrTruncated = false
        if file.fileNumber != fileNumber || size < file.offset || (size == file.offset && file.modifiedAt != modifiedAt) {
            file = CachedFile(fileNumber: fileNumber, offset: 0, modifiedAt: modifiedAt)
            wasReplacedOrTruncated = true
        }
        let previousTokens = file.tokens
        guard size > file.offset else {
            return FileRead(totalTokens: file.tokens, newlyObservedTokens: 0)
        }
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return FileRead(totalTokens: file.tokens, newlyObservedTokens: 0)
        }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: UInt64(file.offset))) != nil else {
            return FileRead(totalTokens: file.tokens, newlyObservedTokens: 0)
        }

        file.tokens -= file.incompleteLineTokens
        file.incompleteLineTokens = 0
        while file.offset < size {
            let readCount = autoreleasepool { () -> Int in
                guard let chunk = try? handle.read(upToCount: min(65_536, size - file.offset)),
                      !chunk.isEmpty else { return 0 }
                var start = chunk.startIndex
                while let newline = chunk.nextLineFeed(from: start) {
                    let fragment = chunk[start..<newline]
                    if file.incompleteLine.isEmpty {
                        file.tokens += tokens(inLine: fragment, provider: provider, extractor: extractor, file: &file)
                    } else {
                        file.incompleteLine.append(contentsOf: fragment)
                        file.tokens += tokens(inLine: file.incompleteLine, provider: provider, extractor: extractor, file: &file)
                        file.incompleteLine.removeAll(keepingCapacity: false)
                    }
                    start = chunk.index(after: newline)
                }
                file.incompleteLine.append(contentsOf: chunk[start...])
                return chunk.count
            }
            guard readCount > 0 else { break }
            file.offset += readCount
            totalBytesRead += readCount
        }
        var incompleteFile = file
        file.incompleteLineTokens = tokens(inLine: file.incompleteLine, provider: provider, extractor: extractor, file: &incompleteFile)
        file.activitySources = incompleteFile.activitySources
        file.activitySessionId = incompleteFile.activitySessionId
        file.activityAgentId = incompleteFile.activityAgentId
        file.tokens += file.incompleteLineTokens
        file.modifiedAt = modifiedAt
        if wasReplacedOrTruncated {
            baselineSourceKeys.formUnion(file.activitySources.keys)
        }
        cachedFiles[fileURL] = file
        return FileRead(
            totalTokens: file.tokens,
            newlyObservedTokens: wasReplacedOrTruncated ? 0 : max(0, file.tokens - previousTokens)
        )
    }

    private func tokens(inLine line: Data, provider: String, extractor: ([String: Any]) -> Int, file: inout CachedFile) -> Int {
        autoreleasepool {
            guard !line.isEmpty,
                  let record = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return 0 }
            let payload = record["payload"] as? [String: Any] ?? [:]
            let cumulativeUsage = record["type"] as? String == "event_msg" && payload["type"] as? String == "token_count"
                ? (payload["info"] as? [String: Any])?["total_token_usage"] as? [String: Any] : nil
            let cumulative = cumulativeUsage.map { usage in
                max(0, numericValue(named: "input_tokens", in: usage) - numericValue(named: "cached_input_tokens", in: usage))
                    + numericValue(named: "output_tokens", in: usage)
            }
            let total = cumulative ?? extractor(record)
            recordActivity(record, provider: provider, total: max(0, total), cumulative: cumulative != nil, file: &file)
            if let cumulative {
                let delta = max(0, cumulative - file.codexCumulativeTokens)
                file.codexCumulativeTokens = max(file.codexCumulativeTokens, cumulative)
                return delta
            }
            if record["type"] as? String == "assistant",
               let message = record["message"] as? [String: Any], let id = message["id"] as? String {
                let previous = file.claudeMessageTokens[id] ?? 0
                file.claudeMessageTokens[id] = max(previous, total)
                return max(0, total - previous)
            }
            return total
        }
    }

    private func recordActivity(_ record: [String: Any], provider: String, total: Int, cumulative: Bool, file: inout CachedFile) {
        let payload = record["payload"] as? [String: Any] ?? [:]
        if provider == "codex", record["type"] as? String == "session_meta", let id = payload["id"] as? String {
            file.activitySessionId = id
        }
        if let id = record["sessionId"] as? String ?? record["session_id"] as? String ?? payload["session_id"] as? String {
            file.activitySessionId = id
        }
        if let agent = record["agentId"] as? String { file.activityAgentId = agent }
        let message = record["message"] as? [String: Any] ?? [:]
        let messageId = message["id"] as? String
        let identity: String
        if let session = file.activitySessionId, !session.isEmpty {
            identity = "session:\(session)|agent:\(file.activityAgentId ?? "main")"
        } else if provider == "claude", let messageId, !messageId.isEmpty {
            // Missing stable session metadata: only deduplicate/update this message.
            identity = "message:\(messageId)"
        } else {
            // Anonymous legacy rows remain visible in local totals, not award payloads.
            return
        }
        let key = SHA256.hash(data: Data("pokeailday-activity-v1|\(provider)|\(identity)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        var source = file.activitySources[key] ?? SourceTotals()
        if provider == "claude", record["type"] as? String == "assistant", let messageId {
            source.individualTokens[messageId] = max(source.individualTokens[messageId] ?? 0, total)
        } else if provider == "codex", cumulative {
            source.cumulativeTokens = max(source.cumulativeTokens, total)
        } else if provider == "codex", let eventId = record["id"] as? String ?? record["timestamp"] as? String {
            guard total > 0 else { return }
            source.individualTokens[eventId] = max(source.individualTokens[eventId] ?? 0, total)
        } else {
            return
        }
        if let text = record["timestamp"] as? String,
           let date = preciseTimestampParser.date(from: text) ?? timestampParser.date(from: text) {
            source.firstActivityAt = min(source.firstActivityAt ?? date, date)
        } else {
            source.hasUndatedActivity = true
        }
        file.activitySources[key] = source
    }

    private func claudeTokens(from record: [String: Any]) -> Int {
        guard record["type"] as? String == "assistant",
              let message = record["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any]
        else {
            return 0
        }

        return numericValue(named: "input_tokens", in: usage)
            + numericValue(named: "output_tokens", in: usage)
    }

    private func codexTokens(from record: [String: Any]) -> Int {
        if record["type"] as? String == "event_msg",
           let payload = record["payload"] as? [String: Any],
           payload["type"] as? String == "token_count",
           let info = payload["info"] as? [String: Any],
           let usage = info["last_token_usage"] as? [String: Any] {
            return max(0, numericValue(named: "input_tokens", in: usage) - numericValue(named: "cached_input_tokens", in: usage))
                + numericValue(named: "output_tokens", in: usage)
        }
        guard record["type"] as? String == "token_usage_record",
              let payload = record["payload"] as? [String: Any],
              let usage = payload["usage"] as? [String: Any]
        else {
            return 0
        }

        if usage["input_tokens"] != nil || usage["output_tokens"] != nil {
            return max(0, numericValue(named: "input_tokens", in: usage) - numericValue(named: "cached_input_tokens", in: usage))
                + numericValue(named: "output_tokens", in: usage)
        }
        return numericValue(named: "total_tokens", in: usage)
    }

    private func numericValue(named name: String, in dictionary: [String: Any]) -> Int {
        (dictionary[name] as? NSNumber)?.intValue ?? 0
    }
}

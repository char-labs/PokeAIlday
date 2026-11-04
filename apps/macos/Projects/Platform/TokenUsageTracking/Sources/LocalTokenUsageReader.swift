import Foundation
import PetDomain

public struct TokenUsageObservation: Equatable, Sendable {
    public let snapshot: TokenUsageSnapshot
    public let newlyObservedTokens: Int

    public init(snapshot: TokenUsageSnapshot, newlyObservedTokens: Int) {
        self.snapshot = snapshot
        self.newlyObservedTokens = newlyObservedTokens
    }
}

public final class LocalTokenUsageReader: @unchecked Sendable {
    private let claudeRoot: URL
    private let codexRoot: URL
    private let lock = NSLock()
    private var cachedFiles: [URL: CachedFile] = [:]
    private var totalBytesRead = 0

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
    }

    public init(
        claudeRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects"),
        codexRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")
    ) {
        self.claudeRoot = claudeRoot
        self.codexRoot = codexRoot
    }

    public func readSnapshot() -> TokenUsageSnapshot {
        readObservation().snapshot
    }

    public func readObservation() -> TokenUsageObservation {
        lock.withLock {
            var seen = Set<URL>()
            let claude = tokens(in: claudeRoot, seen: &seen, extractor: claudeTokens(from:))
            var codex = tokens(in: codexRoot, seen: &seen, extractor: codexTokens(from:))
            let orcaRoot = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/orca/codex-runtime-home/home/sessions")
            let defaultRoot = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")
            if codexRoot.standardizedFileURL == defaultRoot.standardizedFileURL {
                let orca = tokens(in: orcaRoot, seen: &seen, extractor: codexTokens(from:))
                codex = FileRead(totalTokens: codex.totalTokens + orca.totalTokens,
                                 newlyObservedTokens: codex.newlyObservedTokens + orca.newlyObservedTokens)
            }
            let snapshot = TokenUsageSnapshot(
                claudeTokens: claude.totalTokens,
                codexTokens: codex.totalTokens
            )
            cachedFiles = cachedFiles.filter { seen.contains($0.key) }
            return TokenUsageObservation(
                snapshot: snapshot,
                newlyObservedTokens: claude.newlyObservedTokens + codex.newlyObservedTokens
            )
        }
    }

    private struct FileRead {
        let totalTokens: Int
        let newlyObservedTokens: Int
    }

    private func tokens(in root: URL, seen: inout Set<URL>, extractor: ([String: Any]) -> Int) -> FileRead {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return FileRead(totalTokens: 0, newlyObservedTokens: 0)
        }

        var total = 0
        var newlyObserved = 0
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            seen.insert(fileURL)
            let file = tokens(inFile: fileURL, extractor: extractor)
            total += file.totalTokens
            newlyObserved += file.newlyObservedTokens
        }
        return FileRead(totalTokens: total, newlyObservedTokens: newlyObserved)
    }

    private func tokens(inFile fileURL: URL, extractor: ([String: Any]) -> Int) -> FileRead {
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
                while let newline = chunk[start...].firstIndex(of: 10) {
                    file.incompleteLine.append(contentsOf: chunk[start..<newline])
                    file.tokens += tokens(inLine: file.incompleteLine, extractor: extractor, file: &file)
                    file.incompleteLine.removeAll(keepingCapacity: false)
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
        file.incompleteLineTokens = tokens(inLine: file.incompleteLine, extractor: extractor, file: &incompleteFile)
        file.tokens += file.incompleteLineTokens
        file.modifiedAt = modifiedAt
        cachedFiles[fileURL] = file
        return FileRead(
            totalTokens: file.tokens,
            newlyObservedTokens: wasReplacedOrTruncated ? 0 : max(0, file.tokens - previousTokens)
        )
    }

    private func tokens(inLine line: Data, extractor: ([String: Any]) -> Int, file: inout CachedFile) -> Int {
        autoreleasepool {
            guard !line.isEmpty,
                  let record = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return 0 }
            if record["type"] as? String == "event_msg",
               let payload = record["payload"] as? [String: Any],
               payload["type"] as? String == "token_count",
               let info = payload["info"] as? [String: Any],
               let usage = info["total_token_usage"] as? [String: Any] {
                let cumulative = max(0, numericValue(named: "input_tokens", in: usage) - numericValue(named: "cached_input_tokens", in: usage))
                    + numericValue(named: "output_tokens", in: usage)
                let delta = max(0, cumulative - file.codexCumulativeTokens)
                file.codexCumulativeTokens = max(file.codexCumulativeTokens, cumulative)
                return delta
            }
            if record["type"] as? String == "assistant",
               let message = record["message"] as? [String: Any], let id = message["id"] as? String {
                let total = extractor(record)
                let previous = file.claudeMessageTokens[id] ?? 0
                file.claudeMessageTokens[id] = max(previous, total)
                return max(0, total - previous)
            }
            return extractor(record)
        }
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

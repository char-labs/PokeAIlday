import Foundation
import PetDomain

public struct LocalTokenUsageReader {
    private let claudeRoot: URL
    private let codexRoot: URL

    public init(
        claudeRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects"),
        codexRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")
    ) {
        self.claudeRoot = claudeRoot
        self.codexRoot = codexRoot
    }

    public func readSnapshot() -> TokenUsageSnapshot {
        TokenUsageSnapshot(
            claudeTokens: tokens(in: claudeRoot, extractor: claudeTokens(from:)),
            codexTokens: tokens(in: codexRoot, extractor: codexTokens(from:))
        )
    }

    private func tokens(in root: URL, extractor: ([String: Any]) -> Int) -> Int {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        return enumerator.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "jsonl" }
            .reduce(0) { partialResult, fileURL in
                partialResult + tokens(inFile: fileURL, extractor: extractor)
            }
    }

    private func tokens(inFile fileURL: URL, extractor: ([String: Any]) -> Int) -> Int {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return 0
        }

        return text.split(whereSeparator: \.isNewline).reduce(0) { partialResult, line in
            guard let data = line.data(using: .utf8),
                  let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                return partialResult
            }

            return partialResult + extractor(record)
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
            + numericValue(named: "cache_read_input_tokens", in: usage)
            + numericValue(named: "cache_creation_input_tokens", in: usage)
    }

    private func codexTokens(from record: [String: Any]) -> Int {
        guard record["type"] as? String == "token_usage_record",
              let payload = record["payload"] as? [String: Any],
              let usage = payload["usage"] as? [String: Any]
        else {
            return 0
        }

        return numericValue(named: "total_tokens", in: usage)
    }

    private func numericValue(named name: String, in dictionary: [String: Any]) -> Int {
        (dictionary[name] as? NSNumber)?.intValue ?? 0
    }
}

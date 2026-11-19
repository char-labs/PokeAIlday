import Foundation
import Testing
@testable import TokenUsageTracking

/// Activity polls every 350 ms; walking every transcript folder that often cost the pet most of its CPU.
struct AgentActivityRescanTests {
    private let start = Date().addingTimeInterval(-3_000)

    private func prompt(at seconds: TimeInterval) -> String {
        let time = ISO8601DateFormatter().string(from: start.addingTimeInterval(seconds))
        return "{\"timestamp\":\"\(time)\",\"type\":\"user\",\"promptId\":\"p\(Int(seconds))\",\"turnOrigin\":\"human\",\"promptSource\":\"typed\"}\n"
    }

    private func write(_ text: String, to file: URL, modifiedAt seconds: TimeInterval) throws {
        if FileManager.default.fileExists(atPath: file.path) {
            let handle = try FileHandle(forWritingTo: file)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
            try handle.close()
        } else {
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        try FileManager.default.setAttributes([.modificationDate: start.addingTimeInterval(seconds)], ofItemAtPath: file.path)
    }

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test func aKnownTranscriptIsReadOnEveryPollButNewOnesWaitForTheFolderRescan() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        let known = root.appending(path: "known.jsonl")
        try write(prompt(at: 2), to: known, modifiedAt: 2)
        #expect(reader.read(now: at(100)).isActive == false)

        let fresh = root.appending(path: "fresh.jsonl")
        try write(prompt(at: 101), to: fresh, modifiedAt: 101)
        #expect(reader.read(now: at(101)).isActive == false)
        #expect(reader.read(now: at(100 + AgentActivityReader.folderRescanInterval)).isActive)

        #expect(reader.read(now: at(200)).isActive == false)
        try write(prompt(at: 201), to: known, modifiedAt: 201)
        #expect(reader.read(now: at(201)).isActive)
    }
}

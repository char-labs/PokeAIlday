import Foundation
import Testing
@testable import TokenUsageTracking

/// 2026-11-29 report: a prompt with a pasted screenshot is one transcript row of about 650 KB, longer than one read.
/// The reader skipped it, so the turn it starts never began and the pet rested through the whole turn.
struct AgentActivityLargeRowTests {
    private let start = Date().addingTimeInterval(-3_000)

    private func time(_ seconds: TimeInterval) -> String {
        ISO8601DateFormatter().string(from: start.addingTimeInterval(seconds))
    }

    /// The shape Claude Code 2.1.332 writes: the prompt id at the start, the image in the middle, the origin at the end.
    private func promptWithImage(bytes: Int, at seconds: TimeInterval) -> String {
        let image = String(repeating: "A", count: bytes)
        return #"{"parentUuid":"p0","isSidechain":false,"promptId":"big","type":"user","message":{"role":"user","content":[{"type":"text","text":"screenshot"},{"type":"image","source":{"type":"base64","media_type":"image/jpeg","data":"\#(image)"}}]},"uuid":"u1","timestamp":"\#(time(seconds))","origin":{"kind":"human"},"promptSource":"typed","turnOrigin":"human","sessionId":"s"}"# + "\n"
    }

    private func finishedTurn(at seconds: TimeInterval) -> String {
        #"{"type":"user","promptId":"small","turnOrigin":"human","promptSource":"typed","timestamp":"\#(time(seconds))"}"# + "\n"
            + #"{"type":"system","subtype":"turn_duration","timestamp":"\#(time(seconds + 1))"}"# + "\n"
    }

    private func toolCall(at seconds: TimeInterval) -> String {
        #"{"type":"assistant","timestamp":"\#(time(seconds))","message":{"id":"m\#(Int(seconds))","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t\#(Int(seconds))","name":"Bash","input":{"command":"xcodebuild test"}}]}}"# + "\n"
    }

    private func append(_ text: String, to file: URL, modifiedAt seconds: TimeInterval) throws {
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
        try FileManager.default.setAttributes([.modificationDate: start.addingTimeInterval(seconds)], ofItemAtPath: file.path)
    }

    @Test(arguments: [700 * 1024, 3 * 1024 * 1024])
    func aPromptWithAPastedImageStartsItsTurn(imageBytes: Int) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "session.jsonl")
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        try append(finishedTurn(at: 1), to: file, modifiedAt: 2)
        #expect(!reader.read(now: start.addingTimeInterval(3)).isActive)

        try append(promptWithImage(bytes: imageBytes, at: 10) + toolCall(at: 12), to: file, modifiedAt: 12)
        var active = false
        // A long row may take a few polls to reach; it must not take the whole turn.
        for poll in 0..<8 where !active { active = reader.read(now: start.addingTimeInterval(13 + Double(poll) * 0.35)).isActive }
        #expect(active)
    }

    /// A long row still being written is not skipped: it is read once its line feed arrives.
    @Test func aLongRowStillBeingWrittenIsReadWhenItEnds() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "session.jsonl")
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        try append(finishedTurn(at: 1), to: file, modifiedAt: 2)
        #expect(!reader.read(now: start.addingTimeInterval(3)).isActive)

        let row = promptWithImage(bytes: 700 * 1024, at: 10)
        try append(String(row.dropLast(200)), to: file, modifiedAt: 10)
        #expect(!reader.read(now: start.addingTimeInterval(11)).isActive)
        try append(String(row.suffix(200)) + toolCall(at: 12), to: file, modifiedAt: 12)
        #expect(reader.read(now: start.addingTimeInterval(13)).isActive)
    }
}

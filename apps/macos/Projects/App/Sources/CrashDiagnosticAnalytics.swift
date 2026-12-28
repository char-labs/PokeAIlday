import Foundation

/// Turns one MetricKit crash diagnostic into `app_crashed` (spec 2026-12-04-crash-diagnostics). Only version and
/// exception numbers and the app executable's own frame offsets leave the Mac; the release dSYM resolves them offline.
enum CrashDiagnosticAnalytics {
    static let maxFrames = 8

    static func event(version: String, build: String, exceptionType: Int?, exceptionCode: Int?, signal: Int?,
                      callStackTree: Data, appBinary: String) -> AnalyticsEvent {
        var properties: [String: AnalyticsEvent.Value] = ["crashVersion": .string(version), "crashBuild": .string(build)]
        if let exceptionType { properties["exceptionType"] = .int(exceptionType) }
        if let exceptionCode { properties["exceptionCode"] = .int(exceptionCode) }
        if let signal { properties["signal"] = .int(signal) }
        let frames = appFrames(in: callStackTree, binary: appBinary)
        if let uuid = frames.first?.binaryUUID {
            properties["appFrames"] = .string(frames.compactMap(\.offsetIntoBinaryTextSegment)
                .map { "0x" + String($0, radix: 16) }.joined(separator: ","))
            properties["appBinaryUUID"] = .string(uuid)
        }
        return AnalyticsEvent(name: "app_crashed", properties: properties)
    }

    /// The crashed thread's frames from the top, kept only where they are in the app executable.
    static func appFrames(in callStackTree: Data, binary: String) -> [Frame] {
        guard let tree = try? JSONDecoder().decode(Tree.self, from: callStackTree),
              let stack = tree.callStacks.first(where: { $0.threadAttributed == true })
        else { return [] }
        var frames: [Frame] = [], next = stack.callStackRootFrames.first
        while let frame = next, frames.count < maxFrames {
            if frame.binaryName == binary, frame.offsetIntoBinaryTextSegment != nil { frames.append(frame) }
            next = frame.subFrames?.first
        }
        return frames
    }

    /// `MXCallStackTree.jsonRepresentation()`: each frame's first sub-frame is its caller.
    struct Frame: Decodable {
        let binaryName: String?
        let binaryUUID: String?
        let offsetIntoBinaryTextSegment: UInt64?
        let subFrames: [Frame]?
    }

    private struct Tree: Decodable {
        let callStacks: [Stack]
    }

    private struct Stack: Decodable {
        let threadAttributed: Bool?
        let callStackRootFrames: [Frame]
    }
}

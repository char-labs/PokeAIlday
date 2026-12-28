import Foundation
import Testing

struct CrashDiagnosticAnalyticsTests {
    private func frame(_ binary: String, _ offset: Int, caller: String = "") -> String {
        #"{"binaryName":"\#(binary)","binaryUUID":"\#(binary)-UUID","offsetIntoBinaryTextSegment":\#(offset),"sampleCount":1,"address":1\#(caller.isEmpty ? "" : #","subFrames":[\#(caller)]"#)}"#
    }

    /// A crashed thread from the top: one system frame, ten app frames, then another system frame.
    private var tree: Data {
        var stack = frame("libsystem_c.dylib", 9)
        for offset in (1...10).reversed() { stack = frame("PokeAIlday", offset * 16, caller: stack) }
        stack = frame("libswiftCore.dylib", 7, caller: stack)
        let other = frame("PokeAIlday", 4095)
        return Data(#"{"callStackPerThread":true,"callStacks":[{"threadAttributed":false,"callStackRootFrames":[\#(other)]},{"threadAttributed":true,"callStackRootFrames":[\#(stack)]}]}"#.utf8)
    }

    @Test func sendsOnlyTheCrashedThreadsTopEightAppFramesAndNumbers() {
        let event = CrashDiagnosticAnalytics.event(version: "0.3.4", build: "41", exceptionType: 6, exceptionCode: 1, signal: 5,
                                                   callStackTree: tree, appBinary: "PokeAIlday")
        #expect(event.name == "app_crashed")
        #expect(event.properties == [
            "crashVersion": .string("0.3.4"), "crashBuild": .string("41"),
            "exceptionType": .int(6), "exceptionCode": .int(1), "signal": .int(5),
            "appFrames": .string("0x10,0x20,0x30,0x40,0x50,0x60,0x70,0x80"),
            "appBinaryUUID": .string("PokeAIlday-UUID")])
    }

    @Test func neverReportsAnotherThreadsFramesWhenAttributionIsMissing() {
        let other = frame("PokeAIlday", 42)
        let data = Data(#"{"callStacks":[{"threadAttributed":false,"callStackRootFrames":[\#(other)]}]}"#.utf8)
        let event = CrashDiagnosticAnalytics.event(version: "1", build: "2", exceptionType: nil, exceptionCode: nil,
                                                   signal: 6, callStackTree: data, appBinary: "PokeAIlday")
        #expect(event.name == "app_crashed")
        #expect(event.properties == ["crashVersion": .string("1"), "crashBuild": .string("2"), "signal": .int(6)])
    }

    @Test func aFrameWithoutAnOffsetDoesNotProduceAnEmptyGroup() {
        let data = Data(#"{"callStacks":[{"threadAttributed":true,"callStackRootFrames":[{"binaryName":"PokeAIlday","binaryUUID":"app"}]}]}"#.utf8)
        let event = CrashDiagnosticAnalytics.event(version: "1", build: "2", exceptionType: nil, exceptionCode: nil,
                                                   signal: nil, callStackTree: data, appBinary: "PokeAIlday")
        #expect(event.properties == ["crashVersion": .string("1"), "crashBuild": .string("2")])
    }

    @Test func aCrashOutsideTheAppStillRecordsTheNumbers() {
        let event = CrashDiagnosticAnalytics.event(version: "0.3.4", build: "41", exceptionType: nil, exceptionCode: nil, signal: 6,
                                                   callStackTree: Data("not json".utf8), appBinary: "PokeAIlday")
        #expect(event.properties == ["crashVersion": .string("0.3.4"), "crashBuild": .string("41"), "signal": .int(6)])
    }
}

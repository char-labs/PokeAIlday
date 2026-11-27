import Foundation
import Testing
@testable import TokenUsageTracking

/// Commands that keep running until someone stops them are not agent work (2026-11-27 decision).
struct ServiceCommandTests {
    @Test(arguments: [
        "cd fe && pnpm dev:only --port 3002 --strictPort", "npm run dev", "yarn start", "bun run preview",
        "npx vite", "next dev -p 3000", "./gradlew bootRun", "SPRING_PROFILES_ACTIVE=local SERVER_PORT=14570 ./gradlew :app:run",
        "PROMPT_MANAGER_PORT=23975 java -jar app.jar", "uvicorn main:app --reload", "python3 -m http.server 8000",
        "docker compose up", "docker logs -f api", "kubectl logs --follow pod/x", "tail -f /tmp/app.log", "tail -n 20 -F log",
        "tsc --watch", "watch -n 5 ls", "POKEAILDAY_ANALYTICS_QA=1 /x/Debug/PokeAIlday.app/Contents/MacOS/PokeAIlday",
    ])
    func serviceCommandsAreNotWork(_ command: String) {
        #expect(AgentActivityReader.isServiceCommand(command))
    }

    @Test(arguments: [
        "make", "xcodebuild -scheme PetPresentation test", "pnpm build", "pnpm test", "npx vite build", "sleep 600",
        "gh run watch 44040654522 --exit-status", "until curl -s localhost:3000; do sleep 2; done", "tail -n 50 log",
        "docker compose up -d", "./gradlew test", "python3 script.py", "open /x/PokeAIlday.app",
    ])
    func finiteCommandsAreWork(_ command: String) {
        #expect(!AgentActivityReader.isServiceCommand(command))
    }
}

/// A command whose process tree listens on a port and stays quiet is serving; one that keeps using CPU is working.
struct ServiceProcessProbeTests {
    private let start = Date()
    // 10 runs the command (a shell), 11 is its server child, 12 belongs to someone else.
    private let processes = [ChildProcess(parentPID: 10, parentName: "zsh", startedAt: Date(), pid: 11),
                             ChildProcess(parentPID: 1, parentName: "launchd", startedAt: Date(), pid: 12)]
    private let command = ChildProcess(parentPID: 1, parentName: "claude", startedAt: Date(), pid: 10)

    final class Clock: @unchecked Sendable { var cpu: TimeInterval = 0 }

    private func probe(listening: Set<Int>, clock: Clock, line: String = "/bin/zsh -c ./run.sh") -> ServiceProcessProbe {
        ServiceProcessProbe(arguments: { $0 == 10 ? line : nil }, isListening: { listening.contains($0) },
                            cpuSeconds: { $0 == 11 ? clock.cpu : 0 })
    }

    @Test func aQuietListenerInTheTreeIsAServerAfterThreeMinutes() {
        let probe = probe(listening: [11], clock: Clock())
        #expect(!probe.isService(command, among: processes, now: start))
        #expect(!probe.isService(command, among: processes, now: start.addingTimeInterval(179)))
        #expect(probe.isService(command, among: processes, now: start.addingTimeInterval(180)))
    }

    @Test func aListenerThatKeepsUsingCPUIsWork() {
        let clock = Clock()
        let probe = probe(listening: [11], clock: clock)
        for minute in 0...10 {
            clock.cpu = Double(minute) * 20 // A test suite with an embedded server: busy all along.
            #expect(!probe.isService(command, among: processes, now: start.addingTimeInterval(Double(minute) * 60)))
        }
    }

    @Test func quietWithoutListeningIsStillWork() {
        // `sleep 600` or `gh run watch`: waiting on something that ends.
        let probe = probe(listening: [12], clock: Clock())
        #expect(!probe.isService(command, among: processes, now: start))
        #expect(!probe.isService(command, among: processes, now: start.addingTimeInterval(3_600)))
    }

    @Test func theCommandLineAloneCanMarkAServer() {
        let probe = probe(listening: [], clock: Clock(), line: "/bin/zsh -c eval 'pnpm dev:only --port 3002'")
        #expect(probe.isService(command, among: processes, now: start))
    }

    /// Real processes: a shell whose child listens on a loopback port.
    @Test func theRealProbesReadArgumentsListeningAndCPU() throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "/usr/bin/python3 -c 'import socket,time;s=socket.socket();s.bind((\"127.0.0.1\",0));s.listen();time.sleep(30)'"]
        try shell.run()
        defer { shell.terminate() }
        let pid = Int(shell.processIdentifier)
        var listening = false
        for _ in 0..<50 where !listening {
            Thread.sleep(forTimeInterval: 0.1)
            listening = ServiceProcessProbe.tree(of: pid, in: AgentActivityReader.runningChildProcesses()).contains(where: ServiceProcessProbe.isListening)
        }
        #expect(listening)
        #expect(ServiceProcessProbe.arguments(of: pid)?.contains("socket.socket()") == true)
        #expect(!ServiceProcessProbe.isListening(Int(getpid())))
        #expect(ServiceProcessProbe.cpuSeconds(of: Int(getpid())) > 0)
    }
}

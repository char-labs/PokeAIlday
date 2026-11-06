import AppKit
import CoreGraphics
import PetDomain

@MainActor
final class DesktopActivityMonitor {
    private var tracker = DesktopActivityTracker()
    private var lastSubmission = Date.distantPast
    private var lastProvider: String?
    private var sessionAvailable = true
    private var observers: [NSObjectProtocol] = []
    private let center = NSWorkspace.shared.notificationCenter

    init() {
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.sessionAvailable = false; self?.reset() }
            })
        }
        for name in [NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.sessionAvailable = true; self?.reset() }
            })
        }
    }
    deinit { for observer in observers { center.removeObserver(observer) } }

    var isActive: Bool { tracker.isActive }

    func observe(cliObserved: Bool, enabled: Bool) {
        guard enabled else { tracker.reset(); return }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let unlocked = session?["CGSSessionScreenIsLocked"] as? Bool != true
        let onConsole = session?[kCGSessionOnConsoleKey as String] as? Bool == true
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
            eventType: CGEventType(rawValue: UInt32.max)!)
        tracker.observe(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            idleSeconds: idle, sessionActive: sessionAvailable && unlocked && onConsole,
            cliObserved: cliObserved, now: Date())
    }

    func heartbeat() -> (provider: String, seconds: Int)? {
        let now = Date()
        guard now.timeIntervalSince(lastSubmission) >= 15 else { return nil }
        guard let provider = tracker.provider ?? lastProvider else { return nil }
        let seconds = tracker.consumeSeconds()
        lastSubmission = now
        lastProvider = tracker.isActive ? provider : nil
        return (provider, seconds)
    }

    func reset() { tracker.reset(); lastProvider = nil; lastSubmission = .distantPast }
}

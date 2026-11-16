import AppKit
import Foundation
import Security

public enum AppRelocationFailure: String, Error { case copy, signature, existingNewer, launch }

/// Moving the app off a read-only volume so Sparkle can replace it. Injected so tests never copy or quit.
public struct AppRelocation: Sendable {
    public let needed: Bool
    /// Copies the running bundle to the Applications folder and schedules its launch for after this process exits.
    public let perform: @Sendable () throws -> Void
    public let quit: @MainActor @Sendable () -> Void
    public init(needed: Bool, perform: @escaping @Sendable () throws -> Void, quit: @escaping @MainActor @Sendable () -> Void) {
        self.needed = needed; self.perform = perform; self.quit = quit
    }
    public static var live: Self {
        let bundle = Bundle.main.bundleURL
        return Self(needed: AppRelocator.isOnReadOnlyVolume(bundle),
                    perform: { try AppRelocator.relaunch(at: AppRelocator.install(bundle: bundle)) },
                    quit: { NSApplication.shared.terminate(nil) })
    }
}

public enum AppRelocator {
    /// Same test as Sparkle's `SUHost.isRunningOnReadOnlyVolume`: a mounted DMG or a translocated copy.
    public static func isOnReadOnlyVolume(_ url: URL) -> Bool {
        var info = statfs()
        return statfs(url.path, &info) == 0 && info.f_flags & UInt32(MNT_RDONLY) != 0
    }

    static func destinationFolder(fileManager: FileManager = .default) -> URL {
        let system = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if fileManager.isWritableFile(atPath: system.path) { return system }
        return fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    }

    /// Never replaces a different app or a newer build, and leaves the destination untouched unless the staged
    /// copy carries the same signature as the running app.
    static func install(bundle: URL, into folder: URL = destinationFolder(),
                        verify: (URL) -> Bool = hasSignatureOfRunningApp) throws -> URL {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(bundle.lastPathComponent)
        let exists = fileManager.fileExists(atPath: destination.path)
        if exists {
            guard let ours = identity(of: bundle), let theirs = identity(of: destination),
                  ours.id == theirs.id, theirs.build <= ours.build else { throw AppRelocationFailure.existingNewer }
        }
        let staged = folder.appendingPathComponent(".\(bundle.lastPathComponent).moving-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: staged) }
        do { try fileManager.copyItem(at: bundle, to: staged) } catch { throw AppRelocationFailure.copy }
        // The copy inherits the DMG's quarantine flag; without clearing it macOS would translocate the copy again.
        run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path])
        guard verify(staged) else { throw AppRelocationFailure.signature }
        do {
            if exists { _ = try fileManager.replaceItemAt(destination, withItemAt: staged) }
            else { try fileManager.moveItem(at: staged, to: destination) }
        } catch { throw AppRelocationFailure.copy }
        return destination
    }

    private static func identity(of bundle: URL) -> (id: String, build: Int64)? {
        guard let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")),
              let id = info["CFBundleIdentifier"] as? String,
              let build = (info["CFBundleVersion"] as? String).flatMap(Int64.init) else { return nil }
        return (id, build)
    }

    static func hasSignatureOfRunningApp(_ url: URL) -> Bool {
        var running: SecCode?, runningStatic: SecStaticCode?, requirement: SecRequirement?, copy: SecStaticCode?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
              SecCodeCopyStaticCode(running, [], &runningStatic) == errSecSuccess, let runningStatic,
              SecCodeCopyDesignatedRequirement(runningStatic, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(url as CFURL, [], &copy) == errSecSuccess, let copy else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(copy, flags, requirement) == errSecSuccess
    }

    /// The single-instance lock belongs to this process, so the copy is opened only once this process is gone.
    static func relaunch(at destination: URL) throws {
        let script = #"while /bin/kill -0 "$0" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open "$1""#
        guard run("/bin/sh", ["-c", script, "\(ProcessInfo.processInfo.processIdentifier)", destination.path], wait: false) else {
            throw AppRelocationFailure.launch
        }
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String], wait: Bool = true) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool); process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        if wait { process.waitUntilExit() }
        return true
    }
}

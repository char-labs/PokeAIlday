import AppKit
import Foundation
import Security

public enum AppRelocationFailure: String, Error { case copy, signature, existingNewer, launch }

/// Moving the app off a read-only volume so Sparkle can replace it. Injected so tests never copy or quit.
public struct AppRelocation: Sendable {
    public struct InstalledApp: Equatable, Sendable {
        let url: URL
        let version: String
        let build: Int64
    }

    public let needed: Bool
    /// Copies the running bundle to the Applications folder and schedules its launch for after this process exits.
    public let perform: @Sendable () throws -> Void
    public let quit: @MainActor @Sendable () -> Void
    let findInstalled: @Sendable (Int64) -> InstalledApp?
    let openInstalled: @Sendable (InstalledApp) throws -> Void

    public init(needed: Bool, perform: @escaping @Sendable () throws -> Void, quit: @escaping @MainActor @Sendable () -> Void,
                findInstalled: @escaping @Sendable (Int64) -> InstalledApp? = { _ in nil },
                openInstalled: @escaping @Sendable (InstalledApp) throws -> Void = { _ in throw AppRelocationFailure.launch }) {
        self.needed = needed; self.perform = perform; self.quit = quit
        self.findInstalled = findInstalled; self.openInstalled = openInstalled
    }
    public static var live: Self {
        let bundle = Bundle.main.bundleURL
        return Self(needed: AppRelocator.isOnReadOnlyVolume(bundle),
                    perform: { try AppRelocator.relaunch(at: AppRelocator.install(bundle: bundle)) },
                    quit: { NSApplication.shared.terminate(nil) },
                    findInstalled: { AppRelocator.installedUpdate(from: bundle, minimumBuild: $0) },
                    openInstalled: { try AppRelocator.openInstalledUpdate($0, from: bundle) })
    }
}

public enum AppRelocator {
    public static let firstInstallLaunchArgument = "--opened-after-dmg-install"

    /// Same test as Sparkle's `SUHost.isRunningOnReadOnlyVolume`: a mounted DMG or a translocated copy.
    public static func isOnReadOnlyVolume(_ url: URL) -> Bool {
        var info = statfs()
        return statfs(url.path, &info) == 0 && info.f_flags & UInt32(MNT_RDONLY) != 0
    }

    public static func installedAppForFirstLaunch(from bundle: URL = Bundle.main.bundleURL) -> URL? {
        firstLaunchCandidate(from: bundle)?.url
    }

    public static func openFromApplicationsAfterFirstLaunch(bundle: URL = Bundle.main.bundleURL) throws {
        let destination = try firstLaunchDestination(from: bundle)
        try relaunch(at: destination, arguments: [firstInstallLaunchArgument])
    }

    private static func firstLaunchCandidate(from bundle: URL, folders: [URL] = applicationsFolders,
                                             verify: (URL) -> Bool = hasSignatureOfRunningApp) -> AppRelocation.InstalledApp? {
        folders.compactMap {
            verifiedInstalledApp(at: $0.appendingPathComponent(bundle.lastPathComponent), from: bundle,
                                 minimumBuild: 0, requiresNewerBuild: false, verify: verify)
        }.max { $0.build < $1.build }
    }

    static func firstLaunchDestination(from bundle: URL, folders: [URL] = applicationsFolders,
                                       installFolder: URL = destinationFolder(),
                                       verify: (URL) -> Bool = hasSignatureOfRunningApp) throws -> URL {
        if let existing = firstLaunchCandidate(from: bundle, folders: folders, verify: verify) { return existing.url }
        return try install(bundle: bundle, into: installFolder, forFirstLaunch: true, verify: verify)
    }

    private static var applicationsFolders: [URL] {
        [URL(fileURLWithPath: "/Applications", isDirectory: true),
         FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)]
    }

    static func destinationFolder(fileManager: FileManager = .default) -> URL {
        let system = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if fileManager.isWritableFile(atPath: system.path) { return system }
        return fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    }

    /// Never replaces a different app or a newer build, and leaves the destination untouched unless the staged
    /// copy carries the same signature as the running app.
    static func install(bundle: URL, into folder: URL = destinationFolder(), forFirstLaunch: Bool = false,
                        verify: (URL) -> Bool = hasSignatureOfRunningApp) throws -> URL {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(bundle.lastPathComponent)
        let exists = fileManager.fileExists(atPath: destination.path)
        if exists {
            guard !forFirstLaunch, let ours = identity(of: bundle), let theirs = identity(of: destination),
                  ours.id == theirs.id, theirs.build <= ours.build else { throw AppRelocationFailure.existingNewer }
        }
        let staged = folder.appendingPathComponent(".\(bundle.lastPathComponent).moving-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: staged) }
        do { try fileManager.copyItem(at: bundle, to: staged) } catch { throw AppRelocationFailure.copy }
        if !forFirstLaunch {
            // Sparkle's existing update handoff uses a relocated copy of the running app.
            run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path])
        }
        guard verify(staged) else { throw AppRelocationFailure.signature }
        do {
            if exists { _ = try fileManager.replaceItemAt(destination, withItemAt: staged) }
            else { try fileManager.moveItem(at: staged, to: destination) }
        } catch { throw AppRelocationFailure.copy }
        return destination
    }

    static func installedUpdate(from bundle: URL, minimumBuild: Int64,
                                folders: [URL] = applicationsFolders,
                                verify: (URL) -> Bool = hasSignatureOfRunningApp) -> AppRelocation.InstalledApp? {
        folders.compactMap { folder in
            verifiedInstalledApp(at: folder.appendingPathComponent(bundle.lastPathComponent),
                                 from: bundle, minimumBuild: minimumBuild, verify: verify)
        }.max { $0.build < $1.build }
    }

    static func openInstalledUpdate(_ installed: AppRelocation.InstalledApp, from bundle: URL,
                                    verify: (URL) -> Bool = hasSignatureOfRunningApp,
                                    schedule: (URL) throws -> Void = relaunch) throws {
        guard let verified = verifiedInstalledApp(at: installed.url, from: bundle, minimumBuild: installed.build, verify: verify)
        else { throw AppRelocationFailure.signature }
        try schedule(verified.url)
    }

    private static func verifiedInstalledApp(at url: URL, from bundle: URL, minimumBuild: Int64, requiresNewerBuild: Bool = true,
                                             verify: (URL) -> Bool) -> AppRelocation.InstalledApp? {
        guard let ours = identity(of: bundle), let candidate = identity(of: url),
              candidate.id == ours.id, candidate.build >= minimumBuild, !requiresNewerBuild || candidate.build > ours.build,
              let version = candidate.version, !version.isEmpty, !isOnReadOnlyVolume(url), verify(url) else { return nil }
        return .init(url: url, version: version, build: candidate.build)
    }

    private static func identity(of bundle: URL) -> (id: String, build: Int64, version: String?)? {
        guard let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")),
              let id = info["CFBundleIdentifier"] as? String,
              let build = (info["CFBundleVersion"] as? String).flatMap(Int64.init) else { return nil }
        return (id, build, info["CFBundleShortVersionString"] as? String)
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
        try relaunch(at: destination, arguments: [])
    }

    /// Mounted read-only volumes (install DMGs) that hold this app, including ones earlier versions left mounted.
    static func diskImageVolumes(holding bundle: URL,
                                 volumes: [URL] = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                                                        options: [.skipHiddenVolumes]) ?? []) -> [URL] {
        guard let ours = identity(of: bundle)?.id else { return [] }
        return volumes.filter {
            isOnReadOnlyVolume($0) && identity(of: $0.appendingPathComponent(bundle.lastPathComponent))?.id == ours
        }
    }

    /// Run once the app starts from a writable folder: whether it was dragged there or moved there and relaunched,
    /// the install DMGs are no longer needed. A busy volume simply stays mounted; the save never lives on one.
    public static func ejectInstallDiskImages(bundle: URL = Bundle.main.bundleURL) {
        guard !isOnReadOnlyVolume(bundle) else { return }
        for volume in diskImageVolumes(holding: bundle) { run("/usr/bin/hdiutil", ["detach", volume.path, "-quiet"], wait: false) }
    }

    private static func relaunch(at destination: URL, arguments: [String]) throws {
        let script = #"while /bin/kill -0 "$0" 2>/dev/null; do /bin/sleep 0.2; done; app="$1"; shift; /usr/bin/open -n -a "$app" "$@""#
        let launchOptions = arguments.isEmpty ? [] : ["--args"] + arguments
        guard run("/bin/sh", ["-c", script, "\(ProcessInfo.processInfo.processIdentifier)", destination.path] + launchOptions,
                  wait: false) else {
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

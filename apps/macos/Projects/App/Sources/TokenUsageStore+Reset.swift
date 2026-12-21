import AppKit
import Foundation
import PetDomain
import PetPresentation

extension TokenUsageStore {
    /// Spec 2026-12-21-local-data-reset: copies the save beside it, removes it, then quits; once this process is
    /// gone a helper clears the app's preferences and opens it again on a new adventure.
    func resetLocalAdventure() {
        guard isLocalOnly, let localSave else { return }
        do {
            try Self.removeLocalSave(localSave, now: Date())
        } catch {
            accountMessage = L10n.t("데이터를 초기화하지 못했어요. 저장 폴더 접근 권한을 확인해 주세요.")
            return
        }
        // Nothing may write a save again before the relaunch.
        localSaveBlocked = true
        self.localSave = nil
        let script = #"while /bin/kill -0 "$0" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/defaults delete "$1"; /usr/bin/open -n -a "$2""#
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "\(ProcessInfo.processInfo.processIdentifier)",
                             Bundle.main.bundleIdentifier ?? "com.pokeailday.macos", Bundle.main.bundlePath]
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        // shortcut: if the helper cannot start the save is already gone, so the app still quits and opens fresh by hand.
        try? process.run()
        quitReason = "dataReset"
        NSApp.terminate(nil)
    }

    /// Keeps one copy as `before-reset-<time>.pokeaildaysave`, then removes the backup and the save, in that order,
    /// so a failure before the last step leaves the adventure loadable.
    nonisolated static func removeLocalSave(_ store: LocalGameSaveStore, now: Date, fileManager: FileManager = .default) throws {
        guard let source = [store.url, store.backupURL].first(where: { fileManager.fileExists(atPath: $0.path) }) else { return }
        let stamp = Int(now.timeIntervalSince1970)
        let copy = store.url.deletingLastPathComponent().appendingPathComponent("before-reset-\(stamp).pokeaildaysave")
        try fileManager.copyItem(at: source, to: copy)
        for file in [store.backupURL, store.url] where fileManager.fileExists(atPath: file.path) {
            try fileManager.removeItem(at: file)
        }
    }
}

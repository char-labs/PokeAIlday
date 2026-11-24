import AppKit
import Foundation
import PetDomain
import Sparkle

@MainActor
final class SparkleUpdateEngine: NSObject, AppUpdateEngine, SPUUserDriver, SPUUpdaterDelegate {
    private var updater: SPUUpdater?
    private var release: AppUpdateRelease?
    private var callbacks: AppUpdateCallbacks?
    private var cancellation: (() -> Void)?
    private var cancelRequested = false
    private var received: UInt64 = 0
    private var total: UInt64?
    func start(release: AppUpdateRelease, callbacks: AppUpdateCallbacks) throws {
        cancelRequested = false
        self.release = release; self.callbacks = callbacks; received = 0; total = nil
        if updater == nil {
            let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
            try updater.start(); self.updater = updater
        }
        guard updater?.canCheckForUpdates == true else { throw AppUpdateFailure.invalidResponse }
        updater?.checkForUpdates()
    }
    func cancel() { cancelRequested = true; callbacks = nil; let cancel = cancellation; cancellation = nil; cancel?() }
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        if cancelRequested { cancellation() } else { self.cancellation = cancellation }
    }
    func feedURLString(for updater: SPUUpdater) -> String? {
        AppUpdateConfiguration.load().appcastURL(forPageHost: release?.downloadPageURL?.host)?.absoluteString
    }
    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws { try validate(item) }
    private func validate(_ item: SUAppcastItem) throws {
        guard let release, item.signingValidationStatus == .succeeded,
              item.versionString == String(release.buildNumber), item.fileURL == release.artifactURL,
              item.contentLength == release.artifactBytes,
              let enclosure = item.propertiesDictionary["enclosure"] as? [String: Any],
              enclosure["sparkle:edSignature"] as? String == release.edSignature,
              item.propertiesDictionary["pokeailday:sha256"] as? String == release.sha256 else { throw AppUpdateFailure.untrustedRelease }
    }
    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard !cancelRequested else { reply(.dismiss); return }
        do {
            try validate(appcastItem)
            if state.stage == .installing { showReady(toInstallAndRelaunch: reply) }
            else { reply(.install) }
        }
        catch { callbacks?.failed(updateFailureText(error)); reply(.dismiss) }
    }
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        callbacks?.failed(L10n.t("피드에 요청한 업데이트가 없습니다. 배포 정보를 다시 확인해 주세요.")); acknowledgement()
    }
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) { callbacks?.failed(updateFailureText(error)); acknowledgement() }
    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        if cancelRequested { cancellation() } else { self.cancellation = cancellation; callbacks?.progress(0, nil) }
    }
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        total = expectedContentLength > 0 ? expectedContentLength : nil; callbacks?.progress(received, total)
    }
    func showDownloadDidReceiveData(ofLength length: UInt64) {
        let result = received.addingReportingOverflow(length); received = result.overflow ? UInt64.max : result.partialValue
        callbacks?.progress(received, total)
    }
    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) { cancellation = nil; callbacks?.stage(.validating) }
    func showDownloadDidStartExtractingUpdate() { cancellation = nil; callbacks?.stage(.extracting) }
    func showExtractionReceivedProgress(_ progress: Double) {}
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        Task { @MainActor in
            do {
                guard let callbacks else { throw AppUpdateFailure.localSaveFailed }
                try await callbacks.prepare(); reply(.install)
            } catch {
                callbacks?.failed(updateFailureText(error))
                reply(.skip)
            }
        }
    }
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) { callbacks?.stage(.installing) }
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }
    func dismissUpdateInstallation() { cancellation = nil }
    func showUpdateInFocus() {}
}

import Foundation
import PetDomain
import Testing

struct AppUpdateAnalyticsTests {
    private func available(build: Int64 = 14) -> AppUpdateDisplayState {
        var state = AppUpdateDisplayState()
        state.policy = AppUpdatePolicy(decision: .optional, currentBuild: 13, minimumSupportedBuild: 0, policyVersion: 0,
            targetRelease: AppUpdateRelease(id: UUID(), version: "0.1.12", buildNumber: build, minimumOSVersion: "",
                architecture: "universal", artifactURL: URL(string: "https://github.com/a.dmg")!, artifactBytes: 1,
                sha256: "", edSignature: "", releaseNotes: "", downloadPageURL: nil))
        state.stage = .available; state.visible = true; state.installationConfigured = true
        return state
    }

    @Test func onAReadOnlyVolumeUpdateBecomesAMoveAndItsFailureCarriesOnlyACode() {
        let defaults = UserDefaults(suiteName: "update-analytics-\(UUID())")!
        var analytics = AppUpdateAnalytics(canReplace: false)
        var state = available()
        #expect(analytics.events(for: state).map(\.name) == ["app_update_shown"])
        #expect(analytics.events(for: state).isEmpty)
        #expect(analytics.started(state, defaults: defaults)?.name == "app_move_started")
        state.stage = .preparing
        #expect(analytics.events(for: state).isEmpty)
        state.stage = .failed; state.error = "앱을 옮기지 못했어요."; state.relocationFailure = "copy"
        let failed = analytics.events(for: state)
        #expect(failed.map(\.name) == ["app_move_failed"])
        #expect(failed[0].properties["reason"] == .string("copy"))
        #expect(!failed[0].properties.values.contains(.string(state.error!)))
        #expect(analytics.events(for: state).isEmpty)
        #expect(AppUpdateAnalytics.moveLaunchEvent(defaults: defaults, canReplace: true)?.name == "app_move_completed")
        #expect(AppUpdateAnalytics.moveLaunchEvent(defaults: defaults, canReplace: true) == nil)
    }

    @Test func failureNamesTheLastStageAndCancelIsNotAFailure() {
        let defaults = UserDefaults(suiteName: "update-analytics-\(UUID())")!
        var analytics = AppUpdateAnalytics(canReplace: true)
        var state = available()
        _ = analytics.events(for: state); _ = analytics.started(state, defaults: defaults)
        state.stage = .downloading; _ = analytics.events(for: state)
        state.stage = .failed
        #expect(analytics.events(for: state).first?.properties["failedStage"] == .string("downloading"))
        state.stage = .available
        _ = analytics.started(state, defaults: defaults)
        state.stage = .downloading; _ = analytics.events(for: state)
        state.stage = .available
        #expect(analytics.events(for: state).isEmpty)
        state.stage = .failed
        #expect(analytics.events(for: state).isEmpty)
    }

    @Test func openingAnAlreadyInstalledAppDoesNotReportARelocationCompleted() {
        let defaults = UserDefaults(suiteName: "update-analytics-\(UUID())")!
        var analytics = AppUpdateAnalytics(canReplace: false)
        var state = available()
        _ = analytics.events(for: state, defaults: defaults)
        #expect(analytics.started(state, defaults: defaults)?.name == "app_move_started")
        state.installedVersion = "0.1.12"
        #expect(analytics.events(for: state, defaults: defaults).isEmpty)
        #expect(AppUpdateAnalytics.moveLaunchEvent(defaults: defaults, canReplace: true) == nil)
    }

    @Test func nextLaunchReportsACompletedUpdateOnce() {
        let defaults = UserDefaults(suiteName: "update-analytics-\(UUID())")!
        #expect(AppUpdateAnalytics.launchEvent(defaults: defaults, build: 13) == nil)
        var analytics = AppUpdateAnalytics(canReplace: true)
        _ = analytics.started(available(), defaults: defaults)
        let done = AppUpdateAnalytics.launchEvent(defaults: defaults, build: 14)
        #expect(done?.name == "app_update_completed")
        #expect(done?.properties["fromBuild"] == .int(13))
        #expect(done?.properties["inApp"] == .bool(true))
        #expect(AppUpdateAnalytics.launchEvent(defaults: defaults, build: 14) == nil)
    }
}

import Foundation
import PetDomain

/// Turns update-panel state changes into analytics events. Only codes and build numbers leave the app,
/// never the error text or the bundle path.
struct AppUpdateAnalytics {
    static let lastBuildKey = "analytics-last-run-build"
    static let startedBuildKey = "analytics-update-started-build"
    static let moveStartedKey = "analytics-move-started"
    private static let working: [AppUpdateDisplayState.Stage] = [.checking, .downloading, .validating, .extracting, .preparing, .installing]

    /// False on a read-only volume (`AppRelocator.isOnReadOnlyVolume`); Update then moves the app first.
    let canReplace: Bool
    private var shownBuild: Int64?
    private var installing = false
    private var lastWorking = AppUpdateDisplayState.Stage.checking

    init(canReplace: Bool) { self.canReplace = canReplace }

    /// Once per launch after Update started a move: did this launch come from a replaceable place?
    static func moveLaunchEvent(defaults: UserDefaults, canReplace: Bool) -> AnalyticsEvent? {
        guard defaults.bool(forKey: moveStartedKey) else { return nil }
        defaults.removeObject(forKey: moveStartedKey)
        return canReplace ? AnalyticsEvent(name: "app_move_completed") : nil
    }

    /// Once per launch: the build number went up since the last run.
    static func launchEvent(defaults: UserDefaults, build: Int64) -> AnalyticsEvent? {
        let previous = defaults.object(forKey: lastBuildKey) as? Int64
        let started = defaults.object(forKey: startedBuildKey) as? Int64
        defaults.set(build, forKey: lastBuildKey)
        defaults.removeObject(forKey: startedBuildKey)
        guard let previous, previous < build else { return nil }
        return AnalyticsEvent(name: "app_update_completed", properties: [
            "fromBuild": .int(Int(previous)), "targetBuild": .int(Int(build)), "inApp": .bool(started == build)])
    }

    /// The user pressed Update (a move first when the app cannot be replaced where it is), or the moved copy continues it.
    mutating func started(_ state: AppUpdateDisplayState, defaults: UserDefaults) -> AnalyticsEvent? {
        guard state.canInstall, let build = state.policy?.targetRelease?.buildNumber else { return nil }
        installing = true; lastWorking = .checking
        guard canReplace else {
            defaults.set(true, forKey: Self.moveStartedKey)
            return AnalyticsEvent(name: "app_move_started", properties: ["targetBuild": .int(Int(build))])
        }
        defaults.set(build, forKey: Self.startedBuildKey)
        return AnalyticsEvent(name: "app_update_started", properties: ["targetBuild": .int(Int(build))])
    }

    mutating func events(for state: AppUpdateDisplayState, defaults: UserDefaults = .standard) -> [AnalyticsEvent] {
        var events: [AnalyticsEvent] = []
        if state.visible, let release = state.policy?.targetRelease, shownBuild != release.buildNumber {
            shownBuild = release.buildNumber
            events.append(AnalyticsEvent(name: "app_update_shown", properties: [
                "targetBuild": .int(Int(release.buildNumber)), "required": .bool(state.policy?.isRequired == true),
                "canReplace": .bool(canReplace)]))
        }
        guard installing else { return events }
        if state.canOpenInstalled && !canReplace {
            installing = false
            defaults.removeObject(forKey: Self.moveStartedKey)
        } else if Self.working.contains(state.stage) { lastWorking = state.stage }
        else if state.stage == .failed {
            installing = false
            let build = AnalyticsEvent.Value.int(Int(state.policy?.targetRelease?.buildNumber ?? 0))
            events.append(canReplace
                ? AnalyticsEvent(name: "app_update_failed", properties: ["targetBuild": build, "failedStage": .string(lastWorking.rawValue)])
                : AnalyticsEvent(name: "app_move_failed", properties: ["targetBuild": build, "reason": .string(state.relocationFailure ?? "unknown")]))
        } else { installing = false } // cancelled or dismissed
        return events
    }
}

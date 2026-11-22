import Foundation
import os
import PetDomain

/// What the update screen says for an error. Our own failures explain themselves; a system or Sparkle error
/// goes to the local log and the player gets a plain sentence instead of its code or English text.
func updateFailureText(_ error: Error) -> String {
    if let own = error as? AppUpdateFailure { return own.localizedDescription }
    Logger(subsystem: "com.pokeailday.macos", category: "updates").error("update failed: \(String(describing: error), privacy: .public)")
    return L10n.t("업데이트하지 못했어요. 잠시 뒤 다시 시도해 주세요.")
}
import PetDomain

@MainActor
public struct AppUpdateCallbacks {
    public let progress: (UInt64, UInt64?) -> Void
    public let stage: (AppUpdateDisplayState.Stage) -> Void
    public let prepare: () async throws -> Void
    public let failed: (String) -> Void
    public init(progress: @escaping (UInt64, UInt64?) -> Void, stage: @escaping (AppUpdateDisplayState.Stage) -> Void,
                prepare: @escaping () async throws -> Void, failed: @escaping (String) -> Void) {
        self.progress = progress; self.stage = stage; self.prepare = prepare; self.failed = failed
    }
}

@MainActor
public protocol AppUpdateEngine: AnyObject {
    func start(release: AppUpdateRelease, callbacks: AppUpdateCallbacks) throws
    func cancel()
}

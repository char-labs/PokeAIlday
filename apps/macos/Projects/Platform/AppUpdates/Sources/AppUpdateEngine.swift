import Foundation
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

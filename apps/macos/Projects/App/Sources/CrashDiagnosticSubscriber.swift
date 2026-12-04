import Foundation
import MetricKit

/// Receives the crash diagnostics macOS hands over through MetricKit, usually on the launch after a crash.
final class CrashDiagnosticSubscriber: NSObject, MXMetricManagerSubscriber {
    private let record: @MainActor @Sendable (AnalyticsEvent) -> Void

    init(record: @escaping @MainActor @Sendable (AnalyticsEvent) -> Void) {
        self.record = record
        super.init()
        MXMetricManager.shared.add(self)
    }

    deinit { MXMetricManager.shared.remove(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let binary = Bundle.main.executableURL?.lastPathComponent ?? "PokeAIlday"
        let events = payloads.flatMap { $0.crashDiagnostics ?? [] }.map { diagnostic in
            CrashDiagnosticAnalytics.event(version: diagnostic.applicationVersion,
                build: diagnostic.metaData.applicationBuildVersion, exceptionType: diagnostic.exceptionType?.intValue,
                exceptionCode: diagnostic.exceptionCode?.intValue, signal: diagnostic.signal?.intValue,
                callStackTree: diagnostic.callStackTree.jsonRepresentation(), appBinary: binary)
        }
        guard !events.isEmpty else { return }
        let record = record
        Task { @MainActor in events.forEach(record) }
    }
}

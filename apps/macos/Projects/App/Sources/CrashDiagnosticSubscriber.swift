import Foundation
import MetricKit
import OSLog

/// Receives the crash diagnostics macOS hands over through MetricKit, usually on the launch after a crash.
final class CrashDiagnosticSubscriber: NSObject, MXMetricManagerSubscriber {
    private static let logger = Logger(subsystem: "com.pokeailday.macos", category: "MetricKit")
    private let record: @MainActor @Sendable (AnalyticsEvent) -> Void

    init(record: @escaping @MainActor @Sendable (AnalyticsEvent) -> Void) {
        self.record = record
        super.init()
        MXMetricManager.shared.add(self)
        Self.logger.notice("MetricKit add returned")
    }

    deinit { MXMetricManager.shared.remove(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let crashes = payloads.flatMap { $0.crashDiagnostics ?? [] }
        Self.logger.notice("MetricKit callback payloads=\(payloads.count, privacy: .public) crashes=\(crashes.count, privacy: .public)")
        let binary = Bundle.main.executableURL?.lastPathComponent ?? "PokeAIlday"
        let events = crashes.map { diagnostic in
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

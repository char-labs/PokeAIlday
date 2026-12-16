import Foundation

public struct AppUpdateDisplayState: Equatable, Sendable {
    public enum Stage: String, Equatable, Sendable { case idle, checking, available, downloading, validating, extracting, preparing, installing, relaunched, failed }
    public var stage: Stage = .idle
    public var policy: AppUpdatePolicy?
    public var visible = false
    public var received: UInt64 = 0
    public var total: UInt64?
    public var error: String?
    public var installationConfigured = false
    /// The app runs from a read-only volume (a mounted DMG), where it cannot be replaced; it must move first.
    public var needsRelocation = false
    public var installedVersion: String?
    /// Analytics code for why the move failed; never shown.
    public var relocationFailure: String?
    /// The download, its check or the unpack has not moved on for a while (spec 2026-12-15-update-later-after-stall).
    public var stalled = false
    public var blocksGameplay: Bool { policy?.isRequired == true || [.preparing, .installing].contains(stage) }
    public var progress: Double? {
        guard stage == .downloading, let total, total > 0 else { return nil }
        return min(1, Double(received) / Double(total))
    }
    public var canInstall: Bool {
        installedVersion == nil && installationConfigured && policy?.targetRelease != nil && [.available, .failed].contains(stage)
    }
    public var canOpenInstalled: Bool { installedVersion != nil && [.available, .failed].contains(stage) }
    public var canCancel: Bool { stage == .checking || stage == .downloading }
    /// The update is running: shows the wait note and hides LATER/CLOSE.
    public var isUpdating: Bool { [.downloading, .validating, .extracting, .preparing, .installing].contains(stage) }
    /// LATER/CLOSE: not while the game is held, nor while the update runs unless that stage stalled.
    public var canDismiss: Bool { !blocksGameplay && (stalled || !isUpdating) }
    public var label: String {
        if canOpenInstalled, let installedVersion {
            return L10n.t("{version} 버전이 이미 설치되어 있어요.", ["version": installedVersion])
        }
        return switch stage {
        case .idle, .available: policy?.decision == .osUnsupported ? L10n.t("이 Mac에서는 지원 버전을 설치할 수 없어요.") : policy?.decision == .upToDate ? L10n.t("최신 버전이에요.") : policy?.isRequired == true ? L10n.t("업데이트가 필요해요.") : L10n.t("새 업데이트가 있어요.")
        case .checking: L10n.t("업데이트를 확인하고 있어요.")
        case .downloading: L10n.t("새 버전을 내려받고 있어요.")
        case .validating: L10n.t("받은 파일을 확인하고 있어요.")
        case .extracting: L10n.t("설치 파일을 준비하고 있어요.")
        case .preparing: L10n.t("게임을 안전하게 저장하고 있어요.")
        case .installing: L10n.t("설치가 끝나면 앱이 다시 시작돼요.")
        case .relaunched: L10n.t("새 버전으로 다시 시작했어요.")
        case .failed: L10n.t("업데이트를 진행하지 못했어요.")
        }
    }
    public init() {}
}

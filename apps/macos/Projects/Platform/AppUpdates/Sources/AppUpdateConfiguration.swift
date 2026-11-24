import Foundation
import PetDomain

public struct AppUpdateConfiguration: Sendable {
    public let enabled: Bool
    public let feedURL: URL?
    public let publicKey: String
    public let artifactHosts: Set<String>
    /// Host that serves the same feed files when the primary feed host is unreachable.
    public let fallbackHost: String?
    public var ready: Bool {
        enabled && feedURL?.scheme == "https" && feedURL?.host != nil &&
        feedURL?.user == nil && Data(base64Encoded: publicKey)?.count == 32 && !artifactHosts.isEmpty
    }
    public static func load(_ bundle: Bundle = .main) -> Self {
        let enabled = (bundle.object(forInfoDictionaryKey: "PokeAIldayUpdatesEnabled") as? String)?.uppercased() == "YES"
        return Self(enabled: enabled, feedURL: (bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String).flatMap(URL.init(string:)),
                    publicKey: bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "",
                    artifactHosts: Set((bundle.object(forInfoDictionaryKey: "PokeAIldayUpdateArtifactHosts") as? String ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }),
                    fallbackHost: (bundle.object(forInfoDictionaryKey: "PokeAIldayUpdateFallbackHost") as? String).flatMap { $0.isEmpty ? nil : $0.lowercased() })
    }
    public init(enabled: Bool, feedURL: URL?, publicKey: String, artifactHosts: Set<String>, fallbackHost: String? = nil) {
        self.enabled = enabled; self.feedURL = feedURL; self.publicKey = publicKey; self.artifactHosts = artifactHosts
        self.fallbackHost = fallbackHost
    }
    public func validate(_ release: AppUpdateRelease, identity: AppUpdateIdentity) throws {
        guard ready, release.buildNumber > identity.build, release.artifactBytes > 0,
              release.artifactURL.scheme == "https", release.artifactURL.user == nil, release.artifactURL.fragment == nil,
              artifactHosts.contains(release.artifactURL.host?.lowercased() ?? ""),
              ["universal", identity.architecture].contains(release.architecture),
              release.sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              Data(base64Encoded: release.edSignature)?.count == 64 else { throw AppUpdateFailure.untrustedRelease }
    }

    /// The appcast on the fallback host when the release was found there, so a blocked primary host does not stop the install;
    /// `nil` keeps Sparkle on `SUFeedURL`.
    func appcastURL(forPageHost pageHost: String?) -> URL? {
        guard let fallbackHost, pageHost?.lowercased() == fallbackHost else { return nil }
        return feedURL?.onHost(fallbackHost)
    }
}

public enum AppUpdateFailure: LocalizedError {
    case unconfigured, untrustedRelease, invalidResponse, localSaveFailed
    public var errorDescription: String? {
        switch self {
        case .unconfigured: L10n.t("서명된 업데이트 배포가 아직 설정되지 않았습니다.")
        case .untrustedRelease: L10n.t("배포 정보가 일치하지 않거나 신뢰할 수 없습니다. 기존 앱을 유지합니다.")
        case .invalidResponse: L10n.t("업데이트 서버 응답을 확인할 수 없습니다.")
        case .localSaveFailed: L10n.t("게임 상태를 저장하지 못했습니다. 설치하지 않고 기존 앱을 유지합니다.")
        }
    }
}

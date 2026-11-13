import Foundation

public struct AppUpdateRelease: Codable, Equatable, Sendable {
    public let id: UUID
    public let version: String
    public let buildNumber: Int64
    public let minimumOSVersion: String
    public let architecture: String
    public let artifactURL: URL
    public let artifactBytes: UInt64
    public let sha256: String
    public let edSignature: String
    public let releaseNotes: String
    /// Set when the release is announced by the static web feed: the user downloads it from this page.
    public let downloadPageURL: URL?
    public init(id: UUID, version: String, buildNumber: Int64, minimumOSVersion: String, architecture: String,
                artifactURL: URL, artifactBytes: UInt64, sha256: String, edSignature: String, releaseNotes: String,
                downloadPageURL: URL? = nil) {
        self.id = id; self.version = version; self.buildNumber = buildNumber; self.minimumOSVersion = minimumOSVersion
        self.architecture = architecture; self.artifactURL = artifactURL; self.artifactBytes = artifactBytes
        self.sha256 = sha256; self.edSignature = edSignature; self.releaseNotes = releaseNotes
        self.downloadPageURL = downloadPageURL
    }
}

public struct AppUpdatePolicy: Codable, Equatable, Sendable {
    public enum Decision: String, Codable, Sendable { case upToDate, optional, required, osUnsupported }
    public let decision: Decision
    public let currentBuild: Int64
    public let minimumSupportedBuild: Int64
    public let policyVersion: Int64
    public let targetRelease: AppUpdateRelease?
    public let reason: String?
    public var isRequired: Bool { decision == .required || decision == .osUnsupported }
    public init(decision: Decision, currentBuild: Int64, minimumSupportedBuild: Int64, policyVersion: Int64,
                targetRelease: AppUpdateRelease?, reason: String? = nil) {
        self.decision = decision; self.currentBuild = currentBuild; self.minimumSupportedBuild = minimumSupportedBuild
        self.policyVersion = policyVersion; self.targetRelease = targetRelease; self.reason = reason
    }
}

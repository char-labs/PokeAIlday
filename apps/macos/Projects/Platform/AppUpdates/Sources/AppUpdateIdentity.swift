import PetDomain
import Foundation

public struct AppUpdateIdentity: Sendable {
    public let build: Int64
    public let version: String
    public let osVersion: String
    public let architecture: String
    public static var current: Self {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif
        return Self(build: Int64(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
                    version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? L10n.t("개발 버전"),
                    osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)", architecture: architecture)
    }
    public init(build: Int64, version: String, osVersion: String, architecture: String) {
        self.build = build; self.version = version; self.osVersion = osVersion; self.architecture = architecture
    }
    public func apply(to request: inout URLRequest) {
        request.setValue("macos", forHTTPHeaderField: "X-PokeAIlday-Platform")
        request.setValue(String(build), forHTTPHeaderField: "X-PokeAIlday-Build")
        request.setValue(osVersion, forHTTPHeaderField: "X-PokeAIlday-OS-Version")
        request.setValue(architecture, forHTTPHeaderField: "X-PokeAIlday-Architecture")
    }
}

import Foundation
import PetDomain

/// `latest.json` published as a static file by the web site. No server, no identifiers sent:
/// the app only GETs the file and compares build numbers locally.
struct StaticReleaseFeed: Decodable, Equatable {
    let version: String
    let build: Int64
    let downloadPage: [String: URL]
    let notes: [String: String]

    static let maximumNotesLength = 500

    /// Rejects anything that is not a plain HTTPS page on the feed's own host.
    func policy(feedURL: URL, identity: AppUpdateIdentity, language: AppLanguage) throws -> AppUpdatePolicy {
        guard build > 0, version.range(of: #"^\d+(\.\d+){0,3}$"#, options: .regularExpression) != nil,
              notes.values.allSatisfy({ $0.count <= Self.maximumNotesLength }),
              let page = downloadPage[language.rawValue] ?? downloadPage[AppLanguage.fallback.rawValue],
              page.scheme == "https", page.user == nil, page.host?.lowercased() == feedURL.host?.lowercased()
        else { throw AppUpdateFailure.invalidResponse }
        guard build > identity.build else {
            return AppUpdatePolicy(decision: .upToDate, currentBuild: identity.build, minimumSupportedBuild: 0,
                                   policyVersion: 0, targetRelease: nil)
        }
        let release = AppUpdateRelease(id: UUID(), version: version, buildNumber: build, minimumOSVersion: "",
            architecture: "universal", artifactURL: page, artifactBytes: 0, sha256: "", edSignature: "",
            releaseNotes: notes[language.rawValue] ?? notes[AppLanguage.fallback.rawValue] ?? "", downloadPageURL: page)
        return AppUpdatePolicy(decision: .optional, currentBuild: identity.build, minimumSupportedBuild: 0,
                               policyVersion: 0, targetRelease: release)
    }
}

extension AppUpdateCoordinator {
    public static func staticFeedFetch(url feedURL: URL) -> (AppUpdateIdentity) async throws -> AppUpdatePolicy {
        { identity in
            guard feedURL.scheme == "https", feedURL.host != nil, feedURL.user == nil else { throw AppUpdateFailure.invalidResponse }
            var request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.httpShouldHandleCookies = false
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppUpdateFailure.invalidResponse }
            let feed = try JSONDecoder().decode(StaticReleaseFeed.self, from: data)
            return try feed.policy(feedURL: feedURL, identity: identity, language: L10n.language)
        }
    }
}

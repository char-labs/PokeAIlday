import Foundation
import PetDomain

/// `latest.json` published as a static file by the web site. No server, no identifiers sent:
/// the app only GETs the file and compares build numbers locally.
struct StaticReleaseFeed: Decodable, Equatable {
    let version: String
    let build: Int64
    let downloadPage: [String: URL]
    let notes: [String: String]
    /// Sparkle-signed DMG for one-click install; without it the app only links to the download page.
    let artifact: Artifact?

    struct Artifact: Decodable, Equatable {
        let url: URL
        let bytes: UInt64
        let sha256: String
        let edSignature: String
    }

    static let maximumNotesLength = 500

    /// Rejects anything that is not a plain HTTPS page, and opens it on the feed's own host. The same file is served
    /// from every site domain while older builds still require the page on their feed host (pokeailday.vercel.app).
    func policy(feedURL: URL, identity: AppUpdateIdentity, language: AppLanguage) throws -> AppUpdatePolicy {
        guard build > 0, version.range(of: #"^\d+(\.\d+){0,3}$"#, options: .regularExpression) != nil,
              notes.values.allSatisfy({ $0.count <= Self.maximumNotesLength }),
              let listed = downloadPage[language.rawValue] ?? downloadPage[AppLanguage.fallback.rawValue],
              listed.scheme == "https", listed.user == nil, var components = URLComponents(url: listed, resolvingAgainstBaseURL: false)
        else { throw AppUpdateFailure.invalidResponse }
        components.host = feedURL.host; components.port = feedURL.port
        guard let page = components.url else { throw AppUpdateFailure.invalidResponse }
        guard build > identity.build else {
            return AppUpdatePolicy(decision: .upToDate, currentBuild: identity.build, minimumSupportedBuild: 0,
                                   policyVersion: 0, targetRelease: nil)
        }
        let release = AppUpdateRelease(id: UUID(), version: version, buildNumber: build, minimumOSVersion: "",
            architecture: "universal", artifactURL: artifact?.url ?? page, artifactBytes: artifact?.bytes ?? 0,
            sha256: artifact?.sha256 ?? "", edSignature: artifact?.edSignature ?? "",
            releaseNotes: notes[language.rawValue] ?? notes[AppLanguage.fallback.rawValue] ?? "", downloadPageURL: page)
        return AppUpdatePolicy(decision: .optional, currentBuild: identity.build, minimumSupportedBuild: 0,
                               policyVersion: 0, targetRelease: release)
    }
}

extension AppUpdateCoordinator {
    public typealias FeedLoader = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// Reads `feedURL`, then the same path on `fallbackHost` when the first host fails or answers with something that
    /// is not the feed (some networks block pokeailday.com but not pokeailday.vercel.app).
    public static func staticFeedFetch(url feedURL: URL, fallbackHost: String? = nil,
                                       load: @escaping FeedLoader = { try await URLSession.shared.data(for: $0) })
        -> (AppUpdateIdentity) async throws -> AppUpdatePolicy {
        { identity in
            do { return try await fetchFeed(feedURL, identity: identity, load: load) } catch {
                guard let fallback = feedURL.onHost(fallbackHost) else { throw error }
                return try await fetchFeed(fallback, identity: identity, load: load)
            }
        }
    }

    private static func fetchFeed(_ feedURL: URL, identity: AppUpdateIdentity, load: FeedLoader) async throws -> AppUpdatePolicy {
        guard feedURL.scheme == "https", feedURL.host != nil, feedURL.user == nil else { throw AppUpdateFailure.invalidResponse }
        var request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        let (data, response) = try await load(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppUpdateFailure.invalidResponse }
        let feed = try JSONDecoder().decode(StaticReleaseFeed.self, from: data)
        return try feed.policy(feedURL: feedURL, identity: identity, language: L10n.language)
    }
}

extension URL {
    /// The same URL on another host, or `nil` when there is no different host to try.
    func onHost(_ host: String?) -> URL? {
        guard let host, !host.isEmpty, host != self.host,
              var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return nil }
        components.host = host; components.port = nil
        return components.url
    }
}

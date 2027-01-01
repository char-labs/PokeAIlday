import Foundation

/// The GitHub calls the profile pet needs: device-flow login and refresh (no client secret), the installation check and
/// the Contents API on `<login>/<login>`.
public struct GitHubClient: Sendable {
    static let commitMessage = "chore: update PokeAIlday pet"
    /// The `pokeailday` GitHub App's bot, so the app's commits do not count on the user's contribution graph.
    static let author = ["name": "pokeailday[bot]", "email": "371698300+pokeailday[bot]@users.noreply.github.com"]

    private let clientID: String
    private let transport: HTTPTransport
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(clientID: String, transport: HTTPTransport, now: @escaping @Sendable () -> Date = Date.init,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.clientID = clientID
        self.transport = transport
        self.now = now
        self.sleep = sleep
    }

    // MARK: Device flow

    public func startDeviceLogin() async throws -> DeviceCode {
        let json = try await oauth("https://github.com/login/device/code", ["client_id": clientID])
        guard let deviceCode = json["device_code"] as? String, let userCode = json["user_code"] as? String,
              let uri = (json["verification_uri"] as? String).flatMap(URL.init(string:)),
              let expiresIn = json["expires_in"] as? Int else { throw GitHubError.malformed }
        return DeviceCode(deviceCode: deviceCode, userCode: userCode, verificationURL: uri,
                          interval: .seconds(json["interval"] as? Int ?? 5), expiry: now() + TimeInterval(expiresIn))
    }

    /// Waits for the user to approve the code, polling at GitHub's interval (longer after `slow_down`).
    public func pollToken(_ code: DeviceCode) async throws -> GitHubTokens {
        var interval = code.interval
        while true {
            try await sleep(interval)
            do {
                return try await token(["client_id": clientID, "device_code": code.deviceCode,
                                        "grant_type": "urn:ietf:params:oauth:grant-type:device_code"])
            } catch GitHubError.authorizationPending {
                continue
            } catch GitHubError.slowDown {
                interval += .seconds(5)
            }
        }
    }

    public func refresh(_ tokens: GitHubTokens) async throws -> GitHubTokens {
        try await token(["client_id": clientID, "grant_type": "refresh_token", "refresh_token": tokens.refresh])
    }

    private func token(_ form: [String: String]) async throws -> GitHubTokens {
        let json = try await oauth("https://github.com/login/oauth/access_token", form)
        switch json["error"] as? String {
        case nil: break
        case "authorization_pending": throw GitHubError.authorizationPending
        case "slow_down": throw GitHubError.slowDown
        case "expired_token": throw GitHubError.expired
        case "access_denied": throw GitHubError.denied
        case "bad_refresh_token": throw GitHubError.badRefreshToken
        default: throw GitHubError.malformed
        }
        guard let access = json["access_token"] as? String, let refresh = json["refresh_token"] as? String,
              let expiresIn = json["expires_in"] as? Int, let refreshIn = json["refresh_token_expires_in"] as? Int
        else { throw GitHubError.malformed }
        let start = now()
        return GitHubTokens(access: access, accessExpiry: start + TimeInterval(expiresIn),
                            refresh: refresh, refreshExpiry: start + TimeInterval(refreshIn))
    }

    private func oauth(_ url: String, _ form: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = form.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves ":" alone; a form body must encode it.
        request.httpBody = Data((components.percentEncodedQuery ?? "").replacingOccurrences(of: ":", with: "%3A").utf8)
        return try await json(request)
    }

    // MARK: REST API

    public func login(token: String) async throws -> String {
        guard let login = try await json(api("user", token: token))["login"] as? String else { throw GitHubError.malformed }
        return login
    }

    public func repoExists(token: String, login: String) async throws -> Bool {
        do {
            _ = try await json(api("repos/\(login)/\(login)", token: token))
            return true
        } catch GitHubError.notFound {
            return false
        }
    }

    /// Whether the user installed the app on their profile repo.
    // shortcut: reads the first 100 installations and 100 repositories of each, enough for a profile repo choice.
    public func profileRepoInstalled(token: String, login: String) async throws -> Bool {
        let installations = try await json(api("user/installations?per_page=100", token: token))["installations"] as? [[String: Any]] ?? []
        for id in installations.compactMap({ $0["id"] as? Int }) {
            let page = try await json(api("user/installations/\(id)/repositories?per_page=100", token: token))
            let names = (page["repositories"] as? [[String: Any]] ?? []).compactMap { $0["full_name"] as? String }
            if names.contains(where: { $0.caseInsensitiveCompare("\(login)/\(login)") == .orderedSame }) { return true }
        }
        return false
    }

    /// An independent root keeps the user's files out of the pet branch. Never move an existing ref.
    func petBranch(token: String, login: String, create: Bool, initialize: Bool = false) async throws -> Bool {
        let repo = "repos/\(login)/\(login)"
        let branch = ReadmePetBlock.branch
        let metadata = try await json(api(repo, token: token))
        guard let main = metadata["default_branch"] as? String, main != branch else { throw GitHubError.conflict }
        let marker = ".pokeailday"
        let signature = "PokeAIlday profile pet v1\n"
        if let file = try await file(token: token, login: login, path: marker, branch: branch) {
            guard file.content == Data(signature.utf8) else { throw GitHubError.conflict }
            return true
        }
        guard create else { return false }
        if initialize {
            do {
                _ = try await json(api("\(repo)/commits/HEAD", token: token))
            } catch GitHubError.conflict {
                // GitHub cannot create a ref in an empty repository. No SHA means create only.
                try await put(token: token, login: login, path: "README.md", content: Data("\n".utf8), sha: nil)
            }
        }
        let tree = try await json(api("\(repo)/git/trees", token: token, method: "POST", body: [
            "tree": [["path": marker, "mode": "100644", "type": "blob", "content": signature]]
        ]))
        guard let treeID = tree["sha"] as? String else { throw GitHubError.malformed }
        let commit = try await json(api("\(repo)/git/commits", token: token, method: "POST", body: [
            "message": "chore: initialize PokeAIlday pet branch", "author": Self.author, "tree": treeID, "parents": []
        ]))
        guard let sha = commit["sha"] as? String else { throw GitHubError.malformed }
        do {
            _ = try await json(api("\(repo)/git/refs", token: token, method: "POST",
                                   body: ["ref": "refs/heads/\(branch)", "sha": sha]))
        } catch GitHubError.conflict {
            guard try await file(token: token, login: login, path: marker, branch: branch)?.content == Data(signature.utf8)
            else { throw GitHubError.conflict }
        }
        return true
    }

    public func file(token: String, login: String, path: String, branch: String? = nil) async throws -> (content: Data, sha: String)? {
        do {
            let query = branch.map { "?ref=\($0)" } ?? ""
            let json = try await json(api("repos/\(login)/\(login)/contents/\(path)\(query)", token: token))
            guard let sha = json["sha"] as? String, let encoded = json["content"] as? String,
                  let content = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters) else { throw GitHubError.malformed }
            if path == "README.md", json["encoding"] as? String == "none" || String(data: content, encoding: .utf8) == nil {
                throw GitHubError.malformed
            }
            return (content, sha)
        } catch GitHubError.notFound {
            return nil
        }
    }

    public func put(token: String, login: String, path: String, content: Data, sha: String?, branch: String? = nil) async throws {
        var body: [String: Any] = ["message": Self.commitMessage, "content": content.base64EncodedString(), "author": Self.author]
        if let branch { body["branch"] = branch }
        if let sha { body["sha"] = sha }
        _ = try await json(api("repos/\(login)/\(login)/contents/\(path)", token: token, method: "PUT", body: body))
    }

    public func delete(token: String, login: String, path: String, sha: String, branch: String? = nil) async throws {
        var body: [String: Any] = ["message": Self.commitMessage, "sha": sha, "author": Self.author]
        if let branch { body["branch"] = branch }
        _ = try await json(api("repos/\(login)/\(login)/contents/\(path)", token: token, method: "DELETE", body: body))
    }

    private func api(_ path: String, token: String, method: String = "GET", body: [String: Any]? = nil) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.github.com/\(path)")!)
        request.httpMethod = method
        // GitHub allows 60 seconds of caching, which would hide an app installed or a README edited just now.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        return request
    }

    private func json(_ request: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200..<300: break
        case 401: throw GitHubError.unauthorized
        case 403: throw GitHubError.forbidden
        case 404: throw GitHubError.notFound
        case 409, 422: throw GitHubError.conflict
        default: throw GitHubError.http(response.statusCode)
        }
        if data.isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}

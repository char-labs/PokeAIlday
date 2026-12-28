import CryptoKit
import Foundation
import GameNotifications
@testable import PetDomain
import Testing
import TokenUsageTracking

private final class CloudProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var responseBody = Data()
    nonisolated(unsafe) static var methods: [String] = []
    nonisolated(unsafe) static var putResponse: Data?
    nonisolated(unsafe) static var responses: [String: Data] = [:]
    nonisolated(unsafe) static var bodies: [[String: String]] = []
    nonisolated(unsafe) static var authorization: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, let method = request.httpMethod else { return }
        Self.methods.append("\(method) \(url.path)")
        Self.authorization.append(request.value(forHTTPHeaderField: "Authorization") ?? "")
        if method == "POST" {
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 4096)
                let count = stream.read(&bytes, maxLength: bytes.count)
                if count > 0 { body = Data(bytes.prefix(count)) }
            }
            Self.bodies.append((try? JSONDecoder().decode([String: String].self, from: body)) ?? [:])
        }
        if Self.status == 0 {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let put = method == "PUT" ? Self.putResponse : nil
        guard let response = HTTPURLResponse(url: url, statusCode: put == nil ? Self.status : 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: put ?? Self.responses[url.path] ?? Self.responseBody)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class CloudNotifications: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}

@MainActor
@Suite(.serialized)
struct CloudAccountTests {
    /// Run only on a disposable local service with two freshly seeded sessions. Never reads a player's save or Keychain.
    private struct Member {
        let name: String
        let held: InventoryItem?
        let evolution: String?
        init(_ name: String, _ held: InventoryItem? = nil, _ evolution: String? = nil) {
            self.name = name
            self.held = held
            self.evolution = evolution
        }
    }

    private func armClient(_ mode: String, root: URL, tag: String, pair: Int = 0) throws -> CloudAccount {
        struct Seed: Decodable { let userId: UUID; let deviceId: UUID; let token: String }
        let env = ProcessInfo.processInfo.environment
        let input = URL(fileURLWithPath: try #require(env["POKEAILDAY_\(mode)_TEST_DIR"]))
        let port = try #require(env["POKEAILDAY_\(mode)_TEST_PORT"].flatMap(UInt16.init))
        let origin = try #require(URL(string: "http://127.0.0.1:\(port)"))
        let scope = "cloud.\(Bundle.main.bundleIdentifier ?? "mac").\(origin.absoluteString)"
        let seed = try JSONDecoder().decode(Seed.self, from: Data(contentsOf: input.appendingPathComponent("\(pair)-\(tag).json")))
        guard let defaults = UserDefaults(suiteName: root.lastPathComponent + tag) else { throw CloudError.invalidResponse }
        let folder = root.appendingPathComponent(tag)
        if defaults.string(forKey: scope + ".device") == nil {
            defaults.set(seed.deviceId.uuidString, forKey: scope + ".device")
            defaults.set(true, forKey: scope + ".signedIn")
            defaults.set(true, forKey: scope + ".\(seed.userId).consent")
        }
        let credentials = CloudTransport.Session(userId: seed.userId, token: seed.token, expiresAt: Date().addingTimeInterval(200000))
        let data = try JSONEncoder().encode(credentials)
        let client = CloudTransport(origin: origin, defaults: defaults,
                                    read: { String(decoding: data, as: UTF8.self) }, persist: { _ in })
        let store = TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"),
            notificationTransport: CloudNotifications(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        return CloudAccount(store: store, api: client)
    }

    /// Real API + two independent save roots. A third signed-in device observes account-wide invalidation.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["POKEAILDAY_SYNC_TEST_DIR"] != nil))
    func syntheticArmMultiMac() async throws {
        let input = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["POKEAILDAY_SYNC_TEST_DIR"]))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cloud-pair-\(UUID())")
        defer {
            for tag in ["a", "b", "c"] { UserDefaults.standard.removePersistentDomain(forName: root.lastPathComponent + tag) }
            try? FileManager.default.removeItem(at: root)
        }
        func signal(_ command: String, waitFor response: String) async throws {
            try Data().write(to: input.appendingPathComponent(command))
            let deadline = ContinuousClock.now.advanced(by: .seconds(120))
            while !FileManager.default.fileExists(atPath: input.appendingPathComponent(response).path) {
                guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        func checkBackups(_ account: CloudAccount, remote: CloudAccount) throws {
            let folder = try #require(account.conflict?.folder)
            let save = try #require(account.store.localSave)
            let mac = try save.decodeBackup(at: folder.appendingPathComponent("mac.pokeaildaysave")).game
            let cloud = try save.decodeBackup(at: folder.appendingPathComponent("cloud.pokeaildaysave")).game
            #expect(mac == account.store.game)
            #expect(try CloudSnapshot(cloud).fingerprint == CloudSnapshot(remote.store.game).fingerprint)
            #expect(cloud.analyticsProfile == mac.analyticsProfile)
        }
        let a = try armClient("SYNC", root: root, tag: "a")
        var b = try armClient("SYNC", root: root, tag: "b")
        let c = try armClient("SYNC", root: root, tag: "c")
        try #require(a.owner == b.owner && a.owner == c.owner && a.owner != nil)
        try #require(a.api.device != b.api.device && a.store.localSave?.url != b.store.localSave?.url)
        try await a.loadAccount()
        #expect(a.devices.count == 3)
        a.store.chooseStarter("Bulbasaur")
        try await a.synchronize()
        try await b.synchronize()
        try checkBackups(b, remote: a)
        try await b.synchronize(choice: .cloud)
        #expect(a.store.game.activeID == b.store.game.activeID)
        #expect(a.store.game.analyticsProfile != b.store.game.analyticsProfile)
        let peer = UUID()
        b.store.changeLocal { $0.blockTrader(peer, name: "Test") }

        try await signal("stop", waitFor: "offline")
        a.store.changeLocal { $0.buyBall() }
        b.store.changeLocal { $0.buyPotion() }
        let progress = b.store.game
        for player in [a, b] {
            await #expect(throws: URLError.self) { try await player.synchronize() }
            #expect(player.enabled && player.store.isLocalOnly && !player.store.localSaveBlocked)
            #expect(player.store.tradeCenter != nil && player.store.linkBattleCenter != nil)
        }
        await #expect(throws: URLError.self) { try await b.leave(delete: true) }
        #expect(b.owner != nil && b.enabled)
        b = try armClient("SYNC", root: root, tag: "b")
        #expect(b.store.game == progress)
        try await signal("start", waitFor: "online")

        try await a.synchronize()
        try await b.synchronize()
        try checkBackups(b, remote: a)
        try await b.synchronize(choice: .mac)
        try await a.synchronize()
        #expect(b.conflict == nil && a.conflict == nil)
        #expect(a.store.game.inventory == progress.inventory && b.store.game.inventory == progress.inventory)
        #expect(!a.store.game.isBlocked(peer) && b.store.game.isBlocked(peer))
        let latest = try await CloudSnapshot.read(a.request("/v1/cloud/save"))
        #expect(latest.version == 3)
        #expect(try latest.snapshot.fingerprint == CloudSnapshot(progress).fingerprint)

        a.store.changeLocal { $0.buyEther() }
        b.store.changeLocal { $0.buyBall() }
        try await a.synchronize()
        try await b.synchronize()
        try checkBackups(b, remote: a)
        try await b.synchronize(choice: .cloud)
        #expect(b.store.game.inventory == a.store.game.inventory)
        #expect(b.store.game.isBlocked(peer))
        #expect(try b.store.localSave?.load()?.snapshot.game == b.store.game)

        try await a.leave(delete: false)
        try await b.loadAccount()
        #expect(!b.devices.contains { $0.deviceId == a.api.device } && b.devices.count == 2)
        let loggedOut = try armClient("SYNC", root: root, tag: "a")
        #expect(loggedOut.owner == nil && !loggedOut.enabled)
        #expect(loggedOut.store.game == a.store.game)
        try await b.leave(delete: true)
        #expect(b.owner == nil && !b.enabled)
        #expect(try b.store.localSave?.load()?.snapshot.game == b.store.game)
        c.perform { try await c.loadAccount() }
        while c.busy { try await Task.sleep(for: .milliseconds(10)) }
        #expect(c.owner == nil && !c.enabled)
        #expect(c.store.isLocalOnly && !c.store.localSaveBlocked)
    }

    private func withArmPlayers(_ mode: String, pair: Int = 0, left: Member = Member("Vaporeon"),
                                right: Member = Member("Vaporeon"), _ run: (CloudAccount, CloudAccount) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cloud-test-\(UUID())")
        defer {
            for tag in ["a", "b"] { UserDefaults.standard.removePersistentDomain(forName: root.lastPathComponent + tag) }
            try? FileManager.default.removeItem(at: root)
        }
        func account(_ tag: String, _ species: String, _ item: InventoryItem? = nil) throws -> CloudAccount {
            let actor = try armClient(mode, root: root, tag: tag, pair: pair)
            let store = actor.store
            if mode == "PVP" && pair > 0 {
                store.chooseStarter(species)
                return actor
            }
            var pet = GamePokemon(species: species, level: 30)
            var random = LocalBattleRandom(state: 77)
            pet.refreshLocalStats(random: &random, initialAbilitySlot: 1)
            pet.heldItem = item?.heldID
            if mode == "PVP" {
                let tailWhip = try #require(LocalMoveCatalog.data.moves.first(where: { $0.moveId == 39 }))
                pet.moves = [tailWhip]
            }
            store.changeLocal {
                $0.setTrainer(name: "Test" + tag, appearance: .male)
                $0.pokemon = [pet]
                $0.activeID = pet.id
                $0.caughtSpecies = [pet.serverStats?.dexNumber ?? 0]
            }
            #expect(store.game.tradeRejection(giving: pet.id) == nil)
            return actor
        }
        let a = try account("a", left.name, left.held)
        let b = try account("b", right.name, right.held)
        for player in [a, b] {
            try await player.loadAccount()
            try await player.synchronize()
            try #require(player.lastSync != nil && player.conflict == nil)
        }
        try await run(a, b)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["POKEAILDAY_PVP_TEST_DIR"] != nil))
    func syntheticArmStarters() async throws {
        let pairs = [("Bulbasaur", "Chikorita"), ("Charmander", "Cyndaquil"), ("Squirtle", "Totodile")]
        for (index, pair) in pairs.enumerated() {
            try await withArmPlayers("PVP", pair: index + 1, left: Member(pair.0), right: Member(pair.1)) { a, b in
                try await playArmBattle(a, b)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["POKEAILDAY_PVP_TEST_DIR"] != nil))
    func syntheticArmPvp() async throws {
        try await withArmPlayers("PVP") { a, b in try await playArmBattle(a, b) }
    }

    private func playArmBattle(_ a: CloudAccount, _ b: CloudAccount) async throws {
        let recipient = try #require(b.owner)
        let id = UUID()
        let path = "/v1/battle-invitations"
        let body = try JSONEncoder().encode(["recipientId": recipient.uuidString, "requestId": id.uuidString])
        _ = try await a.request(path, method: "POST", body: body)
        let inbox = try await JSONDecoder().decode(InvitationInbox.self, from: b.request(path))
        try #require(inbox.invitations.contains { $0.id == id && $0.status == .pending })
        _ = try await b.request("\(path)/\(id)/response", method: "POST", body: JSONEncoder().encode(["status": "ACCEPTED"]))
        func current(_ player: CloudAccount) async throws -> PvpBattle {
            try await CloudTransport.wireDecoder().decode(PvpBattle.self, from: player.request("/v1/pvp/current"))
        }
        func submit(_ player: CloudAccount, _ action: PvpAction) async throws -> PvpBattle {
            let response = try await player.request("/v1/pvp/\(id)/actions", method: "POST", body: JSONEncoder().encode(action))
            return try CloudTransport.wireDecoder().decode(PvpBattle.self, from: response)
        }
        let first = try await current(a)
        try #require(first.isActive && first.id == id)
        let move = PvpAction(turn: 1, kind: "MOVE", moveSlot: 0)
        _ = try await submit(a, move)
        _ = try await submit(a, move)
        let next = try await submit(b, PvpAction(turn: 1, kind: "MOVE", moveSlot: 0))
        if next.isActive {
            try #require(next.turn == 2)
            _ = try await submit(a, PvpAction(turn: 2, kind: "FORFEIT"))
        }
        let final = try await current(b)
        try #require(!final.isActive && final.winner != nil)
        if next.isActive { #expect(final.winner == recipient) }
        for player in [a, b] {
            try await player.loadAccount()
            let result = try await CloudSnapshot.read(player.request("/v1/cloud/save"))
            #expect(result.version == 1)
            #expect(try CloudSnapshot(player.store.game).fingerprint == result.snapshot.fingerprint)
        }
        let victor = final.winner == recipient ? b : a
        let defeated = final.winner == recipient ? a : b
        #expect(defeated.history?.onlineLosses == 1)
        #expect(victor.history?.onlineWins == 1)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["POKEAILDAY_TRADE_TEST_DIR"] != nil))
    func syntheticArmTrade() async throws {
        struct Offer: Encodable { let action: String; var peer: UUID?; var pokemon: UUID?; var version: Int? }
        struct Status: Decodable { let status: String }

        let pairs: [(Member, Member)] = [
            (Member("Onix", .metalCoat, "Steelix"), Member("Machoke", .expShare, "Machamp")),
            (Member("Seadra", .dragonScale, "Kingdra"), Member("Slowpoke", .kingsRock, "Slowking")),
            (Member("Porygon", .upGrade, "Porygon2"), Member("Poliwhirl", .kingsRock, "Politoed")),
            (Member("Scyther", .metalCoat, "Scizor"), Member("Haunter", nil, "Gengar")),
            (Member("Kadabra", nil, "Alakazam"), Member("Graveler", nil, "Golem")),
            (Member("Vaporeon", .leftovers), Member("Onix", .oranBerry))
        ]
        for (index, pair) in pairs.enumerated() {
            try await withArmPlayers("TRADE", pair: index, left: pair.0, right: pair.1) { a, b in
                let id = UUID()
                func update(_ actor: CloudAccount, _ body: Offer) async throws -> String {
                    let response = try await actor.request("/v1/cloud/trades/\(id)", method: "POST", body: JSONEncoder().encode(body))
                    return try JSONDecoder().decode(Status.self, from: response).status
                }
                let first = try #require(a.store.game.activeID)
                let second = try #require(b.store.game.activeID)
                let offered = try await update(a, Offer(action: "OFFER", peer: b.owner, pokemon: first, version: 1))
                try #require(offered == "OFFERED")
                let accepted = try await update(b, Offer(action: "ACCEPT", pokemon: second, version: 1))
                try #require(accepted == "ACCEPTED")
                let confirmed = try await update(a, Offer(action: "CONFIRM"))
                try #require(confirmed == "COMPLETED")
                for player in [a, b] {
                    let result = try await CloudSnapshot.read(player.request("/v1/cloud/save"))
                    #expect(result.version == 2)
                    try await player.synchronize()
                    #expect(player.conflict == nil)
                    #expect(try player.store.localSave?.load()?.snapshot.game == player.store.game)
                }
                for (player, member, incoming) in [(a, pair.1, second), (b, pair.0, first)] {
                    var game = player.store.game
                    #expect(game.activeID == incoming)
                    let held = member.held == .expShare ? nil : member.held?.heldID
                    #expect(game.active?.heldItem == held)
                    #expect(game.active?.progression.pendingEvolution?.targetSpeciesName == member.evolution)
                    if let evolution = member.evolution {
                        game.acceptEvolution(of: incoming)
                        #expect(game.active?.name == evolution)
                        #expect(game.active?.heldItem == nil)
                    }
                }
                if pair.1.held == .expShare { #expect(b.store.game.inventory.quantity(of: .expShare) == 1) }
            }
        }
    }

    private func withAccount(consent: Bool = true, signedIn: Bool = true, browser: ((URL) async throws -> URL)? = nil,
                             _ test: (CloudAccount) async throws -> Void) async throws {
        let suite = "cloud-test-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let origin = try #require(URL(string: "https://invalid.example"))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CloudProtocol.self]
        let session = URLSession(configuration: config)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
            session.invalidateAndCancel()
        }
        CloudProtocol.methods = []
        CloudProtocol.responses = [:]
        CloudProtocol.bodies = []
        CloudProtocol.authorization = []
        CloudProtocol.status = 200
        CloudProtocol.putResponse = nil
        let credentials = CloudTransport.Session(userId: UUID(), token: "test", expiresAt: Date().addingTimeInterval(200000))
        let scope = "cloud.\(Bundle.main.bundleIdentifier ?? "mac").\(origin.absoluteString)"
        defaults.set(signedIn, forKey: scope + ".signedIn")
        defaults.set(consent, forKey: scope + ".\(credentials.userId).consent")
        let data = try JSONEncoder().encode(credentials)
        let client = CloudTransport(origin: origin, defaults: defaults, session: session,
                                    read: { String(decoding: data, as: UTF8.self) }, persist: { _ in }, browser: browser)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"),
            notificationTransport: CloudNotifications(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        try await test(CloudAccount(store: store, api: client))
    }

    private func payload(_ game: TrainerGame, version: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "state": JSONSerialization.jsonObject(with: CloudSnapshot(game).data),
            "schemaVersion": 1, "version": version,
        ])
    }

    @Test func missingOrInvalidServerLeavesAccountsUnconfigured() {
        #expect(CloudTransport.validatedOrigin(nil) == nil)
        for value in ["", "http://remote.example", "https://user@remote.example", "https://remote.example/login/",
                      "https://remote.example?token=secret", "https://remote.example#fragment"] {
            #expect(CloudTransport.validatedOrigin(value) == nil)
        }
        #expect(CloudTransport.validatedOrigin("https://api.example")?.host == "api.example")
    }

    @Test func unavailableLoginDoesNotOpenBrowserOrAffectLocalAdventure() async throws {
        try await withAccount(signedIn: false, browser: { _ in
            Issue.record("Unexpected browser launch")
            throw CancellationError()
        }) { account in
            account.store.chooseStarter("Bulbasaur")
            CloudProtocol.status = 503
            await #expect(throws: CloudError.self) { try await account.signIn() }
            #expect(account.owner == nil && !account.enabled)
            #expect(account.store.isLocalOnly && !account.store.localSaveBlocked)
            let saved = try account.store.localSave?.load()?.snapshot.game
            #expect(saved?.active?.name == "Bulbasaur")
            #expect(CloudProtocol.methods == ["POST /v1/auth/attempts"])
        }
    }

    @Test func signInUsesOnlyThisAttemptAndAnAppCode() throws {
        let attempt = CloudTransport.Attempt()
        let id = String(repeating: "a", count: 43)
        #expect(attempt.state.count == 43 && attempt.verifier.count == 43 && attempt.challenge.count == 43)
        #expect(attempt.state != attempt.verifier && attempt.state != CloudTransport.Attempt().state)
        #expect(try attempt.website(id: id, linking: nil, language: .korean).absoluteString ==
                "https://pokeailday.com/login/#attempt=\(id)")
        #expect(try attempt.website(id: id, linking: .google, language: .english).absoluteString ==
                "https://pokeailday.com/en/login/#attempt=\(id)&provider=google")
        #expect(throws: CloudError.self) { try attempt.website(id: id + "&provider=github", linking: nil, language: .english) }
        let callback = "pokeailday://auth/callback"
        let query = "code=app.\(id)&state=\(attempt.state)"
        #expect(try attempt.code(from: #require(URL(string: "\(callback)?\(query)"))) == "app.\(id)")
        for value in ["https://auth/callback?\(query)", "pokeailday://wrong/callback?\(query)",
                      "pokeailday://user@auth/callback?\(query)", "\(callback)?\(query)&state=other",
                      "\(callback)?code=app.\(id)", "\(callback)?code=app.\(id)&state=other",
                      "\(callback)?code=web.\(id)&state=\(attempt.state)", "\(callback)?\(query)#extra",
                      "\(callback)?error=authentication_failed&state=\(attempt.state)"] {
            let url = try #require(URL(string: value))
            #expect(throws: CloudError.self) { try attempt.code(from: url) }
        }
        let denied = try #require(URL(string: "\(callback)?error=access_denied&state=\(attempt.state)"))
        #expect(throws: CancellationError.self) { try attempt.code(from: denied) }
    }

    @Test func websiteLoginThenLinkUsesSameDeviceAndNeverEnablesUploads() async throws {
        let id = String(repeating: "x", count: 43)
        let user = UUID()
        var opened: [URL] = []
        let browser: (URL) async throws -> URL = { url in
            opened.append(url)
            let state = try #require(CloudProtocol.bodies.last?["state"])
            return try #require(URL(string: "pokeailday://auth/callback?code=app.\(id)&state=\(state)"))
        }
        try await withAccount(signedIn: false, browser: browser) { account in
            func mock(_ path: String, _ data: Any) throws {
                CloudProtocol.responses["/v1/" + path] = try JSONSerialization.data(withJSONObject: data)
            }
            func exchange(_ owner: UUID) throws {
                try mock("auth/session/exchange", ["userId": owner.uuidString, "token": "new", "expiresAt": "2099-01-01T00:00:00Z"])
            }
            try mock("auth/attempts", ["attemptId": id])
            try exchange(user)
            try mock("cloud/account", ["userId": user.uuidString, "providers": ["google"]])
            try mock("auth/sessions", [])
            try mock("cloud/history", ["onlineWins": 0, "onlineLosses": 0, "onlineDraws": 0, "rematchWins": 0, "leagueWins": 0])
            try await account.signIn()
            #expect(account.owner == user && account.login == nil && account.providers == [.google])
            #expect(!account.enabled && account.store.isLocalOnly)
            let device = account.api.device.uuidString
            let first = try #require(CloudProtocol.bodies.first)
            let second = try #require(CloudProtocol.bodies.dropFirst().first)
            #expect(first["deviceId"] == device && second["deviceId"] == device && first["linkProvider"] == nil)
            #expect(second["code"] == "app.\(id)")
            let verifier = try #require(second["codeVerifier"])
            let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            #expect(first["codeChallenge"] == challenge)
            #expect(opened.first?.fragment == "attempt=\(id)" && opened.first?.query == nil)
            #expect(CloudProtocol.authorization.prefix(2) == ["", ""])
            try exchange(UUID())
            await #expect(throws: CloudError.self) { try await account.signIn(linking: .github) }
            #expect(account.owner == user && account.api.owner == user && account.providers == [.google])
            try exchange(user)
            try mock("cloud/account", ["userId": user.uuidString, "githubLogin": "tester", "providers": ["github", "google"]])
            try await account.signIn(linking: .github)
            #expect(account.owner == user && account.login == "tester" && !account.enabled)
            #expect(account.providers == [.github, .google])
            #expect(CloudProtocol.bodies.dropLast().last?["linkProvider"] == "github")
            #expect(CloudProtocol.authorization.suffix(5).prefix(2) == ["Bearer new", ""])
            #expect(opened.last?.fragment == "attempt=\(id)&provider=github")
            #expect(!CloudProtocol.methods.contains { $0.contains("/save") })
        }
    }

    @Test func loginAloneNeverUploadsOrChangesLocalGameMode() async throws {
        try await withAccount(consent: false) { account in
            #expect(account.owner != nil)
            account.store.chooseStarter("Bulbasaur")
            try await account.synchronize()
            #expect(CloudProtocol.methods.isEmpty)
            #expect(account.store.isLocalOnly && account.store.online == nil)
            #expect(account.store.tradeCenter != nil && account.store.linkBattleCenter != nil)
        }
    }

    @Test func failedGetLeavesLocalActivityAvailableAndNeverIssuesPut() async throws {
        try await withAccount { account in
            let store = account.store
            CloudProtocol.status = 0
            await #expect(throws: URLError.self) { try await account.synchronize() }
            store.chooseStarter("Bulbasaur")
            #expect(try store.localSave?.load()?.snapshot.game.active?.name == "Bulbasaur")
            CloudProtocol.status = 503
            await #expect(throws: CloudError.self) { try await account.synchronize() }
            #expect(CloudProtocol.methods == ["GET /v1/cloud/save", "GET /v1/cloud/save"])
            #expect(!store.localSaveBlocked && store.isLocalOnly)
            try await account.leave(delete: false)
            #expect(account.owner == nil && !account.enabled)
            #expect(store.game.active?.name == "Bulbasaur")
        }
    }

    @Test func distinctFirstSavePreservesBothSealedBackupsAndChecksVersionAgain() async throws {
        try await withAccount { account in
            let store = account.store
            store.chooseStarter("Bulbasaur")
            let local = store.game
            var remote = TrainerGame()
            remote.chooseStarter("Squirtle")
            CloudProtocol.responseBody = try payload(remote, version: 7)
            try await account.synchronize()
            let review = try #require(account.conflict)
            let save = try #require(store.localSave)
            #expect(try save.decodeBackup(at: review.folder.appendingPathComponent("mac.pokeaildaysave")).game == local)
            #expect(try save.decodeBackup(at: review.folder.appendingPathComponent("cloud.pokeaildaysave")).game.active?.name == "Squirtle")
            CloudProtocol.responseBody = try payload(remote, version: 8)
            try await account.synchronize(choice: .cloud)
            #expect(account.conflict?.version == 8)
            #expect(store.game == local)
            try await account.synchronize(choice: .cloud)
            #expect(store.game.active?.name == "Squirtle")
            #expect(store.game.analyticsProfile == local.analyticsProfile)
            #expect(try save.load()?.snapshot.game.active?.name == "Squirtle")
            #expect(account.conflict == nil)
            let remoteData = try CloudSnapshot(remote).data
            let localData = try CloudSnapshot(store.game).data
            #expect(remoteData == localData)
            try await account.synchronize()
            #expect(CloudProtocol.methods == Array(repeating: "GET /v1/cloud/save", count: 4))
        }
    }

    @Test func damagedBackupRequiresNewPairAndAnotherChoice() async throws {
        try await withAccount { account in
            let store = account.store
            store.chooseStarter("Bulbasaur")
            let local = store.game
            var remote = TrainerGame()
            remote.chooseStarter("Squirtle")
            CloudProtocol.responseBody = try payload(remote, version: 7)
            try await account.synchronize()
            let original = try #require(account.conflict?.folder)
            try Data("damaged".utf8).write(to: original.appendingPathComponent("mac.pokeaildaysave"))
            try await account.synchronize(choice: .cloud)
            #expect(store.game == local)
            let replacement = try #require(account.conflict?.folder)
            #expect(original != replacement)
            let save = try #require(store.localSave)
            #expect(try save.decodeBackup(at: replacement.appendingPathComponent("mac.pokeaildaysave")).game == local)
            #expect(try save.decodeBackup(at: replacement.appendingPathComponent("cloud.pokeaildaysave")).game.activeID == remote.activeID)
            try await account.synchronize(choice: .cloud)
            #expect(store.game.activeID == remote.activeID)
            #expect(account.conflict == nil)
        }
    }

    @Test func firstUploadThenRetryAndRemoteOnlyUpdate() async throws {
        try await withAccount { account in
            let store = account.store
            store.chooseStarter("Bulbasaur")
            CloudProtocol.status = 404
            let payload1 = try payload(store.game, version: 1)
            CloudProtocol.putResponse = payload1
            try await account.synchronize()
            #expect(CloudProtocol.methods == ["GET /v1/cloud/save", "PUT /v1/cloud/save"])
            #expect(account.lastSync != nil)
            CloudProtocol.status = 200
            CloudProtocol.responseBody = payload1
            try await account.synchronize()
            var remote = TrainerGame()
            remote.chooseStarter("Charmander")
            CloudProtocol.responseBody = try payload(remote, version: 2)
            try await account.synchronize()
            #expect(CloudProtocol.methods.filter { $0.hasPrefix("PUT") }.count == 1)
            #expect(account.conflict == nil)
            #expect(store.game.active?.name == "Charmander")
            #expect(try store.localSave?.load()?.snapshot.game.active?.name == "Charmander")
        }
    }

    @Test func failedDeletionKeepsAccountAndLocalAdventure() async throws {
        try await withAccount { account in
            let store = account.store
            store.chooseStarter("Bulbasaur")
            CloudProtocol.status = 503
            await #expect(throws: CloudError.self) { try await account.leave(delete: true) }
            #expect(account.owner != nil && account.enabled)
            CloudProtocol.status = 204
            try await account.leave(delete: true)
            #expect(account.owner == nil && !account.enabled)
            #expect(store.game.active?.name == "Bulbasaur")
        }
    }

    @Test func fractionalAndWholeSessionDates() throws {
        for time in ["2026-12-23T12:17:32.018213Z", "2026-12-23T12:17:32Z"] {
            let body = try JSONEncoder().encode(["userId": UUID().uuidString, "token": "demo", "expiresAt": time])
            let session = try CloudTransport.wireDecoder().decode(CloudTransport.Session.self, from: body)
            #expect(session.token == "demo")
        }
    }

    @Test func cloudProjectionUsesGameFieldsOnlyAndRoundTrips() throws {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        game.assignAnalyticsProfileIfNeeded()
        let snapshot = try CloudSnapshot(game)
        let text = String(decoding: snapshot.data, as: UTF8.self)
        for key in ["analytics", "localDesktop", "processedTokens", "processedTokenCount", "serverAuthority", "activitySyncVersion", "message"] {
            #expect(!text.contains(key))
        }
        let remote = try CloudSnapshot.read(payload(game, version: 2))
        #expect(remote.snapshot.fingerprint == snapshot.fingerprint)
        let store = LocalGameSaveStore(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let restored = try remote.snapshot.restoring(over: TrainerGame(), in: store)
        #expect(restored.active?.id == game.active?.id)
        #expect(restored.analyticsProfile == nil)
    }
}

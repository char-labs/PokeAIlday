import AuthenticationServices
import AppKit
import CryptoKit
import AppUpdates
import Foundation
import Security
import PetDomain
import PetPresentation

struct DeviceSessionPayload: Decodable {
    let token: String
    let expiresAt: Date
    let userId: UUID
}

struct GameSavePayload: Codable {
    let version: Int64
    let schemaVersion: Int
    let state: JSONValue
    let updatedAt: Date
    let presentation: BattlePresentation?
    private enum CodingKeys: String, CodingKey { case version, schemaVersion, state, updatedAt, presentation }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int64.self, forKey: .version)
        schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
        state = try values.decode(JSONValue.self, forKey: .state)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        presentation = try? values.decodeIfPresent(BattlePresentation.self, forKey: .presentation)
    }
}

struct DeviceInfoPayload: Decodable {
    let deviceId: UUID
    let deviceName: String
    let createdAt: Date
    let lastSeenAt: Date
}

struct GamePolicyPayload: Decodable {
    struct Roster: Decodable {
        let maximumPokemonCount: Int
    }

    let policyVersion: Int
    let roster: Roster
}

struct WildCatalogPayload: Decodable {
    struct Rules: Decodable {
        let balls: [Offer]
        let items: [Offer]
        let encounterXP: Int
        let cooldownSeconds: Int
        let encounterCooldownSeconds: Int?
    }
    struct Offer: Decodable {
        let id: String
        let name: String
        let price: Int
        let requiredBadges: Int
        let requiredLevel: Int
    }
    let version: String
    let rules: Rules
}

indirect enum JSONValue: Codable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .object(let values): try container.encode(values)
        case .array(let values): try container.encode(values)
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    var foundationValue: Any {
        switch self {
        case .object(let values): values.mapValues(\.foundationValue)
        case .array(let values): values.map(\.foundationValue)
        case .string(let value): value
        case .number(let value): value
        case .bool(let value): value
        case .null: NSNull()
        }
    }
}

@MainActor
final class GameSyncClient: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GameSyncClient()
    private let baseURL = URL(string:
        ProcessInfo.processInfo.environment["POKEAILDAY_API_URL"]
            ?? Bundle.main.object(forInfoDictionaryKey: "PokeAIldayAPIBaseURL") as? String
            ?? "https://api.pokeailday.example"
    )!
    private let defaults = UserDefaults.standard
    private let sessionKey = "pokeailday.device-session"
    private let versionKey = "pokeailday.game-save-version"
    private let sessionExpiryKey = "pokeailday.device-session-expiry"
    private var sessionRefreshTask: Task<Void, Error>?
    private let conflictKey = "pokeailday.game-save-conflict"
    private let syncMessageKey = "pokeailday.game-save-sync-message"
    private let syncedHashKey = "pokeailday.game-save-synced-hash"
    private let pendingCommandKey = "pokeailday.pending-game-command"
    private let accountIDKey = "pokeailday.sync-account-id"
    private let activityEnabledKey = "pokeailday.activity-sync-enabled"
    private var stateRevision = 0
    private(set) var latestAuthoritativeState: Data?
    private(set) var commandWasSuperseded = false
    var accountIdentifier: UUID? { defaults.string(forKey: accountIDKey).flatMap(UUID.init(uuidString:)) }
    var activitySyncEnabled: Bool { defaults.bool(forKey: activityEnabledKey) }
    var currentDeviceIdentifier: UUID { deviceIdentifier }
    private(set) var latestBattlePresentation: BattlePresentation?
    private var authSession: ASWebAuthenticationSession?
    private var syncInFlight = false
    private var accountOperationInFlight = false
    private(set) var isSignedIn = false
    private(set) var hasConflict = false
    private(set) var syncMessage: String?

    private override init() {
        super.init()
        isSignedIn = Keychain.read(key: sessionKey) != nil && (defaults.object(forKey: sessionExpiryKey) as? Date ?? .distantPast) > Date()
        hasConflict = defaults.data(forKey: conflictKey) != nil
        syncMessage = defaults.string(forKey: syncMessageKey)
    }

    func signIn(localState: Data) async throws -> Data? {
        guard !accountOperationInFlight else { throw SyncError.invalidResponse }
        accountOperationInFlight = true
        stateRevision += 1
        defer { accountOperationInFlight = false }
        while syncInFlight { try await Task.sleep(for: .milliseconds(50)) }
        defaults.set(localState, forKey: "pokeailday.pre-sync-local-save")
        let deviceID = deviceIdentifier
        var components = URLComponents(url: baseURL.appending(path: "/v1/auth/github/start"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "deviceId", value: deviceID.uuidString),
            URLQueryItem(name: "deviceName", value: Host.current().localizedName ?? "Mac"),
        ]
        let callback = try await authorize(url: components.url!)
        guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else {
            throw SyncError.invalidCallback
        }
        let session: DeviceSessionPayload = try await request(path: "/v1/auth/session/exchange", method: "POST", body: ["code": code], token: nil)
        if accountIdentifier != session.userId {
            for key in [versionKey, syncedHashKey, pendingCommandKey, conflictKey, activityEnabledKey] {
                defaults.removeObject(forKey: key)
            }
            latestAuthoritativeState = nil
            hasConflict = false
        }
        stateRevision += 1
        defaults.set(session.userId.uuidString, forKey: accountIDKey)
        try Keychain.write(session.token, key: sessionKey)
        defaults.set(session.expiresAt, forKey: sessionExpiryKey)
        isSignedIn = true
        let serverSave: GameSavePayload? = try await requestOptional(path: "/v1/game-save", method: "GET")
        if let serverSave {
            defaults.set(serverSave.version, forKey: versionKey)
            let snapshot = try JSONEncoder.syncEncoder.encode(serverSave)
            defaults.set(snapshot, forKey: conflictKey)
            hasConflict = true
            setSyncMessage("다른 기기 저장본과 비교해 사용할 저장본을 선택해 주세요")
            return nil
        }
        return nil
    }

    func sync(state: Data) async {
        guard !activitySyncEnabled else { return }
        let fingerprint = Self.fingerprint(state)
        guard !accountOperationInFlight, !hasConflict, !syncInFlight,
              defaults.string(forKey: syncedHashKey) != fingerprint else { return }
        syncInFlight = true
        defer { syncInFlight = false }
        do {
            try await refreshSessionIfNeeded()
            guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
            let body: [String: Any] = [
                "expectedVersion": defaults.object(forKey: versionKey) as? Int64 ?? 0,
                "schemaVersion": 1,
                "state": try JSONSerialization.jsonObject(with: state),
            ]
            let data = try JSONSerialization.data(withJSONObject: body)
            let result: GameSavePayload = try await request(path: "/v1/game-save", method: "PUT", rawBody: data, token: token)
            defaults.set(result.version, forKey: versionKey)
            defaults.set(fingerprint, forKey: syncedHashKey)
            setSyncMessage("동기화 완료")
        } catch SyncError.conflict(let current) {
            if let save = try? JSONDecoder.syncDecoder.decode(GameSavePayload.self, from: current),
               case .object(let fields) = save.state,
               case .number(let version)? = fields["activitySyncVersion"], version == 1,
               (try? acceptServerSave(save)) != nil {
                defaults.removeObject(forKey: conflictKey)
                hasConflict = false
                setSyncMessage("다른 기기의 최신 활동 상태를 반영했습니다")
                return
            }
            defaults.set(current, forKey: conflictKey)
            hasConflict = true
            setSyncMessage("다른 기기에서 변경된 저장본을 확인해 주세요")
        } catch {
            setSyncMessage("동기화 대기 중 · 연결 복구 후 자동 재시도")
        }
    }

    func resolveConflict(useServer: Bool) -> Data? {
        guard let data = defaults.data(forKey: conflictKey) else { return nil }
        if !useServer, let save = try? JSONDecoder.syncDecoder.decode(GameSavePayload.self, from: data),
           case .object(let fields) = save.state, case .bool(true)? = fields["serverAuthority"] {
            setSyncMessage("서버에서 판정한 포획·구매 기록이 있습니다. 서버 저장본을 선택해 주세요")
            return nil
        }
        if let save = try? JSONDecoder.syncDecoder.decode(GameSavePayload.self, from: data) {
            defaults.set(save.version, forKey: versionKey)
        }
        defaults.removeObject(forKey: conflictKey)
        defaults.removeObject(forKey: "pokeailday.pre-sync-local-save")
        hasConflict = false
        setSyncMessage("동기화 대기 중")
        if useServer, let save = try? JSONDecoder.syncDecoder.decode(GameSavePayload.self, from: data) {
            return try? JSONSerialization.data(withJSONObject: save.state.foundationValue)
        }
        Task { await sync(state: defaults.data(forKey: "trainer-game") ?? Data()) }
        return nil
    }

    var hasPendingConflict: Bool { hasConflict }

    func markSynced(state: Data) {
        defaults.set(Self.fingerprint(state), forKey: syncedHashKey)
    }

    func reportSignInFailure() {
        setSyncMessage("GitHub 로그인에 실패했습니다. 연결 설정을 확인해 주세요")
    }

    func reportDeviceSessionFailure() {
        setSyncMessage("기기 세션 요청에 실패했습니다. 연결과 로그인 상태를 확인해 주세요")
    }

    func fetchBattleInvitations() async throws -> InvitationInbox {
        try await refreshSessionIfNeeded()
        return try await request(path: "/v1/battle-invitations", method: "GET", body: nil, token: Keychain.read(key: sessionKey))
    }
    func fetchPvpBattle() async throws -> PvpBattle? {
        try await refreshSessionIfNeeded()
        guard let owner = accountIdentifier else { throw SyncError.http(401) }
        let key = "pokeailday.pvp-pending.\(owner.uuidString)"
        if let data = defaults.data(forKey: key), let pending = try? JSONDecoder().decode(PendingPvpAction.self, from: data) {
            do {
                let response: PvpBattle = try await request(path: "/v1/pvp/\(pending.battleID.uuidString)/actions", method: "POST",
                    rawBody: JSONEncoder().encode(pending.action), token: Keychain.read(key: sessionKey))
                defaults.removeObject(forKey: key)
                return response
            } catch SyncError.conflict { defaults.removeObject(forKey: key) }
            catch SyncError.http(let status) where (400..<500).contains(status) && status != 429 { defaults.removeObject(forKey: key) }
        }
        return try await requestOptional(path: "/v1/pvp/current", method: "GET")
    }
    func submitPvpAction(_ action: PvpAction, battleID: UUID) async throws -> PvpBattle {
        try await refreshSessionIfNeeded()
        guard let owner = accountIdentifier else { throw SyncError.http(401) }
        let key = "pokeailday.pvp-pending.\(owner.uuidString)"
        guard defaults.data(forKey: key) == nil else { throw SyncError.pendingCommand }
        defaults.set(try JSONEncoder().encode(PendingPvpAction(battleID: battleID, action: action)), forKey: key)
        do {
            let result: PvpBattle = try await request(path: "/v1/pvp/\(battleID.uuidString)/actions", method: "POST",
                rawBody: JSONEncoder().encode(action), token: Keychain.read(key: sessionKey))
            defaults.removeObject(forKey: key)
            return result
        } catch SyncError.conflict(let data) {
            defaults.removeObject(forKey: key); throw SyncError.conflict(data)
        } catch SyncError.http(let status) where (400..<500).contains(status) && status != 429 {
            defaults.removeObject(forKey: key); throw SyncError.http(status)
        }
    }
    func sendBattleInvitation(to recipient: UUID, requestID: UUID) async throws -> BattleInvitation {
        try await refreshSessionIfNeeded()
        return try await request(path: "/v1/battle-invitations", method: "POST",
            body: ["recipientId": recipient.uuidString, "requestId": requestID.uuidString], token: Keychain.read(key: sessionKey))
    }
    func respondBattleInvitation(_ id: UUID, status: BattleInvitation.Status) async throws -> BattleInvitation {
        try await refreshSessionIfNeeded()
        return try await request(path: "/v1/battle-invitations/\(id.uuidString)/response", method: "POST",
            body: ["status": status.rawValue], token: Keychain.read(key: sessionKey))
    }

    func fetchDeviceSessions() async throws -> [DeviceInfoPayload] {
        try await refreshSessionIfNeeded()
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        return try await request(path: "/v1/auth/sessions", method: "GET", body: nil, token: token)
    }

    func fetchGamePolicy() async throws -> GamePolicyPayload {
        try await request(path: "/v1/game-policy", method: "GET", body: nil, token: nil)
    }

    func fetchWildCatalog() async throws -> WildCatalogPayload {
        try await request(path: "/v1/store/catalog", method: "GET", body: nil, token: nil)
    }

    func recoveryOptions(item: String, state: Data) async throws -> RecoveryItemOptions {
        try await prepareGameCommand(state: state)
        guard !hasPendingGameCommand else { throw SyncError.invalidResponse }
        try await refreshSessionIfNeeded()
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        return try await request(path: "/v1/game/item-options", method: "GET", rawBody: nil, token: token,
                                 queryItems: [URLQueryItem(name: "item", value: item)])
    }

    func gameCommand(id: UUID, action: String, item: String? = nil, pokemonID: UUID? = nil, moveSlot: Int? = nil, controlGeneration: Int64? = nil) async throws -> Data {
        latestBattlePresentation = nil
        commandWasSuperseded = false
        guard !syncInFlight, !hasConflict else { throw SyncError.invalidResponse }
        syncInFlight = true
        stateRevision += 1
        defer { syncInFlight = false }
        try await refreshSessionIfNeeded()
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        var body: [String: Any] = ["commandId": id.uuidString, "action": action,
                                  "expectedVersion": defaults.object(forKey: versionKey) as? Int64 ?? 0]
        if let item { body["item"] = item }
        if let pokemonID { body["pokemonId"] = pokemonID.uuidString }
        if let moveSlot { body["moveSlot"] = moveSlot }
        if let controlGeneration { body["controlGeneration"] = controlGeneration }
        if let pending = defaults.data(forKey: pendingCommandKey),
           let object = try JSONSerialization.jsonObject(with: pending) as? [String: Any],
           object["action"] as? String != action {
            throw SyncError.pendingCommand
        }
        let raw = try defaults.data(forKey: pendingCommandKey) ?? JSONSerialization.data(withJSONObject: body)
        defaults.set(raw, forKey: pendingCommandKey)
        let result: GameSavePayload
        do {
            result = try await request(path: "/v1/game/commands", method: "POST", rawBody: raw, token: token)
        } catch SyncError.conflict(let current) {
            defaults.removeObject(forKey: pendingCommandKey)
            if activitySyncEnabled {
                let save = try JSONDecoder.syncDecoder.decode(GameSavePayload.self, from: current)
                commandWasSuperseded = true
                setSyncMessage("다른 기기의 최신 상태를 반영했습니다. 원하는 행동을 다시 선택해 주세요")
                return try acceptServerSave(save)
            }
            defaults.set(current, forKey: conflictKey)
            hasConflict = true
            throw SyncError.conflict(current)
        } catch SyncError.http(let code) {
            if (400..<500).contains(code) { defaults.removeObject(forKey: pendingCommandKey) }
            throw SyncError.http(code)
        }
        defaults.removeObject(forKey: pendingCommandKey)
        let state = try acceptServerSave(result)
        latestBattlePresentation = result.presentation?.isPlayable == true ? result.presentation : nil
        return state
    }

    var hasPendingGameCommand: Bool { defaults.data(forKey: pendingCommandKey) != nil }

    static func commandFeedback(for error: Error) -> String {
        if case SyncError.pendingCommand = error {
            return "이전 요청의 결과가 아직 확인되지 않았습니다. 같은 행동을 다시 선택해 결과를 확인해 주세요."
        }
        if case SyncError.http(422) = error {
            return "현재 정책으로 사용할 수 없습니다. 기술·대상·PP와 대기 중인 선택을 확인해 주세요."
        }
        if case SyncError.conflict = error {
            return "다른 기기에서 저장이 변경됐습니다. 계정 메뉴에서 서버 저장본을 확인해 주세요."
        }
        return "요청 결과를 확인하지 못했습니다. 연결을 확인한 뒤 다시 시도해 주세요."
    }

    func prepareGameCommand(state: Data) async throws {
        while syncInFlight { try await Task.sleep(for: .milliseconds(50)) }
        if hasPendingGameCommand { return }
        if activitySyncEnabled {
            guard !hasConflict else { throw SyncError.invalidResponse }
            return
        }
        await sync(state: state)
        guard !hasConflict, defaults.string(forKey: syncedHashKey) == Self.fingerprint(state) else {
            throw SyncError.invalidResponse
        }
    }

    func revokeDeviceSession(_ id: UUID) async throws {
        try await refreshSessionIfNeeded()
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        var request = URLRequest(url: baseURL.appending(path: "/v1/auth/sessions/\(id.uuidString)"))
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw SyncError.invalidResponse }
        if response.statusCode == 401 { clearSessionCredentials() }
        guard response.statusCode == 204 else { throw SyncError.http(response.statusCode) }
        if id == deviceIdentifier {
            Keychain.delete(key: sessionKey)
            defaults.removeObject(forKey: sessionExpiryKey)
            isSignedIn = false
        }
    }

    func endAccountSession(deletingAccount: Bool) async throws {
        let pvpOwner = accountIdentifier
        guard !accountOperationInFlight, !hasPendingGameCommand else { throw SyncError.invalidResponse }
        accountOperationInFlight = true
        defer { accountOperationInFlight = false }
        while syncInFlight { try await Task.sleep(for: .milliseconds(50)) }
        try await refreshSessionIfNeeded()
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        let path = deletingAccount ? "/v1/auth/account" : "/v1/auth/sessions"
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SyncError.invalidResponse }
        guard http.statusCode == 204 || (!deletingAccount && http.statusCode == 401) else { throw SyncError.http(http.statusCode) }
        if deletingAccount, let pvpOwner { defaults.removeObject(forKey: "pokeailday.pvp-pending.\(pvpOwner.uuidString)") }
        clearSessionCredentials()
        for key in [versionKey, conflictKey, syncedHashKey, pendingCommandKey, "pokeailday.pre-sync-local-save"] {
            defaults.removeObject(forKey: key)
        }
        latestBattlePresentation = nil
        latestAuthoritativeState = nil
        defaults.removeObject(forKey: activityEnabledKey)
        hasConflict = false
        setSyncMessage(deletingAccount ? "회원탈퇴가 완료되었습니다." : "로그아웃했습니다. 이 Mac의 펫은 유지됩니다.")
    }

    private func setSyncMessage(_ value: String?) {
        syncMessage = value
        defaults.set(value, forKey: syncMessageKey)
    }

    private func clearSessionCredentials() {
        stateRevision += 1
        Keychain.delete(key: sessionKey)
        defaults.removeObject(forKey: sessionExpiryKey)
        isSignedIn = false
    }

    /// Activation is retriable, but never re-uploads an activated save snapshot.
    func activateActivitySync(state: Data) async throws -> Data {
        guard !hasConflict, !accountOperationInFlight else { throw SyncError.invalidResponse }
        if !activitySyncEnabled { await sync(state: state) }
        if activitySyncEnabled, let latestAuthoritativeState { return latestAuthoritativeState }
        guard !syncInFlight, !hasConflict else { throw SyncError.invalidResponse }
        syncInFlight = true
        stateRevision += 1
        defer { syncInFlight = false }
        try await refreshSessionIfNeeded()
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        let result: GameSavePayload = try await request(path: "/v1/game/activity/activate", method: "POST", body: nil, token: token)
        let accepted = try acceptServerSave(result)
        defaults.set(true, forKey: activityEnabledKey)
        setSyncMessage("활동 합산 연결됨")
        return accepted
    }

    func uploadActivities(_ batch: ActivityBatch) async throws -> Data {
        guard activitySyncEnabled, !syncInFlight, !accountOperationInFlight, !hasConflict else { throw SyncError.invalidResponse }
        syncInFlight = true
        stateRevision += 1
        defer { syncInFlight = false }
        try await refreshSessionIfNeeded()
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        let result: GameSavePayload = try await request(path: "/v1/game/activity", method: "POST", rawBody: JSONEncoder().encode(batch), token: token)
        let state = try acceptServerSave(result)
        setSyncMessage("활동 합산 완료")
        return state
    }

    func uploadDesktopActivity(provider: String, seconds: Int, epochId: String?) async throws -> Data {
        guard activitySyncEnabled, !syncInFlight, !accountOperationInFlight, !hasConflict else { throw SyncError.invalidResponse }
        syncInFlight = true
        stateRevision += 1
        defer { syncInFlight = false }
        try await refreshSessionIfNeeded()
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        struct Observation: Encodable { let eventId: UUID; let provider: String; let activeSeconds: Int; let epochId: String? }
        let payload = Observation(eventId: UUID(), provider: provider, activeSeconds: seconds, epochId: epochId)
        let result: GameSavePayload = try await request(path: "/v1/game/activity/desktop", method: "POST",
            rawBody: JSONEncoder().encode(payload), token: token)
        return try acceptServerSave(result)
    }

    /// A request that started before a command/account transition may not replace its result.
    func pollGameSave() async throws -> Data? {
        guard activitySyncEnabled, !syncInFlight, !accountOperationInFlight, !hasConflict else { return nil }
        let revision = stateRevision
        let account = accountIdentifier
        try await refreshSessionIfNeeded()
        let result: GameSavePayload? = try await requestOptional(path: "/v1/game-save", method: "GET")
        guard let result, revision == stateRevision, account == accountIdentifier,
              !syncInFlight, !accountOperationInFlight,
              result.version > (defaults.object(forKey: versionKey) as? Int64 ?? 0) || latestAuthoritativeState == nil else { return nil }
        return try acceptServerSave(result)
    }

    func reportActivitySyncFailure() {
        setSyncMessage("활동 전송 대기 중 · 연결 복구 후 자동 재시도")
    }

    private func acceptServerSave(_ result: GameSavePayload) throws -> Data {
        if result.version < (defaults.object(forKey: versionKey) as? Int64 ?? 0), let latestAuthoritativeState {
            return latestAuthoritativeState
        }
        // Once the canonical version advances, the old expectedVersion can no longer commit.
        // Discard its retry envelope so an unknown old strike cannot block takeover forever.
        if let pending = defaults.data(forKey: pendingCommandKey),
           let object = try? JSONSerialization.jsonObject(with: pending) as? [String: Any],
           let expectedVersion = object["expectedVersion"] as? NSNumber,
           result.version > expectedVersion.int64Value {
            defaults.removeObject(forKey: pendingCommandKey)
        }
        let state = try JSONSerialization.data(withJSONObject: result.state.foundationValue)
        if let game = try? JSONDecoder().decode(TrainerGame.self, from: state) {
            defaults.set(game.activitySyncVersion == 1, forKey: activityEnabledKey)
        }
        defaults.set(result.version, forKey: versionKey)
        latestAuthoritativeState = state
        markSynced(state: state)
        return state
    }

    private static func fingerprint(_ data: Data) -> String {
        let canonicalData: Data
        if let json = try? JSONSerialization.jsonObject(with: data),
           let canonical = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .fragmentsAllowed]) {
            canonicalData = canonical
        } else {
            canonicalData = data
        }
        return SHA256.hash(data: canonicalData).map { String(format: "%02x", $0) }.joined()
    }

    private func refreshSessionIfNeeded() async throws {
        if let task = sessionRefreshTask { return try await task.value }
        guard let token = Keychain.read(key: sessionKey) else { throw SyncError.http(401) }
        guard let expiresAt = defaults.object(forKey: sessionExpiryKey) as? Date else { return }
        if expiresAt <= Date() {
            clearSessionCredentials()
            throw SyncError.http(401)
        }
        guard expiresAt.timeIntervalSinceNow < 7 * 24 * 60 * 60 || accountIdentifier == nil else { return }
        let task = Task { @MainActor in
            let payload: DeviceSessionPayload = try await request(path: "/v1/auth/session/refresh", method: "POST", body: nil, token: token)
            guard Keychain.read(key: sessionKey) == token else { throw SyncError.http(401) }
            try Keychain.write(payload.token, key: sessionKey)
            defaults.set(payload.expiresAt, forKey: sessionExpiryKey)
            defaults.set(payload.userId.uuidString, forKey: accountIDKey)
        }
        sessionRefreshTask = task
        defer { sessionRefreshTask = nil }
        try await task.value
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
    }

    private var deviceIdentifier: UUID {
        if let value = defaults.string(forKey: "pokeailday.device-id"), let id = UUID(uuidString: value) { return id }
        let id = UUID()
        defaults.set(id.uuidString, forKey: "pokeailday.device-id")
        return id
    }

    private func authorize(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "pokeailday") { callback, error in
                if let error { continuation.resume(throwing: error) }
                else if let callback { continuation.resume(returning: callback) }
                else { continuation.resume(throwing: SyncError.invalidCallback) }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            session.start()
        }
    }

    private func request<T: Decodable>(path: String, method: String, body: [String: String]?, token: String?) async throws -> T {
        let raw = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await request(path: path, method: method, rawBody: raw, token: token)
    }

    private func request<T: Decodable>(path: String, method: String, rawBody: Data?, token: String?, queryItems: [URLQueryItem] = []) async throws -> T {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !queryItems.isEmpty { components.queryItems = queryItems }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.httpBody = rawBody
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        AppUpdateIdentity.current.apply(to: &request)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw SyncError.invalidResponse }
        if response.statusCode == 409 {
            let envelope = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard let value = envelope?["current"], JSONSerialization.isValidJSONObject(value) else { throw SyncError.http(409) }
            let current = try JSONSerialization.data(withJSONObject: value)
            throw SyncError.conflict(current)
        }
        if response.statusCode == 401, let token, Keychain.read(key: sessionKey) == token { clearSessionCredentials() }
        if response.statusCode == 426 { NotificationCenter.default.post(name: AppUpdateCoordinator.requiredNotification, object: data) }
        guard (200..<300).contains(response.statusCode) else { throw SyncError.http(response.statusCode) }
        return try JSONDecoder.syncDecoder.decode(T.self, from: data)
    }

    private func requestOptional<T: Decodable>(path: String, method: String) async throws -> T? {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        let token = Keychain.read(key: sessionKey)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        AppUpdateIdentity.current.apply(to: &request)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw SyncError.invalidResponse }
        if response.statusCode == 404 || response.statusCode == 204 { return nil }
        if response.statusCode == 401, let token, Keychain.read(key: sessionKey) == token { clearSessionCredentials() }
        if response.statusCode == 426 { NotificationCenter.default.post(name: AppUpdateCoordinator.requiredNotification, object: data) }
        guard (200..<300).contains(response.statusCode) else { throw SyncError.http(response.statusCode) }
        return try JSONDecoder.syncDecoder.decode(T.self, from: data)
    }
}

private enum SyncError: Error {
    case invalidCallback
    case invalidResponse
    case http(Int)
    case conflict(Data)
    case pendingCommand
}

private enum Keychain {
    static func read(key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.pokeailday.macos", kSecAttrAccount as String: key, kSecReturnData as String: true]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, key: String) throws {
        let data = Data(value.utf8)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.pokeailday.macos", kSecAttrAccount as String: key]
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            let status = SecItemAdd(insert as CFDictionary, nil)
            guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        } else if update != errSecSuccess { throw NSError(domain: NSOSStatusErrorDomain, code: Int(update)) }
    }

    static func delete(key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.pokeailday.macos", kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
    }
}

private extension JSONDecoder {
    static var syncDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

private extension JSONEncoder {
    static var syncEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

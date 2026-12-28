import AppKit
import Combine
import Foundation
import PetDomain
import SwiftUI

@MainActor
@Observable
final class CloudAccount {
    struct Identity: Decodable {
        let userId: UUID
        let githubLogin: String?
        let providers: [CloudTransport.Provider]
    }
    struct Device: Decodable { let deviceId: UUID; let deviceName: String }
    struct History: Decodable {
        let onlineWins: Int
        let onlineLosses: Int
        let onlineDraws: Int
        let rematchWins: Int
        let leagueWins: Int
    }
    struct Conflict {
        let version: Int
        let local: Data
        let remote: Data
        let folder: URL
        let name: String
        let level: Int
        let badges: Int
    }
    struct Baseline: Codable { let version: Int; let fingerprint: Data }
    let store: TokenUsageStore
    let api: CloudTransport
    private(set) var owner: UUID?
    private(set) var enabled: Bool
    private(set) var busy = false
    var message: String?
    private(set) var login: String?
    private(set) var providers: [CloudTransport.Provider] = []
    private(set) var devices: [Device] = []
    private(set) var history: History?
    private(set) var conflict: Conflict?
    private(set) var lastSync: Date?
    @ObservationIgnored private var subscriptions = Set<AnyCancellable>()
    @ObservationIgnored private var window: NSWindow?
    var isWindowActive: Bool { window?.isKeyWindow == true }
    private var prefix: String { api.scope + "." + (owner?.uuidString ?? "none") }

    init(store: TokenUsageStore, api: CloudTransport) {
        self.store = store
        self.api = api
        self.owner = api.owner
        self.enabled = false
        if owner != nil {
            enabled = store.defaults.bool(forKey: prefix + ".consent")
            lastSync = store.defaults.object(forKey: prefix + ".time") as? Date
        }
    }

    func start() {
        // The durable local save is also our retry source. No blocking network I/O on the local commit path.
        Timer.publish(every: 300, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.autoSync() }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.autoSync() }.store(in: &subscriptions)
        store.gameChanges.removeDuplicates { old, new in
            old.pokemon.map(\.id) == new.pokemon.map(\.id) && old.active?.name == new.active?.name &&
                old.caughtSpecies.count == new.caughtSpecies.count && (old.battle == nil) == (new.battle == nil)
        }.dropFirst().debounce(for: .seconds(3), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.autoSync() }.store(in: &subscriptions)
        autoSync()
    }

    private func autoSync() {
        guard enabled, owner != nil, conflict == nil, !busy else { return }
        perform { try await self.synchronize() }
    }

    static func makeOpener(store: TokenUsageStore) -> () -> Void {
        guard let origin = CloudTransport.configuredOrigin else {
            var window: NSWindow?
            return {
                if let window { present(window); return }
                let panel = NSWindow(contentViewController: NSHostingController(rootView: CloudUnavailableView()))
                panel.isReleasedWhenClosed = false
                panel.center()
                window = panel
                present(panel)
            }
        }
        let account = CloudAccount(store: store, api: CloudTransport(origin: origin, defaults: store.defaults))
        account.start()
        return { account.show() }
    }

    private static func present(_ panel: NSWindow) {
        panel.title = L10n.t("계정 및 클라우드 저장")
        // Settings stays open at dock + 2. Do not let it cover the account window.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 3)
        panel.hidesOnDeactivate = true
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func show() {
        if window == nil {
            let panel = NSWindow(contentViewController: NSHostingController(rootView: CloudAccountView(model: self)))
            panel.isReleasedWhenClosed = false
            panel.center()
            window = panel
        }
        if let window { Self.present(window) }
        if owner != nil { perform { try await self.loadAccount() } }
    }

    func perform(_ action: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await action() }
            catch is CancellationError {
                message = nil
            } catch CloudError.accountInUse {
                message = L10n.t("이미 다른 계정에 연결된 로그인 방법이에요. 기존 계정을 그대로 사용해 주세요.")
            } catch CloudError.signInFailed {
                message = L10n.t("로그인을 마치지 못했어요. 이 Mac의 모험은 그대로예요. 다시 시도해 주세요.")
            } catch CloudError.http(401), CloudError.expired {
                forget()
                message = L10n.t("다시 로그인해 주세요. 이 Mac의 모험은 그대로예요.")
            } catch CloudSnapshot.Issue.busy {
                message = L10n.t("배틀과 교환이 끝나고 저장을 마치면 다시 시도해 주세요.")
            } catch CloudSnapshot.Issue.changed, CloudError.http(409) {
                conflict = nil
                message = L10n.t("저장본이 바뀌었어요. 다시 동기화해 주세요.")
            } catch CloudError.http(422) {
                message = L10n.t("참가 조건을 확인해 주세요. 일부 포켓몬과 기술은 온라인에서 쓸 수 없어요.")
            } catch is DecodingError, CloudSnapshot.Issue.incompatible, CloudError.http(400), CloudError.http(413) {
                message = L10n.t("데이터 형식을 확인할 수 없어요. 앱 업데이트를 확인해 주세요.")
            } catch {
                message = L10n.t("서버와 작업을 마치지 못했어요. 이 Mac에서 계속 플레이할 수 있어요.")
            }
        }
    }

    func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        try await api.authorized(path, method: method, body: body)
    }

    func signIn(linking provider: CloudTransport.Provider? = nil) async throws {
        do {
            try await api.login(linking: provider)
        } catch CloudError.http(409) {
            throw CloudError.accountInUse
        }
        if provider == nil {
            owner = api.owner
            store.defaults.set(true, forKey: api.scope + ".signedIn")
            store.defaults.removeObject(forKey: prefix + ".consent")
        }
        message = nil
        try await loadAccount()
    }

    func loadAccount() async throws {
        let account = try await JSONDecoder().decode(Identity.self, from: request("/v1/cloud/account"))
        guard owner == account.userId else { throw CloudError.expired }
        providers = account.providers
        login = providers.contains(.github) ? account.githubLogin : nil
        devices = try await JSONDecoder().decode([Device].self, from: request("/v1/auth/sessions"))
        history = try await JSONDecoder().decode(History.self, from: request("/v1/cloud/history"))
    }

    func revoke(_ id: UUID) async throws {
        _ = try await request("/v1/auth/sessions/\(id)", method: "DELETE")
        devices.removeAll { $0.deviceId == id }
    }

    func leave(delete: Bool) async throws {
        if delete {
            _ = try await request("/v1/auth/account", method: "DELETE")
            forget()
            message = L10n.t("회원탈퇴를 마쳤어요. 이 Mac의 모험은 그대로예요.")
        } else {
            let revoked = (try? await request("/v1/auth/sessions", method: "DELETE")) != nil
            forget()
            message = revoked ? L10n.t("로그아웃했어요.") : L10n.t("이 Mac에서 로그아웃했어요. 서버의 기기 연결은 다른 기기에서 확인해 주세요.")
        }
    }

    private func forget() {
        for suffix in [".consent", ".baseline", ".time", ".pvp"] { store.defaults.removeObject(forKey: prefix + suffix) }
        store.defaults.removeObject(forKey: api.scope + ".signedIn")
        api.clear()
        owner = nil
        enabled = false
        devices = []
        history = nil
        conflict = nil
        lastSync = nil
        login = nil
        providers = []
    }

    func setConsent(_ value: Bool) {
        guard owner != nil, !busy else { return }
        enabled = value
        store.defaults.set(value, forKey: prefix + ".consent")
        if value { autoSync() }
        else {
            conflict = nil
            store.defaults.removeObject(forKey: prefix + ".baseline")
            message = L10n.t("이 Mac의 동기화를 껐어요. 서버 저장본은 남아 있어요.")
        }
    }

    func availableStore() throws -> LocalGameSaveStore {
        guard enabled, owner != nil, store.isLocalOnly, let save = store.localSave, !store.localSaveBlocked,
              !store.hasPendingLocalSave, !store.preparingAppUpdate, !store.appUpdateBlocked,
              store.game.battle == nil, store.localBattleSteps.isEmpty, store.game.unsettledTrade == nil,
              store.tradeCenter?.blocksNewRequest != true, store.linkBattleCenter?.blocksNewRequest != true
        else { throw CloudSnapshot.Issue.busy }
        return save
    }

    enum Choice { case mac, cloud }

    func synchronize(choice: Choice? = nil) async throws {
        guard enabled, owner != nil else { return }
        let save = try availableStore()
        let remote: (version: Int, snapshot: CloudSnapshot)?
        do { remote = try await CloudSnapshot.read(request("/v1/cloud/save")) }
        catch CloudError.http(404) { remote = nil }
        _ = try availableStore()
        let local = store.game
        let revision = store.gameRevision
        let snapshot = try await Task.detached { try CloudSnapshot(local) }.value
        guard store.canCommitLocalSave(from: revision) else { throw CloudSnapshot.Issue.changed }
        let fingerprint = snapshot.fingerprint
        let baseline = store.defaults.data(forKey: prefix + ".baseline").flatMap { try? JSONDecoder().decode(Baseline.self, from: $0) }
        if let remote {
            if remote.snapshot.fingerprint == fingerprint {
                try mark(version: remote.version, snapshot: snapshot)
                return
            }
            var reviewed = conflict?.local == fingerprint && conflict?.remote == remote.snapshot.fingerprint && conflict?.version == remote.version
            let remoteChanged = baseline?.version != remote.version
            if remoteChanged || choice != nil {
                let restored = try await Task.detached { try remote.snapshot.restoring(over: local, in: save) }.value
                guard store.canCommitLocalSave(from: revision) else { throw CloudSnapshot.Issue.changed }
                _ = try availableStore()
                if reviewed, choice != nil, let folder = conflict?.folder {
                    reviewed = await Task.detached {
                        (try? CloudSnapshot.verifyBackups(at: folder, local: snapshot, remote: restored, in: save)) == true
                    }.value
                    guard store.canCommitLocalSave(from: revision) else { throw CloudSnapshot.Issue.changed }
                    _ = try availableStore()
                }
                if reviewed && choice == .mac {
                    // Explicit selection of this Mac is the only way to overwrite a divergent cloud version.
                } else if (reviewed && choice == .cloud) || (choice == nil && baseline?.fingerprint == fingerprint) {
                    guard restored.battle == nil else { throw CloudSnapshot.Issue.incompatible }
                    try save.restore(restored)
                    store.desktopEncounterActivity.reset()
                    store.desktopEncounterSeconds = 0
                    store.game = restored
                    store.dismissFirstPokemonGuide()
                    try mark(version: remote.version, snapshot: CloudSnapshot(restored))
                    return
                } else {
                    if !reviewed {
                        let folder = try await Task.detached { try CloudSnapshot.backup(local, restored, in: save) }.value
                        guard store.canCommitLocalSave(from: revision) else { throw CloudSnapshot.Issue.changed }
                        _ = try availableStore()
                        conflict = Conflict(version: remote.version, local: fingerprint, remote: remote.snapshot.fingerprint,
                                            folder: folder, name: restored.active?.name ?? "—",
                                            level: restored.active?.progression.profile.level ?? 0, badges: restored.gymBadgeTier)
                    }
                    message = L10n.t("두 저장본을 백업했어요. 이어갈 모험을 선택해 주세요.")
                    return
                }
            }
        } else if baseline != nil || choice != nil {
            throw CloudSnapshot.Issue.changed
        }
        guard !local.pokemon.isEmpty else {
            message = L10n.t("첫 포켓몬을 선택하면 저장을 시작해요.")
            return
        }
        _ = try availableStore()
        let body = try snapshot.writeBody(version: remote?.version ?? 0)
        let committed = try await CloudSnapshot.read(request("/v1/cloud/save", method: "PUT", body: body))
        guard committed.version > (remote?.version ?? 0), committed.snapshot.fingerprint == fingerprint else {
            throw CloudSnapshot.Issue.incompatible
        }
        try mark(version: committed.version, snapshot: snapshot)
    }

    private func mark(version: Int, snapshot: CloudSnapshot) throws {
        let baseline = Baseline(version: version, fingerprint: snapshot.fingerprint)
        store.defaults.set(try JSONEncoder().encode(baseline), forKey: prefix + ".baseline")
        conflict = nil
        lastSync = Date()
        store.defaults.set(lastSync, forKey: prefix + ".time")
        message = L10n.t("클라우드 저장을 마쳤어요.")
    }
}

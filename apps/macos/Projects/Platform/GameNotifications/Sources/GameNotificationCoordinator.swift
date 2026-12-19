import Combine
import Foundation
import os
import PetDomain

@MainActor
public final class GameNotificationCoordinator: ObservableObject {
    private struct Ledger: Codable {
        var rematches: [String: GameNotificationRoute]?
        var initialized = false
        var active: Set<String> = []
        var seen: [String] = []
        var routes: [String: GameNotificationRoute] = [:]
    }
    @Published public private(set) var permission: GameNotificationPermission = .notDetermined
    @Published public private(set) var error: String?
    public var onOpen: ((GameNotificationRoute) -> Void)?
    /// Growth the battle dialogue has not shown yet: an evolution before its Pokémon's level-up lines are done, a move
    /// before its "wants to learn" line is on screen. Its notice waits, like the desktop pet's alerts.
    public var holdsGrowth: (GameNotificationRoute.Kind, UUID, GameMove?) -> Bool = { _, _, _ in false }
    private static let log = Logger(subsystem: "com.pokeailday.macos", category: "notifications")
    private let transport: GameNotificationTransport
    private let defaults: UserDefaults
    private var account: UUID?
    private var ledger = Ledger()
    private var inFlight: Set<String> = []
    private var retryAfter: [String: Date] = [:]
    // Resubmit once per launch with the same OS identifiers, and when the localized content changes.
    private var scheduledRematches: [String: GameNotice] = [:]
    private var unsentEncounter: UUID?
    public init(transport: GameNotificationTransport, defaults: UserDefaults = .standard) { self.transport = transport; self.defaults = defaults }
    private var key: String { "game-notices-v1-\(account?.uuidString ?? "none")" }
    public func switchAccount(_ accountId: UUID?) {
        guard account != accountId else { return }
        if let rematches = ledger.rematches {
            transport.remove(ids: rematches.values.map(\.id))
            ledger.rematches = nil
            persist()
        }
        scheduledRematches.removeAll()
        transport.remove(ids: Array(ledger.routes.keys)); inFlight = []; retryAfter = [:]; unsentEncounter = nil
        account = accountId
        ledger = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Ledger.self, from: $0) } ?? Ledger()
        // No invitation survives the app process. Keep the bounded route for clicks already in flight.
        let expired = Set(ledger.routes.values.filter(\.isNearbyRequest).map(\.id))
        if !expired.isEmpty { transport.remove(ids: Array(expired)) }
        error = nil
    }
    public func refreshPermission(requestIfNeeded: Bool = false) async {
        permission = await transport.permission()
        if requestIfNeeded && permission == .notDetermined {
            do { _ = try await transport.requestPermission(); permission = await transport.permission() }
            catch {
                // The system's reason stays in the local log; the player gets what to do about it.
                Self.log.error("notification permission request failed: \(String(describing: error), privacy: .public)")
                self.error = L10n.t("알림을 켜지 못했어요. 시스템 설정의 알림에서 PokeAIlday를 허용해 주세요.")
            }
        }
    }
    public func open(_ id: String) {
        guard let route = ledger.routes[id] ?? ledger.rematches?.values.first(where: { $0.id == id }), route.accountId == account else { return }
        onOpen?(route)
    }
    /// Called serially by the local store. Keep weekly routes separate from the bounded one-shot ledger.
    /// Kanto leaders after the eighth Kanto badge, Johto leaders after the eighth Johto badge.
    public func scheduleRematches(unlocked: Bool, johtoUnlocked: Bool = false, accountId: UUID) async -> Bool {
        guard accountId == account else { return true }
        typealias Leader = (key: String, kanto: GymBadge?, johto: JohtoGymBadge?, schedule: (weekday: Int, slot: GymRematch.Slot),
                            leader: String, city: String, invitation: String)
        let kanto: [Leader] = GymBadge.allCases.map {
            ($0.rawValue, $0, nil, GymRematch.schedule(for: $0), $0.leaderName, GymLeaderParty.party(for: $0).city, GymRematch.invitation(for: $0))
        }
        let johto: [Leader] = JohtoGymBadge.allCases.map {
            ($0.rawValue, nil, $0, JohtoGym.schedule(for: $0), $0.leaderName, JohtoGym.city(for: $0), JohtoGym.invitation(for: $0))
        }
        let leaders = permission == .allowed ? (unlocked ? kanto : []) + (johtoUnlocked ? johto : []) : []
        let keys = Set(leaders.map(\.key))
        if let routes = ledger.rematches, routes.keys.contains(where: { !keys.contains($0) }) {
            let stale = routes.filter { !keys.contains($0.key) }
            transport.remove(ids: stale.values.map(\.id))
            for key in stale.keys { scheduledRematches[key] = nil }
            ledger.rematches = keys.isEmpty ? nil : routes.filter { keys.contains($0.key) }
            persist()
        }

        var complete = true
        for leader in leaders {
            guard account == accountId else { return true }
            let route: GameNotificationRoute
            if let existing = ledger.rematches?[leader.key] {
                route = existing
            } else {
                let id = UUID()
                route = .init(id: id.uuidString, kind: .gymRematch, accountId: accountId, targetId: id,
                              badge: leader.kanto, johtoBadge: leader.johto)
                var routes = ledger.rematches ?? [:]
                routes[leader.key] = route
                ledger.rematches = routes
                persist()
            }
            let hours = leader.schedule.slot.hours
            let time = L10n.t("오늘 {start}~{end} · {city} 체육관", [
                "start": "\(hours.lowerBound):00", "end": "\(hours.upperBound - 1):59", "city": leader.city])
            let notice = GameNotice(id: route.id, title: L10n.t("{leader} 관장의 재대결 신청!", ["leader": leader.leader]),
                                    body: time + "\n" + leader.invitation,
                                    weekly: DateComponents(hour: hours.lowerBound, minute: 0, second: 0, weekday: leader.schedule.weekday))
            guard scheduledRematches[leader.key] != notice else { continue }
            do {
                try await transport.deliver(notice)
                guard account == accountId, ledger.rematches?[leader.key] == route else {
                    transport.remove(ids: [notice.id])
                    return true
                }
                scheduledRematches[leader.key] = notice
            } catch {
                complete = false
                Self.log.error("Could not schedule a gym rematch reminder: \(String(describing: error), privacy: .public)")
            }
        }
        return complete
    }

    public func observe(game: TrainerGame, accountId: UUID) async {
        switchAccount(accountId)
        let encounterID = game.pendingEncounter?.pokemon.id
        let expiredEncounters = Set(ledger.routes.filter {
            $0.value.kind == .encounter && $0.value.targetId != encounterID
        }.keys)
        retireRoutes(keys: expiredEncounters)
        // An encounter is announced once; keep trying while it waits if that delivery failed or permission was undecided.
        if let encounterID, unsentEncounter == encounterID {
            await encounter(id: encounterID, accountId: accountId, trainerName: game.pendingEncounter?.trainer?.trainerClass?.name)
        }
        var signals: [String: (GameNotificationRoute.Kind, UUID, String, String)] = [:]
        for pokemon in game.pokemon {
            lazy var name = PokemonDisplayName.name(of: pokemon)
            if let evolution = pokemon.progression.pendingEvolution, !holdsGrowth(.evolution, pokemon.id, nil) {
                let id = "evolution-\(pokemon.id)-\(evolution.targetSpeciesName)-\(evolution.level)"
                signals[id] = (.evolution, pokemon.id, L10n.t("어라? 몸이 반짝이고 있어요!"), L10n.t("{name|이/가} 진화를 하고 싶어요! 새로운 모습이 궁금하지 않나요?", ["name": name]))
            }
            if let move = pokemon.learning?.pending.first, !holdsGrowth(.learning, pokemon.id, move) {
                let id = "learning-\(pokemon.id)-\(move.moveId.map(String.init) ?? move.name)"
                signals[id] = (.learning, pokemon.id, L10n.t("새로운 기술이 떠올랐어요!"), LearningText.invitation(pokemon: name, move: MoveDisplayName.name(for: move)))
            }
        }
        if let egg = game.egg, egg.isReadyToHatch {
            signals["hatch-\(egg.id)"] = (.hatch, egg.id, L10n.t("어라? 알이 움직이고 있어요!"), L10n.t("곧 알이 태어날 것 같아요. 패널을 열어 지켜봐 주세요."))
        }
        if !ledger.initialized { ledger.initialized = true; ledger.active = Set(signals.keys); ledger.seen.append(contentsOf: signals.keys); persist(); return }
        let removed = ledger.active.subtracting(signals.keys)
        retireRoutes(keys: removed)
        // Failed deliveries remain eligible while the pending state exists.
        let old = ledger.active
        let active = Set(signals.keys)
        if old != active || !expiredEncounters.isEmpty {
            ledger.active = active
            persist()
        }
        for (id, signal) in signals where !old.contains(id) || !ledger.seen.contains(id) {
            guard account == accountId else { return }
            await send(eventKey: id, route: .init(id: opaqueID(for: id), kind: signal.0, accountId: accountId, targetId: signal.1), title: signal.2, body: signal.3)
        }
    }
    public func tokenLevelUp(_ pokemon: GamePokemon, accountId: UUID) async {
        switchAccount(accountId)
        let level = pokemon.progression.profile.level
        let key = "token-level-\(pokemon.id)-\(level)"
        let route = GameNotificationRoute(id: opaqueID(for: key), kind: .levelUp, accountId: accountId, targetId: pokemon.id)
        await send(eventKey: key, route: route, title: L10n.t("펫이 토큰을 먹고 레벨업했어요!"),
                   body: L10n.t("{name|은/는} 레벨 {level|이/가} 되었다!",
                                ["name": PokemonDisplayName.name(of: pokemon), "level": String(level)]))
    }

    /// A wild Pokémon keeps the grass line; a gauge trainer (`trainerName`) is announced as a challenge.
    public func encounter(id: UUID, accountId: UUID, trainerName: String? = nil) async {
        switchAccount(accountId)
        unsentEncounter = id
        let title = trainerName == nil ? L10n.t("풀숲에서 바스락…!") : L10n.t("트레이너와 눈이 마주쳤어요!")
        let body = trainerName.map { L10n.t("{name|이/가} 승부를 걸어왔어요! 배틀에서 맞서 볼까요?", ["name": $0]) }
            ?? L10n.t("야생 포켓몬이 나타났어요! 누가 찾아왔는지 확인해 볼까요?")
        await send(eventKey: "encounter-\(id)", route: .init(id: opaqueID(for: "encounter-\(id)"), kind: .encounter, accountId: accountId, targetId: id),
            title: title, body: body)
        if ledger.seen.contains("encounter-\(id)"), unsentEncounter == id { unsentEncounter = nil }
    }
    /// Nearby requests and hidden-panel updates target a specific session.
    /// Each event is announced once.
    public func trade(session: UUID, title: String, body: String, accountId: UUID, kind: GameNotificationRoute.Kind = .trade, invitation: Bool = false) async {
        switchAccount(accountId)
        let key = "\(kind.rawValue)-\(UUID())"
        let id = (invitation ? GameNotificationRoute.nearbyRequestPrefix : "") + opaqueID(for: key)
        await send(eventKey: key, route: .init(id: id, kind: kind, accountId: accountId, targetId: session), title: title, body: body)
    }

    public func endInvitation(_ session: UUID, kind: GameNotificationRoute.Kind) {
        let ids = Set(ledger.routes.values.filter {
            $0.isNearbyRequest && $0.kind == kind && $0.targetId == session
        }.map(\.id))
        if !ids.isEmpty { transport.remove(ids: Array(ids)) }
    }
    public func invitations(_ values: [BattleInvitation], accountId: UUID) async {
        switchAccount(accountId)
        let pending = Set(values.filter { $0.recipientId == accountId && $0.isPending() }.map(\.id))
        let stale = ledger.routes.filter { $0.value.kind == .invitation && !pending.contains($0.value.targetId) }
        if !stale.isEmpty {
            retireRoutes(keys: Set(stale.keys))
            persist()
        }
        for value in values where value.recipientId == accountId && value.isPending() {
            guard account == accountId else { return }
            let name = value.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
            await send(eventKey: "invitation-\(value.id)", route: .init(id: opaqueID(for: "invitation-\(value.id)"), kind: .invitation, accountId: accountId, targetId: value.id),
                title: L10n.t("도전장이 도착했어요!"), body: L10n.t("{prefix}님이 배틀을 신청했어요. 도전을 확인해 볼까요?", ["prefix": "\(name.isEmpty ? value.senderId.uuidString : String(name.prefix(100)))"]))
        }
    }
    private func retireRoutes(keys: Set<String>) {
        let ids = Set(keys.compactMap { ledger.routes[$0]?.id })
        guard !ids.isEmpty else { return }
        transport.remove(ids: Array(ids))
        ledger.routes = ledger.routes.filter { !ids.contains($0.value.id) }
        for key in keys { retryAfter.removeValue(forKey: key) }
    }
    private func opaqueID(for event: String) -> String { ledger.routes[event]?.id ?? UUID().uuidString }
    private func send(eventKey: String, route: GameNotificationRoute, title: String, body: String) async {
        guard !ledger.seen.contains(eventKey), !inFlight.contains(eventKey), retryAfter[eventKey, default: .distantPast] <= Date() else { return }
        inFlight.insert(eventKey); let owner = account
        defer { if owner == account { inFlight.remove(eventKey) } }
        await refreshPermission()
        guard owner == account else { return }
        if permission == .notDetermined { return }
        if permission == .denied { ledger.seen.append(eventKey); persist(); return }
        // Persist route before scheduling so an immediate click is routable.
        ledger.routes[eventKey] = route; ledger.routes[route.id] = route; persist()
        do {
            try await transport.deliver(GameNotice(id: route.id, title: title, body: body))
            guard owner == account, ledger.routes[eventKey]?.id == route.id else {
                transport.remove(ids: [route.id]); return
            }
            ledger.seen.append(eventKey); retryAfter.removeValue(forKey: eventKey); error = nil; persist()
        } catch {
            guard owner == account, ledger.routes[eventKey]?.id == route.id else { return }
            self.error = L10n.t("알림을 보내지 못했습니다. 게임 화면에서 대기 중인 항목을 확인해 주세요.")
            retryAfter[eventKey] = Date().addingTimeInterval(60)
        }
    }
    private func persist() {
        if ledger.seen.count > 500 { ledger.seen = Array(ledger.seen.suffix(500)) }
        let keep = Set(ledger.seen).union(ledger.active).union(inFlight)
        let routes = ledger.routes.filter { keep.contains($0.key) }
        ledger.routes = routes
        for route in routes.values { ledger.routes[route.id] = route }
        if let data = try? JSONEncoder().encode(ledger) { defaults.set(data, forKey: key) }
    }
}

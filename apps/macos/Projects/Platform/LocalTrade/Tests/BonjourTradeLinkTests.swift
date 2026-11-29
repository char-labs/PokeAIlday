import dnssd
import Foundation
import Network
import PetDomain
import Testing
@testable import LocalTrade

@MainActor
struct BonjourTradeLinkTests {
    private func trainer(_ name: String) throws -> TradeTrainer {
        var game = TrainerGame()
        game.setTrainer(name: name, appearance: .female)
        return try #require(game.tradeTrainer)
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async throws -> Bool {
        let clock = ContinuousClock(), deadline = clock.now.advanced(by: .seconds(5))
        while !condition(), clock.now < deadline { try await clock.sleep(for: .milliseconds(20)) }
        return condition()
    }

    /// Two links on this Mac, connected by port instead of Bonjour, exchange a whole trade conversation in order.
    @Test func messagesTravelBothWaysInOrder() async throws {
        let gold = try trainer("Gold"), lyra = try trainer("Lyra")
        let host = BonjourTradeLink(advertises: false), guest = BonjourTradeLink(advertises: false)
        defer { host.stop(); guest.stop() }
        var hostHeard: [TradeMessage] = [], guestHeard: [TradeMessage] = []
        host.onMessage = { hostHeard.append($0) }
        guest.onMessage = { guestHeard.append($0) }
        host.start(as: gold); guest.start(as: lyra)
        #expect(try await waitUntil { host.listeningPort != nil })
        let port = try #require(host.listeningPort.flatMap(NWEndpoint.Port.init(rawValue:)))
        guest.connect(to: .hostPort(host: "127.0.0.1", port: port))

        let pokemon = GamePokemon(species: "Squirtle", level: 5)
        let offer = TradeMessage.offer(pokemon, revision: lyra.id)
        let confirm = TradeMessage.confirmOffers(mine: lyra.id, theirs: gold.id)
        let request = TradeMessage.request(lyra, session: lyra.id, previewsFocus: true)
        let focus = TradeMessage.focus(dexNumber: 7), cleared = TradeMessage.focus(dexNumber: nil)
        for message in [request, focus, cleared, offer, confirm] { guest.send(message) }
        #expect(try await waitUntil { hostHeard.count == 5 })
        #expect(hostHeard == [request, focus, cleared, offer, confirm])
        host.send(.accept(gold)); host.send(.cancel)
        #expect(try await waitUntil { guestHeard.count == 2 })
        #expect(guestHeard == [.accept(gold), .cancel])
    }

    /// The real path: both advertise over Bonjour, find each other by Trainer Card, and one connects to the other.
    @Test func twoAdvertisingLinksFindEachOtherAndConnect() async throws {
        let gold = try trainer("Gold"), lyra = try trainer("Lyra")
        let host = BonjourTradeLink(), guest = BonjourTradeLink()
        defer { host.stop(); guest.stop() }
        var hostSees: [TradeTrainer] = [], guestSees: [TradeTrainer] = [], heard: [TradeMessage] = []
        host.onPeers = { peers in
            #expect(!peers.contains { $0.id == gold.id })
            hostSees = peers
        }
        guest.onPeers = { peers in
            #expect(!peers.contains { $0.id == lyra.id })
            guestSees = peers
        }
        host.onMessage = { heard.append($0) }
        host.start(as: gold); guest.start(as: lyra)
        #expect(try await waitUntil { guestSees.contains(gold) && hostSees.contains(lyra) })
        guest.stop()
        guestSees = []
        guest.start(as: lyra)
        #expect(try await waitUntil { guestSees.contains(gold) })
        guest.connect(to: gold)
        guest.send(.request(lyra, session: lyra.id))
        #expect(try await waitUntil { heard == [.request(lyra, session: lyra.id)] })
    }

    /// Battles use their own message type over the same TCP framing.
    @Test func battleMessagesRoundTripOverTCP() async throws {
        let host = BonjourLink<BattleLinkMessage>(serviceType: BonjourLink<BattleLinkMessage>.battleServiceType, appVersion: "1.0 (1)", advertises: false)
        let guest = BonjourLink<BattleLinkMessage>(serviceType: BonjourLink<BattleLinkMessage>.battleServiceType, advertises: false)
        defer { host.stop(); guest.stop() }
        var hostHeard: [BattleLinkMessage] = [], guestHeard: [BattleLinkMessage] = []
        host.onMessage = { hostHeard.append($0) }
        guest.onMessage = { guestHeard.append($0) }
        host.start(as: try trainer("Gold")); guest.start(as: try trainer("Lyra"))
        #expect(try await waitUntil { host.listeningPort != nil })
        let port = try #require(host.listeningPort.flatMap(NWEndpoint.Port.init(rawValue:)))
        guest.connect(to: .hostPort(host: "127.0.0.1", port: port))
        let action = BattleLinkMessage.action(turn: 1, step: 0, .move(slot: 2))
        let digest = BattleLinkMessage.digest(turn: 1, "abc")
        guest.send(action); guest.send(digest)
        #expect(try await waitUntil { hostHeard.count == 2 })
        #expect(hostHeard == [action, digest])
        host.send(.ready)
        #expect(try await waitUntil { guestHeard == [.ready] })
    }

    /// Two advertising battle links see each other's app version from the TXT record.
    @Test func battlePeersReportTheirAppVersion() async throws {
        let gold = try trainer("Gold"), lyra = try trainer("Lyra")
        let type = BonjourLink<BattleLinkMessage>.battleServiceType
        let host = BonjourLink<BattleLinkMessage>(serviceType: type, appVersion: "0.2.15 (37)")
        let guest = BonjourLink<BattleLinkMessage>(serviceType: type, appVersion: "0.2.14 (36)")
        defer { host.stop(); guest.stop() }
        var versionsAtPeers: [UUID: String] = [:]
        guest.onPeers = { _ in versionsAtPeers = guest.peerVersions }
        host.start(as: gold); guest.start(as: lyra)
        #expect(try await waitUntil { versionsAtPeers[gold.id] == "0.2.15 (37)" })
    }

    @Test func closingOneSideTellsTheOther() async throws {
        let host = BonjourTradeLink(advertises: false), guest = BonjourTradeLink(advertises: false)
        defer { host.stop(); guest.stop() }
        var hostDropped = false, heard = 0
        host.onDisconnect = { hostDropped = true }
        host.onMessage = { _ in heard += 1 }
        host.start(as: try trainer("Gold")); guest.start(as: try trainer("Lyra"))
        #expect(try await waitUntil { host.listeningPort != nil })
        let port = try #require(host.listeningPort.flatMap(NWEndpoint.Port.init(rawValue:)))
        guest.connect(to: .hostPort(host: "127.0.0.1", port: port))
        guest.send(.cancel)
        #expect(try await waitUntil { heard == 1 })
        guest.disconnect()
        #expect(try await waitUntil { hostDropped })
    }

    /// A refused local network permission reaches Bonjour as a DNS-SD policy error (TN3179), whether the listener
    /// advertising this trainer or the browser looking for others hits it first.
    @Test func refusedLocalNetworkPermissionIsReportedAsPermission() {
        let denied = NWError.dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied))
        #expect(BonjourTradeLink.status(for: denied) == .permissionDenied)
        #expect(BonjourTradeLink.listenerStatus(for: .waiting(denied)) == .permissionDenied)
        #expect(BonjourTradeLink.listenerStatus(for: .failed(denied)) == .permissionDenied)
        #expect(BonjourTradeLink.listenerStatus(for: .failed(.posix(.ENETDOWN))) == .unavailable)
        #expect(BonjourTradeLink.listenerStatus(for: .waiting(.posix(.ENETDOWN))) == nil)
        #expect(BonjourTradeLink.listenerStatus(for: .ready) == nil)
    }

    /// Names and looks in a Bonjour record come from another Mac and are cleaned like a typed name.
    @Test func advertisedTrainersAreRebuiltFromUntrustedRecords() throws {
        let id = UUID()
        let peer = try #require(BonjourTradeLink.trainer(id: id, name: "  아주아주긴트레이너이름  ", look: "female"))
        #expect(peer.name == "아주아주긴트레" && peer.appearance == .female && peer.idText == TrainerProfile.idText(for: id))
        #expect(BonjourTradeLink.trainer(id: id, name: "   ", look: "male") == nil)
        #expect(BonjourTradeLink.trainer(id: id, name: "Gold", look: "robot") == nil)
        #expect(BonjourTradeLink.trainer(id: id, name: nil, look: "male") == nil)
    }
}

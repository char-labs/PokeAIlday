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

    @Test func lockedTrainerWithdrawsAndReturnsWithoutDroppingAnExistingSession() async throws {
        let host = BonjourTradeLink(), guest = BonjourTradeLink()
        defer { host.stop(); guest.stop() }
        let gold = try trainer("Gold"), lyra = try trainer("Lyra")
        var visible = false, heard: [TradeMessage] = []
        guest.onPeers = { visible = $0.contains(gold) }
        host.onMessage = { heard.append($0) }
        host.setDiscoverable(false)
        host.setBrowsing(false)
        host.start(as: gold)
        guest.start(as: lyra)
        #expect(host.listeningPort == nil)
        host.setDiscoverable(true)
        try #require(await waitUntil { visible })
        guest.connect(to: gold)
        guest.send(.request(lyra, session: lyra.id))
        try #require(await waitUntil { heard.count == 1 })
        host.setDiscoverable(false)
        #expect(host.listeningPort == nil)
        try #require(await waitUntil { !visible })
        guest.send(.cancel)
        #expect(try await waitUntil { heard.last == .cancel })
        host.setDiscoverable(true)
        #expect(try await waitUntil { visible })
    }

    @Test func hiddenCardCanBrowseAndReceiveAFinalReplyWithoutHoldingThePort() async throws {
        let host = BonjourTradeLink(), guest = BonjourTradeLink()
        defer { host.stop(); guest.stop() }
        let gold = try trainer("Gold"), lyra = try trainer("Lyra")
        var seen = false, reply: TradeMessage?
        guest.setAdvertising(false)
        guest.onPeers = { seen = $0.contains(gold) }
        guest.onMessage = { reply = $0 }
        host.onMessage = { [weak host] _ in host?.sendFinal(.unavailable(.retryLater)) }
        host.start(as: gold); guest.start(as: lyra)
        try #require(await waitUntil { seen })
        #expect(guest.listeningPort == nil)
        guest.connect(to: gold)
        guest.send(.request(lyra, session: UUID(), detailedReplies: true))
        #expect(try await waitUntil { reply == .unavailable(.retryLater) })
        guest.setAdvertising(true)
        #expect(try await waitUntil { guest.listeningPort != nil })
    }

    @Test func listenerWithoutBrowserReceivesRequestAndKeepsPort() async throws {
        let host = BonjourTradeLink(), guest = BonjourTradeLink()
        defer { host.stop(); guest.stop() }
        let gold = try trainer("Gold"), lyra = try trainer("Lyra")
        var seen = false, heard = false
        host.setBrowsing(false)
        host.onPeers = { _ in Issue.record("Idle listener browsed") }
        guest.onPeers = { seen = $0.contains(gold) }
        host.onMessage = { heard = $0 == .request(lyra, session: lyra.id) }
        host.start(as: gold); guest.start(as: lyra)
        try #require(await waitUntil { seen })
        let port = try #require(host.listeningPort)
        guest.connect(to: gold)
        guest.send(.request(lyra, session: lyra.id))
        #expect(try await waitUntil { heard })
        host.setBrowsing(true); host.setBrowsing(false)
        #expect(host.listeningPort == port)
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
        try #require(await waitUntil { versionsAtPeers[gold.id] == "0.2.15 (37)" })
        host.setDiscoverable(false)
        #expect(host.peerVersions.isEmpty)
        try #require(await waitUntil { versionsAtPeers[gold.id] == nil })
        host.setDiscoverable(true)
        #expect(try await waitUntil {
            versionsAtPeers[gold.id] == "0.2.15 (37)" && host.peerVersions[lyra.id] == "0.2.14 (36)"
        })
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

    /// One battle at a time: while a connection is held, a second caller hears the busy reply to its first line and is
    /// closed, and the held connection carries on untouched.
    @Test func aSecondCallerHearsTheBusyReplyAndTheHeldConnectionStays() async throws {
        let type = BonjourLink<BattleLinkMessage>.battleServiceType
        let host = BonjourLink<BattleLinkMessage>(serviceType: type, advertises: false)
        let first = BonjourLink<BattleLinkMessage>(serviceType: type, advertises: false)
        let second = BonjourLink<BattleLinkMessage>(serviceType: type, advertises: false)
        defer { host.stop(); first.stop(); second.stop() }
        var hostHeard: [BattleLinkMessage] = [], secondHeard: [BattleLinkMessage] = []
        var hostDropped = false, secondDropped = false
        host.onMessage = { hostHeard.append($0) }
        host.onDisconnect = { hostDropped = true }
        host.onBusyMessage = { message in
            if case .request = message { return .decline(.busy) }
            return nil
        }
        second.onMessage = { secondHeard.append($0) }
        second.onDisconnect = { secondDropped = true }
        let kris = try trainer("Kris")
        host.start(as: try trainer("Lyra")); first.start(as: kris); second.start(as: try trainer("Gold"))
        #expect(try await waitUntil { host.listeningPort != nil })
        let port = try #require(host.listeningPort.flatMap(NWEndpoint.Port.init(rawValue:)))
        first.connect(to: .hostPort(host: "127.0.0.1", port: port))
        first.send(.ready)
        #expect(try await waitUntil { hostHeard == [.ready] })
        second.connect(to: .hostPort(host: "127.0.0.1", port: port))
        second.send(.request(try trainer("Gold"), battleID: UUID(), rule: .single, size: .free, appVersion: "1.0 (1)", seedHalf: 1))
        #expect(try await waitUntil { secondHeard == [.decline(.busy)] && secondDropped })
        first.send(.forfeit)
        #expect(try await waitUntil { hostHeard == [.ready, .forfeit] })
        #expect(!hostDropped)
    }

    /// A trade link has no busy reply: a second caller is closed, as before, and the held trade goes on.
    @Test func aTradeLinkClosesASecondCaller() async throws {
        let host = BonjourTradeLink(advertises: false), first = BonjourTradeLink(advertises: false), second = BonjourTradeLink(advertises: false)
        defer { host.stop(); first.stop(); second.stop() }
        var hostHeard: [TradeMessage] = [], hostDropped = false, secondDropped = false
        host.onMessage = { hostHeard.append($0) }
        host.onDisconnect = { hostDropped = true }
        second.onDisconnect = { secondDropped = true }
        host.start(as: try trainer("Lyra")); first.start(as: try trainer("Kris")); second.start(as: try trainer("Gold"))
        #expect(try await waitUntil { host.listeningPort != nil })
        let port = try #require(host.listeningPort.flatMap(NWEndpoint.Port.init(rawValue:)))
        first.connect(to: .hostPort(host: "127.0.0.1", port: port))
        first.send(.decline)
        #expect(try await waitUntil { hostHeard == [.decline] })
        second.connect(to: .hostPort(host: "127.0.0.1", port: port))
        second.send(.cancel)
        #expect(try await waitUntil { secondDropped })
        first.send(.cancel)
        #expect(try await waitUntil { hostHeard == [.decline, .cancel] })
        #expect(!hostDropped)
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

    /// mDNSResponder refuses a service type it does not find in the app's `NSBonjourServices` with NoAuth (seen in
    /// real-app QA, 2026-11-29): the app is kept off the local network, not missing Wi‑Fi.
    @Test func aNoAuthRefusalIsReportedAsPermission() {
        let noAuth = NWError.dns(DNSServiceErrorType(kDNSServiceErr_NoAuth))
        #expect(BonjourTradeLink.status(for: noAuth) == .permissionDenied)
        #expect(BonjourTradeLink.listenerStatus(for: .waiting(noAuth)) == .permissionDenied)
        #expect(BonjourTradeLink.listenerStatus(for: .failed(noAuth)) == .permissionDenied)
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

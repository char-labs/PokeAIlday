import dnssd
import Foundation
import Network
import PetDomain

/// Nearby trade over the local network: Bonjour to advertise and find trainers, one TCP connection for the trade.
/// Messages are JSON with a 4-byte big-endian length prefix. No pairing code or encryption yet (spec 2026-11-22).
/// A peer that vanishes without closing (Wi‑Fi off, lid closed) is noticed by TCP keepalive within about ten seconds.
@MainActor
public final class BonjourLink<Message: Codable & Sendable>: NearbyDiscovery {
    public static var tradeServiceType: String { "_pokeailday-trade._tcp" }
    public static var battleServiceType: String { "_pokeailday-battle._tcp" }
    /// A message carries one Pokémon or a party of six; anything larger is not ours.
    nonisolated static var maximumMessageLength: Int { 256 * 1024 }

    public var onPeers: (([TradeTrainer]) -> Void)?
    public var onMessage: ((Message) -> Void)?
    public var onDisconnect: (() -> Void)?
    public var onStatus: ((TradeLinkStatus) -> Void)?
    /// A line that comes in on a second connection while one is held. The reply, if any, goes back on that
    /// connection before it is closed; nil (trade) closes it at once. The held connection is not touched.
    public var onBusyMessage: ((Message) -> Message?)?
    /// A connection that is not ready by then is given up.
    static var connectTimeout: Duration { .seconds(10) }

    private var trainer: TradeTrainer?
    private var listener: NWListener?
    private var advertising = true
    private var discoverable = true
    private var browsing = true
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var awaitingFirstMessage = false
    private var endpoints: [UUID: NWEndpoint] = [:]
    private let serviceType: String
    private let appVersion: String?
    private let advertises: Bool
    /// App versions read from the TXT records of the peers last reported to `onPeers`.
    public private(set) var peerVersions: [UUID: String] = [:]

    /// `advertises: false` keeps Bonjour off for tests that connect to a known port.
    public init(serviceType: String, appVersion: String? = nil, advertises: Bool = true) {
        self.serviceType = serviceType
        self.appVersion = appVersion
        self.advertises = advertises
    }

    /// The port the listener got, once it is ready.
    public var listeningPort: UInt16? { listener?.port.map(\.rawValue).flatMap { $0 == 0 ? nil : $0 } }

    public func start(as trainer: TradeTrainer) {
        stop()
        self.trainer = trainer
        startListener()
    }

    /// Withdraw both Bonjour and the listening port. Established sessions have their own NWConnection.
    public func setDiscoverable(_ enabled: Bool) {
        guard enabled != discoverable else { return }
        discoverable = enabled
        if enabled { startListener() }
        else {
            stopDiscovery()
            onPeers?([])
        }
    }

    /// Hiding this card still permits browsing and outgoing requests.
    public func setAdvertising(_ enabled: Bool) {
        guard advertising != enabled else { return }
        advertising = enabled
        if enabled { startListener() }
        else { listener?.cancel(); listener = nil }
    }

    private func startListener() {
        guard discoverable, let trainer else { return }
        guard advertising else { setBrowsing(browsing); return }
        let parameters = Self.parameters()
        guard let listener = try? NWListener(using: parameters) else { onStatus?(.unavailable); return }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor in
                guard let self, let listener, self.listener === listener else { return }
                if let status = Self.listenerStatus(for: state) { self.onStatus?(status) }
            }
        }
        if advertises {
            // The TXT record lets the list show a trainer before any connection is made.
            var fields = ["id": trainer.id.uuidString, "name": trainer.name, "look": trainer.appearance.rawValue]
            if let appVersion { fields["v"] = appVersion }
            let record = NWTXTRecord(fields)
            listener.service = NWListener.Service(name: trainer.id.uuidString, type: serviceType, txtRecord: record)
        }
        listener.newConnectionHandler = { [weak self, weak listener] incoming in
            Task { @MainActor in
                guard let self, let listener, self.listener === listener else { incoming.cancel(); return }
                self.adopt(incoming, inbound: true)
            }
        }
        listener.start(queue: .main)
        self.listener = listener
        setBrowsing(browsing)
    }

    public func setBrowsing(_ enabled: Bool) {
        browsing = enabled
        guard enabled else {
            browser?.cancel(); browser = nil
            endpoints = [:]; peerVersions = [:]
            return
        }
        guard advertises, discoverable, trainer != nil, browser == nil else { return }
        let parameters = Self.parameters()
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: serviceType, domain: nil), using: parameters)
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            Task { @MainActor in
                guard let self, let browser, self.browser === browser else { return }
                self.update(results)
            }
        }
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            Task { @MainActor in
                guard let self, let browser, self.browser === browser else { return }
                switch state {
                case .ready: self.onStatus?(.searching)
                case .waiting(let error), .failed(let error): self.onStatus?(Self.status(for: error))
                default: break
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    public func stop() {
        disconnect()
        stopDiscovery()
        trainer = nil
    }

    private func stopDiscovery() {
        listener?.cancel(); listener = nil
        browser?.cancel(); browser = nil
        endpoints = [:]; peerVersions = [:]
    }

    public func connect(to peer: TradeTrainer) {
        guard let endpoint = endpoints[peer.id] else { onDisconnect?(); return }
        connect(to: endpoint)
    }

    func connect(to endpoint: NWEndpoint) {
        adopt(NWConnection(to: endpoint, using: Self.parameters()))
    }

    /// TCP with keepalive: 5 s idle, then 3 probes 2 s apart, so a silent peer ends the session instead of hanging it.
    static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5; tcp.keepaliveInterval = 2; tcp.keepaliveCount = 3
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    /// Advertising meets a refused permission as the browser does. A listener only waiting for a network leaves the
    /// status alone; nil means no change.
    static func listenerStatus(for state: NWListener.State) -> TradeLinkStatus? {
        switch state {
        case .failed(let error): status(for: error)
        case .waiting(let error): status(for: error) == .permissionDenied ? .permissionDenied : nil
        default: nil
        }
    }

    /// Bonjour reports a refused local network permission as a DNS-SD policy error (TN3179). NoAuth is mDNSResponder
    /// not letting the app use the service type: the app record it checks lacks it in `NSBonjourServices` (in QA,
    /// 2026-11-29, an older Debug build with the same bundle ID). Either way the app is kept off the local network,
    /// so neither is a Wi‑Fi problem.
    static func status(for error: NWError) -> TradeLinkStatus {
        let refusals = [kDNSServiceErr_PolicyDenied, kDNSServiceErr_NoAuth].map { DNSServiceErrorType($0) }
        if case .dns(let code) = error, refusals.contains(code) { return .permissionDenied }
        return .unavailable
    }

    public func send(_ message: Message) {
        guard let connection else { return }
        Self.write(message, on: connection)
    }

    /// One message: a 4-byte big-endian length, then the JSON.
    private static func write(_ message: Message, on connection: NWConnection, then done: @escaping @Sendable () -> Void = {}) {
        guard let body = try? JSONEncoder().encode(message) else { done(); return }
        var length = UInt32(body.count).bigEndian
        connection.send(content: Data(bytes: &length, count: 4) + body, completion: .contentProcessed { _ in done() })
    }

    /// Detach before sending. Completion must never close a newer connection.
    public func sendFinal(_ message: Message) {
        guard let last = connection else { return }
        connection = nil
        last.stateUpdateHandler = nil
        Self.write(message, on: last) { last.cancel() }
        Task { [weak last] in
            try? await Task.sleep(for: Self.connectTimeout)
            last?.cancel()
        }
    }

    public func disconnect() {
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        var found: [TradeTrainer] = []
        endpoints = [:]
        peerVersions = [:]
        for result in results {
            guard case .bonjour(let record) = result.metadata, let id = record["id"].flatMap(UUID.init(uuidString:)),
                  id != trainer?.id, let peer = Self.trainer(id: id, name: record["name"], look: record["look"]) else { continue }
            endpoints[id] = result.endpoint
            if let version = record["v"] { peerVersions[id] = version }
            found.append(peer)
        }
        onPeers?(found.sorted { ($0.name, $0.idText) < ($1.name, $1.idText) })
    }

    /// TXT records are untrusted: the trainer is rebuilt through the same decoding as a message.
    static func trainer(id: UUID, name: String?, look: String?) -> TradeTrainer? {
        guard let name, let look,
              let data = try? JSONSerialization.data(withJSONObject: ["id": id.uuidString, "name": name, "appearance": look]) else { return nil }
        return try? JSONDecoder().decode(TradeTrainer.self, from: data)
    }

    /// One trade or battle at a time: a second connection is answered by `onBusyMessage` and closed while one is open.
    private func adopt(_ candidate: NWConnection, inbound: Bool = false) {
        guard connection == nil else { answerBusy(candidate); return }
        connection = candidate
        awaitingFirstMessage = inbound
        candidate.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.connection === candidate else { return }
                switch state {
                case .failed, .cancelled: self.connection = nil; self.onDisconnect?()
                default: break
                }
            }
        }
        candidate.start(queue: .main)
        receive(on: candidate)
        Task { [weak self] in
            try? await Task.sleep(for: Self.connectTimeout)
            guard let self, self.connection === candidate, self.awaitingFirstMessage || candidate.state != .ready else { return }
            self.drop(candidate)
        }
    }

    /// The held connection is left alone. The caller's first line gets the busy reply, if there is one, and the
    /// connection closes once that is sent; one that says nothing is given up like any other connection.
    private func answerBusy(_ candidate: NWConnection) {
        guard onBusyMessage != nil else { candidate.cancel(); return }
        candidate.start(queue: .main)
        Self.read(on: candidate) { [weak self] message in
            guard let message, let reply = self?.onBusyMessage?(message) else { candidate.cancel(); return }
            Self.write(reply, on: candidate) { candidate.cancel() }
        }
        Task {
            try? await Task.sleep(for: Self.connectTimeout)
            candidate.cancel()
        }
    }

    private func receive(on connection: NWConnection) {
        Self.read(on: connection) { [weak self] message in
            guard let self, self.connection === connection else { return }
            guard let message else { self.drop(connection); return }
            self.awaitingFirstMessage = false
            self.onMessage?(message)
            if self.connection === connection { self.receive(on: connection) }
        }
    }

    /// Reads one message; nil when the connection ended or sent something that is not ours.
    private static func read(on connection: NWConnection, _ done: @escaping @MainActor (Message?) -> Void) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { header, _, _, error in
            guard error == nil, let header, header.count == 4 else { Task { @MainActor in done(nil) }; return }
            let length = Int(header.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            guard length > 0, length <= Self.maximumMessageLength else { Task { @MainActor in done(nil) }; return }
            connection.receive(minimumIncompleteLength: length, maximumLength: length) { body, _, _, error in
                let message = error == nil ? body.flatMap { try? JSONDecoder().decode(Message.self, from: $0) } : nil
                Task { @MainActor in done(message) }
            }
        }
    }

    private func drop(_ dropped: NWConnection) {
        guard connection === dropped else { return }
        dropped.stateUpdateHandler = nil
        dropped.cancel()
        connection = nil
        onDisconnect?()
    }
}

/// Nearby trade: the original service, record and behaviour.
public typealias BonjourTradeLink = BonjourLink<TradeMessage>

extension BonjourLink where Message == TradeMessage {
    public convenience init(advertises: Bool = true) {
        self.init(serviceType: Self.tradeServiceType, advertises: advertises)
    }
}

extension BonjourLink: TradeLink where Message == TradeMessage {}
extension BonjourLink: BattleLink where Message == BattleLinkMessage {}

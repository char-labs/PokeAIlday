import dnssd
import Foundation
import Network
import PetDomain

/// Nearby trade over the local network: Bonjour to advertise and find trainers, one TCP connection for the trade.
/// Messages are JSON with a 4-byte big-endian length prefix. No pairing code or encryption yet (spec 2026-11-22).
/// A peer that vanishes without closing (Wi‑Fi off, lid closed) is noticed by TCP keepalive within about ten seconds.
@MainActor
public final class BonjourLink<Message: Codable & Sendable> {
    public static var tradeServiceType: String { "_pokeailday-trade._tcp" }
    public static var battleServiceType: String { "_pokeailday-battle._tcp" }
    /// A message carries one Pokémon or a party of six; anything larger is not ours.
    static var maximumMessageLength: Int { 256 * 1024 }

    public var onPeers: (([TradeTrainer]) -> Void)?
    public var onMessage: ((Message) -> Void)?
    public var onDisconnect: (() -> Void)?
    public var onStatus: ((TradeLinkStatus) -> Void)?
    /// A connection that is not ready by then is given up.
    static var connectTimeout: Duration { .seconds(10) }

    private var trainer: TradeTrainer?
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connection: NWConnection?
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
        let parameters = Self.parameters()
        guard let listener = try? NWListener(using: parameters) else { onStatus?(.unavailable); return }
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.listener === listener else { return }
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
                self.adopt(incoming)
            }
        }
        listener.start(queue: .main)
        self.listener = listener
        guard advertises else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: serviceType, domain: nil), using: parameters)
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            Task { @MainActor in
                guard let self, let browser, self.browser === browser else { return }
                self.update(results)
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.browser === browser else { return }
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
        listener?.cancel(); listener = nil
        browser?.cancel(); browser = nil
        endpoints = [:]
        trainer = nil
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

    /// Bonjour reports a refused local network permission as a DNS-SD policy error (TN3179).
    static func status(for error: NWError) -> TradeLinkStatus {
        if case .dns(let code) = error, code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) { return .permissionDenied }
        return .unavailable
    }

    public func send(_ message: Message) {
        guard let connection, let body = try? JSONEncoder().encode(message) else { return }
        var length = UInt32(body.count).bigEndian
        connection.send(content: Data(bytes: &length, count: 4) + body, completion: .contentProcessed { _ in })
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

    /// One trade at a time: a second connection is refused while one is open.
    private func adopt(_ candidate: NWConnection) {
        guard connection == nil else { candidate.cancel(); return }
        connection = candidate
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
            guard let self, self.connection === candidate, candidate.state != .ready else { return }
            self.drop(candidate)
        }
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] header, _, _, error in
            guard error == nil, let header, header.count == 4 else { Task { @MainActor in self?.drop(connection) }; return }
            let length = Int(header.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            guard length > 0, length <= Self.maximumMessageLength else { Task { @MainActor in self?.drop(connection) }; return }
            connection.receive(minimumIncompleteLength: length, maximumLength: length) { body, _, _, error in
                Task { @MainActor in
                    guard let self, self.connection === connection else { return }
                    guard error == nil, let body, let message = try? JSONDecoder().decode(Message.self, from: body) else {
                        self.drop(connection); return
                    }
                    self.onMessage?(message)
                    self.receive(on: connection)
                }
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

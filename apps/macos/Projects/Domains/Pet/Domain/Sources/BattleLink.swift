import Foundation

/// The link to nearby Macs for a battle. Same shape as `TradeLink`, with battle messages and the app version each peer advertises.
@MainActor
public protocol BattleLink: NearbyDiscovery {
    var onPeers: (([TradeTrainer]) -> Void)? { get set }
    var onMessage: ((BattleLinkMessage) -> Void)? { get set }
    var onDisconnect: (() -> Void)? { get set }
    var onStatus: ((TradeLinkStatus) -> Void)? { get set }
    /// A line from a second trainer while a connection is held. The reply, if any, goes back to them alone and
    /// their connection closes; the held one is not touched.
    var onBusyMessage: ((BattleLinkMessage) -> BattleLinkMessage?)? { get set }
    /// The app version (`v` in the Bonjour record) of each peer last reported to `onPeers`.
    var peerVersions: [UUID: String] { get }
    func start(as trainer: TradeTrainer)
    func stop()
    func connect(to peer: TradeTrainer)
    func sendFinal(_ message: BattleLinkMessage)
    func send(_ message: BattleLinkMessage)
    func disconnect()
}

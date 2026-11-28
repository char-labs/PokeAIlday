import Foundation

/// The link to nearby Macs for a battle. Same shape as `TradeLink`, with battle messages and the app version each peer advertises.
@MainActor
public protocol BattleLink: AnyObject {
    var onPeers: (([TradeTrainer]) -> Void)? { get set }
    var onMessage: ((BattleLinkMessage) -> Void)? { get set }
    var onDisconnect: (() -> Void)? { get set }
    var onStatus: ((TradeLinkStatus) -> Void)? { get set }
    /// The app version (`v` in the Bonjour record) of each peer last reported to `onPeers`.
    var peerVersions: [UUID: String] { get }
    func start(as trainer: TradeTrainer)
    func stop()
    func connect(to peer: TradeTrainer)
    func send(_ message: BattleLinkMessage)
    func disconnect()
}

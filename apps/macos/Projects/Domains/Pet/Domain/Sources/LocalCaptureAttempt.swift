public struct LocalCaptureAttempt: Equatable, Sendable {
    public let ball: InventoryItem
    public let result: CaptureResolution
    public let initialPartyCount: Int

    public init(ball: InventoryItem, result: CaptureResolution, initialPartyCount: Int) {
        self.ball = ball
        self.result = result
        self.initialPartyCount = initialPartyCount
    }
}

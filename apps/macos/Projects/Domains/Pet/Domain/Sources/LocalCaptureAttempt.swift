public struct LocalCaptureAttempt: Equatable, Sendable {
    public let ball: InventoryItem
    public let result: CaptureResolution
    public let initialPartyCount: Int

    public let deflected: Bool

    public init(deflectedBall ball: InventoryItem, initialPartyCount: Int) {
        self.ball = ball
        self.initialPartyCount = initialPartyCount
        self.deflected = true
        self.result = CaptureResolution(success: false, shakes: 0, chance: 0, modifiedCatchValue: 0, shakeThreshold: 0, rolls: [])
    }

    public init(ball: InventoryItem, result: CaptureResolution, initialPartyCount: Int) {
        self.ball = ball
        self.deflected = false
        self.result = result
        self.initialPartyCount = initialPartyCount
    }
}

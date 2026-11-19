public enum LocalDefeatPolicy {
    /// Double the HGSS blackout loss, capped at the current wallet balance.
    public static func moneyLoss(highestLevel: Int, badges: Int, money: Int) -> Int {
        let factors = [2, 4, 6, 9, 12, 16, 20, 25, 30]
        return min(max(0, money), max(0, min(100, highestLevel)) * 8 * factors[max(0, min(8, badges))])
    }
}

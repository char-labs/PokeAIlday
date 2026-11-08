public enum LocalDefeatPolicy {
    /// HGSS CalcMoneyLoss: maximum party level ×4 × badge factor, capped at wallet.
    public static func moneyLoss(highestLevel: Int, badges: Int, money: Int) -> Int {
        let factors = [2, 4, 6, 9, 12, 16, 20, 25, 30]
        return min(max(0, money), max(0, min(100, highestLevel)) * 4 * factors[max(0, min(8, badges))])
    }
}

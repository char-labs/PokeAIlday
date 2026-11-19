/// Local wild-encounter progress: whole credits plus a persisted remainder in 1/180-credit units.
enum EncounterGauge {
    static let unitsPerCredit = 180

    /// Adds `gainedUnits` and stops at `thresholdCredits`; the caller applies ability modifiers to `gainedUnits`.
    static func advance(credits: Int, remainder: Int, gainedUnits: Int, thresholdCredits: Int) -> (credits: Int, remainder: Int) {
        let units = min(thresholdCredits * unitsPerCredit, credits * unitsPerCredit + remainder + gainedUnits)
        return (units / unitsPerCredit, units % unitsPerCredit)
    }
}

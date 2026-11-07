/// NitroSDK FX_Div's64/32 quotient and positive-half rounding, returned in fx12.
/// Source: ntrtwl/NitroSDK eaae40f, libraries/fx/src/fx_cp.c70–72,107–111.
enum HGSSMoveFixedMath {
    static func increment(delta: Int, count: Int) -> Int {
        precondition(count > 0)
        let quotient = (Int64(delta) << 32) / Int64(count)
        return Int((quotient + (1 << 19)) >> 20)
    }
}

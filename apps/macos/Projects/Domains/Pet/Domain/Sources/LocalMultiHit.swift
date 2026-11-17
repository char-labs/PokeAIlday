/// Moves that strike several times and end with HGSS's "Hit N time(s)!" line. Recognised by the local
/// handler or by the HGSS move effect, so Arm Thrust (effect 30), Triple Kick (105) and Beat Up (155)
/// follow the same reporting if they are ever added to the local battle catalog.
enum LocalMultiHit: Equatable {
    /// Double Kick, Bonemerang, Double Hit, Twineedle.
    case twice
    /// Fury Attack and the other 2-5 hit moves.
    case twoToFive
    /// Up to three kicks at 1x, 2x and 3x power, each later kick with its own accuracy check.
    case tripleKick
    /// One hit per healthy party member in HGSS. The local engine resolves a turn without the party,
    /// so it makes the user's own hit only.
    case beatUp

    init?(handler: String, effectId: Int?) {
        switch (handler, effectId) {
        case ("double", _), (_, 45), (_, 78): self = .twice
        case ("multi", _), (_, 30): self = .twoToFive
        case (_, 105): self = .tripleKick
        case (_, 155): self = .beatUp
        default: return nil
        }
    }
}

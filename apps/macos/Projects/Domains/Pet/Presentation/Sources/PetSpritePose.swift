import CoreGraphics
import Foundation

/// The desktop pet's dance bob and jump squash at one moment, shared by the desktop window and the GitHub profile GIF.
struct PetSpritePose: Equatable {
    /// 0…1 of the dance's rise (`DesktopPetLayout.bounce`) and tilt (`DesktopPetLayout.tilt`).
    let bounce: CGFloat
    let squash: CGSize

    static let dancePeriod: TimeInterval = 0.36

    static func pose(at date: Date, dancing: Bool, jump: PetJump?) -> PetSpritePose {
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: dancePeriod) / dancePeriod
        let jumping = jump.map { date < $0.end } ?? false
        // The dance pauses in the air so the jump's own squash and stretch reads clearly.
        let bounce = dancing && !jumping ? (1 - cos(phase * 2 * .pi)) / 2 : 0
        return PetSpritePose(bounce: bounce, squash: jump?.scale(at: date) ?? CGSize(width: 1, height: 1))
    }
}

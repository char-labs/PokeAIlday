import Foundation
import PetDomain

struct PendingPvpAction: Codable {
    let battleID: UUID
    let action: PvpAction
}

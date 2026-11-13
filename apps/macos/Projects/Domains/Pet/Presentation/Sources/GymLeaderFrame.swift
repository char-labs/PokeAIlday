import Foundation
import PetDomain

/// App-authored choreography using unmodified HGSS sprite frames.
struct GymLeaderFrame: Equatable {
    enum Phase: Equatable { case vs, introduction, throwBall, result, finished }
    let gymId: String
    let leaderName: String
    let phase: Phase
    let tick: Int
    let progress: Double
    let pokemonVisible: Bool
    let reducedMotion: Bool
    let playerWon: Bool?

    var message: String {
        switch phase {
        case .vs, .introduction: L10n.t("체육관 관장 {leaderName|이/가} 승부를 걸어왔다!", ["leaderName": leaderName])
        case .throwBall: L10n.t("{leaderName|이/가} 포켓몬을 내보냈다!", ["leaderName": leaderName])
        case .result: playerWon == true ? L10n.t("체육관 관장 {leaderName}에게 이겼다!", ["leaderName": leaderName]) : L10n.t("체육관 관장 {leaderName}에게 패배했다.", ["leaderName": leaderName])
        case .finished: ""
        }
    }
}

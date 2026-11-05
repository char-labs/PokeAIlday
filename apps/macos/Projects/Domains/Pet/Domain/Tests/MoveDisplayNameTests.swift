import Foundation
import Testing
@testable import PetDomain

struct MoveDisplayNameTests {
    @Test func allHGSSMoveIDsAndBundledLearnsetNamesHaveKoreanNames() {
        for id in 1...467 {
            let name = MoveDisplayName.name(for: "unknown", moveId: id)
            #expect(name != "알 수 없는 기술")
            #expect(name.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) })
        }
        for move in LocalMoveCatalog.data.moves {
            #expect(MoveDisplayName.name(for: move) == move.displayName)
            #expect(MoveDisplayName.name(for: move.name) == move.displayName)
        }
    }

    @Test func oldAndMissingDisplayNamesResolveWithoutChangingIdentifiers() throws {
        let move = GameMove(name: "Ice Beam", power: 95, pp: 10, maxPP: 10)
        #expect(MoveDisplayName.name(for: move) == "냉동빔")
        #expect(move.name == "Ice Beam")
        #expect(MoveDisplayName.name(for: "Tackle", localizedName: "Tackle") == "몸통박치기")
        #expect(MoveDisplayName.name(for: "ViceGrip") == "찝기")
        #expect(MoveDisplayName.name(for: "Hi Jump Kick") == "무릎차기")
        #expect(MoveDisplayName.name(for: "Future Move") == "알 수 없는 기술")
        #expect(MoveDisplayName.name(for: "Future Move", localizedName: "새로운기술") == "새로운기술")
    }

    @Test func storedBattleMessagesReplaceWholeNamesWithoutDamagingOtherText() {
        #expect(MoveDisplayName.localizeKnownNames(in: "리자몽의 Flamethrower! 급소에 맞았다!") == "리자몽의 화염방사! 급소에 맞았다!")
        #expect(MoveDisplayName.localizeKnownNames(in: "Thunderbolt! Thunder! Ice Beam!") == "10만볼트! 번개! 냉동빔!")
        #expect(MoveDisplayName.localizeKnownNames(in: "ThunderPunch! SolarBeam!") == "번개펀치! 솔라빔!")
        #expect(MoveDisplayName.localizeKnownNames(in: "Tackler") == "Tackler")
        #expect(MoveDisplayName.localizeKnownNames(in: "몸통박치기! 효과가 없다!") == "몸통박치기! 효과가 없다!")
    }
}

import Testing
@testable import PetDomain

struct MoveInformationTests {
    @Test func allKantoLearnsetsAndDescriptionsAreAvailable() {
        #expect(Set(LocalMoveCatalog.data.species.map(\.dexNumber)) == Set(1...151))
        let known = Set(LocalMoveCatalog.data.moves.compactMap(\.moveId))
        for species in LocalMoveCatalog.data.species {
            #expect(species.learnset.allSatisfy { known.contains($0.moveId) && (0...100).contains($0.level) })
        }
        for move in LocalMoveCatalog.data.moves {
            let info = MoveInformation.find(move)
            #expect(info != nil)
            #expect(info?.versionGroup != 0)
            #expect(info?.description.isEmpty == false)
            #expect(info?.pp == move.basePP)
        }
    }
}

import Testing
@testable import PetDomain

struct PetProfileTests {
    @Test func starterProfileIsPikachuAtLevelFive() {
        let starter = PetProfile.starter

        #expect(starter.speciesName == "Pikachu")
        #expect(starter.level == 5)
        #expect(starter.experience == 0)
    }
}

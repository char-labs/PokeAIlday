import Testing
@testable import PetDomain

struct BattleExperiencePolicyTests {
    @Test func geodudeRewardsMatchOriginalWildTrainerAndParticipantShares() {
        #expect(BattleExperiencePolicy.share(defeatedDex:74,level:5,isTrainer:false,participants:1) == 52)
        #expect(BattleExperiencePolicy.share(defeatedDex:74,level:5,isTrainer:true,participants:1) == 78)
        #expect(BattleExperiencePolicy.share(defeatedDex:74,level:5,isTrainer:false,participants:2) == 26)
        #expect(BattleExperiencePolicy.share(defeatedDex:74,level:5,isTrainer:true,participants:2) == 39)
    }
    @Test func floorsParticipantShareBeforeTrainerBonusAndRetainsSourceMinimum() {
        //Pidgey yields55: floor(55/7)=7; floor(7/2)=3; floor(3*1.5)=4.
        #expect(BattleExperiencePolicy.share(defeatedDex:16,level:1,isTrainer:true,participants:2) == 4)
        //Rattata yields57: floor(285/7)=40; floor(40/3)=13; floor(13*1.5)=19.
        #expect(BattleExperiencePolicy.share(defeatedDex:19,level:5,isTrainer:true,participants:3) == 19)
        #expect(BattleExperiencePolicy.share(defeatedDex:129,level:1,isTrainer:false,participants:6) == 1)
        #expect(BattleExperiencePolicy.share(defeatedDex:74,level:5,isTrainer:false,participants:0) == 0)
        #expect(BattleExperiencePolicy.share(defeatedDex:0,level:5,isTrainer:false,participants:1) == 0)
        #expect(BattleExperiencePolicy.share(defeatedDex:152,level:5,isTrainer:false,participants:1) == 0)
        #expect(BattleExperiencePolicy.share(defeatedDex:74,level:101,isTrainer:false,participants:1) == 0)
    }
    @Test func speciesLevelIntervalsUseOriginalGrowthTablesWithoutChangingProductXpScale() {
        #expect(BattleExperiencePolicy.levelSpan(species:"Bulbasaur",level:5) == 44)
        #expect(BattleExperiencePolicy.levelSpan(species:"Charizard",level:5) == 44)
        #expect(BattleExperiencePolicy.levelSpan(species:"Pikachu",level:5) == 91)
        #expect(BattleExperiencePolicy.levelSpan(species:"Clefairy",level:5) == 72)
        #expect(BattleExperiencePolicy.levelSpan(species:"Mewtwo",level:5) == 114)
        #expect(BattleExperiencePolicy.levelSpan(species:"Pikachu",level:100) == nil)
        #expect(BattleExperiencePolicy.levelSpan(species:"MissingNo",level:5) == nil)
        #expect(BattleExperiencePolicy.levelSpan(species:"Pikachu",level:0) == nil)
    }
    @Test func originalCatalogCoversEveryKantoSpeciesAndIncludesPinnedProvenance() {
        let catalog = BattleExperienceCatalog.definition
        #expect(catalog.generation == 4 && catalog.species.map(\.dexNumber) == Array(1...151))
        #expect(catalog.sourceRepository == "https://github.com/pret/pokeheartgold")
        #expect(catalog.sourceCommit == "e1d5a4606640e31c44d36714ad0b5cdd9c8763fd")
        #expect(catalog.sourceFiles.map(\.sha256) == [
            "8efcb2a809186a8ba85eb9dd123f4d210e06444405b613f9aa04876f19567f29",
            "d022a2eabb9ce1e1751c5a248c980901fe4a247ec41901befea78ceae916a1ad"
        ])
        for species in KantoSpecies.catalog {
            for level in 1..<100 {
                #expect((BattleExperiencePolicy.levelSpan(species:species.name,level:level) ?? 0) > 0)
            }
        }
    }
}

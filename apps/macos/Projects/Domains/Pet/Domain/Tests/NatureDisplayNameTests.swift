import Testing
@testable import PetDomain

struct NatureDisplayNameTests {
    @Test func everyCatalogNatureHasAKoreanDisplayName() {
        #expect(LocalBattleCatalog.stats.natures.count == 25)
        for nature in LocalBattleCatalog.stats.natures {
            let display = NatureDisplayName.name(for: nature.name)
            #expect(display != "기록 없음")
            #expect(display.unicodeScalars.allSatisfy { (0xAC00...0xD7A3).contains($0.value) })
        }
    }

    @Test func savedIdentifiersAndMissingValuesAreHandled() {
        #expect(NatureDisplayName.name(for: "careful") == "신중")
        #expect(NatureDisplayName.name(for: " Careful\n") == "신중")
        #expect(NatureDisplayName.name(for: "신중") == "신중")
        #expect(NatureDisplayName.name(for: nil) == "기록 없음")
        #expect(NatureDisplayName.name(for: "unknown-nature") == "기록 없음")
    }
}

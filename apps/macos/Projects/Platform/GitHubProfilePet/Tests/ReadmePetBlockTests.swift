import Foundation
import Testing
@testable import GitHubProfilePet
import PetDomain

struct ReadmePetBlockTests {
    private let korean = ReadmePetBlock.block(language: .korean)

    @Test func theBlockLinksTheGifToTheGuide() {
        #expect(korean == """
        <!-- pokeailday-pet:start -->
        [![PokeAIlday에서 키우는 내 대표 펫](./pokeailday-pet.gif)](https://pokeailday.com/#github-pet)
        <!-- pokeailday-pet:end -->
        """)
        #expect(ReadmePetBlock.block(language: .english).contains("[![My PokeAIlday pet](./pokeailday-pet.gif)]"))
    }

    @Test func insertsTheBlockAtTheTopAndKeepsTheRest() {
        #expect(ReadmePetBlock.inserting(into: "# Hi\n\ntext", language: .korean) == korean + "\n\n# Hi\n\ntext")
    }

    /// Wherever the user moved the block, it stays there.
    @Test func leavesAReadmeThatAlreadyHasTheBlock() {
        #expect(ReadmePetBlock.inserting(into: "# Hi\n\n" + korean + "\n\nmore", language: .korean) == nil)
        // The English block counts too: only the markers matter.
        #expect(ReadmePetBlock.inserting(into: ReadmePetBlock.block(language: .english), language: .korean) == nil)
    }

    @Test func createsAReadmeWhenThereIsNone() {
        #expect(ReadmePetBlock.inserting(into: nil, language: .korean) == korean + "\n")
    }

    @Test func keepsCRLFAndAMissingFinalNewline() throws {
        let original = "a\r\nb"
        let inserted = try #require(ReadmePetBlock.inserting(into: original, language: .korean))
        #expect(inserted.hasSuffix("a\r\nb"))
        #expect(ReadmePetBlock.removing(from: inserted) == original)
    }

    @Test func removingTakesOnlyTheBlockAndItsBlankLine() {
        #expect(ReadmePetBlock.removing(from: "# Hi\n\n" + korean + "\n\nmore\n") == "# Hi\n\nmore\n")
        #expect(ReadmePetBlock.removing(from: "# Hi\n") == nil)
    }
}

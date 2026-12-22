import Foundation
import Testing
@testable import GitHubProfilePet
import PetDomain

struct ReadmePetBlockTests {
    private let korean = ReadmePetBlock.block(language: .korean, owner: "m1")

    @Test func theBlockLinksTheGifToTheGuide() {
        #expect(korean == """
        <!-- pokeailday-pet:start -->
        <!-- pokeailday-pet:mac m1 -->
        [![PokeAIlday에서 키우는 내 대표 펫](./pokeailday-pet.gif)](https://pokeailday.com/#github-pet)
        <!-- pokeailday-pet:end -->
        """)
        #expect(ReadmePetBlock.block(language: .english, owner: "m1").contains("[![My PokeAIlday pet](./pokeailday-pet.gif)]"))
    }

    @Test func insertsTheBlockAtTheTopAndKeepsTheRest() {
        #expect(ReadmePetBlock.inserting(into: "# Hi\n\ntext", language: .korean, owner: "m1") == korean + "\n\n# Hi\n\ntext")
    }

    /// Wherever the user moved the block, it stays there.
    @Test func leavesAReadmeThatAlreadyHasTheBlock() {
        #expect(ReadmePetBlock.inserting(into: "# Hi\n\n" + korean + "\n\nmore", language: .korean, owner: "m1") == nil)
        // The English block counts too: only the markers matter.
        #expect(ReadmePetBlock.inserting(into: ReadmePetBlock.block(language: .english, owner: "m1"), language: .korean, owner: "m1") == nil)
    }

    /// The Mac connected last owns the block; everything else, wherever the user moved it, stays byte for byte.
    @Test func aNewMacOnlyChangesTheOwnerLine() {
        let readme = "# Hi\n\n" + korean + "\n\nmore"
        #expect(ReadmePetBlock.inserting(into: readme, language: .korean, owner: "m2")
            == readme.replacingOccurrences(of: "mac m1", with: "mac m2"))
        #expect(ReadmePetBlock.isOwnedByAnother(readme, than: "m2") && !ReadmePetBlock.isOwnedByAnother(readme, than: "m1"))
    }

    /// A block written before the owner line belongs to anyone until a Mac connects or publishes by hand.
    @Test func anEarlierBlockGetsAnOwnerLine() {
        for newline in ["\n", "\r\n"] {
            let old = "a" + newline + "<!-- pokeailday-pet:start -->" + newline + "mine" + newline + "<!-- pokeailday-pet:end -->"
            #expect(!ReadmePetBlock.isOwnedByAnother(old, than: "m1"))
            #expect(ReadmePetBlock.inserting(into: old, language: .korean, owner: "m1")
                == old.replacingOccurrences(of: "start -->", with: "start -->" + newline + "<!-- pokeailday-pet:mac m1 -->"))
        }
    }

    @Test func createsAReadmeWhenThereIsNone() {
        #expect(ReadmePetBlock.inserting(into: nil, language: .korean, owner: "m1") == korean + "\n")
    }

    @Test func keepsCRLFAndAMissingFinalNewline() throws {
        let original = "a\r\nb"
        let inserted = try #require(ReadmePetBlock.inserting(into: original, language: .korean, owner: "m1"))
        #expect(inserted.hasSuffix("a\r\nb"))
        #expect(ReadmePetBlock.removing(from: inserted) == original)
    }

    @Test func removingTakesOnlyTheBlockAndItsBlankLine() {
        #expect(ReadmePetBlock.removing(from: "# Hi\n\n" + korean + "\n\nmore\n") == "# Hi\n\nmore\n")
        #expect(ReadmePetBlock.removing(from: "# Hi\n") == nil)
    }
}

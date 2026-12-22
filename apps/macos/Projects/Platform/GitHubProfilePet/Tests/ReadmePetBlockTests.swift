import Foundation
import Testing
@testable import GitHubProfilePet
import PetDomain

struct ReadmePetBlockTests {
    /// A GIF header 640 px wide.
    private static let gif = Data("GIF89a".utf8) + Data([0x80, 0x02, 0x8E, 0x00])
    private let korean = ReadmePetBlock.block(language: .korean, owner: "m1", gif: Self.gif)

    @Test func theBlockLinksTheGifToTheGuide() {
        #expect(korean == """
        <!-- pokeailday-pet:start -->
        <!-- pokeailday-pet:mac m1 -->
        <div align="center">
        <a href="https://pokeailday.com/#github-pet">
          <img src="./pokeailday-pet.gif" alt="PokeAIlday에서 키우는 내 대표 펫" width="640" />
        </a>
        </div>
        <!-- pokeailday-pet:end -->
        """)
        #expect(ReadmePetBlock.block(language: .english, owner: "m1", gif: Self.gif).contains(#"alt="My PokeAIlday pet""#))
    }

    @Test func insertsTheBlockAtTheTopAndKeepsTheRest() {
        #expect(ReadmePetBlock.inserting(into: "# Hi\n\ntext", language: .korean, owner: "m1", gif: Self.gif) == korean + "\n\n# Hi\n\ntext")
    }

    /// Wherever the user moved the block, it stays there.
    @Test func leavesAReadmeThatAlreadyHasTheBlock() {
        #expect(ReadmePetBlock.inserting(into: "# Hi\n\n" + korean + "\n\nmore", language: .korean, owner: "m1", gif: Self.gif) == nil)
        // The English block counts too: only the markers matter.
        #expect(ReadmePetBlock.inserting(into: ReadmePetBlock.block(language: .english, owner: "m1", gif: Self.gif), language: .korean, owner: "m1", gif: Self.gif) == nil)
    }

    /// The Mac connected last owns the block; everything else, wherever the user moved it, stays byte for byte.
    @Test func aNewMacOnlyChangesTheOwnerLine() {
        let readme = "# Hi\n\n" + korean + "\n\nmore"
        #expect(ReadmePetBlock.inserting(into: readme, language: .korean, owner: "m2", gif: Self.gif)
            == readme.replacingOccurrences(of: "mac m1", with: "mac m2"))
        #expect(ReadmePetBlock.isOwnedByAnother(readme, than: "m2") && !ReadmePetBlock.isOwnedByAnother(readme, than: "m1"))
    }

    /// A block written before the owner line belongs to anyone until a Mac connects or publishes by hand.
    @Test func anEarlierBlockGetsAnOwnerLine() {
        for newline in ["\n", "\r\n"] {
            let old = "a" + newline + "<!-- pokeailday-pet:start -->" + newline + "mine" + newline + "<!-- pokeailday-pet:end -->"
            #expect(!ReadmePetBlock.isOwnedByAnother(old, than: "m1"))
            #expect(ReadmePetBlock.inserting(into: old, language: .korean, owner: "m1", gif: Self.gif)
                == old.replacingOccurrences(of: "start -->", with: "start -->" + newline + "<!-- pokeailday-pet:mac m1 -->"))
        }
    }

    /// The small GIF is 320 px wide, and the width and alignment the user chose stay when another Mac takes the block over.
    @Test func theWidthFollowsTheGIFAndThenTheUser() throws {
        let small = Data("GIF89a".utf8) + Data([0x40, 0x01, 0x47, 0x00])
        #expect(ReadmePetBlock.block(language: .korean, owner: "m1", gif: small).contains(#"width="320""#))
        let resized = korean.replacingOccurrences(of: #"width="640""#, with: #"width="450""#)
            .replacingOccurrences(of: #"align="center""#, with: #"align="right""#)
        #expect(ReadmePetBlock.inserting(into: resized, language: .korean, owner: "m1", gif: small) == nil)
        let taken = try #require(ReadmePetBlock.inserting(into: resized, language: .korean, owner: "m2", gif: small))
        #expect(taken.contains(#"width="450""#) && taken.contains(#"align="right""#))
    }

    @Test func createsAReadmeWhenThereIsNone() {
        #expect(ReadmePetBlock.inserting(into: nil, language: .korean, owner: "m1", gif: Self.gif) == korean + "\n")
    }

    @Test func keepsCRLFAndAMissingFinalNewline() throws {
        let original = "a\r\nb"
        let inserted = try #require(ReadmePetBlock.inserting(into: original, language: .korean, owner: "m1", gif: Self.gif))
        #expect(inserted.hasSuffix("a\r\nb"))
        #expect(ReadmePetBlock.removing(from: inserted) == original)
    }

    @Test func removingTakesOnlyTheBlockAndItsBlankLine() {
        #expect(ReadmePetBlock.removing(from: "# Hi\n\n" + korean + "\n\nmore\n") == "# Hi\n\nmore\n")
        #expect(ReadmePetBlock.removing(from: "# Hi\n") == nil)
    }
}

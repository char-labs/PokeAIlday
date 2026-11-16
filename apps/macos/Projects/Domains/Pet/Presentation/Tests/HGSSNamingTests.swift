import AppKit
import Carbon.HIToolbox
import Testing
@testable import PetPresentation

struct HGSSNamingTests {
    private func typed(_ jamo: String, limit: Int = 10, start: String = "") -> HangulComposer {
        var composer = HangulComposer(text: start, limit: limit)
        for character in jamo { composer.input(character) }
        return composer
    }

    @Test func jamoComposeIntoSyllablesWithCompoundVowelsAndFinals() {
        #expect(typed("ㄱㅏㄴㅏ").text == "가나")
        #expect(typed("ㅎㅏㄴㄱㅡㄹ").text == "한글")
        #expect(typed("ㄱㅗㅏ").text == "과")
        #expect(typed("ㄷㅏㄹㄱ").text == "닭")
        // A vowel after a final takes it as the next initial; a compound final splits.
        #expect(typed("ㄷㅏㄹㄱㅏ").text == "달가")
        #expect(typed("ㄱㅏㄴㅏ").count == 2)
        // ㄸ cannot be a final, so it starts a new syllable.
        #expect(typed("ㄱㅏㄸㅏ").text == "가따")
        // Lone jamo and other characters stay as they are.
        #expect(typed("ㄱㄴ").text == "ㄱㄴ")
        #expect(typed("ㅏ").text == "ㅏ")
        var mixed = typed("ㄱㅏ")
        mixed.input("A")
        #expect(mixed.text == "가A")
    }

    @Test func backspaceRemovesOneJamoFromTheSyllableBeingComposed() {
        var composer = typed("ㄷㅏㄹㄱ")
        composer.deleteBackward()
        #expect(composer.text == "달")
        composer.deleteBackward()
        #expect(composer.text == "다")
        composer.deleteBackward(); composer.deleteBackward()
        #expect(composer.text.isEmpty)
        var existing = HangulComposer(text: "피카", limit: 10)
        existing.deleteBackward()
        #expect(existing.text == "피")
    }

    @Test func theLimitStopsNewSyllablesButLetsTheLastOneTakeAFinal() {
        var composer = typed("ㄱㅏㄴㅏ", limit: 2)
        let final = composer.input("ㄴ")
        #expect(final && composer.text == "가난")
        let rejected = [composer.input("ㄷ"), composer.input("ㅏ"), composer.input("A")]
        #expect(rejected == [false, false, false])
        #expect(composer.text == "가난")
        #expect(HangulComposer(text: "ABCDEFGHIJKL", limit: 10).text == "ABCDEFGHIJ")
    }

    @Test func everyPageIsAThirteenByFiveGridAndTypedCharactersAreFound() {
        for page in HGSSNamingKeyboard.Page.allCases {
            let rows = HGSSNamingKeyboard.characters(page)
            #expect(rows.count == HGSSNamingKeyboard.rows - 1)
            #expect(rows.allSatisfy { $0.count == HGSSNamingKeyboard.columns }, "\(page)")
        }
        // The Korean release's 33 jamo: compound vowels and double finals are composed, not typed.
        let simpleVowels = HangulComposer.medials.filter { !"ㅘㅙㅚㅝㅞㅟㅢ".contains($0) }
        let hangul = Set(HGSSNamingKeyboard.characters(.hangul).joined())
        #expect((HangulComposer.initials + simpleVowels).allSatisfy(hangul.contains))
        #expect(HGSSNamingKeyboard.locate("k", preferring: .hangul)! == (.latin, 10, 3))
        #expect(HGSSNamingKeyboard.locate("ㅎ", preferring: .latin)! == (.hangul, 4, 3))
        // Digits are on every page; the current page wins.
        #expect(HGSSNamingKeyboard.locate("7", preferring: .symbols)! == (.symbols, 7, 1))
        #expect(HGSSNamingKeyboard.locate("'", preferring: .latin)! == (.symbols, 3, 3))
        #expect(HGSSNamingKeyboard.locate("é", preferring: .latin) == nil)
    }

    @Test func theCursorFollowsTheOriginalWrapAndSkipRules() {
        let moved = { (cursor: HGSSNamingCursor, direction: HGSSNamingCursor.Direction) in
            let next = cursor.moved(direction, on: .hangul)
            return [next.x, next.y]
        }
        #expect(moved(HGSSNamingCursor(), .left) == [12, 1])
        #expect(moved(HGSSNamingCursor(), .up) == [0, 0])
        // Up from a SKIP column keeps going to the bottom row, as SKIP is never a stop.
        #expect(moved(HGSSNamingCursor(x: 6, y: 1), .up) == [6, 5])
        // Leaving BACK sideways passes its other cells and both SKIP cells.
        #expect(moved(HGSSNamingCursor(x: 9, y: 0), .left) == [5, 0])
        #expect(moved(HGSSNamingCursor(x: 9, y: 0), .right) == [11, 0])
        #expect(moved(HGSSNamingCursor(x: 12, y: 0), .right) == [0, 0])
        // The column is kept between rows; y wraps over the home row and five character rows.
        #expect(moved(HGSSNamingCursor(x: 9, y: 0), .down) == [9, 1])
        #expect(moved(HGSSNamingCursor(x: 3, y: 5), .down) == [3, 0])
        #expect(HGSSNamingCursor(x: 3, y: 2).spritePosition == CGPoint(x: 74, y: 110))
        #expect(HGSSNamingCursor.ok.spritePosition == CGPoint(x: 0xC6, y: 68))
    }

    @Test func koreanInputSourcesAreRecognisedByIDOrLanguage() {
        #expect(HGSSInputSourceMonitor.isKorean(sourceID: "com.apple.inputmethod.Korean.2SetKorean", languages: ["ko"]))
        #expect(HGSSInputSourceMonitor.isKorean(sourceID: "org.youknowone.inputmethod.Gureum.han2", languages: ["ko", "en"]))
        #expect(!HGSSInputSourceMonitor.isKorean(sourceID: "com.apple.keylayout.ABC", languages: ["en"]))
        #expect(!HGSSInputSourceMonitor.isKorean(sourceID: nil, languages: nil))
    }

    @Test func keysDecodeToNamingInputAndKoreanLayoutUsesDubeolsikPositions() {
        func decode(_ code: Int, _ characters: String? = nil, _ flags: NSEvent.ModifierFlags = [], korean: Bool = false) -> HGSSNamingInput? {
            HGSSNamingInput.decode(keyCode: UInt16(code), characters: characters, modifiers: flags, koreanLayout: korean)
        }
        #expect(decode(kVK_LeftArrow) == .move(.left))
        #expect(decode(kVK_Return) == .ok)
        #expect(decode(kVK_Delete) == .delete)
        #expect(decode(kVK_Escape) == .cancel)
        #expect(decode(kVK_Tab, nil, .shift) == .page(forward: false))
        #expect(decode(kVK_Space, " ") == .press)
        #expect(decode(kVK_ANSI_R, "r") == .character("r"))
        #expect(decode(kVK_ANSI_R, "R", .shift) == .character("R"))
        #expect(decode(kVK_ANSI_R, "ㄱ", korean: true) == .character("ㄱ"))
        #expect(decode(kVK_ANSI_R, "ㄲ", .shift, korean: true) == .character("ㄲ"))
        #expect(decode(kVK_ANSI_K, "k", korean: true) == .character("ㅏ"))
        #expect(decode(kVK_ANSI_1, "1", korean: true) == .character("1"))
        #expect(decode(kVK_ANSI_Q, "q", .command) == nil)
        // Caps Lock is the system 한/영 key; it never changes how a key decodes.
        #expect(decode(kVK_ANSI_K, "k", .capsLock, korean: true) == .character("ㅏ"))
        #expect(decode(kVK_ANSI_K, "K", .capsLock) == .character("K"))
    }
}

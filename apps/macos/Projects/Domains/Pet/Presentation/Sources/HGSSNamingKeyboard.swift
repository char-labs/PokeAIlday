import AppKit
import Carbon.HIToolbox
import SwiftUI

/// HGSS naming screen keyboard (pret/pokeheartgold `naming_screen.c`): a home row of three page tabs, BACK and OK
/// above a 13 × 5 character grid. The pages follow the Korean release (Bulbapedia "Nicknaming_Korean_IV"):
/// 한글 jamo in 두벌식 order, ABC, and digits/symbols, labelled 가 · ABC · 1/? with DEL and END.
enum HGSSNamingKeyboard {
    static let columns = 13
    /// Row 0 is the home row; rows 1…5 are characters.
    static let rows = 6

    enum Page: Int, CaseIterable {
        case hangul, latin, symbols

        /// Board colours (namein screens 6, 7, 8) and the tab sprite names.
        var board: String { ["upper", "lower", "others"][rawValue] }
        var tab: String { ["hangul", "latin", "symbols"][rawValue] }
        var title: String {
            switch self {
            case .hangul: "가"
            case .latin: "ABC"
            case .symbols: "1/?"
            }
        }
    }

    enum Key: Equatable {
        case character(Character)
        case space
        case page(Page)
        case back, ok, skip
    }

    /// `sKeyboardHomeRow_All`: two columns per tab, two greyed SKIP columns, three for BACK and two for OK.
    static let homeRow: [Key] = [.page(.hangul), .page(.hangul), .page(.latin), .page(.latin), .page(.symbols), .page(.symbols),
                                 .skip, .skip, .back, .back, .back, .ok, .ok]

    /// " " cells type a space, as the blank cells (CHAR_SPACE) do in HGSS.
    static func characters(_ page: Page) -> [String] {
        switch page {
        case .hangul: [
            "ㅃㅉㄸㄲㅆ!?~ㅒㅖ ♂♀",
            "ㅂㅈㄷㄱㅅㅛㅕㅑㅐㅔ   ",
            "ㅁㄴㅇㄹㅎㅗㅓㅏㅣ/   ",
            "ㅋㅌㅊㅍ ㅠㅜㅡ,.   ",
            "0123456789   ",
        ]
        case .latin: ["ABCDEFGHIJKLM", "NOPQRSTUVWXYZ", "abcdefghijklm", "nopqrstuvwxyz", "0123456789., "]
        case .symbols: [
            "0123456789 !?",
            ",.…·~:;#   ♂♀",
            "“”‘’()+-*/=%@",
            "◉●■▲◆♠♥♦♣★♪  ",
            "☀☁☂☃☺♚♛☹☽↗↘  ",
        ]
        }
    }

    static func key(_ page: Page, x: Int, y: Int) -> Key {
        guard y > 0 else { return homeRow[x] }
        let character = Array(characters(page)[y - 1])[x]
        return character == " " ? .space : .character(character)
    }

    /// Where a typed character sits, preferring the current page (digits, ♂♀ and punctuation repeat).
    static func locate(_ character: Character, preferring page: Page) -> (page: Page, x: Int, y: Int)? {
        let character = typedEquivalents[character] ?? character
        guard character != " " else { return nil }
        for candidate in [page] + Page.allCases.filter({ $0 != page }) {
            for (row, line) in characters(candidate).enumerated() {
                if let column = Array(line).firstIndex(of: character) { return (candidate, column, row + 1) }
            }
        }
        return nil
    }

    /// ASCII quotes and dots typed on a Mac keyboard pick the game's typographic characters.
    static let typedEquivalents: [Character: Character] = ["'": "’", "\"": "”"]
}

/// The keyboard cursor with `NamingScreen_MoveKeyboardCursor`'s rules: x wraps over 13 columns, y over the
/// home row and five character rows, and the cursor skips SKIP cells and further cells of the button it left.
struct HGSSNamingCursor: Equatable {
    var x = 0
    var y = 1
    /// Row the cursor was drawn on before the last move (-1 at start), and the last horizontal step.
    var previousY = -1
    var deltaX = 1

    enum Direction {
        case up, down, left, right
        var delta: (x: Int, y: Int) {
            switch self {
            case .up: (0, -1)
            case .down: (0, 1)
            case .left: (-1, 0)
            case .right: (1, 0)
            }
        }
    }

    static let ok = HGSSNamingCursor(x: 12, y: 0)

    func key(on page: HGSSNamingKeyboard.Page) -> HGSSNamingKeyboard.Key { HGSSNamingKeyboard.key(page, x: x, y: y) }

    func moved(_ direction: Direction, on page: HGSSNamingKeyboard.Page) -> HGSSNamingCursor {
        let wrap = { (value: Int, count: Int) in (value % count + count) % count }
        let columns = HGSSNamingKeyboard.columns, rows = HGSSNamingKeyboard.rows
        let previousKey = key(on: page)
        let step = direction.delta
        var newX = wrap(x + step.x, columns), newY = wrap(y + step.y, rows)
        func blocked(_ key: HGSSNamingKeyboard.Key) -> Bool {
            if key == .skip { return true }
            switch key {
            case .page, .back, .ok: return key == previousKey
            default: return false
            }
        }
        var guardCount = 0
        while blocked(HGSSNamingKeyboard.key(page, x: newX, y: newY)), guardCount < columns * rows {
            guardCount += 1
            if y == 0, HGSSNamingKeyboard.key(page, x: newX, y: newY) == .skip, step.y != 0 {
                newX = wrap(newX + deltaX, columns)
            } else {
                newX = wrap(newX + step.x, columns)
                newY = wrap(newY + step.y, rows)
            }
        }
        return HGSSNamingCursor(x: newX, y: newY, previousY: y, deltaX: step.x != 0 ? step.x : deltaX)
    }

    /// `sHomeRowCursorXCoords` for the tabs, BACK and OK; key cells are 16 × 19 from (26, 91).
    var spritePosition: CGPoint {
        guard y == 0 else { return CGPoint(x: x * 16 + 26, y: (y - 1) * 19 + 91) }
        switch HGSSNamingKeyboard.homeRow[x] {
        case .page(.hangul): return CGPoint(x: 0x19, y: 68)
        case .page(.latin): return CGPoint(x: 0x39, y: 68)
        case .page(.symbols): return CGPoint(x: 0x59, y: 68)
        case .back: return CGPoint(x: 0x9E, y: 68)
        default: return CGPoint(x: 0xC6, y: 68)
        }
    }

    var sequence: String {
        guard y == 0 else { return "cursor-key" }
        if case .page = HGSSNamingKeyboard.homeRow[x] { return "cursor-tab" }
        return "cursor-button"
    }
}

/// One keyboard event on the naming screen.
enum HGSSNamingInput: Equatable {
    case move(HGSSNamingCursor.Direction)
    /// A/Space presses the key under the cursor; B/Backspace is BACK; START/Return jumps to and confirms OK.
    case press, ok, delete, cancel
    /// SELECT (Tab): next page; Shift+Tab goes back.
    case page(forward: Bool)
    case character(Character)

    /// 두벌식 positions by ANSI key code: (plain, shifted).
    static let dubeolsik: [UInt16: (Character, Character)] = [
        UInt16(kVK_ANSI_Q): ("ㅂ", "ㅃ"), UInt16(kVK_ANSI_W): ("ㅈ", "ㅉ"), UInt16(kVK_ANSI_E): ("ㄷ", "ㄸ"),
        UInt16(kVK_ANSI_R): ("ㄱ", "ㄲ"), UInt16(kVK_ANSI_T): ("ㅅ", "ㅆ"), UInt16(kVK_ANSI_Y): ("ㅛ", "ㅛ"),
        UInt16(kVK_ANSI_U): ("ㅕ", "ㅕ"), UInt16(kVK_ANSI_I): ("ㅑ", "ㅑ"), UInt16(kVK_ANSI_O): ("ㅐ", "ㅒ"),
        UInt16(kVK_ANSI_P): ("ㅔ", "ㅖ"), UInt16(kVK_ANSI_A): ("ㅁ", "ㅁ"), UInt16(kVK_ANSI_S): ("ㄴ", "ㄴ"),
        UInt16(kVK_ANSI_D): ("ㅇ", "ㅇ"), UInt16(kVK_ANSI_F): ("ㄹ", "ㄹ"), UInt16(kVK_ANSI_G): ("ㅎ", "ㅎ"),
        UInt16(kVK_ANSI_H): ("ㅗ", "ㅗ"), UInt16(kVK_ANSI_J): ("ㅓ", "ㅓ"), UInt16(kVK_ANSI_K): ("ㅏ", "ㅏ"),
        UInt16(kVK_ANSI_L): ("ㅣ", "ㅣ"), UInt16(kVK_ANSI_Z): ("ㅋ", "ㅋ"), UInt16(kVK_ANSI_X): ("ㅌ", "ㅌ"),
        UInt16(kVK_ANSI_C): ("ㅊ", "ㅊ"), UInt16(kVK_ANSI_V): ("ㅍ", "ㅍ"), UInt16(kVK_ANSI_B): ("ㅠ", "ㅠ"),
        UInt16(kVK_ANSI_N): ("ㅜ", "ㅜ"), UInt16(kVK_ANSI_M): ("ㅡ", "ㅡ"),
    ]

    /// `koreanLayout`: the current input source is Korean, so letter keys mean 두벌식 jamo.
    /// Caps Lock is ignored here: macOS uses it (or whatever the user configured) to switch input sources,
    /// and the screen follows the input source itself (`HGSSInputSourceMonitor`).
    static func decode(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags, koreanLayout: Bool) -> HGSSNamingInput? {
        let flags = modifiers.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        guard flags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        let shift = flags.contains(.shift)
        switch Int(keyCode) {
        case kVK_LeftArrow: return .move(.left)
        case kVK_RightArrow: return .move(.right)
        case kVK_UpArrow: return .move(.up)
        case kVK_DownArrow: return .move(.down)
        case kVK_Return, kVK_ANSI_KeypadEnter: return .ok
        case kVK_Delete: return .delete
        case kVK_Escape: return .cancel
        case kVK_Tab: return .page(forward: !shift)
        case kVK_Space: return .press
        default: break
        }
        if koreanLayout, let jamo = dubeolsik[keyCode] { return .character(shift ? jamo.1 : jamo.0) }
        guard let characters, characters.count == 1, let character = characters.first,
              !character.isNewline, character.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        return .character(character)
    }
}

/// Follows the macOS keyboard input source, so whichever 한/영 key the user configured (Caps Lock by default,
/// Ctrl+Space, a remapped Right ⌘, …) switches the naming screen between the 한글 and ABC pages.
@MainActor
final class HGSSInputSourceMonitor: ObservableObject {
    @Published private(set) var isKorean: Bool
    private var observer: NSObjectProtocol?

    init() {
        isKorean = Self.currentSourceIsKorean()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.refresh() }
        }
    }

    deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }

    /// Re-reads the source; key events also call this because the notification can arrive after the key.
    @discardableResult
    func refresh() -> Bool {
        let korean = Self.currentSourceIsKorean()
        if korean != isKorean { isKorean = korean }
        return korean
    }

    /// Whether the active keyboard input source is a Korean one (2-Set, 3-Set, Romaja, …): by source ID, or by
    /// the languages the source declares (third-party Korean IMEs such as Gureum).
    static func currentSourceIsKorean() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return false }
        return isKorean(sourceID: property(source, kTISPropertyInputSourceID) as String?,
                        languages: property(source, kTISPropertyInputSourceLanguages) as [String]?)
    }

    nonisolated static func isKorean(sourceID: String?, languages: [String]?) -> Bool {
        if let sourceID, sourceID.localizedCaseInsensitiveContains("korean") { return true }
        return languages?.first?.hasPrefix("ko") == true
    }

    private static func property<T>(_ source: TISInputSource, _ key: CFString) -> T? {
        guard let raw = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue() as? T
    }
}

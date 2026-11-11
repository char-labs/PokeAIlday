import AppKit
import Testing
@testable import PetPresentation

struct GameKeyboardTests {
    @Test func physicalKeysWorkWithoutDependingOnInputLanguage() {
        #expect(GameKey.decode(code: 123, modifiers: []) == .left)
        #expect(GameKey.decode(code: 125, modifiers: [.function, .numericPad]) == .down)
        #expect(GameKey.decode(code: 36, modifiers: []) == .confirm)
        #expect(GameKey.decode(code: 76, modifiers: []) == .confirm)
        #expect(GameKey.decode(code: 46, modifiers: []) == .menu)
        #expect(GameKey.decode(code: 22, modifiers: []) == .number(6))
        #expect(GameKey.decode(code: 18, modifiers: .command) == .destination(0))
        #expect(GameKey.decode(code: 44, modifiers: .shift) == .help)
        #expect(GameKey.decode(code: 48, modifiers: .shift) == .pocket(backwards: true))
    }

    @Test func unrelatedSystemShortcutsPassThrough() {
        #expect(GameKey.decode(code: 18, modifiers: [.command, .shift]) == nil)
        #expect(GameKey.decode(code: 36, modifiers: .control) == nil)
        #expect(GameKey.decode(code: 123, modifiers: .option) == nil)
        #expect(GameKey.decode(code: 0, modifiers: .command) == nil)
    }

    @Test func gridRespectsRowsEdgesAndPartialLastRows() {
        #expect(GameGridNavigation.move(.right, index: 1, count: 6) == 1)
        #expect(GameGridNavigation.move(.down, index: 1, count: 5) == 3)
        #expect(GameGridNavigation.move(.down, index: 3, count: 5) == 4)
        #expect(GameGridNavigation.move(.up, index: 0, count: 6) == 0)
        #expect(GameGridNavigation.move(.number(6), index: 2, count: 3) == 2)
        #expect(GameGridNavigation.move(.number(3), index: 0, count: 3) == 2)
        #expect(GameGridNavigation.move(.down, index: 0, count: 0) == 0)
    }

    @Test func navigationCanLeaveAPartyCommandWhenFightAndFleeAreDisabled() {
        #expect(GameGridNavigation.move(.up, index: 2, count: 4, selectable: [1, 2]) == 1)
        #expect(GameGridNavigation.move(.down, index: 1, count: 4, selectable: [1, 2]) == 2)
        #expect(GameGridNavigation.move(.number(1), index: 2, count: 4, selectable: [1, 2]) == 2)
        #expect(GameGridNavigation.move(.right, index: 0, count: 4, selectable: [0]) == 0)
    }

    @Test func listsWrapAndSkipUnavailableEntriesInEveryDirection() {
        for key in [GameKey.down, .right] {
            #expect(GameListNavigation.move(key, index: 0, selectable: [0, 2, 3]) == 2)
            #expect(GameListNavigation.move(key, index: 3, selectable: [0, 2, 3]) == 0)
        }
        for key in [GameKey.up, .left] {
            #expect(GameListNavigation.move(key, index: 0, selectable: [0, 2, 3]) == 3)
        }
        #expect(GameListNavigation.move(.down, index: 1, selectable: [2, 3]) == 2)
        #expect(GameListNavigation.move(.right, index: 2, selectable: [2]) == 2)
        #expect(GameListNavigation.move(.down, index: 2, selectable: []) == 2)
        #expect(GameListNavigation.move(.number(2), index: 0, selectable: [0, 2]) == 0)
    }

    @Test func partyNavigationIncludesReturnAndSkipsEmptySlots() {
        for count in 1...6 {
            for direction in [GameKey.left, .right, .up, .down] {
                var index = 0
                for _ in 0...count {
                    index = GamePartyNavigation.move(direction, index: index, count: count)
                    if index == count { break }
                }
                #expect(index == count)
            }
            #expect(GamePartyNavigation.move(.up, index: count, count: count) == count - 1)
            #expect(GamePartyNavigation.move(.left, index: count, count: count) == count - 1)
            #expect(GamePartyNavigation.move(.down, index: count, count: count) == 0)
            #expect(GamePartyNavigation.move(.right, index: count, count: count) == 0)
            #expect(GamePartyNavigation.move(.number(1), index: count, count: count) == 0)
        }
        #expect(GamePartyNavigation.move(.down, index: 3, count: 5) == 4)
        #expect(GamePartyNavigation.move(.right, index: 1, count: 5) == 2)
        #expect(GamePartyNavigation.move(.number(6), index: 3, count: 3) == 3)
        #expect(GamePartyNavigation.move(.down, index: 0, count: 0) == 0)
    }

    @MainActor @Test func overlayOwnsInputBeforeTheUnderlyingScreen() {
        let router = GameKeyboardRouter()
        var events: [String] = []
        let root = GameKeyboardRouter.Entry(view: nil, priority: 0, enabled: true) { _ in events.append("root"); return true }
        let overlay = GameKeyboardRouter.Entry(view: nil, priority: 40, enabled: true) { _ in events.append("overlay"); return true }
        #expect(router.dispatch(.confirm, repeatEvent: false, handlers: [root, overlay]))
        #expect(events == ["overlay"])
    }

    @MainActor @Test func disabledScreenCannotExecuteActions() {
        let router = GameKeyboardRouter()
        var executed = false
        let entry = GameKeyboardRouter.Entry(view: nil, priority: 0, enabled: false) { _ in executed = true; return true }
        #expect(!router.dispatch(.confirm, repeatEvent: false, handlers: [entry]))
        #expect(!executed)
    }

    @MainActor @Test func heldActivationKeysDoNotRepeatPurchasesOrMoves() {
        let router = GameKeyboardRouter()
        var executions = 0
        let entry = GameKeyboardRouter.Entry(view: nil, priority: 0, enabled: true) { _ in executions += 1; return true }
        #expect(router.dispatch(.confirm, repeatEvent: false, handlers: [entry]))
        #expect(router.dispatch(.confirm, repeatEvent: true, handlers: [entry]))
        #expect(router.dispatch(.number(1), repeatEvent: true, handlers: [entry]))
        #expect(executions == 1)
        #expect(router.dispatch(.right, repeatEvent: true, handlers: [entry]))
        #expect(executions == 2)
    }

    @MainActor @Test func unhandledKeysReachParentAndTextEditorsAreRecognized() {
        let router = GameKeyboardRouter()
        var reachedRoot = false
        let child = GameKeyboardRouter.Entry(view: nil, priority: 20, enabled: true) { _ in false }
        let root = GameKeyboardRouter.Entry(view: nil, priority: 0, enabled: true) { _ in reachedRoot = true; return true }
        #expect(router.dispatch(.menu, repeatEvent: false, handlers: [root, child]))
        #expect(reachedRoot)
        #expect(GameKeyboardRouter.isTextInput(NSTextField()))
        #expect(GameKeyboardRouter.isTextInput(NSTextView()))
        #expect(!GameKeyboardRouter.isTextInput(nil))
    }
}

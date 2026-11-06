import Testing
@testable import PetPresentation

struct ItemActionNavigationTests {
    @Test func confirmationCanCancelOrActivateWithoutBypassingDisabledAction() {
        var navigation = ItemActionNavigation()
        #expect(navigation.handle(.confirm, hasAction: true, canAct: false) == .consumed)
        #expect(navigation.handle(.left, hasAction: true, canAct: true) == .consumed)
        #expect(navigation.handle(.confirm, hasAction: true, canAct: true) == .dismiss)
        _ = navigation.handle(.right, hasAction: true, canAct: true)
        #expect(navigation.handle(.confirm, hasAction: true, canAct: true) == .activate)
        for key in [GameKey.previousPage, .nextPage, .pocket(backwards: false), .destination(3), .menu, .number(2)] {
            #expect(navigation.handle(key, hasAction: true, canAct: true) == .consumed)
            #expect(navigation.index == 1)
        }
        #expect(navigation.handle(.help, hasAction: true, canAct: true) == .help)
        #expect(navigation.handle(.back, hasAction: true, canAct: true) == .dismiss)
    }

    @Test func emptyStateHasAnExecutableExitWithOrWithoutShopAction() {
        var navigation = ItemActionNavigation()
        navigation.reset(hasAction: false)
        _ = navigation.handle(.right, hasAction: false, canAct: false)
        #expect(navigation.index == 0)
        #expect(navigation.handle(.confirm, hasAction: false, canAct: false) == .dismiss)
        navigation.reset(hasAction: true)
        #expect(navigation.handle(.confirm, hasAction: true, canAct: true) == .activate)
    }
}

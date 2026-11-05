import SwiftUI

enum HGSSPartyBounce {
    static func offset(at time: TimeInterval, selected: Bool, hp: Int, maximumHP: Int,
                       hasStatus: Bool, reduceMotion: Bool) -> CGFloat {
        guard selected, hp > 0, !hasStatus, !reduceMotion else { return 0 }
        let ratio = Double(hp) / Double(max(1, maximumHP))
        let halfCycle = ratio <= 0.2 ? 0.4 : ratio <= 0.5 ? 0.3 : 0.2
        return Int(floor(time / halfCycle)) % 2 == 0 ? HGSS.ds(-3) : HGSS.ds(1)
    }
}

struct HGSSPartyBouncingIcon<Icon: View>: View {
    let selected: Bool
    let hp: Int
    let maximumHP: Int
    let hasStatus: Bool
    @ViewBuilder let icon: () -> Icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if selected && hp > 0 && !hasStatus && !reduceMotion {
            TimelineView(.animation(minimumInterval: 0.1)) { context in
                icon().offset(y: HGSSPartyBounce.offset(at: context.date.timeIntervalSinceReferenceDate,
                    selected: selected, hp: hp, maximumHP: maximumHP,
                    hasStatus: hasStatus, reduceMotion: reduceMotion))
            }
        } else {
            icon()
        }
    }
}

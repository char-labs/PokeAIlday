import SwiftUI

enum HGSSPartyBounce {
    static func offset(at time: TimeInterval, selected: Bool, hp: Int, maximumHP: Int,
                       hasStatus: Bool, reduceMotion: Bool) -> CGFloat {
        guard selected, hp > 0, !hasStatus, !reduceMotion else { return 0 }
        return Int(floor(time / halfCycle(hp: hp, maximumHP: maximumHP))) % 2 == 0 ? HGSS.ds(-3) : HGSS.ds(1)
    }

    static func halfCycle(hp: Int, maximumHP: Int) -> TimeInterval {
        let ratio = Double(hp) / Double(max(1, maximumHP))
        return ratio <= 0.2 ? 0.4 : ratio <= 0.5 ? 0.3 : 0.2
    }

    /// One entry per flip, aligned to the same half-cycle boundaries as `offset(at:)`, so the icon redraws only when it moves.
    static func timeline(hp: Int, maximumHP: Int) -> PeriodicTimelineSchedule {
        .periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: halfCycle(hp: hp, maximumHP: maximumHP))
    }

    /// The offset shown from a `timeline` entry until the next. Entry dates can round just below their boundary,
    /// so the frame is read at its middle instead of at its start.
    static func frameOffset(at frame: Date, hp: Int, maximumHP: Int) -> CGFloat {
        offset(at: frame.timeIntervalSinceReferenceDate + halfCycle(hp: hp, maximumHP: maximumHP) / 2, selected: true,
               hp: hp, maximumHP: maximumHP, hasStatus: false, reduceMotion: false)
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
        // Built once per body, not per timeline entry: building the icon can read its image.
        let icon = icon()
        if selected && hp > 0 && !hasStatus && !reduceMotion {
            TimelineView(HGSSPartyBounce.timeline(hp: hp, maximumHP: maximumHP)) { context in
                icon.offset(y: HGSSPartyBounce.frameOffset(at: context.date, hp: hp, maximumHP: maximumHP))
            }
        } else {
            icon
        }
    }
}

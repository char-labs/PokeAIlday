import AppKit
import PetDomain
import SwiftUI

/// The 펫 page's size control (spec 2026-12-17-pet-menu-discoverability item 4): drag left or right along a pill like
/// the system brightness slider, taking the line's whole width. The value snaps to the 크게/작게 steps (`petScaleStep`) inside `petScaleRange`.
struct PetSizeSlider: View {
    @Binding var scale: Double
    /// Called once a drag ends, with the size it started from.
    let onEnd: (Double) -> Void

    @State private var dragStart: Double?

    private static let range = PetDisplayPreferences.petScaleRange
    private static let step = PetDisplayPreferences.petScaleStep

    var body: some View {
        GeometryReader { proxy in
            let knob = HGSS.ds(7)
            let travel = max(proxy.size.width - knob, 1)
            let fraction = (scale - Self.range.lowerBound) / (Self.range.upperBound - Self.range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(HGSS.slate.opacity(0.45))
                    .overlay { Capsule().stroke(HGSS.ink, lineWidth: 2) }
                    .frame(height: HGSS.ds(4))
                Capsule().fill(HGSS.shopBlue)
                    .frame(width: knob / 2 + travel * fraction, height: HGSS.ds(4))
                    .overlay { Capsule().stroke(HGSS.ink, lineWidth: 2) }
                RoundedRectangle(cornerRadius: HGSS.ds(2)).fill(.white)
                    .overlay { RoundedRectangle(cornerRadius: HGSS.ds(2)).stroke(HGSS.ink, lineWidth: 2) }
                    .frame(width: knob, height: HGSS.ds(9))
                    .offset(x: travel * fraction)
            }
            .frame(height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragStart == nil { dragStart = scale }
                    scale = Self.snapped(fraction: (value.location.x - knob / 2) / travel)
                }
                .onEnded { _ in
                    if let start = dragStart { onEnd(start) }
                    dragStart = nil
                })
        }
        .frame(minWidth: HGSS.ds(40), maxWidth: .infinity)
        .frame(height: HGSS.ds(13))
        .accessibilityElement()
        .accessibilityLabel(L10n.t("크기"))
        .accessibilityValue("\(Int((scale * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            let start = scale
            scale = min(max(scale + (direction == .increment ? Self.step : -Self.step), Self.range.lowerBound), Self.range.upperBound)
            onEnd(start)
        }
    }

    /// The position along the track as a size on the 0.25 steps, clamped to the range.
    static func snapped(fraction: Double) -> Double {
        let raw = range.lowerBound + min(max(fraction, 0), 1) * (range.upperBound - range.lowerBound)
        return (raw / step).rounded() * step
    }
}

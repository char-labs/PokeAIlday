import PetDomain
import SwiftUI

/// Shared controls for settings-like choices (spec 2026-12-17-pet-menu-discoverability). ▶ is the HGSS cursor and
/// reads as "play", so a chosen value is never marked with it: an on/off value is a switch line, one of several is a lamp.

/// One line of an options list, as the HGSS options screen lays them out: the name on the left, its control on the
/// right. The cursor marks the whole line (a coral frame on a tinted line), never the value.
struct HGSSOptionRow<Control: View>: View {
    let title: String
    var isFocused = false
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: HGSS.ds(6)) {
            Text(title).font(HGSS.font(16, bold: true)).foregroundStyle(HGSS.ink).lineLimit(1).hgssFit()
            Spacer(minLength: 0)
            control
        }
        .padding(.horizontal, HGSS.ds(5))
        .frame(minHeight: HGSS.ds(17))
        .contentShape(Rectangle())
        .hgssOptionFocus(isFocused)
    }
}

extension View {
    /// The options-list cursor: a coral frame on a tinted line, behind the line's content.
    func hgssOptionFocus(_ isFocused: Bool) -> some View {
        background {
            if isFocused {
                HGSSFrame().fill(HGSS.coral.opacity(0.16))
                    .overlay { HGSSFrame().stroke(HGSS.coral, lineWidth: 3) }
                    .allowsHitTesting(false)
            }
        }
    }
}

/// An on/off value as a whole line: pressing anywhere on it flips the switch.
struct HGSSSwitchRow: View {
    let title: String
    let isOn: Bool
    var isFocused = false
    let action: () -> Void

    var body: some View {
        Button { action() } label: {
            HGSSOptionRow(title: title, isFocused: isFocused) { HGSSSwitch(isOn: isOn) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? L10n.t("켜짐") : L10n.t("꺼짐"))
        .accessibilityAddTraits(.isToggle)
    }
}

/// The switch drawing: an inked track, green when on and slate when off, with a paper knob at the matching end.
struct HGSSSwitch: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: HGSS.ds(2))
            .fill(isOn ? HGSS.selectedGreen : HGSS.slate)
            .overlay(alignment: isOn ? .trailing : .leading) {
                RoundedRectangle(cornerRadius: HGSS.ds(1.5)).fill(HGSS.paper)
                    .overlay { RoundedRectangle(cornerRadius: HGSS.ds(1.5)).stroke(HGSS.ink, lineWidth: 2) }
                    .frame(width: HGSS.ds(7), height: HGSS.ds(7))
                    .padding(HGSS.ds(1))
            }
            .overlay { RoundedRectangle(cornerRadius: HGSS.ds(2)).stroke(HGSS.ink, lineWidth: 2) }
            .frame(width: HGSS.ds(16), height: HGSS.ds(9))
            .accessibilityHidden(true)
    }
}

/// One of several values (language, waiting screen): a lamp before the title is lit gold on the value in use.
struct HGSSChoiceButton: View {
    let title: String
    let isChosen: Bool
    var isFocused = false
    let action: () -> Void

    var body: some View {
        Button { action() } label: {
            HStack(spacing: HGSS.ds(3)) {
                Circle().fill(isChosen ? HGSS.ballGold : HGSS.ink.opacity(0.55))
                    .overlay { Circle().stroke(HGSS.ink, lineWidth: 2) }
                    .frame(width: HGSS.ds(5), height: HGSS.ds(5))
                    .accessibilityHidden(true)
                Text(title).font(HGSS.font(14, bold: isChosen))
            }
        }
        .buttonStyle(HGSSButtonStyle(selected: isFocused))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

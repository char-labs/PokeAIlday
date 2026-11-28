import SwiftUI

/// The question `PetView` is asking: start a battle, forfeit it, then accept the defeat penalty.
enum GameConfirmation {
    case challenge(title: String, start: () -> Void)
    case forfeit
    case forfeitPenalty
}

/// A two-button question over the game panel: cancel on the left (cursor 0), the action on the right (cursor 1).
/// Used before a gym or trainer battle starts and before a forfeit (spec 2026-11-28-gym-challenge-confirmation).
struct HGSSConfirmationPanel: View {
    let title: String
    var details: [String] = []
    let cancelTitle: String
    let confirmTitle: String
    @Binding var cursor: Int
    let onCancel: () -> Void
    let onConfirm: () -> Void

    func handle(_ key: GameKey) -> Bool {
        switch key {
        case .left, .up: cursor = 0
        case .right, .down: cursor = 1
        case .cancel, .back: onCancel()
        case .confirm: if cursor == 1 { onConfirm() } else { onCancel() }
        default: break
        }
        return true
    }

    var body: some View {
        VStack(spacing: 18) {
            Text(title).font(HGSS.font(22)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            ForEach(details, id: \.self) { line in
                Text(line).font(HGSS.font(18)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(cancelTitle, action: onCancel).buttonStyle(HGSSButtonStyle(selected: cursor == 0))
                Button(confirmTitle, action: onConfirm).buttonStyle(HGSSButtonStyle(selected: cursor == 1))
            }
        }
        .padding(24).frame(width: 440).background(HGSS.paper)
        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
        .buttonStyle(HGSSButtonStyle())
        .gameKeyboard(priority: 80, handle: handle)
    }
}

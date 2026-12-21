import SwiftUI

/// The question `PetView` is asking: start a battle, forfeit it, then accept the defeat penalty.
enum GameConfirmation {
    case challenge(title: String, start: () -> Void)
    case forfeit
    case forfeitPenalty
    /// Spec 2026-12-21-local-data-reset: asked twice before the save and settings are erased.
    case resetData
    case resetDataFinal
}

/// A question in the HGSS field message box, with the choice window above its right end as YES/NO opens:
/// the action on top (cursor 1), the cancel below (cursor 0, where each question starts).
/// Lines are paged two at a time like field dialogue; the choice opens on the last page.
/// Used before a gym or trainer battle starts and before a forfeit (spec 2026-11-28-gym-challenge-confirmation).
struct HGSSConfirmationPanel: View {
    let title: String
    var details: [String] = []
    let cancelTitle: String
    let confirmTitle: String
    @Binding var cursor: Int
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @State private var page = 0

    private var pages: [String] {
        let lines = [title] + details
        return stride(from: 0, to: lines.count, by: 2).map { lines[$0..<min($0 + 2, lines.count)].joined(separator: "\n") }
    }
    private var isLast: Bool { page >= pages.count - 1 }

    func handle(_ key: GameKey) -> Bool {
        switch key {
        case .cancel, .back: onCancel()
        case .confirm where !isLast: page += 1
        case .confirm: if cursor == 1 { onConfirm() } else { onCancel() }
        case .up, .down: if isLast { cursor = 1 - cursor }
        default: break
        }
        return true
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: HGSS.Metrics.gap) {
            Spacer(minLength: 0)
            if isLast {
                HGSSFieldChoices(titles: [confirmTitle, cancelTitle], selected: cursor == 1 ? 0 : 1,
                                 onHover: { cursor = $0 == 0 ? 1 : 0 }) { $0 == 0 ? onConfirm() : onCancel() }
                    .padding(.trailing, HGSS.Metrics.gap)
            }
            Button { if !isLast { page += 1 } } label: {
                HGSSDialogueWindow(text: pages[min(page, pages.count - 1)], showsContinue: !isLast)
            }
            .buttonStyle(.plain)
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
        .gameKeyboard(priority: 80, handle: handle)
    }
}

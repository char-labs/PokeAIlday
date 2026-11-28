import PetDomain
import SwiftUI

/// Making or changing the Trainer Card, in the HGSS intro order (msg_0219 lines 36–42):
/// "Are you a boy? Or are you a girl?" → "So, you're a … then?" → "Please tell me your name." → "Your name is …?".
struct HGSSTrainerSetupFlow: View {
    enum Step: Equatable { case appearance, confirmAppearance, name, confirmName }

    let current: TrainerProfile?
    /// Saves the profile; false keeps the flow open on the name question.
    let onCommit: (String, TrainerProfile.Appearance) -> Bool
    let onCancel: () -> Void
    @State private var step: Step
    @State private var appearance: TrainerProfile.Appearance
    @State private var name: String
    @State private var answer = 0
    @State private var failed = false

    init(current: TrainerProfile?, onCommit: @escaping (String, TrainerProfile.Appearance) -> Bool, onCancel: @escaping () -> Void) {
        self.current = current
        self.onCommit = onCommit
        self.onCancel = onCancel
        // An existing card only changes its name; the appearance is chosen once.
        _step = State(initialValue: current == nil ? .appearance : .name)
        _appearance = State(initialValue: current?.appearance ?? .male)
        _name = State(initialValue: current?.name ?? "")
    }

    static func line(_ step: Step, appearance: TrainerProfile.Appearance, name: String) -> String {
        switch step {
        case .appearance: L10n.t("너는 남자니?\n아니면 여자니?")
        case .confirmAppearance: appearance == .male ? L10n.t("그렇구나, 남자구나?") : L10n.t("그렇구나, 여자구나?")
        case .name: L10n.t("너의 이름을 가르쳐 다오.")
        case .confirmName: L10n.t("너의 이름은 {name|이구나/구나}?", ["name": name])
        }
    }

    var body: some View {
        if step == .name {
            HGSSNamingScreen(prompt: Self.line(.name, appearance: appearance, name: name), initialText: name,
                             gender: appearance == .male ? .male : .female, dualScreen: false,
                             limit: TrainerProfile.maximumNameLength, iconBobPeriod: 150,
                             onCommit: { text in
                                 guard let normalized = TrainerProfile.normalizedName(text) else { NSSound.beep(); return }
                                 name = normalized; answer = 0; failed = false; step = .confirmName
                             },
                             onCancel: { if current == nil { answer = 0; step = .appearance } else { onCancel() } }) {
                HGSSTrainerCardArt(name: appearance == .male ? "intro-male" : "intro-female")
                    .aspectRatio(0.5, contentMode: .fit)
            }
        } else {
            question
        }
    }

    /// One menu-sized screen: the two pictures at DS scale over the dialogue window.
    private var question: some View {
        ZStack(alignment: .bottom) {
            HGSSTrainerCardArt(name: "lower-background")
            HStack(spacing: 64) {
                ForEach(TrainerProfile.Appearance.allCases, id: \.self) { option in
                    if step == .appearance || option == appearance { picture(option) }
                }
            }
            .padding(.top, 8).frame(maxHeight: .infinity, alignment: .top)
            HStack(alignment: .bottom, spacing: 12) {
                Text(HGSS.dialogueLines(failed ? StorageRejection.notSaved.message : Self.line(step, appearance: appearance, name: name)))
                    .hgssDialogue(window: true).hgssFit(lines: 2)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                    .padding(.horizontal, 24).padding(.vertical, 8)
                    .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
                    .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
                if step != .appearance {
                    VStack(spacing: HGSS.Metrics.inset) {
                        ForEach(Array([L10n.t("예"), L10n.t("아니요")].enumerated()), id: \.offset) { index, title in
                            Button { answer = index; confirm() } label: { Text(title).frame(maxWidth: .infinity) }
                                .buttonStyle(HGSSButtonStyle(selected: index == answer))
                                .onHover { if $0 { answer = index } }
                        }
                    }
                    .frame(width: 112)
                }
            }
            .padding(12)
        }
        .frame(width: 512, height: 384)
        .clipped()
        .environment(\.colorScheme, .light)
        .gameKeyboard(priority: 30) { key in
            switch (key, step) {
            case (.left, .appearance): appearance = .male
            case (.right, .appearance): appearance = .female
            case (.up, _), (.down, _): if step != .appearance { answer = 1 - answer }
            case (.confirm, _): confirm()
            case (.cancel, _), (.back, _): back()
            default: return false
            }
            return true
        }
    }

    private func picture(_ option: TrainerProfile.Appearance) -> some View {
        Button {
            guard step == .appearance else { return }
            appearance = option; confirm()
        } label: {
            HGSSTrainerCardArt(name: option == .male ? "intro-male" : "intro-female")
                .frame(width: 128, height: 256)
                .opacity(step == .appearance && option != appearance ? 0.55 : 1)
                .padding(.horizontal, 8)
                .overlay { if step == .appearance, option == appearance { HGSSFrame(radius: 6).stroke(Color.white, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .onHover { if $0, step == .appearance { appearance = option } }
        .accessibilityLabel(option == .male ? L10n.t("남자") : L10n.t("여자"))
        .accessibilityAddTraits(option == appearance ? .isSelected : [])
    }

    private func confirm() {
        switch step {
        case .appearance: answer = 0; step = .confirmAppearance
        case .confirmAppearance: step = answer == 0 ? .name : .appearance; answer = 0
        case .confirmName:
            if answer == 1 { failed = false; step = .name } else if !onCommit(name, appearance) { failed = true }
        case .name: break
        }
    }

    private func back() {
        switch step {
        case .appearance: onCancel()
        case .confirmAppearance: step = .appearance
        case .confirmName: failed = false; step = .name
        case .name: break
        }
    }
}

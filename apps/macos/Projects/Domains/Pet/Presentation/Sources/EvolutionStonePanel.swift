import AppKit
import PetDomain
import SwiftUI

struct EvolutionStonePanel: View {
    struct Choice: Identifiable {
        let pokemon: GamePokemon
        let target: KantoSpecies
        var id: UUID { pokemon.id }
    }

    let item: InventoryItem
    let choices: [Choice]
    let sprite: (String) -> NSImage?
    let onBack: (UUID?) -> Void
    let onUse: (UUID, Int) -> GamePokemon?

    @State private var selectedID: UUID?
    @State private var confirmation: Choice?
    @State private var confirmsUse = false
    /// ↓ past the last row focuses RETURN, like the HGSS party's CANCEL.
    @State private var returnSelected = false
    @State private var result: GamePokemon?
    @State private var saveFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selected: Choice? { choices.first { $0.id == selectedID } ?? choices.first }

    var body: some View {
        VStack(alignment: .leading, spacing: HGSS.Metrics.gap) {
            HStack {
                HGSSResourceSprite(name: item.hgssSpriteName, size: HGSS.Metrics.itemIcon)
                Text(item.displayName).font(.title2.bold())
                Spacer()
            }
            Divider()
            if let result, let confirmation {
                Self.resultSummary(before: confirmation.pokemon, after: result, sprite: sprite)
                Spacer(minLength: 0)
                Button(L10n.t("확인")) { goBack() }
            } else if let confirmation {
                Text(L10n.t("이 포켓몬에게 돌을 사용할까요?")).font(.headline)
                Self.forms(from: confirmation.pokemon.name, to: confirmation.target.name, sprite: sprite)
                Spacer(minLength: 0)
                HStack {
                    Button(L10n.t("돌아가기")) { goBack() }
                        .tint(confirmsUse ? nil : .accentColor)
                    Spacer()
                    Button(L10n.t("진화시키기")) { evolve(confirmation) }
                        .buttonStyle(.borderedProminent)
                        .opacity(confirmsUse ? 1 : 0.75)
                }
            } else {
                Text(choices.isEmpty ? L10n.t("이 돌로 진화할 수 있는 포켓몬이 없어요.") :
                    L10n.t("돌을 사용할 포켓몬을 골라 주세요.")).font(.headline)
                if saveFailed { Text(L10n.t("진화를 저장하지 못했어요. 돌은 가방에 남아 있어요.")).foregroundStyle(.red) }
                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: HGSS.Metrics.gap),
                    GridItem(.flexible(), spacing: HGSS.Metrics.gap),
                ], spacing: HGSS.Metrics.gap) {
                    ForEach(choices) { choice in
                        Button {
                            showConfirmation(choice)
                        } label: {
                            HStack {
                                    Self.speciesIcon(sprite(choice.pokemon.name))
                                Text(PokemonDisplayName.name(of: choice.pokemon)).lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.right").accessibilityHidden(true)
                                Text(PokemonDisplayName.name(for: choice.target.name))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                        .background(!returnSelected && selected?.id == choice.id ? Color.accentColor.opacity(0.2) : .clear,
                                    in: RoundedRectangle(cornerRadius: HGSS.Radius.panel))
                        .accessibilityAddTraits(selected?.id == choice.id ? .isSelected : [])
                    }
                }
                Spacer(minLength: 0)
                Button(L10n.t("돌아가기")) { goBack() }
                    .background(returnSelected || choices.isEmpty ? Color.accentColor.opacity(0.2) : .clear,
                                in: RoundedRectangle(cornerRadius: HGSS.Radius.panel))
                    .accessibilityAddTraits(returnSelected || choices.isEmpty ? .isSelected : [])
            }
        }
        .padding(HGSS.Metrics.menuSpacing)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .gameKeyboard(priority: 40, handle: handleKey)
    }

    static func resultSummary(before: GamePokemon, after: GamePokemon, sprite: (String) -> NSImage?) -> some View {
        VStack(alignment: .leading, spacing: HGSS.Metrics.gap) {
            Text(L10n.t("진화 완료")).font(.headline)
            forms(from: before.name, to: after.name, sprite: sprite)
            statResults(before: before, after: after)
            if let ability = after.ability {
                Text(L10n.t("진화 후 특성은 {ability}예요.", ["ability": ability.summary]))
            }
        }
    }

    private static func forms(from: String, to: String, sprite: (String) -> NSImage?) -> some View {
        HStack {
            form(from, sprite: sprite)
            Image(systemName: "arrow.right").accessibilityHidden(true)
            form(to, sprite: sprite)
        }
        .frame(maxWidth: .infinity)
    }

    private static func form(_ name: String, sprite: (String) -> NSImage?) -> some View {
        VStack {
            speciesIcon(sprite(name))
            Text(PokemonDisplayName.name(for: name)).font(.headline)
        }
        .frame(maxWidth: .infinity)
    }

    private static func speciesIcon(_ image: NSImage?) -> some View {
        let size = HGSS.ds(20)
        return Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                    .offset(HGSSPCStorageView.centring(image, size: size))
            } else {
                Image(systemName: "questionmark.circle")
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static func statResults(before: GamePokemon, after: GamePokemon) -> some View {
        let labels = ["HP", L10n.t("공격"), L10n.t("방어"), L10n.t("특수공격"), L10n.t("특수방어"), L10n.t("스피드")]
        let stats = Array(zip(before.serverStats?.values ?? [], after.serverStats?.values ?? []).prefix(labels.count))
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: HGSS.Metrics.gap), count: 3),
                         spacing: HGSS.Metrics.gap) {
            ForEach(stats.indices, id: \.self) { index in
                VStack {
                    Text(labels[index]).font(HGSS.font(HGSS.ds(9))).lineLimit(1)
                    Text("\(stats[index].0) → \(stats[index].1)").font(HGSS.font(HGSS.ds(9))).monospacedDigit().lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func showConfirmation(_ choice: Choice) {
        saveFailed = false
        selectedID = choice.id
        confirmation = choice
        confirmsUse = false
    }

    private func evolve(_ choice: Choice) {
        guard result == nil else { return }
        guard let evolved = onUse(choice.id, choice.target.dexNumber) else {
            saveFailed = true
            confirmation = nil
            return
        }
        withAnimation(reduceMotion ? nil : .easeInOut) { result = evolved }
    }

    private func goBack() {
        if let result { onBack(result.id) }
        else if confirmation != nil { confirmation = nil }
        else { onBack(nil) }
    }

    private func handleKey(_ key: GameKey) -> Bool {
        switch key {
        case .cancel, .back: goBack()
        case .confirm:
            if result != nil { goBack() }
            else if let confirmation {
                if confirmsUse { evolve(confirmation) } else { goBack() }
            } else if returnSelected || choices.isEmpty { goBack() }
            else if let selected { showConfirmation(selected) }
        case .left, .up, .right, .down:
            if confirmation != nil && result == nil {
                confirmsUse = key == .right || key == .down
            } else if result == nil, returnSelected {
                if key == .up { returnSelected = false }
            } else if result == nil, let selected, let index = choices.firstIndex(where: { $0.id == selected.id }) {
                let columnCount = 2
                let offset = switch key {
                case .up: -columnCount
                case .down: columnCount
                case .left: -1
                default: 1
                }
                if choices.indices.contains(index + offset) { selectedID = choices[index + offset].id }
                else if key == .down { returnSelected = true }
            }
        default: return false
        }
        return true
    }
}

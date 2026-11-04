import AppKit
import PetDomain
import SwiftUI

struct PartyPokemonSummaryView: View {
    let pokemon: GamePokemon
    let sprite: NSImage?
    let isActive: Bool
    let onBack: () -> Void
    let onHeal: () -> Void
    let onChooseActive: () -> Void
    let canChooseActive: Bool
    @State private var page = SummaryPage.condition

    private enum SummaryPage: String, CaseIterable {
        case condition = "상태"
        case stats = "능력치"
        case moves = "기술"
    }

    var body: some View {
        VStack(spacing: 4) {
            HGSSChoiceTabs(values: SummaryPage.allCases, selection: $page, title: { $0.rawValue })
            HStack(alignment: .top, spacing: 6) {
              VStack(alignment: .leading, spacing: 0) {
                Text(page.rawValue).font(HGSS.font(18)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                summaryTable
              }
              .frame(maxWidth: .infinity)
              .background(HGSS.coral)
              .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
              VStack(spacing: 6) {
                HStack(spacing: 4) {
                    HGSSBallMark()
                    Text(pokemon.name).font(HGSS.font(18)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(HGSS.slate)
                Text("Lv.\(pokemon.progression.profile.level)").font(HGSS.font(18))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let sprite {
                    Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit()
                        .frame(width: 102, height: 102).accessibilityHidden(true)
                }
                Text(pokemon.hp == 0 ? "기절" : pokemon.status?.displayName ?? "정상")
                    .font(HGSS.font(16))
                Text(isActive ? "대표 펫" : "파티 포켓몬").font(HGSS.font(14))
                    .padding(4).background(HGSS.slate.opacity(0.35))
              }
              .frame(width: 174)
              .foregroundStyle(HGSS.ink)
            }
            HStack {
                Button("파티로") { onBack() }
                Spacer()
                Button("회복 도구") { onHeal() }
                Button(isActive ? "현재 대표 펫" : "대표 펫으로 변경") { onChooseActive() }
                    .disabled(isActive || !canChooseActive)
            }
        }
        .padding(6)
        .background(HGSS.paper)
        .font(HGSS.font(16))
        .buttonStyle(HGSSButtonStyle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(pokemon.name) 상태")
    }

    private var summaryTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch page {
            case .condition:
                tableRow("성격", pokemon.serverStats?.nature ?? "기록 없음")
                tableRow("경험치", String(pokemon.progression.profile.experience))
                tableRow("상태", pokemon.hp == 0 ? "기절" : pokemon.status?.displayName ?? "정상")
                tableRow("HP", "\(pokemon.hp)/\(pokemon.maxHP)")
                HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP).padding(6)
            case .stats:
                ForEach(Array(["HP", "공격", "방어", "특수공격", "특수방어", "스피드"].enumerated()), id: \.offset) { index, title in
                    tableRow(title, statDescription(at: index))
                }
            case .moves:
                ForEach(pokemon.moves.indices, id: \.self) { slot in
                    let move = pokemon.moves[slot]
                    tableRow(move.name, "\(move.pp)/\(move.maxPP)")
                }
            }
            Text(page == .stats ? "능력치 / 개체값" : page == .moves ? "기술 이름 / 남은 PP" : "포켓몬의 현재 상태입니다.")
                .font(HGSS.font(12)).foregroundStyle(HGSS.ink)
                .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white)
        }
        .padding(4)
    }

    private func tableRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 0) {
            Text(title).foregroundStyle(.white)
                .padding(.leading, 6).frame(width: 106, height: 28, alignment: .leading)
                .background(HGSS.slate)
            Text(value).foregroundStyle(HGSS.ink).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .trailing).padding(.trailing, 6)
                .background(HGSS.paper)
        }
        .font(HGSS.font(16))
        .overlay(alignment: .bottom) { Rectangle().fill(.white).frame(height: 2) }
    }


    private func statDescription(at index: Int) -> String {
        guard let stats = pokemon.serverStats, stats.values.indices.contains(index), stats.ivs.indices.contains(index) else {
            return index == 0 ? "\(pokemon.maxHP) / —" : "— / —"
        }
        return "\(stats.values[index]) / \(stats.ivs[index])"
    }
}

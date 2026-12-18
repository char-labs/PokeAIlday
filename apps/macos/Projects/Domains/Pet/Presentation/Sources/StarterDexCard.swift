import PetDomain
import SwiftUI

/// Pokédex facts for the six starters: height and weight from PokeAPI `pokemon.csv`, the entry from
/// `pokemon_species_flavor_text.csv` (Pokémon X, version 23, Korean 3 / English 9), revision
/// e5b79b2e15d7c50735a945936afd4cd1cfd94eae (the same pinned data as the move and nature names).
struct StarterDexEntry: Equatable {
    let heightDecimetres: Int
    let weightHectograms: Int
    let entry: String

    static func entry(for species: String) -> StarterDexEntry? {
        switch species {
        case "Bulbasaur": .init(heightDecimetres: 7, weightHectograms: 69,
            entry: L10n.t("태어났을 때부터 등에 이상한 씨앗이 심어져 있으며 몸과 함께 자란다고 한다."))
        case "Charmander": .init(heightDecimetres: 6, weightHectograms: 85,
            entry: L10n.t("꼬리의 불꽃은 파이리의 생명력의 상징이다. 건강할 때 왕성하게 불타오른다."))
        case "Squirtle": .init(heightDecimetres: 5, weightHectograms: 90,
            entry: L10n.t("등껍질에 숨어 몸을 보호한다. 상대의 빈틈을 놓치지 않고 물을 뿜어내어 반격한다."))
        case "Chikorita": .init(heightDecimetres: 9, weightHectograms: 64,
            entry: L10n.t("머리의 잎사귀에서 살짝 달콤한 향기가 감돈다. 얌전하며 햇볕을 쬐는 것을 매우 좋아한다."))
        case "Cyndaquil": .init(heightDecimetres: 5, weightHectograms: 79,
            entry: L10n.t("겁이 많아서 늘 몸을 웅크리고 있다. 습격당하면 등의 불꽃을 타오르게 해서 몸을 보호한다."))
        case "Totodile": .init(heightDecimetres: 6, weightHectograms: 95,
            entry: L10n.t("작아도 성격은 아주 거칠다. 눈앞에서 움직이는 것이 있으면 무조건 물어버린다."))
        default: nil
        }
    }

    var size: String {
        String(format: "%.1fm · %.1fkg", Double(heightDecimetres) / 10, Double(weightHectograms) / 10)
    }
}

/// Top-right card inside the case (concept 3/4): number, name, category, type, size and the two-line entry.
struct StarterDexCard: View {
    let candidate: StarterSelectionState.Candidate

    static let width = HGSS.ds(176)
    static let entryFont = HGSS.font(12)
    static let entryLine = HGSS.ds(8)

    var body: some View {
        let dex = StarterDexEntry.entry(for: candidate.species)
        VStack(alignment: .leading, spacing: HGSS.ds(2)) {
            HStack(spacing: HGSS.Metrics.gap) {
                Text(String(format: "No.%03d", candidate.dex))
                    .font(HGSS.text(.secondary)).foregroundStyle(.white)
                    .padding(.horizontal, HGSS.ds(3))
                    .background(HGSS.StarterCase.dexChip, in: HGSSFrame(radius: HGSS.Radius.control))
                Text(candidate.name).font(HGSS.text(.body)).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            }
            Text(candidate.classification).font(HGSS.text(.secondary)).lineLimit(1).fixedSize()
            HStack(spacing: HGSS.Metrics.gap) {
                ForEach(candidate.types, id: \.self) { type in
                    Text(PokemonTypeName.name(for: type) ?? type)
                        .font(HGSS.text(.secondary)).foregroundStyle(.white).lineLimit(1).fixedSize()
                        .padding(.horizontal, HGSS.ds(3))
                        .background(HGSS.typeColor(type), in: HGSSFrame(radius: HGSS.Radius.control))
                }
                Spacer(minLength: 0)
                if let dex { Text(dex.size).font(HGSS.text(.secondary)).lineLimit(1).fixedSize() }
            }
            if let dex {
                Rectangle().fill(HGSS.slate).frame(height: HGSS.ds(0.5))
                Text(dex.entry).font(Self.entryFont).lineSpacing(HGSS.ds(1))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(HGSS.ink)
        .padding(.horizontal, HGSS.Metrics.gap)
        .padding(.vertical, HGSS.ds(3))
        .frame(width: Self.width, alignment: .leading)
        .background(Color.white.opacity(0.96), in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).strokeBorder(HGSS.badgeCase, lineWidth: 2) }
        .accessibilityElement(children: .combine)
    }
}

/// Top-left region label: both regions, the open one highlighted.
struct StarterRegionLabel: View {
    let regions: [StarterRegion]
    let current: StarterRegion

    static func title(_ region: StarterRegion) -> String { region == .kanto ? L10n.t("관동") : L10n.t("성도") }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(regions, id: \.self) { region in
                Text(Self.title(region)).font(HGSS.text(.secondary)).lineLimit(1).fixedSize()
                    .foregroundStyle(region == current ? Color.white : HGSS.ink)
                    .padding(.horizontal, HGSS.Metrics.gap)
                    .padding(.vertical, HGSS.ds(1))
                    .background(region == current ? HGSS.badgeCase : Color.clear, in: HGSSFrame(radius: HGSS.Radius.control))
            }
        }
        .padding(HGSS.ds(1))
        .background(Color.white, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).strokeBorder(HGSS.badgeCase, lineWidth: 2) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.title(current))
    }
}

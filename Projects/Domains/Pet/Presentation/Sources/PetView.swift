import PetDomain
import SwiftUI

@MainActor
public protocol TokenUsageViewState: ObservableObject {
    var snapshot: TokenUsageSnapshot { get }
    var petProfile: PetProfile { get }
    var pendingEvolution: PendingEvolution? { get }

    func acceptPendingEvolution()
    func cancelPendingEvolution()
}

public struct PetView<UsageStore: TokenUsageViewState>: View {
    @ObservedObject private var tokenUsageStore: UsageStore
    private let movePet: (CGSize) -> Void
    @State private var dragTracker = PetDragTracker()

    public init(tokenUsageStore: UsageStore, movePet: @escaping (CGSize) -> Void = { _ in }) {
        _tokenUsageStore = ObservedObject(wrappedValue: tokenUsageStore)
        self.movePet = movePet
    }

    public var body: some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.yellow)
                .overlay {
                    Text("P")
                        .font(.system(size: 32, weight: .black, design: .monospaced))
                        .foregroundStyle(.black)
                }
                .frame(width: 72, height: 72)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            movePet(dragTracker.delta(for: value.translation))
                        }
                        .onEnded { _ in
                            dragTracker.reset()
                        }
                )

            Text("\(tokenUsageStore.petProfile.speciesName) Lv.\(tokenUsageStore.petProfile.level)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)

            Text("Claude \(tokenUsageStore.snapshot.claudeTokens) · Codex \(tokenUsageStore.snapshot.codexTokens)")
                .font(.system(size: 8, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.8))

            if let evolution = tokenUsageStore.pendingEvolution {
                VStack(spacing: 4) {
                    Text("Evolve to \(evolution.targetSpeciesName)?")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)

                    HStack(spacing: 8) {
                        Button("Evolve") {
                            tokenUsageStore.acceptPendingEvolution()
                        }
                        Button("Not now") {
                            tokenUsageStore.cancelPendingEvolution()
                        }
                    }
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                }
            }
        }
        .padding(8)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 10))
    }
}

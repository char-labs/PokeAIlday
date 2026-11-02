import AppKit
import PetDomain
import SwiftUI

@MainActor
public protocol TokenUsageViewState: ObservableObject {
    var game: TrainerGame { get }
    func chooseStarter(_ species: String)
    func chooseActive(_ id: UUID)
    func startBattle()
    func runAway()
    func useMove(at slot: Int)
    func resolveVictory(capture: Bool)
    func buyBall()
    func buyPotion()
    func buyEther()
    func usePotion()
    func useEther()
    func freeRest()
    func acceptPendingEvolution()
    func cancelPendingEvolution()
}

public struct SpriteDisplayMetrics {
    public let size: CGSize
    public let opaquePixels: Int

    public init(size: CGSize, opaquePixels: Int) {
        self.size = size
        self.opaquePixels = opaquePixels
    }
}

public struct PetView<UsageStore: TokenUsageViewState>: View {
    @ObservedObject private var store: UsageStore
    private let movePet: (CGSize) -> Void
    private let sprite: (String) -> NSImage?
    private let spriteMetrics: (String) -> SpriteDisplayMetrics?
    @State private var dragTracker = PetDragTracker()
    @State private var showsStatus = false
    @State private var showsCollection = false
    @State private var evolutionTask: Task<Void, Never>?
    @State private var evolutionKeyMonitor: Any?
    @State private var isEvolving = false
    @State private var showsEvolvedSprite = false
    @State private var usesWhiteSilhouette = false
    @State private var flashesWhite = false
    @State private var completedEvolutionName: String?
    @State private var completionBurst = false
    @State private var showsPetCompletionEffect = false

    public init(
        tokenUsageStore: UsageStore,
        movePet: @escaping (CGSize) -> Void = { _ in },
        sprite: @escaping (String) -> NSImage? = { _ in nil },
        spriteMetrics: @escaping (String) -> SpriteDisplayMetrics? = { _ in nil }
    ) {
        _store = ObservedObject(wrappedValue: tokenUsageStore)
        self.movePet = movePet
        self.sprite = sprite
        self.spriteMetrics = spriteMetrics
    }

    public var body: some View {
        Button {
            showsStatus.toggle()
        } label: {
            ZStack(alignment: .topTrailing) {
                if let pet = store.game.active {
                    if showsPetCompletionEffect {
                        Circle()
                            .fill(.white.opacity(0.85))
                            .frame(width: 102, height: 102)
                            .blur(radius: 10)
                        Circle()
                            .stroke(.white, lineWidth: 4)
                            .frame(width: 82, height: 82)
                            .scaleEffect(completionBurst ? 1.5 : 0.4)
                            .opacity(completionBurst ? 0 : 1)
                    }
                    spriteView(pet.name, size: 88, maxWidth: 112)
                    if showsPetCompletionEffect {
                        Image(systemName: "sparkles")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .mint, radius: 4)
                            .offset(x: 9, y: -13)
                    }
                } else {
                    Image(systemName: "questionmark.circle.fill")
                        .font(.system(size: 45))
                        .foregroundStyle(.yellow)
                        .frame(width: 88, height: 88)
                }
                if store.game.active?.progression.pendingEvolution != nil {
                    evolutionAlert
                        .offset(x: 3, y: -5)
                } else if store.game.pendingEncounter != nil {
                    encounterAlert
                        .offset(x: 4, y: -4)
                }
            }
            .frame(width: 112, height: 112)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("앱 종료") { NSApp.terminate(nil) }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 5)
                .onChanged { value in movePet(dragTracker.delta(for: value.translation)) }
                .onEnded { _ in dragTracker.reset() }
        )
        .popover(isPresented: $showsStatus, arrowEdge: .trailing) {
            statusContent
                .padding(12)
                .frame(width: 240)
        }
        .onAppear {
            if store.game.active == nil { showsStatus = true }
        }
        .onChange(of: store.game.active?.id) { _, id in
            if id != nil { showsStatus = false }
        }
        .onChange(of: showsStatus) { _, visible in
            if !visible && isEvolving { cancelEvolution() }
        }
    }

    private var evolutionAlert: some View {
        Text("오잉..?")
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .foregroundStyle(.black)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(.white, in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).stroke(.black, lineWidth: 2) }
            .shadow(color: .black.opacity(0.35), radius: 0, x: 2, y: 2)
            .accessibilityLabel("진화할 수 있습니다")
    }

    private var encounterAlert: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .fill(.white)
                .frame(width: 28, height: 27)
                .overlay {
                    RoundedRectangle(cornerRadius: 3).stroke(.black, lineWidth: 2)
                }
            Text("!")
                .font(.system(size: 21, weight: .black, design: .monospaced))
                .foregroundStyle(.red)
        }
        .overlay(alignment: .bottomLeading) {
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 9))
                .foregroundStyle(.white)
                .offset(x: 3, y: 7)
        }
        .accessibilityLabel("야생 포켓몬이 나타났습니다")
    }

    @ViewBuilder
    private func spriteView(_ name: String, size: CGFloat, maxWidth: CGFloat? = nil) -> some View {
        if let image = sprite(name) {
            let width = maxWidth ?? size
            let scale = maxWidth.map { maxWidth in
                EvolutionSpriteSizing.scale(for: name, canvas: CGSize(width: maxWidth, height: size)) {
                    spriteMetrics($0) ?? sprite($0).map { image in
                        SpriteDisplayMetrics(size: image.size, opaquePixels: Int(image.size.width * image.size.height))
                    }
                }
            } ?? 1
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: width, height: size)
                .scaleEffect(scale)
        } else {
            Text(String(name.prefix(1)))
                .font(.system(size: 36, weight: .black))
                .frame(width: maxWidth ?? size, height: size)
        }
    }

    private var statusContent: some View {
        VStack(spacing: 8) {
            if let pet = store.game.active {
                if let completedEvolutionName {
                    evolutionCompletionScene(completedEvolutionName)
                } else if isEvolving, let evolution = pet.progression.pendingEvolution {
                    evolutionScene(evolution)
                } else {
                Text("\(pet.name) · Lv.\(pet.progression.profile.level)")
                    .font(.headline)
                ProgressView(value: Double(pet.progression.profile.experience % 100), total: 100)
                Text("XP \(pet.progression.profile.experience % 100)/100 · HP \(pet.hp)/\(pet.maxHP)")
                    .font(.caption)
                Text("¥\(store.game.money) · 볼 \(store.game.balls)")
                    .font(.caption)
                if pet.progression.pendingEvolution != nil {
                    Text("오잉..? \(pet.name)의 상태가...!")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                    HStack {
                        Button("진화 시작") { startEvolution() }
                        Button("취소") { store.cancelPendingEvolution() }
                    }
                }
                if let encounter = store.game.pendingEncounter {
                    HStack {
                        spriteView(encounter.pokemon.name, size: 52)
                        Text("야생 \(encounter.pokemon.name) 등장!")
                    }
                    HStack {
                        Button("배틀") { store.startBattle() }
                        Button("도망치다") { store.runAway() }
                    }
                }
                if let battle = store.game.battle {
                    spriteView(battle.wild.name, size: 60)
                    Text("\(battle.wild.name) HP \(battle.wild.hp)/\(battle.wild.maxHP)")
                    Text(battle.log).font(.caption)
                    if battle.wild.hp == 0 {
                        HStack {
                            Button("포획") { store.resolveVictory(capture: true) }
                                .disabled(store.game.balls == 0)
                            Button("보내기") { store.resolveVictory(capture: false) }
                        }
                    } else {
                        ForEach(pet.moves.indices, id: \.self) { slot in
                            Button("\(pet.moves[slot].name) · PP \(pet.moves[slot].pp)") {
                                store.useMove(at: slot)
                            }
                            .disabled(pet.moves[slot].pp == 0)
                        }
                    }
                }
                Button("보관함 · \(store.game.pokemon.count)마리") { showsCollection.toggle() }
                if showsCollection {
                    ForEach(store.game.pokemon) { pokemon in
                        Button("\(pokemon.name) Lv.\(pokemon.progression.profile.level)") {
                            store.chooseActive(pokemon.id)
                        }
                    }
                    Button("볼 구매 · ¥200") { store.buyBall() }.disabled(store.game.money < 200)
                    Button("포션 구매 · ¥300") { store.buyPotion() }.disabled(store.game.money < 300)
                    Button("에테르 구매 · ¥400") { store.buyEther() }.disabled(store.game.money < 400)
                    Button("포션 사용 (\(store.game.potions))") { store.usePotion() }
                    Button("에테르 사용 (\(store.game.ethers))") { store.useEther() }
                    Button("무료 휴식 · 20분") { store.freeRest() }
                }
                if !store.game.message.isEmpty { Text(store.game.message).font(.caption) }
                }
            } else {
                Text("스타팅 포켓몬을 선택하세요").font(.headline)
                HStack {
                    ForEach(["Bulbasaur", "Charmander", "Squirtle"], id: \.self) { name in
                        Button {
                            store.chooseStarter(name)
                        } label: {
                            VStack {
                                spriteView(name, size: 56)
                                Text(name).font(.system(size: 9))
                            }
                        }
                    }
                }
            }
            Button("앱 종료") { NSApp.terminate(nil) }
        }
    }

    private func evolutionScene(_ evolution: PendingEvolution) -> some View {
        VStack(spacing: 12) {
            Text("오잉..? \(evolution.sourceSpeciesName)의 상태가...!")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.black)
            ZStack {
                Color(red: 0.94, green: 0.98, blue: 0.94)
                if usesWhiteSilhouette {
                    RadialGradient(
                        colors: [.white.opacity(0.9), .white.opacity(0)],
                        center: .center,
                        startRadius: 12,
                        endRadius: 100
                    )
                    EvolutionSpiral()
                        .allowsHitTesting(false)
                    Color.white.mask {
                        spriteView(showsEvolvedSprite ? evolution.targetSpeciesName : evolution.sourceSpeciesName, size: 140, maxWidth: 180)
                    }
                } else {
                    spriteView(showsEvolvedSprite ? evolution.targetSpeciesName : evolution.sourceSpeciesName, size: 140, maxWidth: 180)
                }
                if flashesWhite { Color.white }
            }
            .frame(height: 155)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            Button("진화 취소  ⌘C") { cancelEvolution() }
                .keyboardShortcut("c", modifiers: .command)
        }
        .padding(10)
        .background(.white)
        .frame(width: 235)
        .accessibilityIdentifier("evolution-scene")
    }

    private func evolutionCompletionScene(_ name: String) -> some View {
        VStack(spacing: 12) {
            Text("축하합니다!")
                .font(.system(size: 14, weight: .black, design: .monospaced))
                .foregroundStyle(.black)
            ZStack {
                RadialGradient(
                    colors: [.white, Color(red: 0.78, green: 0.95, blue: 0.83)],
                    center: .center,
                    startRadius: 12,
                    endRadius: 120
                )
                completionRing(delay: 0)
                completionRing(delay: 0.18)
                spriteView(name, size: 140, maxWidth: 180)
                ForEach(0..<4) { index in
                    Text("✦")
                        .font(.system(size: 20, weight: .black, design: .monospaced))
                        .foregroundStyle(.white)
                        .offset(
                            x: index.isMultiple(of: 2) ? -78 : 78,
                            y: index < 2 ? -56 : 56
                        )
                        .opacity(completionBurst ? 1 : 0)
                }
            }
            .frame(height: 155)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            Text("\(name)으로 진화했습니다!")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.black)
            Button("확인") {
                completedEvolutionName = nil
                showsPetCompletionEffect = false
                showsStatus = false
            }
        }
        .padding(10)
        .background(.white)
        .frame(width: 235)
        .accessibilityIdentifier("evolution-complete")
    }

    private func completionRing(delay: Double) -> some View {
        Circle()
            .stroke(.white.opacity(0.85), lineWidth: 5)
            .frame(width: 70, height: 70)
            .scaleEffect(completionBurst ? 2.8 : 0.25)
            .opacity(completionBurst ? 0 : 1)
            .animation(.easeOut(duration: 1.0).delay(delay), value: completionBurst)
    }

    private func startEvolution() {
        guard !isEvolving,
              let targetName = store.game.active?.progression.pendingEvolution?.targetSpeciesName else { return }
        isEvolving = true
        completedEvolutionName = nil
        evolutionKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.contains(.command),
                  event.charactersIgnoringModifiers?.lowercased() == "c" else { return event }
            Task { @MainActor in cancelEvolution() }
            return nil
        }
        showsEvolvedSprite = false
        usesWhiteSilhouette = false
        flashesWhite = false
        evolutionTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.0))
            guard !Task.isCancelled else { return }
            usesWhiteSilhouette = true
            for step in 0..<14 {
                guard !Task.isCancelled else { return }
                showsEvolvedSprite = step.isMultiple(of: 2) == false
                try? await Task.sleep(for: .milliseconds(max(85, 240 - step * 11)))
            }
            guard !Task.isCancelled else { return }
            showsEvolvedSprite = true
            flashesWhite = true
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            usesWhiteSilhouette = false
            flashesWhite = false
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            store.acceptPendingEvolution()
            removeEvolutionKeyMonitor()
            isEvolving = false
            if store.game.active?.name == targetName {
                completedEvolutionName = targetName
                completionBurst = false
                showsPetCompletionEffect = true
                try? await Task.sleep(for: .milliseconds(50))
                withAnimation(.easeOut(duration: 1.0)) { completionBurst = true }
            }
            evolutionTask = nil
        }
    }

    private func cancelEvolution() {
        guard isEvolving else { return }
        evolutionTask?.cancel()
        evolutionTask = nil
        removeEvolutionKeyMonitor()
        isEvolving = false
        showsEvolvedSprite = false
        usesWhiteSilhouette = false
        flashesWhite = false
        store.cancelPendingEvolution()
    }

    private func removeEvolutionKeyMonitor() {
        if let evolutionKeyMonitor { NSEvent.removeMonitor(evolutionKeyMonitor) }
        evolutionKeyMonitor = nil
    }
}

enum EvolutionSpriteSizing {
    static func scale(
        for speciesName: String,
        canvas: CGSize,
        metrics: (String) -> SpriteDisplayMetrics?
    ) -> CGFloat {
        guard let species = KantoSpecies.species(named: speciesName),
              let evolution = species.evolution,
              let evolved = KantoSpecies.species(dexNumber: evolution.targetDexNumber),
              let source = metrics(speciesName),
              let target = metrics(evolved.name),
              let sourceAreas = fittedAreas(source, in: canvas),
              let targetAreas = fittedAreas(target, in: canvas) else { return 1 }

        let evolvedScale = scale(for: evolved.name, canvas: canvas, metrics: metrics)
        let targetFactor = evolvedScale * evolvedScale / 1.10
        return min(
            1,
            sqrt(targetAreas.frame * targetFactor / sourceAreas.frame),
            sqrt(targetAreas.opaque * targetFactor / sourceAreas.opaque)
        )
    }

    private static func fittedAreas(_ metrics: SpriteDisplayMetrics, in canvas: CGSize) -> (frame: CGFloat, opaque: CGFloat)? {
        let size = metrics.size
        guard size.width > 0, size.height > 0, metrics.opaquePixels > 0 else { return nil }
        let fit = min(canvas.width / size.width, canvas.height / size.height)
        return (size.width * size.height * fit * fit, CGFloat(metrics.opaquePixels) * fit * fit)
    }
}

private struct EvolutionSpiral: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let rotation = timeline.date.timeIntervalSinceReferenceDate * 4.5

                for arm in 0..<3 {
                    var spiral = Path()
                    for step in 0...32 {
                        let angle = rotation + Double(arm) * .pi * 2 / 3 + Double(step) * 0.15
                        let radius = 13 + Double(step) * 2.1
                        let point = CGPoint(
                            x: center.x + cos(angle) * radius,
                            y: center.y + sin(angle) * radius * 0.64
                        )
                        if step == 0 {
                            spiral.move(to: point)
                        } else {
                            spiral.addLine(to: point)
                        }
                    }
                    context.stroke(spiral, with: .color(.mint.opacity(0.16)), style: StrokeStyle(lineWidth: 18, lineCap: .round))
                    context.stroke(spiral, with: .color(.white.opacity(0.64)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                }
            }
        }
        .blur(radius: 2.5)
    }
}

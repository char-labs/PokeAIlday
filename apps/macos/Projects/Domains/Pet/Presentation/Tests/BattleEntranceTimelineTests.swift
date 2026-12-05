import Foundation
import PetDomain
import Testing
@testable import PetPresentation

/// docs/specs/2026-11-23-hgss-battle-intro-trainer-send-out.md: HGSS subscript_0000 with 30 Hz frames as two ticks.
@MainActor
struct BattleEntranceTimelineTests {
    private let player = GamePokemon(species: "Cyndaquil")
    private let foe = GamePokemon(species: "Rattata")
    private func timeline(_ player: GamePokemon? = nil, appearance: TrainerProfile.Appearance = .male,
                          gym: BattleEntranceTimeline.Gym? = nil, reduced: Bool = false) -> BattleEntranceTimeline {
        BattleEntranceTimeline(player: player ?? self.player, opponent: foe, reducedMotion: reduced,
            appearance: appearance, gym: gym, entryCatalog: nil)
    }
    private var throwStart: Int { BattleEntranceTimeline.arrival + BattleEntranceTimeline.opponentHUDStart + BattleEntranceTimeline.hudDuration
        + BattleEntranceTimeline.announcementHold + BattleEntranceTimeline.goLead }

    /// HGSS ov12_0225B494 / ov12_0225CE78: 28 frames, then the platforms slide 8 px a frame with the Pokémon and the
    /// trainer on them, at 1.1× pace; the wild Pokémon stays half dark until it arrives, then brightens (user request 2026-12-03).
    @Test func wildPokemonAndTrainerSlideInOnTheirPlatforms() {
        let entrance = timeline()
        let arrival = BattleEntranceTimeline.arrival
        // The original 28-frame wait is cut (user request 2026-12-05: the start felt slow); the 34-frame slide runs
        // at 1.1× in 62 ticks instead of 68.
        #expect(arrival == 62)
        for (tick, opponent, player) in [(0, -80, 336), (1, -80, 336), (2, -72, 328), (61, 184, 72)] as [(Int, CGFloat, CGFloat)] {
            let frame = entrance.frame(at: tick)
            #expect(frame.introPlatforms?.opponent == opponent && frame.introPlatforms?.player == player, "\(tick)")
            // The wild Pokémon sits on its platform (2 pt per DS px) and the trainer on theirs.
            #expect(frame.opponentX == (opponent - 192) * 2 && frame.playerTrainer?.x == player && frame.playerTrainer?.cell == 0)
            #expect(frame.opponentDarkness == 0.5 && frame.opponentEntryTick == nil && frame.message == " ")
            #expect(frame.opponentHUDX == -256)
        }
        let arrived = entrance.frame(at: arrival)
        #expect(arrived.introPlatforms == nil && arrived.opponentX == 0 && arrived.playerTrainer?.x == 64)
        #expect(arrived.opponentDarkness == 0.5 && entrance.frame(at: arrival + 2).opponentDarkness == 7.0 / 16)
        #expect(entrance.frame(at: arrival + 16).opponentDarkness == 0)
        #expect(arrived.opponentEntryTick == 0 && entrance.frame(at: arrival + 10).opponentEntryTick == 10)
        #expect(arrived.playerOpacity == 0 && arrived.playerHUDX == 256)
    }

    @Test func messagesFollowTheHUDAndGo() throws {
        let entrance = timeline()
        let hudStart = BattleEntranceTimeline.arrival + BattleEntranceTimeline.opponentHUDStart
        let announced = hudStart + BattleEntranceTimeline.hudDuration
        #expect(entrance.frame(at: announced - 1).message == " ")
        #expect(entrance.frame(at: hudStart).opponentHUDX == -256)
        try L10n.with(.korean) {
            #expect(entrance.frame(at: announced).message == PokemonDisplayName.wildAnnouncement(for: foe))
            #expect(entrance.frame(at: announced).opponentHUDX == 0)
            let go = entrance.frame(at: throwStart - BattleEntranceTimeline.goLead)
            #expect(go.message == "가랏! \(PokemonDisplayName.name(of: player))!")
            #expect(go.playerTrainer?.x == 64 && go.pokemonTransition == nil)
        }
    }

    @Test func wildConfirmOnlyShortensTheVisibleAnnouncement() {
        let automatic = timeline()
        for reduced in [false, true] {
            let normal = reduced ? timeline(reduced: true) : automatic
            let first = reduced ? 0 : BattleEntranceTimeline.arrival + 34
            for tick in [first - 1, first, first + 28, first + 59, first + 60] {
                var entrance = normal
                let eligible = (first..<first + 60).contains(tick)
                #expect(entrance.canConfirmAnnouncement(at: tick) == eligible)
                entrance.confirmAnnouncement(at: tick)
                let saved = eligible ? first + 60 - tick : 0
                #expect(entrance.totalFrames == normal.totalFrames - saved)
                let go = first + 60 - saved
                #expect(entrance.frame(at: go).message == normal.frame(at: first + 60).message)
                #expect(entrance.frame(at: go).opponentEntryTick == normal.frame(at: go).opponentEntryTick)
                #expect(!entrance.canConfirmAnnouncement(at: go))
            }
        }
    }

    @Test func gymConfirmPreservesLeaderAndGaugeAnimationsAndEnemySendOut() {
        var longIntro = gym
        longIntro.intro = .init(frames: [.init(cell: 0, duration: 230, x: 0, y: 0)])
        for fixture in [gym, longIntro] {
            for reduced in [false, true] {
                let normal = timeline(gym: fixture, reduced: reduced)
                let challenge = reduced ? 0 : gymChallenge
                let ready = reduced ? 0 : max(challenge + HGSSPartyGauge.settled(isPlayer: false) * 2,
                                               BattleEntranceTimeline.arrival + HGSSGymLeaderArtwork.duration(fixture.intro!))
                var entrance = normal
                entrance.confirmAnnouncement(at: challenge - 1)
                #expect(entrance.totalFrames == normal.totalFrames)
                entrance.confirmAnnouncement(at: challenge)
                #expect(entrance.totalFrames == normal.totalFrames - 60)
                #expect(!entrance.canConfirmAnnouncement(at: challenge))
                if ready > challenge {
                    #expect(entrance.frame(at: ready - 1).message == normal.frame(at: challenge).message)
                }
                #expect(entrance.frame(at: ready).message == normal.frame(at: ready + 60).message)
                #expect(entrance.frame(at: ready + 2).opponentOpacity == normal.frame(at: ready + 62).opponentOpacity)
            }
        }
    }

    @Test func trainerThrowsWhileLeavingAtFivePixelsAFrame() {
        let entrance = timeline()
        let cells = [0: 0, 8: 1, 24: 2, 30: 3, 32: 4, 40: 7]
        for (offset, cell) in cells {
            let pose = entrance.frame(at: throwStart + offset).playerTrainer
            #expect(pose?.cell == cell)
            #expect(pose?.x == 64 - CGFloat(5 * (offset / 2)))
        }
        #expect(entrance.frame(at: throwStart + 42).playerTrainer == nil)
        #expect(timeline(appearance: .female).frame(at: 0).playerTrainer?.appearance == .female)
    }

    @Test func ballArcsHoldsAtTheTopAndWhitensBeforeOpening() throws {
        let entrance = timeline()
        let release = throwStart + BattleEntranceTimeline.releaseFrame * 2
        func ball(_ frame: Int) throws -> HGSSSwitchTimeline.Visual { try #require(entrance.frame(at: release + frame * 2).pokemonTransition) }
        // The ball stays in the hand through the wind-up and leaves when the arm is forward (cell 3).
        #expect(entrance.frame(at: release - 1).pokemonTransition?.ballOpacity == 0)
        #expect(entrance.frame(at: release).playerTrainer?.cell == 3)
        #expect(try ball(0).point == CGPoint(x: 20, y: 200) && ball(0).ballOpacity == 1)
        for held in 11...14 { #expect(try ball(held).point == ball(10).point) }
        #expect(try ball(15).point != ball(14).point)
        #expect(try ball(24).point == CGPoint(x: 128, y: 288))
        #expect(try ball(10).point.y < ball(0).point.y)
        #expect(try ball(19).ballWhite == 0 && ball(20).ballWhite == 2.0 / 16 && ball(26).ballWhite == 14.0 / 16)
        #expect(try ball(1).rotation == 45 && ball(21).rotation == 20 * 45 + 2 * 45)
        #expect(try ball(26).scale == 0 && entrance.frame(at: release + 52).playerOpacity == 0)
    }

    @Test func pokemonGrowsInTheBallColourThenTheHUDArrives() throws {
        let entrance = timeline()
        let appear = throwStart + BattleEntranceTimeline.appearFrame * 2
        let opened = try #require(entrance.frame(at: appear).pokemonTransition)
        #expect(opened.ballOpacity == 0 && opened.scale == 0 && entrance.frame(at: appear).playerOpacity == 0)
        let first = entrance.frame(at: appear + 2)
        #expect(first.playerOpacity == 1 && first.pokemonTransition?.scale == 1.0 / 8 && first.pokemonTransition?.tint == 1)
        #expect(first.pokemonTransition?.tintRGB555 == BattleEntranceTimeline.fadeColor(.pokeBall))
        #expect(entrance.frame(at: appear + 16).pokemonTransition?.scale == 1)
        #expect(entrance.frame(at: appear + 18).pokemonTransition?.tint == 1 && entrance.frame(at: appear + 18).playerEntryTick == 0)
        #expect(entrance.frame(at: appear + 17).playerEntryTick == nil)
        #expect(entrance.frame(at: appear + 50).pokemonTransition?.tint == 0)
        #expect(entrance.frame(at: throwStart + BattleEntranceTimeline.playerHUDDelay).playerHUDX == 256)
        let normalColour = appear + (9 + 16) * 2
        #expect(entrance.frame(at: normalColour - 1).pokemonTransition?.tint ?? 0 > 0)
        #expect(entrance.frame(at: normalColour).pokemonTransition?.tint == 0)
        #expect(entrance.frame(at: normalColour + 2).playerHUDX < 256)
        #expect(entrance.frame(at: entrance.totalFrames).playerHUDX == 0)
        var great = player; great.captureBall = .greatBall
        let tinted = timeline(great).frame(at: appear + 2).pokemonTransition
        #expect(tinted?.ball == .greatBall && tinted?.tintRGB555 == BattleEntranceTimeline.fadeColor(.greatBall))
    }

    @Test func faintedPlayerIsNeverSentOut() {
        var fainted = player; fainted.hp = 0
        let entrance = timeline(fainted)
        for tick in 0...entrance.totalFrames {
            let frame = entrance.frame(at: tick)
            #expect(frame.playerTrainer == nil && frame.pokemonTransition == nil && frame.playerOpacity == 0)
            #expect(!frame.message.contains("가랏"))
        }
    }

    /// The challenge comes 8 frames after the trainer arrives.
    private var gymChallenge: Int { BattleEntranceTimeline.arrival + BattleEntranceTimeline.gymChallengeFrame * 2 }

    /// HGSS ov12_0225CE28: trainers slide in on the platforms like wild Pokémon, at the same 1.1× pace, without the
    /// wild half-dark fade (user request 2026-12-05). Covers Gym Leaders and gauge trainers (no intro).
    @Test func trainersSlideInOnTheirPlatforms() throws {
        let trainer = try #require(LocalTrainerClass.with(gymID: "trainer-ace-trainer-f"))
        let gauge = BattleEntranceTimeline.Gym(gymId: trainer.gymID, leaderName: trainer.name, intro: nil,
            opponentBalls: HGSSPartyGauge.balls(for: [], count: 2), playerBalls: HGSSPartyGauge.balls(for: [player]))
        for fixture in [gym, gauge] {
            let entrance = timeline(gym: fixture)
            for (tick, opponent, player) in [(0, -80, 336), (1, -80, 336), (2, -72, 328), (61, 184, 72)] as [(Int, CGFloat, CGFloat)] {
                let frame = entrance.frame(at: tick)
                #expect(frame.introPlatforms?.opponent == opponent && frame.introPlatforms?.player == player, "\(tick)")
                #expect(frame.opponentTrainer?.x == opponent && frame.opponentTrainer?.y == 50 && frame.opponentTrainer?.cell == 0)
                #expect(frame.playerTrainer?.x == player && frame.playerTrainer?.cell == 0)
                #expect(frame.opponentOpacity == 0 && frame.opponentDarkness == 0 && frame.message == " " && frame.partyGauges.isEmpty)
            }
            // The challenge waits 8 frames after arrival instead of the original 34 (user request 2026-12-05).
            #expect(gymChallenge == 62 + 16)
            let arrived = entrance.frame(at: BattleEntranceTimeline.arrival)
            #expect(arrived.introPlatforms == nil && arrived.opponentTrainer?.x == 192 && arrived.playerTrainer?.x == 64)
            #expect(entrance.frame(at: gymChallenge - 1).message == " " && entrance.frame(at: gymChallenge).message != " ")
        }
        // Reduced motion keeps the trainer still from the first frame.
        #expect(timeline(gym: gauge, reduced: true).frame(at: 0).introPlatforms == nil)
        // Green, Red and nearby battles have no platform art for their building and snow backgrounds: no slide.
        for id in ["green", "red", "link-trainer-0"] {
            let still = timeline(gym: .init(gymId: id, leaderName: "N", intro: nil,
                opponentBalls: HGSSPartyGauge.balls(for: [], count: 2), playerBalls: HGSSPartyGauge.balls(for: [player])))
            #expect(still.frame(at: 0).introPlatforms == nil && still.frame(at: 0).opponentTrainer?.x == 192, "\(id)")
            #expect(still.frame(at: BattleEntranceTimeline.gymChallengeFrame * 2).message != " ")
        }
    }

    private var gym: BattleEntranceTimeline.Gym {
        .init(gymId: "boulder", leaderName: "웅",
              intro: .init(frames: [.init(cell: 0, duration: 4, x: 0, y: 0), .init(cell: 2, duration: 2, x: 0, y: 0), .init(cell: 1, duration: 2, x: 2, y: 0)]),
              opponentBalls: HGSSPartyGauge.balls(for: [], count: 2), playerBalls: HGSSPartyGauge.balls(for: [player]))
    }

    @Test func gymLeaderChallengesShowsGaugesThenSendsOutFromAnOpeningBall() throws {
        let entrance = timeline(gym: gym)
        let challenge = gymChallenge
        // The leader arrives with the platforms, then plays the intro.
        let arrival = BattleEntranceTimeline.arrival
        let start = entrance.frame(at: arrival)
        #expect(start.message == " " && start.opponentOpacity == 0 && start.opponentHUDX == -256 && start.partyGauges.isEmpty)
        #expect(start.opponentTrainer?.cell == 0 && start.opponentTrainer?.x == 192 && start.opponentTrainer?.y == 50)
        #expect(entrance.frame(at: arrival + 6).opponentTrainer?.cell == 1 && entrance.frame(at: arrival + 6).opponentTrainer?.x == 194)
        #expect(start.playerTrainer?.x == 64 && start.playerOpacity == 0)
        try L10n.with(.korean) {
            #expect(entrance.frame(at: challenge).message == "체육관 관장 웅이 승부를 걸어왔다!")
        }
        let gauges = entrance.frame(at: challenge).partyGauges
        #expect(gauges.count == 2 && gauges[0].arrowX == -78 && gauges[1].arrowX == 334)
        // Settled: theirs at 94 - 16 * slot, ours at 162 + 16 * slot; two healthy balls then empty slots.
        let sendOut = challenge + HGSSPartyGauge.settled(isPlayer: false) * 2 + BattleEntranceTimeline.announcementHold
        let settled = entrance.frame(at: sendOut - 1).partyGauges
        #expect(settled[0].arrowX == 32 && settled[0].balls.map(\.x) == [94, 78, 62, 46, 30, 14])
        #expect(settled[0].balls.map(\.cell) == [0, 0, 24, 24, 24, 24])
        #expect(settled[1].arrowX == 224 && settled[1].balls.map(\.x) == [162, 178, 194, 210, 226, 242])
        try L10n.with(.korean) {
            #expect(entrance.frame(at: sendOut).message.hasPrefix("체육관 관장 웅은\n") && entrance.frame(at: sendOut).message.hasSuffix("내보냈다!"))
        }
        // The leader leaves right at 5 px per frame; the ball sits at (192, 86), opens and whitens.
        #expect(entrance.frame(at: sendOut + 4).opponentTrainer?.x == 204) // 192 + 2 frames × 5 + the last intro offset 2
        #expect(entrance.frame(at: sendOut + 42).opponentTrainer == nil)
        #expect(entrance.frame(at: sendOut).pokemonTransition?.ballOpacity == 0)
        let ball = try #require(entrance.frame(at: sendOut + 2).pokemonTransition)
        #expect(!ball.isPlayer && ball.point == CGPoint(x: 384, y: 172) && ball.cell == 0 && ball.ballOpacity == 1)
        #expect(entrance.frame(at: sendOut + 26).pokemonTransition?.cell == 8 && entrance.frame(at: sendOut + 30).pokemonTransition?.cell == 9)
        #expect(entrance.frame(at: sendOut + 42).pokemonTransition?.ballWhite == 8.0 / 16)
        let appear = sendOut + BattleEntranceTimeline.gymAppearFrame * 2
        #expect(entrance.frame(at: appear).opponentOpacity == 0 && entrance.frame(at: appear + 2).opponentOpacity == 1)
        #expect(entrance.frame(at: appear + 2).pokemonTransition?.scale == 1.0 / 8)
        #expect(entrance.frame(at: appear + 18).opponentEntryTick == 0)
        // Theirs fades out after four frames; ours stays until "Go!".
        #expect(entrance.frame(at: sendOut + 8).partyGauges.first?.alpha == 15.0 / 16)
        #expect(entrance.frame(at: sendOut + 40).partyGauges.map(\.isPlayer) == [true])
        let hud = sendOut + BattleEntranceTimeline.gymHUDDelay
        #expect(hud == appear + (9 + 16) * 2)
        #expect(entrance.frame(at: hud).pokemonTransition?.tint == 0)
        #expect(entrance.frame(at: hud).opponentHUDX == -256 && entrance.frame(at: hud + 18).opponentHUDX == 0)
        let go = hud + 18
        try L10n.with(.korean) { #expect(entrance.frame(at: go).message.hasPrefix("가랏!")) }
        #expect(entrance.frame(at: go).pokemonTransition == nil && entrance.frame(at: go + BattleEntranceTimeline.goLead).pokemonTransition?.isPlayer == true)
        #expect(entrance.frame(at: go + 40).partyGauges.isEmpty)
        #expect(entrance.frame(at: entrance.totalFrames).playerOpacity == 1 && entrance.frame(at: entrance.totalFrames).opponentOpacity == 1)
    }

    @Test func reducedMotionGymStartKeepsEveryStepStill() throws {
        let entrance = timeline(gym: gym, reduced: true)
        #expect(entrance.frame(at: 0).opponentTrainer?.x == 192 && entrance.frame(at: 0).opponentOpacity == 0)
        #expect(entrance.frame(at: 0).partyGauges.map(\.arrowX) == [32, 224])
        #expect(entrance.frame(at: 60).opponentOpacity == 1 && entrance.frame(at: 60).opponentTrainer == nil)
        #expect(entrance.frame(at: 120).playerOpacity == 1 && entrance.totalFrames == 136)
        for tick in 0...entrance.totalFrames { #expect(entrance.frame(at: tick).pokemonTransition == nil) }
    }

    @Test func gymCutInFollowsOverlay115() {
        let cutIn = HGSSGymCutInTimeline(reducedMotion: false)
        #expect(cutIn.totalFrames == 226)
        #expect(cutIn.frame(at: 4).white == 1 && cutIn.frame(at: 12).white == 0)
        #expect(cutIn.frame(at: 26).bannerEdge == 256 && cutIn.frame(at: 28).bannerEdge < 256 && cutIn.frame(at: 38).bannerEdge == 0)
        #expect(cutIn.frame(at: 30).bannerScroll == 30)
        #expect(cutIn.frame(at: 66).vs == [.init(cell: 1, scale: 2)])
        #expect(cutIn.frame(at: 84).vs.last == .init(cell: 0, scale: 2) && cutIn.frame(at: 96).vs == [.init(cell: 0, scale: 1)])
        #expect(cutIn.frame(at: 96).mugshotX == nil && cutIn.frame(at: 98).mugshotX == 272 && cutIn.frame(at: 106).mugshotX == 214)
        #expect(cutIn.frame(at: 132).mugshotDark && !cutIn.frame(at: 132).nameVisible)
        #expect(cutIn.frame(at: 134).white == 1 && !cutIn.frame(at: 134).mugshotDark && cutIn.frame(at: 134).nameVisible)
        #expect(cutIn.frame(at: 194).white == 0 && cutIn.frame(at: 226).white == 1)
    }

    @Test func bossesAreIntroducedAsPokemonTrainersNotGymLeaders() {
        L10n.with(.korean) {
            for trainer in SpecialTrainer.allCases {
                #expect(BattleEntranceTimeline.challengeMessage(gymId: trainer.rawValue, name: trainer.name).hasPrefix("포켓몬 트레이너 "))
            }
            #expect(BattleEntranceTimeline.challengeMessage(gymId: "boulder", name: "웅") == "체육관 관장 웅이 승부를 걸어왔다!")
        }
    }

    /// Gauge trainers are named by class alone, in the challenge and the send-out (spec 2026-12-04-local-trainer-battles).
    @Test func gaugeTrainersChallengeAndSendOutByClassName() throws {
        let trainer = try #require(LocalTrainerClass.with(gymID: "trainer-youngster"))
        let entrance = timeline(gym: .init(gymId: trainer.gymID, leaderName: trainer.name, intro: nil,
            opponentBalls: HGSSPartyGauge.balls(for: [], count: 2), playerBalls: HGSSPartyGauge.balls(for: [player])))
        let challenge = gymChallenge
        let sendOut = challenge + HGSSPartyGauge.settled(isPlayer: false) * 2 + BattleEntranceTimeline.announcementHold
        L10n.with(.korean) {
            #expect(BattleEntranceTimeline.challengeMessage(gymId: trainer.gymID, name: trainer.name) == "반바지 꼬마가 승부를 걸어왔다!")
            #expect(entrance.frame(at: challenge).message == "반바지 꼬마가 승부를 걸어왔다!")
            #expect(entrance.frame(at: sendOut).message.hasPrefix("반바지 꼬마가 ") && entrance.frame(at: sendOut).message.hasSuffix("내보냈다!"))
        }
        L10n.with(.english) {
            #expect(BattleEntranceTimeline.challengeMessage(gymId: trainer.gymID, name: trainer.name) == "You are challenged by\nYoungster!")
        }
    }
}

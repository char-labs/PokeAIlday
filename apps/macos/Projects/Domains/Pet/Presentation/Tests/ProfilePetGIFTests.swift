import AppKit
import Foundation
import ImageIO
@testable import PetDomain
import Testing
@testable import PetPresentation

/// Spec 2026-12-21-github-readme-pet-gif §1: the GitHub profile GIF walks, hops and dances like the desktop pet.
@MainActor
struct ProfilePetGIFTests {
    private final class Anchor {}
    private var bundle: Bundle { Bundle(for: Anchor.self) }
    private let range: CGFloat = 400, speed: CGFloat = 60
    private var leg: TimeInterval { Double(range / speed) }

    private func gif() -> ProfilePetGIF {
        let bundle = bundle
        // The nameplate's Galmuri9 is registered by the app at launch.
        if let url = bundle.url(forResource: "Galmuri9", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        // The tests' bundle holds the shiny icons; the app passes its sprite loader for the normal ones.
        return ProfilePetGIF(menuIcon: { ShinyPetSprite.menuIcon(name: $0, bundle: bundle) }, assetBundle: bundle)
    }

    @Test func theLoopEndsWhereItStarts() {
        let duration = ProfilePetTimeline.duration(range: range, speed: speed)
        let start = ProfilePetTimeline.frame(at: 0, range: range, speed: speed)
        #expect(start.x == 0 && start.right && start.lift == 0)
        #expect(ProfilePetTimeline.frame(at: duration, range: range, speed: speed) == start)
        let last = ProfilePetTimeline.frame(at: duration - 0.01, range: range, speed: speed)
        #expect(last.x < 1 && !last.right)
    }

    @Test func theFirstJumpComesWithinTwoSeconds() {
        let lifts = stride(from: 0.0, to: 2, by: 0.02).map { ProfilePetTimeline.frame(at: $0, range: range, speed: speed).lift }
        #expect(lifts.contains { $0 > 0 })
    }

    @Test func theDanceHappensAtTheRightEnd() {
        let dance = ProfilePetTimeline.frame(at: leg + 1, range: range, speed: speed)
        #expect(dance.x == range && !dance.right)
        // A second hop on the way back.
        let back = stride(from: leg + 2, to: 2 * leg + 2, by: 0.02).map { ProfilePetTimeline.frame(at: $0, range: range, speed: speed).lift }
        #expect(back.contains { $0 > 0 })
    }

    /// 2026-12-22 user report: like the desktop pet during AI work, it bobs while it walks, not only at the right end;
    /// the loop holds a whole number of bobs so the last frame's bob runs into the first.
    @Test func itBobsWhileWalkingAndTheBobLoopsSeamlessly() {
        let duration = ProfilePetTimeline.duration(range: range, speed: speed)
        let bobs = duration / PetSpritePose.dancePeriod
        #expect(abs(bobs - bobs.rounded()) < 1e-9)
        let walking = stride(from: 2.5, to: 3.5, by: 0.02).map { ProfilePetTimeline.pose(at: $0, range: range, speed: speed).bounce }
        #expect(walking.contains { $0 > 0.9 })
    }

    /// The desktop dance (0.36 s bounce, paused in the air) and the jump's squash, now shared with the GIF.
    @Test func thePoseMatchesTheDesktopFormula() {
        let quarter = PetSpritePose.pose(at: Date(timeIntervalSinceReferenceDate: 0.09), dancing: true, jump: nil)
        #expect(abs(quarter.bounce - 0.5) < 0.0001 && quarter.squash == CGSize(width: 1, height: 1))
        #expect(PetSpritePose.pose(at: Date(timeIntervalSinceReferenceDate: 0.09), dancing: false, jump: nil).bounce == 0)
        let jump = PetJump(start: Date(timeIntervalSinceReferenceDate: 0), crouch: 0.08, air: 0.4)
        let air = PetSpritePose.pose(at: Date(timeIntervalSinceReferenceDate: 0.2), dancing: true, jump: jump)
        #expect(air.bounce == 0 && air.squash == jump.scale(at: Date(timeIntervalSinceReferenceDate: 0.2)))
    }

    @Test func theGIFLoopsForeverSmoothlyUnderThreeMegabytes() async throws {
        // Gyarados is among the largest pictures and Lv.100 the widest nameplate, so the heaviest GIF.
        let renderer = gif()
        let pet = GamePokemon(species: "Gyarados", level: 100)
        #expect(PetNameplate.nameImage("갸라도스 Lv.100") != nil)
        let data = try await renderer.render(pet, language: .korean)
        #expect(data.count < 3 * 1_048_576, "\(data.count) bytes")
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        // 2026-12-22 user report: 10 frames a second looked choppy. Like the desktop pet's 30 a second, every frame
        // lasts 0.03 s (browsers floor shorter GIF delays to 0.1 s), and a 0.36 s bob takes 12 frames.
        let frame = try #require(CGImageSourceCopyPropertiesAtIndex(source, 1, nil) as? [CFString: Any])
        let delay = try #require(frame[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        #expect(abs((delay[kCGImagePropertyGIFDelayTime] as? Double ?? 0) - 0.03) < 0.001)
        #expect(CGImageSourceGetCount(source) > 400)
        let properties = try #require(CGImageSourceCopyProperties(source, nil) as? [CFString: Any])
        let gifProperties = try #require(properties[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        #expect(gifProperties[kCGImagePropertyGIFLoopCount] as? Int == 0)
        #expect(data.prefix(6) == Data("GIF89a".utf8))
        let first = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(first.width <= 830)
        // The corner is transparent so the GIF sits on GitHub's light and dark themes alike.
        let rep = NSBitmapImageRep(cgImage: first)
        #expect((rep.colorAt(x: 0, y: 0)?.alphaComponent ?? 1) == 0)
    }

    /// Spec §1.8: the small size halves the canvas and draws the pet at whole pixels; 3× is not offered and falls back to 2×.
    @Test func theSmallSizeHalvesTheCanvas() async throws {
        let pet = GamePokemon(species: "Gyarados", level: 100)
        let renderer = gif()
        for mini in [false, true] {
            let small = try renderer.layout(pet, look: ProfilePetLook(mini: mini, scale: 1))
            let normal = try renderer.layout(pet, look: ProfilePetLook(mini: mini))
            #expect(small.canvas.width == 320 && normal.canvas.width == 640 && small.canvas.height < normal.canvas.height)
            #expect(small.spriteScale == 1 && small.speed * 2 == normal.speed)
        }
        #expect(try renderer.layout(pet, look: ProfilePetLook(scale: 3)).canvas.width == 640)
        let data = try await renderer.render(pet, language: .korean, look: ProfilePetLook(scale: 1))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)).width == 320)
    }

    @Test func danceAndJumpFramesDifferFromWalkFrames() throws {
        let pet = GamePokemon(species: "Pikachu", level: 12)
        let renderer = gif()
        let layout = try renderer.layout(pet)
        let walkTime = 0.5
        let jumpTime = try #require(stride(from: 0.0, to: 2, by: 0.02).first {
            ProfilePetTimeline.frame(at: $0, range: layout.range, speed: layout.speed).lift > 10
        })
        let legTime = Double(layout.range / layout.speed)
        func pixels(_ t: TimeInterval) throws -> Data {
            let image = try #require(ProfilePetGIF.frame(layout, at: t))
            return try #require(image.dataProvider?.data as Data?)
        }
        #expect(try pixels(legTime + 0.09) != pixels(legTime + 0.18)) // the dance bobs
        #expect(try pixels(jumpTime) != pixels(walkTime))
    }

    /// 2026-12-22 user request: the README pet can be the mini pet, drawn from the same HGSS icon as on the desktop.
    @Test func theMiniPetUsesItsIconAndAHalfBob() throws {
        let pet = GamePokemon(species: "Pikachu", level: 12)
        let full = try gif().layout(pet)
        let mini = try gif().layout(pet, look: ProfilePetLook(mini: true))
        #expect(mini.image.width == 32 && mini.image.height == 32)
        #expect(mini.bobRise == DesktopPetLayout.danceRise / 2 && full.bobRise == DesktopPetLayout.danceRise)
    }

    /// 2026-12-22 user request: the name and level follow the desktop pet's 이름 표시 and 경험치 표시 switches.
    @Test func theNameAndLevelFollowTheDesktopSwitches() throws {
        let pet = GamePokemon(species: "Pikachu", level: 12)
        let both = try gif().layout(pet)
        let levelOnly = try gif().layout(pet, look: ProfilePetLook(showsName: false))
        let neither = try gif().layout(pet, look: ProfilePetLook(showsName: false, showsLevel: false))
        #expect(both.plates.count == 1 && levelOnly.plates.count == 1 && neither.plates.isEmpty)
        #expect((levelOnly.plates.first?.image.width ?? .max) < (both.plates.first?.image.width ?? 0))
        #expect(neither.canvas.height < both.canvas.height)
    }

    /// 2026-12-22 user request: the mini pet's name and level sit centred under it, each narrower than the pet.
    @Test func theMiniPetsNameAndLevelAreNarrowerThanThePet() throws {
        let mini = try gif().layout(GamePokemon(species: "Pikachu", level: 12), look: ProfilePetLook(mini: true))
        #expect(mini.plates.count == 2)
        let pet = CGFloat(mini.image.width) * mini.spriteScale
        for plate in mini.plates {
            #expect(CGFloat(plate.image.width) * plate.scale <= pet * ProfilePetGIF.miniLabelShare)
        }
    }

    /// 2026-12-24 user report: Gengar walked backwards. Its original picture faces right, unlike most.
    @Test func thePetWalksFacingForward() throws {
        let renderer = gif()
        let right = try KantoSpecies.catalog.filter { species in
            let mirrored = try renderer.layout(GamePokemon(species: species.name, level: 12)).mirrored
            #expect(mirrored.right != mirrored.left, "\(species.name)")
            return !mirrored.right
        }.map(\.dexNumber)
        // Wartortle, Gengar, Hypno, Lapras, Eevee, Meganium, Furret, Houndour, Suicune.
        #expect(right.sorted() == [8, 94, 97, 131, 133, 154, 162, 228, 245])
    }

    /// 2026-12-22 user request: the full-size pet is drawn at 0.75 of its former 2×.
    @Test func theFullPetIsThreeQuartersOfItsFormerSize() throws {
        let pet = GamePokemon(species: "Pikachu", level: 12)
        #expect(try gif().layout(pet).spriteScale == 1.5)
        #expect(try gif().layout(pet, look: ProfilePetLook(mini: true)).spriteScale == 2)
    }

    /// 2026-12-23 user request: the full pet is the HGSS picture the game screens show, not the desktop's frame,
    /// without its cell's empty border, for every species in both colours.
    @Test func theFullPetIsTheGamesFrontPicture() throws {
        let renderer = gif()
        for species in KantoSpecies.catalog {
            for shiny in [false, true] {
                var pet = GamePokemon(species: species.name, level: 12)
                pet.shiny = shiny
                let game = try #require(HGSSPokemonEntry.image(pokemon: pet, back: false, tick: nil, bundle: bundle), "\(species.name)")
                let expected = try #require(HGSSGymChallengeView.trimmed("test-\(species.name)-\(shiny)") { game }?
                    .cgImage(forProposedRect: nil, context: nil, hints: nil))
                let layout = try renderer.layout(pet)
                #expect(NSBitmapImageRep(cgImage: layout.image).tiffRepresentation == NSBitmapImageRep(cgImage: expected).tiffRepresentation, "\(species.name)")
            }
        }
        let small = try renderer.layout(GamePokemon(species: "Pikachu", level: 12)).image
        #expect(small.width < 80 && small.height < 80)
    }
}

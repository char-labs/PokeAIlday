import AppKit
import ImageIO
import PetDomain
import UniformTypeIdentifiers

/// The GitHub profile GIF's staged loop (spec 2026-12-21-github-readme-pet-gif §1): walk right with a hop, dance at
/// the right end, walk back with a second hop, bobbing all the way like the desktop pet during AI work. Distances are
/// in GIF pixels, heights in desktop points.
enum ProfilePetTimeline {
    struct Frame: Equatable {
        let x: CGFloat
        let right: Bool
        let lift: CGFloat
        let jump: PetJump?
    }

    static let firstHop: TimeInterval = 1
    /// At least six bobs of the desktop dance at the right end.
    static let dance: TimeInterval = 6 * PetSpritePose.dancePeriod

    /// Rounded up to whole bobs, so the last frame's bob runs into the first.
    static func duration(range: CGFloat, speed: CGFloat) -> TimeInterval {
        let bobs = ((2 * Double(range / speed) + dance) / PetSpritePose.dancePeriod).rounded(.up)
        return bobs * PetSpritePose.dancePeriod
    }

    static func pose(at time: TimeInterval, range: CGFloat, speed: CGFloat) -> PetSpritePose {
        let t = time.truncatingRemainder(dividingBy: duration(range: range, speed: speed))
        return PetSpritePose.pose(at: Date(timeIntervalSinceReferenceDate: t), dancing: true,
                                  jump: frame(at: time, range: range, speed: speed).jump)
    }

    static func frame(at time: TimeInterval, range: CGFloat, speed: CGFloat) -> Frame {
        let leg = Double(range / speed)
        let total = duration(range: range, speed: speed)
        let t = time.truncatingRemainder(dividingBy: total)
        let stay = total - 2 * leg
        let (x, right, hop): (CGFloat, Bool, TimeInterval?) =
            t < leg ? (CGFloat(t) * speed, true, firstHop)
            : t < leg + stay ? (range, false, nil)
            : (range - CGFloat(t - leg - stay) * speed, false, leg + stay + leg / 2)
        let jump = hop.map { PetJump(start: Date(timeIntervalSinceReferenceDate: $0), crouch: PetStageWalk.crouch, air: PetStageWalk.air) }
            .flatMap { t >= $0.start.timeIntervalSinceReferenceDate && Date(timeIntervalSinceReferenceDate: t) < $0.end ? $0 : nil }
        return Frame(x: x, right: right,
                     lift: PetStageWalk.lift(jump, at: Date(timeIntervalSinceReferenceDate: t)), jump: jump)
    }
}

public enum ProfilePetGIFError: Error { case missingSprite, encodeFailed }

/// Draws the public pet's GIF for the GitHub profile README: its desktop sprite at 2×, its name and level under it,
/// on a transparent canvas so it sits on GitHub's light and dark themes alike.
@MainActor public struct ProfilePetGIF {
    struct Layout: @unchecked Sendable {
        let image: CGImage
        let plate: CGImage?
        let range: CGFloat
        let speed: CGFloat
        let canvas: CGSize
        /// Whether the sprite is drawn mirrored while it walks right and while it walks left.
        let mirrored: (right: Bool, left: Bool)
    }

    /// Pixel art doubled; the walk keeps the desktop pace of 30 pt a second.
    nonisolated private static let scale: CGFloat = 2
    /// Narrower than a README column (about 830 px) so GitHub never shrinks the pixels.
    nonisolated private static let width: CGFloat = 640
    /// About 33 frames a second, near the desktop pet's 30: browsers floor shorter GIF delays to 0.1 s, and a
    /// 0.36 s bob takes exactly 12 frames.
    nonisolated private static let frameDelay: Double = 0.03
    nonisolated private static let margin: CGFloat = 8

    private let sprite: (String) -> NSImage?
    private let assetBundle: Bundle

    /// `sprite` gives a species' normal first frame (the app's sprite loader); shiny frames come from `assetBundle`.
    public init(sprite: @escaping (String) -> NSImage?, assetBundle: Bundle) {
        self.sprite = sprite
        self.assetBundle = assetBundle
    }

    /// Lays out the sprite and nameplate here (AppKit text), then draws and encodes the frames off the main actor.
    public func render(_ pet: GamePokemon, language: AppLanguage) async throws -> Data {
        let layout = try layout(pet, language: language)
        return try await Task.detached(priority: .utility) { try Self.encode(layout) }.value
    }

    nonisolated private static func encode(_ layout: Layout) throws -> Data {
        let count = Int((ProfilePetTimeline.duration(range: layout.range, speed: layout.speed) / frameDelay).rounded())
        let data = NSMutableData()
        guard let gif = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, count, nil) else {
            throw ProfilePetGIFError.encodeFailed
        }
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frameDelay]] as CFDictionary
        for index in 0..<count {
            guard let image = frame(layout, at: Double(index) * frameDelay) else {
                throw ProfilePetGIFError.encodeFailed
            }
            CGImageDestinationAddImage(gif, image, delay)
        }
        guard CGImageDestinationFinalize(gif) else { throw ProfilePetGIFError.encodeFailed }
        return data as Data
    }

    func layout(_ pet: GamePokemon, language: AppLanguage = .korean) throws -> Layout {
        let shiny = pet.isShiny ? ShinyPetSprite.image(name: pet.appearanceName, bundle: assetBundle) : nil
        guard let image = (shiny ?? sprite(pet.appearanceName))?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw ProfilePetGIFError.missingSprite
        }
        let label = "\(PokemonDisplayName.name(of: pet, language: language)) Lv.\(pet.progression.profile.level)"
        let plate = PetNameplate.nameImage(label)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let spriteSize = CGSize(width: CGFloat(image.width) * Self.scale, height: CGFloat(image.height) * Self.scale)
        let plateSize = CGSize(width: CGFloat(plate?.width ?? 0) * Self.scale, height: CGFloat(plate?.height ?? 0) * Self.scale)
        let body = max(spriteSize.width, plateSize.width)
        let rise = (PetStageWalk.hopHeight + DesktopPetLayout.danceRise) * Self.scale
        return Layout(image: image, plate: plate, range: Self.width - body - 2 * Self.margin,
                      speed: PetStageWalk.speed * Self.scale,
                      canvas: CGSize(width: Self.width, height: (spriteSize.height + plateSize.height + rise + 2 * Self.margin).rounded(.up)),
                      mirrored: (DesktopPetLayout.mirrorsSprite(species: pet.appearanceName, miniIcon: false, walkingRight: true),
                                 DesktopPetLayout.mirrorsSprite(species: pet.appearanceName, miniIcon: false, walkingRight: false)))
    }

    nonisolated static func frame(_ layout: Layout, at time: TimeInterval) -> CGImage? {
        let step = ProfilePetTimeline.frame(at: time, range: layout.range, speed: layout.speed)
        let pose = ProfilePetTimeline.pose(at: time, range: layout.range, speed: layout.speed)
        guard let context = CGContext(data: nil, width: Int(layout.canvas.width), height: Int(layout.canvas.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        let scale = Self.scale
        let spriteWidth = CGFloat(layout.image.width) * scale, spriteHeight = CGFloat(layout.image.height) * scale
        let plateWidth = CGFloat(layout.plate?.width ?? 0) * scale, plateHeight = CGFloat(layout.plate?.height ?? 0) * scale
        let centre = Self.margin + step.x + max(spriteWidth, plateWidth) / 2
        if let plate = layout.plate {
            context.draw(plate, in: CGRect(x: (centre - plateWidth / 2).rounded(), y: Self.margin, width: plateWidth, height: plateHeight))
        }
        // Around the feet: rise, tilt with the bob, squash, and face the walking direction.
        let mirrored = step.right ? layout.mirrored.right : layout.mirrored.left
        let bob = DesktopPetLayout.danceRise * pose.bounce
        context.translateBy(x: centre, y: Self.margin + plateHeight + ((step.lift + bob) * scale).rounded())
        context.rotate(by: -CGFloat(DesktopPetLayout.tilt * Double(pose.bounce) * (mirrored ? -1 : 1)) * .pi / 180)
        context.scaleBy(x: pose.squash.width * (mirrored ? -1 : 1), y: pose.squash.height)
        context.draw(layout.image, in: CGRect(x: -spriteWidth / 2, y: 0, width: spriteWidth, height: spriteHeight))
        return context.makeImage()
    }
}

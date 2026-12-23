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

/// What the README pet shows: the mini pet or the full sprite, and its name and level as the desktop pet's
/// 이름 표시 and 경험치 표시 switches have them (2026-12-22 user request).
public struct ProfilePetLook: Codable, Equatable, Sendable {
    public var mini: Bool
    /// The user's size choice, one of `ProfilePetGIF.scales`: 1 small, 2 normal.
    public var scale: Int
    public var showsName: Bool
    public var showsLevel: Bool

    public init(mini: Bool = false, scale: Int = ProfilePetGIF.defaultScale, showsName: Bool = true, showsLevel: Bool = true) {
        self.mini = mini
        self.scale = scale
        self.showsName = showsName
        self.showsLevel = showsLevel
    }
}

/// Draws the public pet's GIF for the GitHub profile README: its HGSS front picture at 1.5× (the mini icon at 2×), or
/// both at 1× in the small size, its name and level under it as the desktop switches have them,
/// on a transparent canvas so it sits on GitHub's light and dark themes alike.
@MainActor public struct ProfilePetGIF {
    /// A line of text under the pet, drawn at `scale` GIF pixels per font pixel.
    struct Plate: @unchecked Sendable {
        let image: CGImage
        let scale: CGFloat
        var size: CGSize { CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale) }
    }

    struct Layout: @unchecked Sendable {
        let image: CGImage
        /// GIF pixels per sprite pixel.
        let spriteScale: CGFloat
        /// Top to bottom: the name and level on one line, or on two for the mini pet.
        let plates: [Plate]
        let margin: CGFloat
        let range: CGFloat
        let speed: CGFloat
        let canvas: CGSize
        /// Whether the sprite is drawn mirrored while it walks right and while it walks left.
        let mirrored: (right: Bool, left: Bool)
        /// How far the bob lifts it, in desktop points: half for the mini pet, as on the desktop.
        let bobRise: CGFloat
    }

    /// The sizes the user can choose, in GIF pixels per desktop point: they set the canvas, walk pace and text.
    /// 3× would be wider than a README column.
    nonisolated public static let scales: ClosedRange<Int> = 1...2
    nonisolated public static let defaultScale = 2
    /// The full sprite at 0.75 of 2× (2026-12-22 user request: the pet looked too big); the mini icon stays at 2×.
    /// The small size draws both at 1×.
    nonisolated static let fullSpriteScale: CGFloat = 1.5
    nonisolated static let miniSpriteScale: CGFloat = 2
    /// The mini pet's name and level are each at most this share of the icon's width at 2×, also in the
    /// small size: half of that would be unreadable.
    nonisolated static let miniLabelShare: CGFloat = 0.75
    /// At 1×; 640 px at 2×, narrower than a README column (about 830 px) so GitHub never shrinks the pixels.
    nonisolated private static let width: CGFloat = 320
    /// About 33 frames a second, near the desktop pet's 30: browsers floor shorter GIF delays to 0.1 s, and a
    /// 0.36 s bob takes exactly 12 frames.
    nonisolated private static let frameDelay: Double = 0.03
    nonisolated private static let margin: CGFloat = 4

    /// The HGSS front pictures whose body points right; the others point left or straight ahead (all 251 looked at,
    /// 2026-12-24). Lapras, Eevee, Meganium, Furret and Houndour only turn their heads left.
    nonisolated private static let frontPicturesFacingRight: Set<Int> = [8, 94, 97, 131, 133, 154, 162, 228, 245]

    private let menuIcon: (String) -> NSImage?
    private let assetBundle: Bundle

    /// `menuIcon` gives a species' HGSS icon for the mini pet (the app's sprite loader); the HGSS front pictures and
    /// shiny icons come from `assetBundle`.
    public init(menuIcon: @escaping (String) -> NSImage?, assetBundle: Bundle) {
        self.menuIcon = menuIcon
        self.assetBundle = assetBundle
    }

    /// Lays out the sprite and nameplate here (AppKit text), then draws and encodes the frames off the main actor.
    public func render(_ pet: GamePokemon, language: AppLanguage, look: ProfilePetLook = ProfilePetLook()) async throws -> Data {
        let layout = try layout(pet, language: language, look: look)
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
        // ImageIO labels the file GIF87a although it writes GIF89a delay and loop blocks; some decoders then play it still.
        if data.length >= 6, data.subdata(with: NSRange(location: 0, length: 6)) == Data("GIF87a".utf8) {
            data.replaceBytes(in: NSRange(location: 3, length: 3), withBytes: Array("89a".utf8))
        }
        return data as Data
    }

    /// The picture the game's own screens show (2026-12-23 user request), trimmed so the feet touch the nameplate.
    private func frontPicture(_ pet: GamePokemon) -> NSImage? {
        let name = pet.appearanceName, female = pet.gender == .female
        return HGSSGymChallengeView.trimmed("front-\(name)-\(female)-\(pet.isShiny)") {
            HGSSPokemonEntry.image(name: name, back: false, female: female, shiny: pet.isShiny, bundle: assetBundle)
        }
    }

    func layout(_ pet: GamePokemon, language: AppLanguage = .korean, look: ProfilePetLook = ProfilePetLook()) throws -> Layout {
        let mini = look.mini
        let name = pet.appearanceName
        let picture = mini
            ? (pet.isShiny ? ShinyPetSprite.menuIcon(name: name, bundle: assetBundle) : nil) ?? menuIcon(name)
            : frontPicture(pet)
        guard let image = picture?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw ProfilePetGIFError.missingSprite
        }
        let scale = CGFloat(min(max(look.scale, Self.scales.lowerBound), Self.scales.upperBound))
        let spriteScale = min(scale, mini ? Self.miniSpriteScale : Self.fullSpriteScale)
        let spriteSize = CGSize(width: CGFloat(image.width) * spriteScale, height: CGFloat(image.height) * spriteScale)
        let lines = [look.showsName ? PokemonDisplayName.name(of: pet, language: language) : nil,
                     look.showsLevel ? "Lv.\(pet.progression.profile.level)" : nil].compactMap { $0 }
        // The mini pet's text goes one item a line at 1×, shrunk further only when a long name is still too wide.
        let plates = (mini ? lines : [lines.joined(separator: " ")]).compactMap { line -> Plate? in
            guard let text = PetNameplate.nameImage(line)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let room = CGFloat(image.width) * Self.miniSpriteScale * Self.miniLabelShare
            return Plate(image: text, scale: mini ? min(1, room / CGFloat(text.width)) : scale)
        }
        let platesHeight = plates.reduce(0) { $0 + $1.size.height }
        let body = plates.reduce(spriteSize.width) { max($0, $1.size.width) }
        let facesRight = KantoSpecies.species(named: name).map { Self.frontPicturesFacingRight.contains($0.dexNumber) } ?? false
        let bobRise = mini ? DesktopPetLayout.danceRise / 2 : DesktopPetLayout.danceRise
        let rise = (PetStageWalk.hopHeight + bobRise) * spriteScale
        let width = Self.width * scale, margin = Self.margin * scale
        return Layout(image: image, spriteScale: spriteScale, plates: plates, margin: margin, range: width - body - 2 * margin,
                      speed: PetStageWalk.speed * scale,
                      canvas: CGSize(width: width, height: (spriteSize.height + platesHeight + rise + 2 * margin).rounded(.up)),
                      mirrored: mini ? (DesktopPetLayout.mirrorsSprite(species: name, miniIcon: true, walkingRight: true),
                                        DesktopPetLayout.mirrorsSprite(species: name, miniIcon: true, walkingRight: false))
                          : (!facesRight, facesRight),
                      bobRise: bobRise)
    }

    nonisolated static func frame(_ layout: Layout, at time: TimeInterval) -> CGImage? {
        let step = ProfilePetTimeline.frame(at: time, range: layout.range, speed: layout.speed)
        let pose = ProfilePetTimeline.pose(at: time, range: layout.range, speed: layout.speed)
        guard let context = CGContext(data: nil, width: Int(layout.canvas.width), height: Int(layout.canvas.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        let scale = layout.spriteScale
        let spriteWidth = CGFloat(layout.image.width) * scale, spriteHeight = CGFloat(layout.image.height) * scale
        // Whole pixels, so the pixel art never resamples unevenly as it walks.
        let centre = (layout.margin + step.x + layout.plates.reduce(spriteWidth) { max($0, $1.size.width) } / 2).rounded()
        // Bottom line first; each line centred under the pet. A shrunk line is smoothed rather than dropping pixels.
        var plateHeight: CGFloat = 0
        for plate in layout.plates.reversed() {
            let size = plate.size
            context.interpolationQuality = plate.scale == plate.scale.rounded() ? .none : .high
            context.draw(plate.image, in: CGRect(x: (centre - size.width / 2).rounded(), y: layout.margin + plateHeight,
                                                 width: size.width, height: size.height))
            plateHeight += size.height
        }
        context.interpolationQuality = .none
        // Around the feet: rise, tilt with the bob, squash, and face the walking direction.
        let mirrored = step.right ? layout.mirrored.right : layout.mirrored.left
        let bob = layout.bobRise * pose.bounce
        context.translateBy(x: centre, y: layout.margin + plateHeight + ((step.lift + bob) * scale).rounded())
        context.rotate(by: -CGFloat(DesktopPetLayout.tilt * Double(pose.bounce) * (mirrored ? -1 : 1)) * .pi / 180)
        context.scaleBy(x: pose.squash.width * (mirrored ? -1 : 1), y: pose.squash.height)
        context.draw(layout.image, in: CGRect(x: -spriteWidth / 2, y: 0, width: spriteWidth, height: spriteHeight))
        return context.makeImage()
    }
}

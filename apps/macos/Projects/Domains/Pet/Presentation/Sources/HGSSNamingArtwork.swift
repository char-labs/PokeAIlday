import AppKit
import SwiftUI

/// Original HGSS naming-screen layers exported by `scripts/export-hgss-naming-artwork.py` (DS pixels).
/// Missing artwork (e.g. a checkout without `make private-assets`) leaves the layer empty rather than failing.
@MainActor
final class HGSSNamingArtwork {
    struct Frame: Decodable {
        let image: String
        let glow: Bool
        let x: Int
        let y: Int
        let duration: Int
        let empty: Bool
    }

    struct Sequence: Decodable {
        let loops: Bool
        let frames: [Frame]

        var length: Int { frames.reduce(0) { $0 + $1.duration } }

        /// The frame shown `tick` DS frames (1/60 s) after the sequence started.
        func frame(at tick: Int) -> Frame? {
            guard !frames.isEmpty else { return nil }
            var remaining = loops ? max(tick, 0) % max(length, 1) : max(tick, 0)
            for frame in frames {
                if remaining < frame.duration { return frame }
                remaining -= frame.duration
            }
            return frames.last
        }
    }

    struct Glyph: Decodable {
        let character: String
        let index: Int
        let width: Int
    }

    private struct Manifest: Decodable {
        let sequences: [String: Sequence]
        let glyphs: [Glyph]
        let textColors: [String: [Int]]
    }

    static let directory = "HGSSNamingArtwork"
    private static var cache: [ObjectIdentifier: HGSSNamingArtwork] = [:]

    static func shared(in bundle: Bundle) -> HGSSNamingArtwork {
        if let artwork = cache[ObjectIdentifier(bundle)] { return artwork }
        let artwork = HGSSNamingArtwork(bundle: bundle)
        cache[ObjectIdentifier(bundle)] = artwork
        return artwork
    }

    private let bundle: Bundle
    private let manifest: Manifest?
    private let glyphTable: [Character: Glyph]
    private var images: [String: NSImage] = [:]
    private var glyphImages: [String: NSImage] = [:]

    private init(bundle: Bundle) {
        self.bundle = bundle
        let url = bundle.url(forResource: "naming-artwork-manifest", withExtension: "json", subdirectory: Self.directory)
            ?? bundle.url(forResource: "naming-artwork-manifest", withExtension: "json")
        manifest = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        glyphTable = Dictionary((manifest?.glyphs ?? []).compactMap { glyph in glyph.character.first.map { ($0, glyph) } },
                                uniquingKeysWith: { first, _ in first })
    }

    var isAvailable: Bool { manifest != nil }

    func image(_ name: String) -> NSImage? {
        if let image = images[name] { return image }
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: Self.directory)
                ?? bundle.url(forResource: name, withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        images[name] = image
        return image
    }

    func sequence(_ name: String) -> Sequence? { manifest?.sequences[name] }

    /// Original text colours: message/keyboard/entry + Foreground/Shadow.
    func textColor(_ role: String) -> Color? {
        guard let rgb = manifest?.textColors[role], rgb.count == 3 else { return nil }
        return Color(red: Double(rgb[0]) / 255, green: Double(rgb[1]) / 255, blue: Double(rgb[2]) / 255)
    }

    /// The system-font glyph for `character` in the keyboard or entry colours, with its advance width.
    func glyph(_ character: Character, scheme: Scheme) -> (image: NSImage, width: Int)? {
        guard let glyph = glyphTable[character], let atlas = image("naming-glyphs-\(scheme.rawValue)") else { return nil }
        let key = "\(scheme.rawValue)-\(glyph.index)"
        if let image = glyphImages[key] { return (image, glyph.width) }
        let cell = NSRect(x: (glyph.index % 16) * 16, y: (glyph.index / 16) * 16, width: 16, height: 16)
        guard let cgAtlas = atlas.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cropped = cgAtlas.cropping(to: cell) else { return nil }
        let image = NSImage(cgImage: cropped, size: NSSize(width: 16, height: 16))
        glyphImages[key] = image
        return (image, glyph.width)
    }

    enum Scheme: String { case keyboard, entry }
}

import AppKit
import Testing

@MainActor
struct PokemonSpriteLoaderTests {
    @Test func retainsOnlyCroppedPixelsAndReusesMenuImages() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".bundle")
        defer { try? FileManager.default.removeItem(at: root) }
        let resources = root.appending(path: "Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": UUID().uuidString], format: .xml, options: 0)
            .write(to: root.appending(path: "Contents/Info.plist"))
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        memset(try #require(bitmap.bitmapData), 0, bitmap.bytesPerRow * bitmap.pixelsHigh)
        bitmap.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: 16, y: 16)
        bitmap.setColor(NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 0.5), atX: 31, y: 31)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: resources.appending(path: "1.png"))
        try png.write(to: resources.appending(path: "menu-1.png"))
        try Data(#"{"frames":[{"frame":{"x":16,"y":16,"w":16,"h":16}}]}"#.utf8)
            .write(to: resources.appending(path: "1.json"))
        let loader = PokemonSpriteLoader(bundle: try #require(Bundle(url: root)))
        let image = try #require(loader.image(for: "Bulbasaur"))
        #expect(image.size == NSSize(width: 16, height: 16))
        let pixels = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.dataProvider?.data)
        #expect(CFDataGetLength(pixels) <= 16 * 16 * 4)
        let source = try #require(NSImage(contentsOf: resources.appending(path: "1.png")))
        let cropped = try #require(source.cgImage(forProposedRect: nil, context: nil, hints: nil)?
            .cropping(to: CGRect(x: 16, y: 16, width: 16, height: 16)))
        let expected = NSBitmapImageRep(cgImage: cropped)
        let actual = NSBitmapImageRep(cgImage: try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil)))
        for y in 0..<16 {
            for x in 0..<16 {
                let lhs = try #require(expected.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                let rhs = try #require(actual.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                #expect(abs(lhs.redComponent - rhs.redComponent) < 0.01)
                #expect(abs(lhs.blueComponent - rhs.blueComponent) < 0.01)
                #expect(abs(lhs.alphaComponent - rhs.alphaComponent) < 0.01)
            }
        }
        let icon = try #require(loader.menuIcon(for: "Bulbasaur"))
        #expect(loader.menuIcon(for: "Bulbasaur") === icon)
        #expect(loader.metrics(for: "Bulbasaur")?.size == image.size)
        #expect(loader.metrics(for: "Bulbasaur")?.opaquePixels == 2)
        #expect(loader.image(for: "invalid") == nil)
    }
}

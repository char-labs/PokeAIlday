import AppKit

/// Measures ink in an offscreen render: which rows or columns hold matching pixels, and their span.
/// Coordinates are top-left based like `NSBitmapImageRep`. Fully transparent pixels are never ink.
/// Shared by geometry tests so spacing, centring and fit are checked the same way everywhere.
struct PixelMeasure {
    private let bitmap: NSBitmapImageRep
    let width: Int
    let height: Int

    init(_ image: CGImage) {
        bitmap = NSBitmapImageRep(cgImage: image)
        width = image.width
        height = image.height
    }

    /// Device RGB colour at a pixel, or nil when it is outside the image or fully transparent.
    func color(x: Int, y: Int) -> NSColor? {
        guard (0..<width).contains(x), (0..<height).contains(y),
              let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0 else { return nil }
        return color
    }

    /// Rows (top to bottom) where any pixel in `columns` matches.
    func rows(inColumns columns: Range<Int>, where matches: (NSColor) -> Bool) -> [Int] {
        (0..<height).filter { y in columns.contains { x in color(x: x, y: y).map(matches) ?? false } }
    }

    /// Columns (left to right) where any pixel in `rows` matches.
    func columns(inRows rows: Range<Int>, where matches: (NSColor) -> Bool) -> [Int] {
        (0..<width).filter { x in rows.contains { y in color(x: x, y: y).map(matches) ?? false } }
    }

    /// First...last of sorted indices, or nil when nothing matched.
    func span(_ indices: [Int]) -> ClosedRange<Int>? {
        guard let first = indices.first, let last = indices.last else { return nil }
        return first...last
    }
}

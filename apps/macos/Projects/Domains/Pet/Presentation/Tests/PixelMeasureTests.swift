import AppKit
import Testing

struct PixelMeasureTests {
    /// 10×10 transparent canvas with an opaque black block over columns 2...4 and rows 3...6.
    private func blockImage(opaque: Bool = true) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if opaque {
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            // CoreGraphics origin is bottom-left; rows 3...6 from the top are y 3...6 from the bottom of a 10px image.
            context.fill(CGRect(x: 2, y: 10 - 7, width: 3, height: 4))
        }
        return try #require(context.makeImage())
    }

    private func isDark(_ color: NSColor) -> Bool { color.redComponent < 0.5 && color.greenComponent < 0.5 }

    @Test func pixelMeasureFindsInkRowsColumnsAndSpan() throws {
        let measure = PixelMeasure(try blockImage())
        let rows = measure.rows(inColumns: 0..<10, where: isDark)
        #expect(rows == [3, 4, 5, 6])
        #expect(measure.columns(inRows: 0..<10, where: isDark) == [2, 3, 4])
        #expect(measure.span(rows) == 3...6)
        #expect(measure.span([]) == nil)
    }

    @Test func pixelMeasureIgnoresTransparentPixels() throws {
        let measure = PixelMeasure(try blockImage(opaque: false))
        #expect(measure.rows(inColumns: 0..<10, where: { _ in true }).isEmpty)
        #expect(measure.color(x: 0, y: 0) == nil)
    }
}

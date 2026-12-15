import AppKit

/// Native2D BLDALPHA rendering: coefficients are independent, so A+B may exceed16.
/// Alpha is palette visibility, not a substitute for the OBJ/BG blend coefficients.
@MainActor
struct HGSSSpritePlaneCompositor {
    struct DoubleSizeAffine {
        let center: CGPoint
        let scale: Double
        var scaleY: Double? = nil
        /// NNS rotate/scale about an affine translation: 16-bit angle; pivot and OBJ-centre
        /// offset from the cell origin in app (2x) pixels.
        var rotation: Int? = nil
        var pivot: CGPoint = .zero
        var objectOffset: CGPoint = .zero
        /// Multi-OBJ cell: the cell origin and each OBJ's rectangle in texture pixels. `rows` are the
        /// texture rows that OBJ owns where the exported cell image overlaps another OBJ.
        var cellOrigin: (x: Int, y: Int)? = nil
        var objects: [(x: Int, y: Int, width: Int, height: Int, rows: Range<Int>)] = []
        /// Texture column of each object when the texture is an object sheet rather than the cell image.
        var textureColumns: [Int] = []
        /// Indices of `objects` whose OAM entry is flipped horizontally. NNS folds the flip into the
        /// affine matrix, so the hardware samples the unflipped tiles with a negated column step.
        var flippedObjects: Set<Int> = []
    }

    struct Command {
        let image: NSImage
        /// TL,TR,BR,BL in the512×384 app canvas; source OBJ transforms are affine.
        let corners: [CGPoint]
        let alphaA: Int
        let alphaB: Int
        /// Native DS dimensions (MOSAIC nibble+1), only when OBJ mosaic is enabled.
        var mosaicSize: CGSize? = nil
        var bgPriority: Int = 1
        /// Screen lines above this one do not show the OBJ.
        var firstLine = 0
        var doubleSizeAffine: DoubleSizeAffine? = nil
    }

    /// GPU2D keeps the3D BG'sRGB6 channels; OBJ'sRGB5 channels enter as(value<<1).
    static func blend(source: Int, destination: Int, alphaA: Int, alphaB: Int) -> Int {
        let a = min(16, max(0, alphaA)), b = min(16, max(0, alphaB))
        return min(63, (source * a + destination * b + 8) >> 4)
    }

    /// CPU bitmap is nativeDS256×192; NSImage's logical size provides nearest2× presentation.
    /// Commands are back-to-front. Hardware selects one OBJ pixel before mixing
    /// it with BG; lower OBJ pixels never become a translucent OBJ's target.
    /// Front-plane occluders can reserve pixels while composing a behind-BG batch.
    static func render(base: NSImage, commands: [Command], occludingCommands: [Command] = [],
                       mosaicLatch: MosaicLatch? = nil) -> NSImage? {
        guard let background = Bitmap(base, width: 256, height: 192) else { return nil }
        let objects: [ObjectPixel]
        if var latch = mosaicLatch, commands.contains(where: { $0.mosaicSize != nil }) {
            objects = latchedMosaic(commands, latch: &latch)
        } else { objects = objectPixels(commands) }
        let occluders = occludingCommands.isEmpty ? [] : objectPixels(occludingCommands)
        var output = background.bytes
        for index in objects.indices {
            let pixel = objects[index]
            guard pixel.visible, occluders.isEmpty || !occluders[index].visible else { continue }
            let to = index * 4
            for channel in 0..<3 {
                let source = channel == 0 ? pixel.red : channel == 1 ? pixel.green : pixel.blue
                // The display blends 5-bit channels and truncates (measured on the move 180 capture);
                // green is widened to 6 bits by repeating its top bit.
                let destination = (Int(background.bytes[to + channel]) * 31 + 127) / 255
                let a = min(16, max(0, pixel.alphaA)), b = min(16, max(0, pixel.alphaB))
                let result = min(31, ((source >> 1) * a + destination * b) >> 4)
                output[to + channel] = UInt8(channel == 1 ? ((result << 1) | (result >> 4)) * 255 / 63 : result * 255 / 31)
            }
            output[to + 3] = 255
        }
        return image(output)
    }

    /// OBJ-window masks union palette visibility, do not compete with normal OBJ
    /// priority, and do not receive OBJ mosaic (GPU2D DrawSprites' iswin branch).
    static func objectWindowMask(commands: [Command]) -> NSImage? {
        guard !commands.isEmpty else { return nil }
        var mask = [UInt8](repeating: 0, count: 256 * 192 * 4)
        for var command in commands {
            command.mosaicSize = nil
            visitPixels(command) { to, texture, from, _ in
                guard texture[from + 3] > 0 else { return }
                mask[to] = 255; mask[to + 1] = 255; mask[to + 2] = 255; mask[to + 3] = 255
            }
        }
        return image(mask)
    }

    /// Straight RGBA bytes of a 256×192 screen image.
    static func pixels(_ image: NSImage) -> [UInt8]? { Bitmap(image, width: 256, height: 192)?.bytes }

    /// Per-pixel coverage of a 256×192 layer image.
    static func coverage(_ image: NSImage) -> [Bool]? {
        guard let bitmap = Bitmap(image, width: 256, height: 192) else { return nil }
        return stride(from: 3, to: bitmap.bytes.count, by: 4).map { bitmap.bytes[$0] > 0 }
    }

    static func applyWindowMask(image source: NSImage, mask: NSImage, inside: Bool) -> NSImage? {
        guard let source = Bitmap(source, width: 256, height: 192),
              let mask = Bitmap(mask, width: 256, height: 192) else { return nil }
        var pixels = source.bytes
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let covered = mask.bytes[offset + 3] > 0
            if covered != inside {
                pixels[offset] = 0; pixels[offset + 1] = 0; pixels[offset + 2] = 0; pixels[offset + 3] = 0
            }
        }
        return image(pixels)
    }

    /// Window clipping selects whole BG pixels. They are already final screen
    /// colors, so they bypass the OBJ RGB5 blend path used by `render`.
    static func overlay(_ top: NSImage, over base: NSImage) -> NSImage? {
        guard let top = Bitmap(top, width: 256, height: 192),
              let base = Bitmap(base, width: 256, height: 192) else { return nil }
        var pixels = base.bytes
        for offset in stride(from: 0, to: pixels.count, by: 4) where top.bytes[offset + 3] > 0 {
            pixels.replaceSubrange(offset..<offset + 4, with: top.bytes[offset..<offset + 4])
        }
        return image(pixels)
    }

    /// The reference core's OBJ mosaic (DeSmuME `_MosaicSpriteLinePixel`) keeps two arrays across
    /// lines and frames: the OAM index that last wrote each column and the colour latched for each
    /// column. A column is mosaicked only while its last writer is a mosaic OBJ, and a block copies
    /// whatever its first column latched, even when that column has not been updated this frame.
    struct MosaicLatch: Equatable {
        fileprivate var lastWriterIsMosaic = [Bool](repeating: false, count: 256)
        fileprivate var colors = [ObjectPixel](repeating: ObjectPixel(), count: 256)
        init() {}
    }

    /// The original healthboxes are OBJ that the reference core records as each column's last writer:
    /// the foe's box on rows 18…52 left of x 128, the player's box from row 93 down to 139.
    private static let foeBoxTops: [Int] = Array(repeating: 18, count: 108) + [19] + Array(repeating: 20, count: 8)
        + [21, 22, 28, 34, 41, 46, 46, 47, 47, 48, 49]
    private static let playerBoxTops: [Int] = [133, 132, 132, 131, 131, 130, 125, 116, 107, 98, 97, 96, 96, 97, 94]
        + Array(repeating: 93, count: 113)
    private static func healthboxWrites(x: Int, y: Int) -> Bool {
        x < 128 ? y >= foeBoxTops[x] && y <= 52 : y >= playerBoxTops[x - 128] && y <= 139
    }

    /// Runs one displayed frame through the latch without producing an image.
    static func advanceMosaic(_ latch: inout MosaicLatch, commands: [Command], size: CGSize) {
        _ = latchedMosaic(commands, latch: &latch, size: size)
    }

    private static func latchedMosaic(_ commands: [Command], latch: inout MosaicLatch, size: CGSize? = nil) -> [ObjectPixel] {
        var raw = [ObjectPixel](repeating: ObjectPixel(), count: 256 * 192)
        for command in commands.reversed() {
            var unsampled = command; unsampled.mosaicSize = nil
            visitPixels(unsampled) { to, texture, from, _ in
                let index = to / 4
                guard index / 256 >= command.firstLine else { return }
                guard !raw[index].visible || command.bgPriority < raw[index].priority else { return }
                raw[index] = ObjectPixel(red: ((Int(texture[from]) * 31 + 127) / 255) << 1,
                    green: ((Int(texture[from + 1]) * 31 + 127) / 255) << 1,
                    blue: ((Int(texture[from + 2]) * 31 + 127) / 255) << 1,
                    alphaA: command.alphaA, alphaB: command.alphaB, visible: texture[from + 3] > 0,
                    mosaic: command.mosaicSize != nil, priority: command.bgPriority)
            }
        }
        guard let size = size ?? commands.compactMap(\.mosaicSize).first else { return raw }
        let width = max(1, min(16, Int(size.width))), height = max(1, min(16, Int(size.height)))
        var pixels = raw
        for y in 0..<192 {
            for x in 0..<256 {
                let pixel = raw[y * 256 + x]
                // A healthbox OBJ wins its pixels; otherwise only an opaque texel writes the OAM index.
                if healthboxWrites(x: x, y: y) { latch.lastWriterIsMosaic[x] = false }
                else if pixel.visible { latch.lastWriterIsMosaic[x] = pixel.mosaic }
            }
            guard width > 1 || height > 1 else { continue }
            for x in 0..<256 where latch.lastWriterIsMosaic[x] {
                var color = raw[y * 256 + x]
                if x % width != 0 || y % height != 0 { color = latch.colors[x - x % width] }
                latch.colors[x] = color
                // The latched colour replaces the line buffer, but a pixel no OBJ wrote keeps priority
                // 0x7F and stays hidden; a transparent latch hides the pixel as well.
                let own = raw[y * 256 + x]
                color.visible = color.visible && own.visible
                color.priority = own.priority
                pixels[y * 256 + x] = color
            }
        }
        return pixels
    }

    fileprivate struct ObjectPixel: Equatable {
        var red = 0, green = 0, blue = 0
        var alphaA = 16, alphaB = 0
        var visible = false
        var mosaic = false
        var sourceVisible = true
        var priority = 3
    }
    private static func objectPixels(_ commands: [Command]) -> [ObjectPixel] {
        var pixels = [ObjectPixel](repeating: ObjectPixel(), count: 256 * 192)
        for command in commands.reversed() {
            visitPixels(command) { to, texture, from, sourceVisible in
                let index = to / 4
                guard !pixels[index].visible || command.bgPriority < pixels[index].priority else { return }
                // Transparent texels still participate in the horizontal latch.
                pixels[index] = ObjectPixel(red: ((Int(texture[from]) * 31 + 127) / 255) << 1,
                    green: ((Int(texture[from + 1]) * 31 + 127) / 255) << 1,
                    blue: ((Int(texture[from + 2]) * 31 + 127) / 255) << 1,
                    alphaA: command.alphaA, alphaB: command.alphaB, visible: texture[from + 3] > 0,
                    mosaic: command.mosaicSize != nil, sourceVisible: sourceVisible, priority: command.bgPriority)
            }
        }
        guard let size = commands.compactMap(\.mosaicSize).first else { return pixels }
        let width = max(1, min(16, Int(size.width)))
        for y in 0..<192 {
            var latch = ObjectPixel()
            for x in 0..<256 {
                let index = y * 256 + x, current = pixels[index]
                // GPU2D ApplySpriteMosaicX: screen-aligned counter, with a fresh
                // latch at a mosaic/non-mosaic boundary or a nearer BG priority.
                if x % width == 0 || !current.mosaic || !latch.mosaic || current.priority < latch.priority {
                    latch = current
                }
                pixels[index] = latch
                // The original raster keeps the destination transparent when its
                // unmosaicked texel never wrote an OBJ priority.
                if current.mosaic && !current.sourceVisible { pixels[index].visible = false }
            }
        }
        return pixels
    }

    /// The 80x80 Pokepic copy cell (a/0/0/8 member 77): six OBJs, in OAM order.
    private static let pokepicCopyCell = [
        (x: 0, y: 0, width: 64, height: 64), (x: 64, y: 0, width: 16, height: 32), (x: 64, y: 32, width: 16, height: 32),
        (x: 0, y: 64, width: 32, height: 16), (x: 32, y: 64, width: 32, height: 16), (x: 64, y: 64, width: 16, height: 16)
    ]

    private static func visitPixels(_ command: Command, body: (Int, [UInt8], Int, Bool) -> Void) {
        guard command.corners.count == 4, let texture = Bitmap(command.image) else { return }
        if let affine = command.doubleSizeAffine, let rotation = affine.rotation {
            // NNS: translate(position + pivot) · rotate · scale · translate(-pivot). The OBJ centre is
            // floored to a pixel; the double-size OBJ samples through the inverse matrix in 8.8.
            func floorDiv(_ a: Int, _ b: Int) -> Int { let q = a / b; return a % b != 0 && (a < 0) != (b < 0) ? q - 1 : q }
            let radians = Double((rotation & 0xffff) >> 4) * 2 * .pi / 4096
            let sine = Int((sin(radians) * 4096).rounded()), cosine = Int((cos(radians) * 4096).rounded())
            let scale = Int(affine.scale * 4096)
            let pa = floorDiv(cosine * 4096, scale) >> 4, pb = floorDiv(sine * 4096, scale) >> 4
            let pc = floorDiv(-sine * 4096, scale) >> 4, pd = pa
            let m00 = (cosine * scale) >> 12, m01 = (-sine * scale) >> 12, m10 = (sine * scale) >> 12, m11 = m00
            let pivotX = Int((affine.pivot.x / 2).rounded(.down)), pivotY = Int((affine.pivot.y / 2).rounded(.down))
            let vx = Int((affine.objectOffset.x / 2).rounded(.down)) - pivotX
            let vy = Int((affine.objectOffset.y / 2).rounded(.down)) - pivotY
            let centerX = ((Int((affine.center.x / 2).rounded(.down)) + pivotX) * 4096 + m00 * vx + m01 * vy) >> 12
            let centerY = ((Int((affine.center.y / 2).rounded(.down)) + pivotY) * 4096 + m10 * vx + m11 * vy) >> 12
            let width = texture.width, height = texture.height
            let x0 = max(0, centerX - width), x1 = min(256, centerX + width)
            let y0 = max(0, centerY - height), y1 = min(192, centerY + height)
            guard x0 < x1, y0 < y1 else { return }
            for y in y0..<y1 { for x in x0..<x1 {
                let dx = x - centerX, dy = y - centerY
                let sx = width / 2 + ((pa * dx + pb * dy) >> 8), sy = height / 2 + ((pc * dx + pd * dy) >> 8)
                guard (0..<width).contains(sx), (0..<height).contains(sy) else { continue }
                body((y * 256 + x) * 4, texture.bytes, (sy * width + sx) * 4, true)
            } }
            return
        }
        if let affine = command.doubleSizeAffine {
            // DS double-size OBJ samples at integer coordinates using inverse 8.8 coefficients.
            let xCenter = Int(affine.center.x / 2), yCenter = Int(affine.center.y / 2)
            // FX_Inv rounds the 20.12 reciprocal before it is narrowed to 8.8 (move 132 capture).
            func inverse(_ scale: Double) -> Int {
                Int((Double(4096 * 4096) / Double(Int(scale * 4096))).rounded()) >> 4
            }
            let inverseX = inverse(affine.scale)
            // A flipped OBJ gets the negated 20.12 coefficient narrowed by an arithmetic shift, so its
            // column step is one 8.8 unit larger in magnitude (moves 137 and 184 captures).
            let flippedInverseX = (-Int((Double(4096 * 4096) / Double(Int(affine.scale * 4096))).rounded())) >> 4
            let inverseY = inverse(affine.scaleY ?? affine.scale)
            // NNS transforms each OBJ's centre by the cell matrix and floors it to a pixel.
            let whole = 0..<texture.height
            let pieces = !affine.objects.isEmpty ? affine.objects
                : texture.width == 80 && texture.height == 80 ? pokepicCopyCell.map { (x: $0.x, y: $0.y, width: $0.width, height: $0.height, rows: whole) }
                : [(x: 0, y: 0, width: texture.width, height: texture.height, rows: whole)]
            let origin = affine.cellOrigin ?? (x: texture.width / 2, y: texture.height / 2)
            let scaleX = Int(affine.scale * 4096), scaleY = Int((affine.scaleY ?? affine.scale) * 4096)
            let pivotX = Int((affine.pivot.x / 2).rounded(.down)), pivotY = Int((affine.pivot.y / 2).rounded(.down))
            for (pieceIndex, piece) in pieces.enumerated() {
                let flipped = affine.flippedObjects.contains(pieceIndex)
                let column = affine.textureColumns.indices.contains(pieceIndex) ? affine.textureColumns[pieceIndex] : piece.x
                // The cell matrix scales about the pivot; each OBJ centre is floored after the transform.
                let pieceX = ((xCenter + pivotX) * 4096 + (piece.x + piece.width / 2 - origin.x - pivotX) * scaleX) >> 12
                let pieceY = ((yCenter + pivotY) * 4096 + (piece.y + piece.height / 2 - origin.y - pivotY) * scaleY) >> 12
                let x0 = max(0, pieceX - piece.width), x1 = min(256, pieceX + piece.width)
                let y0 = max(0, pieceY - piece.height), y1 = min(192, pieceY + piece.height)
                guard x0 < x1, y0 < y1 else { continue }
                for y in y0..<y1 {
                    let sy = piece.height / 2 + (((y - pieceY) * inverseY) >> 8)
                    guard (0..<piece.height).contains(sy), piece.rows.contains(piece.y + sy) else { continue }
                    for x in x0..<x1 {
                        let tileX = piece.width / 2 + (((x - pieceX) * (flipped ? flippedInverseX : inverseX)) >> 8)
                        guard (0..<piece.width).contains(tileX) else { continue }
                        let sx = flipped ? piece.width - 1 - tileX : tileX
                        body((y * 256 + x) * 4, texture.bytes, ((piece.y + sy) * texture.width + column + sx) * 4, true)
                    }
                }
            }
            return
        }
        let origin = command.corners[0], right = command.corners[1], bottom = command.corners[3]
        let ax = (right.x - origin.x) / 2, ay = (right.y - origin.y) / 2
        let bx = (bottom.x - origin.x) / 2, by = (bottom.y - origin.y) / 2
        let determinant = ax * by - ay * bx
        guard determinant != 0 else { return }
        let x0 = max(0, Int(floor(command.corners.map(\.x).min()! / 2)))
        let x1 = min(256, Int(ceil(command.corners.map(\.x).max()! / 2)))
        let objectTop = Int(floor(command.corners.map(\.y).min()! / 2))
        let y0 = max(0, objectTop)
        let y1 = min(192, Int(ceil(command.corners.map(\.y).max()! / 2)))
        guard x1 > x0, y1 > y0 else { return }
        for y in y0..<y1 { for x in x0..<x1 {
            let sampleY: Int
            if let size = command.mosaicSize {
                let height = max(1, min(16, Int(size.height)))
                // OBJMosaicLine is screen-aligned. If it precedes this object's
                // top, source DrawSprites clamps its local row to0.
                sampleY = max(objectTop, y - y % height)
            } else { sampleY = y }
            let dx = Double(x) + 0.5 - origin.x / 2, dy = Double(sampleY) + 0.5 - origin.y / 2
            let u = (dx * by - dy * bx) / determinant
            let v = (ax * dy - ay * dx) / determinant
            guard u >= 0, u < 1, v >= 0, v < 1 else { continue }
            let sx = min(texture.width - 1, Int(u * Double(texture.width)))
            let sy = min(texture.height - 1, Int(v * Double(texture.height)))
            let from = (sy * texture.width + sx) * 4, to = (y * 256 + x) * 4
            var sourceVisible = true
            if sampleY != y {
                let originalDY = Double(y) + 0.5 - origin.y / 2
                let originalU = (dx * by - originalDY * bx) / determinant
                let originalV = (ax * originalDY - ay * dx) / determinant
                sourceVisible = false
                if (0..<1).contains(originalU), (0..<1).contains(originalV) {
                    let originalX = min(texture.width - 1, Int(originalU * Double(texture.width)))
                    let originalY = min(texture.height - 1, Int(originalV * Double(texture.height)))
                    sourceVisible = texture.bytes[(originalY * texture.width + originalX) * 4 + 3] > 0
                }
            } else if command.mosaicSize != nil {
                sourceVisible = texture.bytes[from + 3] > 0
            }
            body(to, texture.bytes, from, sourceVisible)
        } }
    }

    private struct Bitmap {
        let width: Int, height: Int
        let bytes: [UInt8]
        init?(_ image: NSImage, width targetWidth: Int? = nil, height targetHeight: Int? = nil) {
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let w = targetWidth ?? cg.width, h = targetHeight ?? cg.height
            width = w; height = h
            var data = [UInt8](repeating: 0, count: w * h * 4)
            let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            let decoded = data.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info) else { return false }
                context.interpolationQuality = .none
                context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard decoded else { return nil }
            for offset in stride(from: 0, to: data.count, by: 4) {
                let alpha = Int(data[offset + 3])
                if alpha > 0 && alpha < 255 {
                    for c in 0..<3 { data[offset + c] = UInt8(min(255, (Int(data[offset + c]) * 255 + alpha / 2) / alpha)) }
                }
            }
            bytes = data
        }
    }

    private static func image(_ pixels: [UInt8]) -> NSImage? {
        var bytes = pixels
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = Int(bytes[offset + 3])
            for c in 0..<3 { bytes[offset + c] = UInt8((Int(bytes[offset + c]) * alpha + 127) / 255) }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: 256, height: 192, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: 1024, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: CGSize(width: 512, height: 384))
    }
}

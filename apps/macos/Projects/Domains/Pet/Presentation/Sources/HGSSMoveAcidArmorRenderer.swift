import AppKit

/// Samples the original copied80×80 picture in a transparent512×512 BG2 map.
/// Alpha-register compositing belongs to the scene's BG plane compositor.
@MainActor enum HGSSMoveAcidArmorRenderer {
    static func render(image: NSImage, frame: HGSSMoveAcidArmorTracks.Frame) -> NSImage? {
        guard let cg = image.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return nil }
        var source = [UInt8](repeating:0,count:80 * 80 * 4)
        let loaded = source.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data:bytes.baseAddress,width:80,height:80,bitsPerComponent:8,
                bytesPerRow:80 * 4,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(cg,in:CGRect(x:0,y:0,width:80,height:80))
            return true
        }
        guard loaded else { return nil }
        var output = [UInt8](repeating:0,count:256 * 192 * 4)
        for row in frame.rows where (0..<192).contains(row.destinationYDS) {
            let sourceY = (row.destinationYDS + row.sourceOffsetYDS) & 511
            guard sourceY < 80 else { continue }
            for x in 0..<256 {
                let sourceX = (x + row.sourceOffsetXDS) & 511
                guard sourceX < 80 else { continue }
                let from = (sourceY * 80 + sourceX) * 4
                let to = (row.destinationYDS * 256 + x) * 4
                output[to] = source[from]; output[to + 1] = source[from + 1]
                output[to + 2] = source[from + 2]; output[to + 3] = source[from + 3]
            }
        }
        guard let provider = CGDataProvider(data:Data(output) as CFData),
              let result = CGImage(width:256,height:192,bitsPerComponent:8,bitsPerPixel:32,
                bytesPerRow:256 * 4,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGBitmapInfo(rawValue:CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
                provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent) else { return nil }
        return NSImage(cgImage:result,size:CGSize(width:512,height:384))
    }
}

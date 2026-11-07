import AppKit
import Testing
@testable import PetPresentation

@MainActor struct HGSSMoveAcidArmorRendererTests {
    @Test func copiedPictureScrollWrapsThe512MapAndLeavesOtherTilesTransparent() throws {
        var pixels = [UInt8](repeating:0,count:80 * 80 * 4)
        pixels[0] = 255; pixels[3] = 255
        let last = (79 * 80 + 79) * 4
        pixels[last + 1] = 255; pixels[last + 3] = 255
        let provider = try #require(CGDataProvider(data:Data(pixels) as CFData))
        let cg = try #require(CGImage(width:80,height:80,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:320,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
            provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent))
        let frame = HGSSMoveAcidArmorTracks.Frame(rows:(0..<192).map {
            .init(destinationYDS:$0,sourceOffsetXDS:-24,sourceOffsetYDS:-54)
        },pictureOriginDS:CGPoint(x:24,y:54),blendAlphaA:8,blendAlphaB:8,hidesActor:true,completed:false)
        let image = try #require(HGSSMoveAcidArmorRenderer.render(image:NSImage(cgImage:cg,size:CGSize(width:80,height:80)),frame:frame))
        #expect(image.size == CGSize(width:512,height:384))
        let bitmap = NSBitmapImageRep(cgImage:try #require(image.cgImage(forProposedRect:nil,context:nil,hints:nil)))
        func pixel(_ x:Int,_ y:Int)->[UInt] {
            var result = [UInt](repeating:0,count:4); bitmap.getPixel(&result,atX:x,y:y); return result
        }
        #expect(pixel(24,54) == [255,0,0,255])
        #expect(pixel(103,133) == [0,255,0,255])
        #expect(pixel(23,54)[3] == 0 && pixel(104,133)[3] == 0)
        #expect(pixel(0,0)[3] == 0)
        let wrappedFrame = HGSSMoveAcidArmorTracks.Frame(rows:[
            .init(destinationYDS:0,sourceOffsetXDS:-512,sourceOffsetYDS:512)
        ],pictureOriginDS:.zero,blendAlphaA:0,blendAlphaB:31,hidesActor:true,completed:false)
        let wrapped = try #require(HGSSMoveAcidArmorRenderer.render(image:NSImage(cgImage:cg,size:CGSize(width:80,height:80)),frame:wrappedFrame))
        let wrappedBitmap = NSBitmapImageRep(cgImage:try #require(wrapped.cgImage(forProposedRect:nil,context:nil,hints:nil)))
        var wrappedPixel = [UInt](repeating:0,count:4)
        wrappedBitmap.getPixel(&wrappedPixel,atX:0,y:0)
        #expect(wrappedPixel == [255,0,0,255]) //register coefficients are not preblended
        let halfMapFrame = HGSSMoveAcidArmorTracks.Frame(rows:[
            .init(destinationYDS:0,sourceOffsetXDS:256,sourceOffsetYDS:0)
        ],pictureOriginDS:.zero,blendAlphaA:16,blendAlphaB:0,hidesActor:true,completed:false)
        let halfMap = try #require(HGSSMoveAcidArmorRenderer.render(image:NSImage(cgImage:cg,size:CGSize(width:80,height:80)),frame:halfMapFrame))
        let halfBitmap = NSBitmapImageRep(cgImage:try #require(halfMap.cgImage(forProposedRect:nil,context:nil,hints:nil)))
        var halfPixel = [UInt](repeating:0,count:4)
        halfBitmap.getPixel(&halfPixel,atX:0,y:0)
        #expect(halfPixel[3] == 0) //BG2 does not repeat at256DS


    }
}

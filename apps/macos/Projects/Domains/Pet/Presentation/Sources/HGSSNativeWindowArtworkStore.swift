import AppKit

@MainActor enum HGSSNativeWindowArtworkStore {
    private static var catalogs: [String: HGSSMoveObjectWindowTracks.Catalog] = [:]
    private static let images = NSCache<NSString, NSImage>()
    static func image(group: String, bundle: Bundle) -> NSImage? {
        if catalogs[bundle.bundlePath] == nil { catalogs[bundle.bundlePath] = HGSSMoveObjectWindowTracks.Catalog.load(bundle: bundle) }
        guard let artwork = catalogs[bundle.bundlePath]?.resources[group] else { return nil }
        let key = "\(bundle.bundlePath):\(artwork.image)" as NSString
        if let image = images.object(forKey: key) { return image }
        guard let url = bundle.url(forResource: artwork.image, withExtension: "png", subdirectory: "HGSSNativeWindowArtwork")
                ?? bundle.url(forResource: artwork.image, withExtension: "png"), let image = NSImage(contentsOf: url) else { return nil }
        images.countLimit = 12; images.setObject(image, forKey: key)
        return image
    }
}

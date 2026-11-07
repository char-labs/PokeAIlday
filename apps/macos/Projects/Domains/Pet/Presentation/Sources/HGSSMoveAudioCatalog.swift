import Foundation

struct HGSSMoveAudioCatalog: Decodable {
    struct Clip: Decodable {
        let file: String
        let sampleRate: Int
        let sampleCount: Int
        let duration: Double
        let loop: Bool
        let loopStart: Int?
        let loopEnd: Int?
        let volumeBaked: Bool?
    }
    struct Failure: Decodable { let kind: String; let id: Int; let error: String }
    let diagnostics: [Failure]
    let sourceSHA256: String
    let rendererLicense: String
    let sourceCommit: String
    let rendererCommit: String
    let limitations: [String]
    let sounds: [String: Clip]
    let cries: [String: Clip]
    let cryVariants: [String: Clip]?

    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource:"HGSSMoveAudio",withExtension:"json",subdirectory:"HGSSMoveAudio")
                ?? bundle.url(forResource:"HGSSMoveAudio",withExtension:"json"),
              let data = try? Data(contentsOf:url) else { return nil }
        return try? JSONDecoder().decode(Self.self,from:data)
    }
    static func url(file: String, bundle: Bundle) -> URL? {
        let name = (file as NSString).deletingPathExtension, suffix = (file as NSString).pathExtension
        return bundle.url(forResource:name,withExtension:suffix,subdirectory:"HGSSMoveAudio")
            ?? bundle.url(forResource:name,withExtension:suffix)
    }
}

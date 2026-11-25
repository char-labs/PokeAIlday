import CryptoKit
import Foundation

/// Authenticated envelope for local saves: `PKSV | version | keyID | salt | nonce | ciphertext | tag`.
/// A deterrent against direct file edits only; the key ships inside every app binary.
public struct LocalSaveCipher: Sendable {
    public enum Failure: Error, Equatable {
        case malformed
        case authenticationFailed
        case unsupportedFormat(Int)
        case unknownKey(Int)
    }

    public static let developmentKeyID: UInt8 = 0
    static let magic = Data("PKSV".utf8)
    static let formatVersion: UInt8 = 1
    static let keyLength = 32
    static let saltLength = 32
    static let nonceLength = 12
    static let tagLength = 16
    static let headerLength = magic.count + 2 + saltLength + nonceLength
    static let derivationInfo = Data("pokeailday.local-save.v1".utf8)

    /// Public development key for Debug builds and tests. Release builds never accept its keyID.
    public static let development = LocalSaveCipher(keyID: developmentKeyID, keyBytes: [
        0x50, 0x6f, 0x6b, 0x65, 0x41, 0x49, 0x6c, 0x64, 0x61, 0x79, 0x2d, 0x64, 0x65, 0x76, 0x2d, 0x6c,
        0x6f, 0x63, 0x61, 0x6c, 0x2d, 0x73, 0x61, 0x76, 0x65, 0x2d, 0x6b, 0x65, 0x79, 0x2d, 0x76, 0x31,
    ])

    public let keyID: UInt8
    private let masterKey: SymmetricKey

    public init(keyID: UInt8, keyBytes: [UInt8]) {
        precondition(keyBytes.count == Self.keyLength, "Local save keys are 256-bit.")
        self.keyID = keyID
        masterKey = SymmetricKey(data: keyBytes)
    }

    public static func isEnvelope(_ data: Data) -> Bool { data.starts(with: magic) }

    public func seal(_ plaintext: Data) throws -> Data {
        let salt = Data((0..<Self.saltLength).map { _ in UInt8.random(in: .min ... .max) })
        let nonce = AES.GCM.Nonce()
        let header = Self.magic + Data([Self.formatVersion, keyID]) + salt + Data(nonce)
        let box = try AES.GCM.seal(plaintext, using: fileKey(salt: salt), nonce: nonce, authenticating: header)
        return header + box.ciphertext + box.tag
    }

    public func open(_ data: Data) throws -> Data {
        guard Self.isEnvelope(data), data.count >= Self.headerLength + Self.tagLength else { throw Failure.malformed }
        let bytes = Data(data)
        let version = bytes[bytes.startIndex + Self.magic.count]
        guard version == Self.formatVersion else { throw Failure.unsupportedFormat(Int(version)) }
        let storedKeyID = bytes[bytes.startIndex + Self.magic.count + 1]
        guard storedKeyID == keyID else { throw Failure.unknownKey(Int(storedKeyID)) }
        let saltStart = bytes.startIndex + Self.magic.count + 2
        let salt = bytes[saltStart..<saltStart + Self.saltLength]
        let nonceStart = saltStart + Self.saltLength
        let header = bytes[bytes.startIndex..<nonceStart + Self.nonceLength]
        let body = bytes[(nonceStart + Self.nonceLength)...]
        do {
            let box = try AES.GCM.SealedBox(
                nonce: AES.GCM.Nonce(data: bytes[nonceStart..<nonceStart + Self.nonceLength]),
                ciphertext: body.dropLast(Self.tagLength), tag: body.suffix(Self.tagLength))
            return try AES.GCM.open(box, using: fileKey(salt: Data(salt)), authenticating: header)
        } catch {
            throw Failure.authenticationFailed
        }
    }

    private func fileKey(salt: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: masterKey, salt: salt, info: Self.derivationInfo,
                               outputByteCount: Self.keyLength)
    }
}

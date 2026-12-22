import CryptoKit
import Foundation

/// The phone's side of a Web Push subscription (RFC 8291). The server encrypts
/// each alert for these keys, so the relay and Apple only carry ciphertext.
public struct PushKeys: Codable, Equatable, Sendable {
    public var privateKey: Data
    public var auth: Data

    public init(privateKey: Data, auth: Data) {
        self.privateKey = privateKey
        self.auth = auth
    }

    public static func generate() -> PushKeys {
        PushKeys(
            privateKey: P256.KeyAgreement.PrivateKey().rawRepresentation,
            auth: SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        )
    }

    public enum DecryptionError: Error {
        case malformed
    }

    /// The JSON a SolidPing server stores as a `webpush` contact, the same shape
    /// a browser's `PushSubscription` serializes to.
    public func subscription(endpoint: URL) throws -> String {
        struct Subscription: Encodable {
            struct Keys: Encodable {
                var auth: String
                var p256dh: String
            }

            var endpoint: String
            var keys: Keys
        }
        let publicKey = try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey).publicKey
        let encoder = JSONEncoder()
        // Stable output: the server matches a contact on its exact value.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let value = Subscription(
            endpoint: endpoint.absoluteString,
            keys: .init(auth: auth.base64URL, p256dh: publicKey.x963Representation.base64URL)
        )
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    /// Decrypts an `aes128gcm` body (RFC 8188) made of a single record.
    public func decrypt(_ body: Data) throws -> Data {
        let bytes = Data(body)
        // salt (16) | record size (4) | key id length (1) | sender public key (65)
        let headerLength = 16 + 4 + 1 + 65
        guard bytes.count > headerLength + 16, bytes[20] == 65 else { throw DecryptionError.malformed }
        let salt = bytes[0 ..< 16]
        let senderKey = bytes[21 ..< headerLength]
        let record = bytes[headerLength...]

        let key = try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
        let secret = try key.sharedSecretFromKeyAgreement(with: .init(x963Representation: senderKey))
        let input = secret.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: auth,
            sharedInfo: Data("WebPush: info\0".utf8) + key.publicKey.x963Representation + senderKey,
            outputByteCount: 32
        )
        let contentKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: input, salt: salt,
            info: Data("Content-Encoding: aes128gcm\0".utf8), outputByteCount: 16
        )
        let nonce = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: input, salt: salt,
            info: Data("Content-Encoding: nonce\0".utf8), outputByteCount: 12
        ).withUnsafeBytes { Data($0) }

        let box = try AES.GCM.SealedBox(
            nonce: .init(data: nonce), ciphertext: record.dropLast(16), tag: record.suffix(16)
        )
        let padded = try AES.GCM.open(box, using: contentKey)
        // The last record ends with 0x02 followed by zero padding.
        guard let end = padded.lastIndex(where: { $0 != 0 }), padded[end] == 2 else {
            throw DecryptionError.malformed
        }
        return padded[..<end]
    }
}

/// The alert inside a push, as `webpush.Message` in the server writes it.
public struct PushMessage: Codable, Equatable, Sendable {
    public var title: String
    public var body: String
    public var url: String?
    public var event: String?
    public var incidentUid: String?
    public var critical: Bool?
}

/// Where a server posts the alerts of one device: the relay hosted by
/// solidping.io, which alone holds the Apple push key.
public enum PushRelay {
    public static func endpoint(deviceToken: Data, sandbox: Bool) -> URL {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        let environment = sandbox ? "sandbox" : "production"
        return URL(string: "https://solidping.io/api/v1/push/apns/\(environment)/\(token)")!
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL text: String) {
        let base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4))
    }
}

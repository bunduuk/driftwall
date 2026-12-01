import Foundation
import Network
import CryptoKit

// How the Mac and the iPhone app talk to each other. This file is used by both apps.
//
// - The Mac advertises itself over Bonjour (`_driftwallphone._tcp`), on the same Wi-Fi or directly
//   to a nearby phone (the same way AirDrop finds people), so the two do not need the same network
//   or the same iCloud account.
// - Pairing happens once: the Mac shows a QR code holding a one-time secret. The phone scans it, the
//   Mac asks you to allow that phone, and then gives it a secret of its own that is kept in each
//   device's Keychain.
// - Everything after the first few bytes is encrypted and authenticated with AES-GCM, using keys
//   made from that secret and fresh random numbers from each side. Nothing goes through iCloud or
//   the internet.

enum PhoneProtocol {
    static let service = "_driftwallphone._tcp"
    static let version = 1
    static let maxFrame = 16 * 1024 * 1024

    /// The Bonjour name the phone looks for after scanning the code.
    static func serviceName(for macID: String) -> String { "dw-" + String(macID.prefix(12)) }

    static func randomBytes(_ count: Int) -> Data {
        SymmetricKey(size: SymmetricKeySize(bitCount: count * 8)).withUnsafeBytes { Data($0) }
    }

    /// A file name that is safe whatever the picture id looks like.
    static func safeName(_ id: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let cleaned = String(id.map { allowed.contains($0) ? $0 : "_" }.prefix(80))
        return cleaned.isEmpty ? "picture" : cleaned
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL text: String) {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        self.init(base64Encoded: s)
    }
}

/// What the QR code holds.
struct PairingLink: Equatable {
    var macID: String
    var macName: String
    var secret: Data

    var text: String {
        var parts = URLComponents()
        parts.scheme = "driftwall"
        parts.host = "pair"
        parts.queryItems = [URLQueryItem(name: "m", value: macID),
                            URLQueryItem(name: "n", value: macName),
                            URLQueryItem(name: "k", value: secret.base64URL)]
        return parts.string ?? ""
    }

    init(macID: String, macName: String, secret: Data) {
        self.macID = macID
        self.macName = macName
        self.secret = secret
    }

    init?(text: String) {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "driftwall", parts.host == "pair",
              let m = parts.queryItems?.first(where: { $0.name == "m" })?.value, !m.isEmpty, m.count <= 64,
              let k = parts.queryItems?.first(where: { $0.name == "k" })?.value,
              let secret = Data(base64URL: k), secret.count == 32 else { return nil }
        macID = m
        macName = String((parts.queryItems?.first(where: { $0.name == "n" })?.value ?? "your Mac").prefix(80))
        self.secret = secret
    }
}

struct PhonePictureInfo: Codable, Hashable {
    var id: String
    var liked: Bool
}

/// One message, either way. Only the fields a given `type` needs are filled in.
///
/// phone to Mac: pair, sync, get, choose, like
/// Mac to phone: paired, list, picture, done, error
struct PhoneMessage: Codable {
    var type: String
    // who is asking
    var phoneID: String?
    var name: String?
    var model: String?
    var width: Int?
    var height: Int?
    // sync
    var limit: Int?
    var pictures: [PhonePictureInfo]?
    var now: String?
    // a picture, a choice, a heart
    var id: String?
    var liked: Bool?
    // pairing answer
    var secret: String?
    var macName: String?
    var macID: String?
    // trouble
    var error: String?
}

enum LinkFailure: LocalizedError {
    case closed, timeout, tooBig, refused, badMessage

    var errorDescription: String? {
        switch self {
        case .closed: return "The connection closed."
        case .timeout: return "No answer in time."
        case .tooBig: return "A message was too large."
        case .refused: return "The other side did not accept the connection."
        case .badMessage: return "A message could not be read."
        }
    }
}

/// Lets a continuation be resumed only once, whichever event arrives first.
final class LinkOnce: @unchecked Sendable {
    private var done = false
    private let lock = NSLock()
    func run(_ work: () -> Void) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { work() }
    }
}

extension NWConnection {
    /// Starts the connection and waits until it can be used.
    func linkReady(timeout: TimeInterval = 8) async throws {
        let once = LinkOnce()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            stateUpdateHandler = { state in
                switch state {
                case .ready: once.run { cont.resume() }
                case .failed(let error): once.run { cont.resume(throwing: error) }
                case .waiting(let error): once.run { cont.resume(throwing: error) }
                case .cancelled: once.run { cont.resume(throwing: LinkFailure.closed) }
                default: break
                }
            }
            start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { once.run { cont.resume(throwing: LinkFailure.timeout) } }
        }
    }

    /// Closes the connection after `seconds`, which also ends any read still waiting. Cancel the result when done.
    func armTimeout(_ seconds: TimeInterval) -> DispatchWorkItem {
        let item = DispatchWorkItem { [weak self] in self?.cancel() }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
        return item
    }

    func linkRead(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let data, data.count == count {
                    cont.resume(returning: data)
                } else {
                    cont.resume(throwing: LinkFailure.closed)
                }
            }
        }
    }

    func linkWrite(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            send(content: data, completion: .contentProcessed { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            })
        }
    }

    /// 4 bytes of length, then that many bytes.
    func linkWriteFrame(_ payload: Data) async throws {
        var length = UInt32(payload.count).bigEndian
        var out = Data(bytes: &length, count: 4)
        out.append(payload)
        try await linkWrite(out)
    }

    func linkReadFrame(max: Int) async throws -> Data {
        let head = try await linkRead(4)
        let length = Int(head.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian)
        guard length > 0, length <= max else { throw LinkFailure.tooBig }
        var body = Data()
        body.reserveCapacity(length)
        while body.count < length {
            body.append(try await linkRead(min(262_144, length - body.count)))
        }
        return body
    }
}

/// An encrypted, authenticated conversation over one connection.
final class SecureLink: @unchecked Sendable {
    let connection: NWConnection
    private let sendKey: SymmetricKey
    private let receiveKey: SymmetricKey
    private var sendCount: UInt64 = 0
    private var receiveCount: UInt64 = 0

    private struct Hello: Codable { var v: Int; var who: String; var nc: String }
    private struct Welcome: Codable { var ns: String }

    private init(_ connection: NWConnection, send: SymmetricKey, receive: SymmetricKey) {
        self.connection = connection
        sendKey = send
        receiveKey = receive
    }

    private static func keys(secret: Data, clientNonce: Data, serverNonce: Data) -> (c2s: SymmetricKey, s2c: SymmetricKey) {
        let base = SymmetricKey(data: secret)
        let salt = clientNonce + serverNonce
        let c2s = HKDF<SHA256>.deriveKey(inputKeyMaterial: base, salt: salt, info: Data("driftwall phone v1 c2s".utf8), outputByteCount: 32)
        let s2c = HKDF<SHA256>.deriveKey(inputKeyMaterial: base, salt: salt, info: Data("driftwall phone v1 s2c".utf8), outputByteCount: 32)
        return (c2s, s2c)
    }

    private static func nonce(_ count: UInt64) throws -> AES.GCM.Nonce {
        var data = Data(count: 4)
        var big = count.bigEndian
        data.append(Data(bytes: &big, count: 8))
        return try AES.GCM.Nonce(data: data)
    }

    /// The phone's side. `who` is "pair" for the first meeting, or the phone's own id afterwards.
    static func connect(_ connection: NWConnection, as who: String, secret: Data) async throws -> SecureLink {
        let clientNonce = PhoneProtocol.randomBytes(16)
        let hello = Hello(v: PhoneProtocol.version, who: who, nc: clientNonce.base64URL)
        try await connection.linkWriteFrame(try JSONEncoder().encode(hello))
        let frame = try await connection.linkReadFrame(max: 1024)
        guard let welcome = try? JSONDecoder().decode(Welcome.self, from: frame),
              let serverNonce = Data(base64URL: welcome.ns), serverNonce.count == 16 else { throw LinkFailure.badMessage }
        let k = keys(secret: secret, clientNonce: clientNonce, serverNonce: serverNonce)
        return SecureLink(connection, send: k.c2s, receive: k.s2c)
    }

    /// The Mac's side. `secretFor` gives the secret for who is asking, or nil to turn them away.
    static func accept(_ connection: NWConnection, secretFor: @Sendable (String) async -> Data?) async throws -> (SecureLink, String) {
        let frame = try await connection.linkReadFrame(max: 1024)
        guard let hello = try? JSONDecoder().decode(Hello.self, from: frame), hello.v == PhoneProtocol.version,
              hello.who.count <= 64,
              let clientNonce = Data(base64URL: hello.nc), clientNonce.count == 16,
              let secret = await secretFor(hello.who) else { throw LinkFailure.refused }
        let serverNonce = PhoneProtocol.randomBytes(16)
        try await connection.linkWriteFrame(try JSONEncoder().encode(Welcome(ns: serverNonce.base64URL)))
        let k = keys(secret: secret, clientNonce: clientNonce, serverNonce: serverNonce)
        return (SecureLink(connection, send: k.s2c, receive: k.c2s), hello.who)
    }

    func send(_ message: PhoneMessage, body: Data = Data()) async throws {
        let header = try JSONEncoder().encode(message)
        var length = UInt32(header.count).bigEndian
        var plain = Data(bytes: &length, count: 4)
        plain.append(header)
        plain.append(body)
        let box = try AES.GCM.seal(plain, using: sendKey, nonce: try Self.nonce(sendCount))
        sendCount += 1
        try await connection.linkWriteFrame(box.ciphertext + box.tag)
    }

    func receive(maxBody: Int = PhoneProtocol.maxFrame) async throws -> (PhoneMessage, Data) {
        let frame = try await connection.linkReadFrame(max: maxBody + 20_000)
        guard frame.count > 16 else { throw LinkFailure.badMessage }
        let box = try AES.GCM.SealedBox(nonce: try Self.nonce(receiveCount),
                                        ciphertext: frame.prefix(frame.count - 16), tag: frame.suffix(16))
        let plain = try AES.GCM.open(box, using: receiveKey)
        receiveCount += 1
        guard plain.count >= 4 else { throw LinkFailure.badMessage }
        let headerLength = Int(plain.prefix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian)
        guard headerLength > 0, 4 + headerLength <= plain.count,
              let message = try? JSONDecoder().decode(PhoneMessage.self, from: plain.subdata(in: 4..<(4 + headerLength)))
        else { throw LinkFailure.badMessage }
        return (message, plain.subdata(in: (4 + headerLength)..<plain.count))
    }
}

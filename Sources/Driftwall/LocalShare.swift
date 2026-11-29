import AppKit
import Network
import Security

/// A Mac you have paired with.
struct PairedDevice: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    /// A random secret both Macs agreed when pairing. Every picture must carry it, so another
    /// computer on the network cannot pretend to be this Mac just by copying its public id.
    var secret: String?
}

/// A Mac running Driftwall on the same network right now.
struct NearbyDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let endpoint: NWEndpoint
}

private struct Packet: Codable {
    var type: String            // "pair", "share" or "reply"
    var deviceID = ""
    var name = ""
    var code = ""
    var secret = ""
    var shareID = ""
    var sourceURL = ""
    var ext = "jpg"
    var size = 0                // bytes of picture that follow this packet
    var ok = false
}

private enum LinkError: LocalizedError {
    case closed, timeout, tooBig
    var errorDescription: String? {
        switch self {
        case .closed: return "The other Mac closed the connection"
        case .timeout: return "The other Mac did not answer"
        case .tooBig: return "That message was too large"
        }
    }
}

/// Lets a continuation be resumed only once, whichever event arrives first.
private final class Once: @unchecked Sendable {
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

private extension NWConnection {
    /// Starts the connection and waits until it is usable.
    func ready(timeout: TimeInterval = 8) async throws {
        let once = Once()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            stateUpdateHandler = { state in
                switch state {
                case .ready: once.run { cont.resume() }
                case .failed(let error): once.run { cont.resume(throwing: error) }
                case .waiting(let error): once.run { cont.resume(throwing: error) }
                case .cancelled: once.run { cont.resume(throwing: LinkError.closed) }
                default: break
                }
            }
            start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { once.run { cont.resume(throwing: LinkError.timeout) } }
        }
    }

    func read(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let data, data.count == count {
                    cont.resume(returning: data)
                } else {
                    cont.resume(throwing: LinkError.closed)
                }
            }
        }
    }

    func write(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            send(content: data, completion: .contentProcessed { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            })
        }
    }

    /// A packet is: 4 bytes (header length), the header as JSON, then `size` bytes of picture.
    func sendPacket(_ packet: Packet, body: Data = Data()) async throws {
        let header = try JSONEncoder().encode(packet)
        var length = UInt32(header.count).bigEndian
        var out = Data(bytes: &length, count: 4)
        out.append(header)
        out.append(body)
        try await write(out)
    }

    /// Reads only the header, so the caller can check who is sending before any picture is read.
    func receiveHeader() async throws -> Packet {
        let lengthData = try await read(4)
        let length = Int(lengthData.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian)
        guard length > 0, length < 16_384 else { throw LinkError.tooBig }
        return try JSONDecoder().decode(Packet.self, from: try await read(length))
    }

    func receiveBody(_ size: Int, max: Int) async throws -> Data {
        guard size >= 0, size <= max else { throw LinkError.tooBig }
        var body = Data()
        body.reserveCapacity(size)
        while body.count < size {
            body.append(try await read(min(262_144, size - body.count)))
        }
        return body
    }

    func receivePacket(maxBody: Int) async throws -> (Packet, Data) {
        let packet = try await receiveHeader()
        return (packet, try await receiveBody(packet.size, max: maxBody))
    }
}

/// Sharing between Macs on the same Wi-Fi, with no iCloud and no folder. Off until you switch it on.
///
/// Each Mac announces itself over Bonjour (`_driftwall._tcp`). You pair once: the other Mac shows
/// the same 4 digit code and asks you to allow it. After that, a picture goes straight from one Mac
/// to the other, and is only accepted from Macs you have paired with.
@MainActor
final class LocalShare: ObservableObject {
    static let shared = LocalShare()

    @Published var nearby: [NearbyDevice] = []
    @Published var pairingCode: String?          // shown while a pairing request waits for the other Mac

    private var listener: NWListener?
    private var browser: NWBrowser?
    private var promptOpen = false
    private var active = 0                       // connections being handled right now
    private let maxActive = 4
    private let maxBody = 80_000_000
    private var engine: Engine { Engine.shared }

    private init() {}

    var isOn: Bool { engine.settings.localSharing }
    var paired: [PairedDevice] { engine.settings.pairedDevices }
    /// Paired, and paired with a secret (older pairings without one must pair again).
    func isPaired(_ id: String) -> Bool { paired.contains { $0.id == id && !($0.secret ?? "").isEmpty } }

    private func secret(for id: String) -> String? { paired.first { $0.id == id }?.secret }

    /// Compares secrets without leaking how many characters matched.
    private func matches(_ a: String, _ b: String?) -> Bool {
        guard let b, !b.isEmpty else { return false }
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in x.indices { diff |= x[i] ^ y[i] }
        return diff == 0
    }

    private static func newSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Starts or stops listening to match the switch in Settings.
    func apply() {
        if isOn { startServices() } else { stopServices() }
    }

    private func startServices() {
        guard listener == nil else { return }
        let id = engine.settings.deviceID
        do {
            let listener = try NWListener(using: .tcp)
            let txt = NetService.data(fromTXTRecord: [
                "id": Data(id.utf8),
                "name": Data(engine.settings.deviceName.utf8),
            ])
            listener.service = NWListener.Service(name: "Driftwall-\(id.prefix(8))", type: "_driftwall._tcp", txtRecord: txt)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            engine.status = "Could not start nearby sharing: \(error.localizedDescription)"
        }

        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_driftwall._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in self?.update(results) }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private func stopServices() {
        listener?.cancel()
        browser?.cancel()
        listener = nil
        browser = nil
        nearby = []
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        var found: [String: NearbyDevice] = [:]
        for result in results {
            guard case .bonjour(let txt) = result.metadata,
                  let id = txt.dictionary["id"], id != engine.settings.deviceID, Net.isPlainID(id) else { continue }
            let name = String((txt.dictionary["name"] ?? "Another Mac").prefix(60))
            found[id] = NearbyDevice(id: id, name: name, endpoint: result.endpoint)
        }
        nearby = found.values.sorted { $0.name < $1.name }
        // Keep the names of paired Macs up to date.
        for device in nearby where isPaired(device.id) {
            if let index = engine.settings.pairedDevices.firstIndex(where: { $0.id == device.id }),
               engine.settings.pairedDevices[index].name != device.name {
                engine.settings.pairedDevices[index].name = device.name
            }
        }
    }

    // MARK: - Talking to another Mac

    /// Sends one packet, optionally with a picture, and returns the other Mac's answer.
    private func exchange(_ endpoint: NWEndpoint, _ packet: Packet, body: Data = Data()) async throws -> Packet {
        let connection = NWConnection(to: endpoint, using: .tcp)
        // Pairing waits for a person at the other end, so allow a couple of minutes, then give up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 150) { connection.cancel() }
        defer { connection.cancel() }
        try await connection.ready()
        try await connection.sendPacket(packet, body: body)
        let (reply, _) = try await connection.receivePacket(maxBody: 0)
        return reply
    }

    private func me(_ type: String) -> Packet {
        Packet(type: type, deviceID: engine.settings.deviceID, name: engine.settings.deviceName)
    }

    func pair(with device: NearbyDevice) {
        guard pairingCode == nil else { return }
        let code = String(format: "%04d", Int.random(in: 0..<10_000))
        let shared = Self.newSecret()
        pairingCode = code
        Task {
            defer { pairingCode = nil }
            do {
                var packet = me("pair")
                packet.code = code
                packet.secret = shared
                let reply = try await exchange(device.endpoint, packet)
                if reply.ok {
                    add(PairedDevice(id: device.id, name: device.name, secret: shared))
                    Navigation.shared.showToast("Paired with \(device.name)")
                } else {
                    Navigation.shared.showToast("\(device.name) did not accept")
                }
            } catch {
                Navigation.shared.showToast("Could not reach \(device.name)")
            }
        }
    }

    func unpair(_ id: String) {
        engine.settings.pairedDevices.removeAll { $0.id == id }
    }

    private func add(_ device: PairedDevice) {
        engine.settings.pairedDevices.removeAll { $0.id == device.id }
        engine.settings.pairedDevices.append(device)
    }

    /// Sends a picture to every paired Mac that is nearby. Returns false if there is none,
    /// so the caller can fall back to the shared folder or the share sheet.
    func sendToNearby(_ entry: LibraryEntry) -> Bool {
        guard isOn else { return false }
        let targets = nearby.filter { isPaired($0.id) }
        guard !targets.isEmpty else { return false }
        let url = engine.url(for: entry)
        guard let data = try? Data(contentsOf: url), data.count <= maxBody else {
            Navigation.shared.showToast("That picture is too large to send")
            return true
        }
        let shareID = UUID().uuidString
        let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
        Task {
            var names: [String] = []
            for target in targets {
                var packet = me("share")
                packet.secret = secret(for: target.id) ?? ""
                packet.shareID = shareID
                packet.sourceURL = entry.sourceURL
                packet.ext = ext
                packet.size = data.count
                if let reply = try? await exchange(target.endpoint, packet, body: data), reply.ok {
                    names.append(target.name)
                }
            }
            if names.isEmpty {
                Navigation.shared.showToast("Could not send. Is Driftwall open on the other Mac?")
            } else {
                engine.settings.shareLog.append(ShareRecord(id: shareID, entryID: entry.id, sentAt: Date(), deliveredAt: Date()))
                engine.settings.shareLog = Array(engine.settings.shareLog.suffix(300))
                Navigation.shared.showToast("Sent to \(names.joined(separator: " and "))")
            }
        }
        return true
    }

    // MARK: - Hearing from another Mac

    private func accept(_ connection: NWConnection) {
        // A few at a time: a flood of connections cannot use up memory.
        guard isOn, active < maxActive else { connection.cancel(); return }
        active += 1
        Task {
            // Nobody is allowed to hold a connection open for long.
            DispatchQueue.main.asyncAfter(deadline: .now() + 180) { connection.cancel() }
            defer { connection.cancel(); active -= 1 }
            do {
                try await connection.ready()
                let packet = try await connection.receiveHeader()
                var reply = me("reply")
                switch packet.type {
                case "pair":
                    reply.ok = askToPair(packet)
                case "share":
                    // Check who is sending before reading a single byte of the picture.
                    guard Net.isPlainID(packet.deviceID), isPaired(packet.deviceID),
                          matches(packet.secret, secret(for: packet.deviceID)),
                          packet.size > 0, packet.size <= maxBody else { break }
                    let body = try await connection.receiveBody(packet.size, max: maxBody)
                    reply.ok = receive(packet, body)
                default: break
                }
                try await connection.sendPacket(reply)
            } catch {
                // A dropped or half-finished connection is simply ignored.
            }
        }
    }

    /// Someone nearby wants to pair. You see the same code they see, then decide.
    private func askToPair(_ packet: Packet) -> Bool {
        let name = String(packet.name.prefix(60))
        // A new secret must be long and random, and the id plain.
        guard Net.isPlainID(packet.deviceID), packet.secret.count >= 32, packet.secret.count <= 128 else { return false }
        // Already paired and it knows our secret: just refresh the name.
        if isPaired(packet.deviceID), matches(packet.secret, secret(for: packet.deviceID)) {
            add(PairedDevice(id: packet.deviceID, name: name, secret: packet.secret))
            return true
        }
        let code = String(packet.code.filter(\.isNumber).prefix(4))
        guard !promptOpen, code.count == 4 else { return false }
        promptOpen = true
        defer { promptOpen = false }
        NSApp.activate(ignoringOtherApps: true)
        let allowed = Confirm.ask("Pair with \(name)?",
                                  "They want to send wallpapers to this Mac. Only allow it if their screen shows the code \(code).",
                                  button: "Pair")
        if allowed { add(PairedDevice(id: packet.deviceID, name: name, secret: packet.secret)) }
        return allowed
    }

    /// A picture from a paired Mac. It waits in the inbox until you add it or say not now.
    private func receive(_ packet: Packet, _ body: Data) -> Bool {
        guard isPaired(packet.deviceID), matches(packet.secret, secret(for: packet.deviceID)), !body.isEmpty else { return false }
        // Only a plain id is accepted, so a name can never point outside the inbox.
        let allowed = Set("0123456789abcdefABCDEF-")
        guard !packet.shareID.isEmpty, packet.shareID.count <= 40, packet.shareID.allSatisfy({ allowed.contains($0) }) else { return false }
        return Household.shared.receiveLocal(shareID: packet.shareID, from: packet.name, fromID: packet.deviceID,
                                             ext: packet.ext, sourceURL: packet.sourceURL, data: body)
    }
}

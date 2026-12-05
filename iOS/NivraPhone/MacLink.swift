import Foundation
import Network
import UIKit

enum MacError: LocalizedError {
    case notPaired, notFound, noLocalNetwork, noPictures, denied(String), failed(String)

    var errorDescription: String? {
        switch self {
        case .notPaired: return "Open Nivra and scan the code on your Mac first."
        case .notFound: return "Your Mac was not found. Check that Nivra is open on it, and that this phone is nearby or on the same Wi-Fi."
        case .noLocalNetwork: return "Nivra is not allowed to find your Mac. Turn on Local Network for Nivra in Settings, Privacy and Security, Local Network."
        case .noPictures: return "There are no wallpapers on this phone yet. Open Nivra near your Mac to fetch some."
        case .denied(let why): return why
        case .failed(let why): return why
        }
    }
}

private final class Flag: @unchecked Sendable { var value = false }

/// Finds the Mac and talks to it. No iCloud: the phone connects straight to the Mac over Wi-Fi, or directly when it is nearby.
enum MacLink {
    private static func parameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        return parameters
    }

    /// Looks for the Mac by the name it announces.
    static func find(macID: String, timeout: TimeInterval) async throws -> NWEndpoint {
        let target = PhoneProtocol.serviceName(for: macID)
        let browser = NWBrowser(for: .bonjour(type: PhoneProtocol.service, domain: nil), using: parameters())
        let once = LinkOnce()
        let denied = Flag()
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<NWEndpoint, Error>) in
            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    if case .service(let name, _, _, _) = result.endpoint, name == target {
                        once.run { browser.cancel(); cont.resume(returning: result.endpoint) }
                        return
                    }
                }
            }
            browser.stateUpdateHandler = { state in
                switch state {
                case .failed(let error):
                    once.run { browser.cancel(); cont.resume(throwing: MacError.failed(error.localizedDescription)) }
                case .waiting(let error):
                    // -65570 is "not allowed on the local network"
                    if case .dns(let code) = error, code == -65570 { denied.value = true }
                default:
                    break
                }
            }
            browser.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                once.run { browser.cancel(); cont.resume(throwing: denied.value ? MacError.noLocalNetwork : MacError.notFound) }
            }
        }
    }

    static func open(macID: String, who: String, secret: Data, findTimeout: TimeInterval) async throws -> SecureLink {
        let endpoint = try await find(macID: macID, timeout: findTimeout)
        let connection = NWConnection(to: endpoint, using: parameters())
        do {
            try await connection.linkReady(timeout: 8)
            return try await SecureLink.connect(connection, as: who, secret: secret)
        } catch {
            connection.cancel()
            throw error
        }
    }

    // MARK: Pairing

    /// Connects with the one-time code from the QR and asks the Mac to allow this phone.
    static func pair(_ code: PairingLink, phoneName: String) async throws {
        let link = try await open(macID: code.macID, who: "pair", secret: code.secret, findTimeout: 12)
        let timer = link.connection.armTimeout(130)
        defer { timer.cancel(); link.connection.cancel() }
        let size = Storage.screenSize
        try await link.send(PhoneMessage(type: "pair", phoneID: Storage.phoneID, name: phoneName,
                                         model: UIDevice.current.model, width: size.width, height: size.height))
        let (reply, _) = try await link.receive()
        guard reply.type == "paired", let text = reply.secret, let secret = Data(base64URL: text), secret.count == 32 else {
            throw MacError.denied(reply.error ?? "The Mac did not accept this phone.")
        }
        Storage.removeEverything()
        Storage.update { $0 = StoredState() }
        Storage.secret = secret
        Storage.phoneName = phoneName
        Storage.mac = PairedMac(macID: code.macID, name: reply.macName ?? code.macName)
    }

    // MARK: Syncing

    private static func session(overall: TimeInterval, findTimeout: TimeInterval) async throws -> SecureLink {
        guard let mac = Storage.mac, let secret = Storage.secret else { throw MacError.notPaired }
        let link = try await open(macID: mac.macID, who: Storage.phoneID, secret: secret, findTimeout: findTimeout)
        _ = link.connection.armTimeout(overall)   // closes by itself if something stalls; the work below closes it sooner
        return link
    }

    /// Sends the choices and hearts that were made while the Mac could not be reached.
    private static func flush(_ link: SecureLink) async throws {
        let state = Storage.state()
        if let id = state.pendingChoice {
            try await link.send(PhoneMessage(type: "choose", id: id))
            _ = try await link.receive()
            Storage.update { if $0.pendingChoice == id { $0.pendingChoice = nil } }
        }
        for (id, liked) in state.pendingLikes {
            try await link.send(PhoneMessage(type: "like", id: id, liked: liked))
            _ = try await link.receive()
            Storage.update { if $0.pendingLikes[id] == liked { $0.pendingLikes[id] = nil } }
        }
    }

    /// Gets the list from the Mac and fetches what is missing, then drops what is no longer wanted.
    static func sync(overall: TimeInterval = 300, findTimeout: TimeInterval = 8,
                     progress: ((Int, Int) -> Void)? = nil) async throws {
        let link = try await session(overall: overall, findTimeout: findTimeout)
        defer { link.connection.cancel() }
        try await flush(link)

        let size = Storage.screenSize
        try await link.send(PhoneMessage(type: "sync", name: Storage.phoneName, width: size.width, height: size.height,
                                         limit: Storage.keepCount))
        let (list, _) = try await link.receive()
        guard list.type == "list", let wanted = list.pictures else { throw MacError.failed(list.error ?? "The Mac gave an unexpected answer.") }

        // Hearts follow the Mac, except ones just made here that it has not heard about yet.
        let pendingLikes = Storage.state().pendingLikes
        func commit(finished: Bool) {
            Storage.update { state in
                state.pictures = wanted.compactMap { info in
                    FileManager.default.fileExists(atPath: Storage.url(for: info.id).path)
                        ? StoredPicture(id: info.id, liked: pendingLikes[info.id] ?? info.liked) : nil
                }
                if finished {
                    state.syncedAt = Date()
                    if state.pendingChoice == nil, let now = list.now, state.currentID != now,
                       FileManager.default.fileExists(atPath: Storage.url(for: now).path) {
                        state.currentID = now
                        state.currentBy = "mac"
                        state.currentAt = Date()
                    }
                }
            }
        }

        let missing = wanted.filter { !FileManager.default.fileExists(atPath: Storage.url(for: $0.id).path) }
        var done = 0
        progress?(0, missing.count)
        commit(finished: false)
        for info in missing {
            try await link.send(PhoneMessage(type: "get", id: info.id))
            let (reply, body) = try await link.receive()
            if reply.type == "picture", reply.id == info.id, !body.isEmpty, body.count < 12_000_000 {
                try? Storage.save(body, for: info.id)
            }
            done += 1
            // Saving the list every few pictures (not after each one) keeps a big first sync quick.
            if done % 5 == 0 { commit(finished: false) }
            progress?(done, missing.count)
        }
        commit(finished: true)

        // Keep the phone tidy: anything the Mac no longer lists goes.
        let keep = Set(wanted.map { PhoneProtocol.safeName($0.id) + ".jpg" })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: Storage.folder.path)) ?? [] where name.hasSuffix(".jpg") && !keep.contains(name) {
            try? FileManager.default.removeItem(at: Storage.folder.appendingPathComponent(name))
        }
        try? await link.send(PhoneMessage(type: "bye"))
    }

    /// Records a choice at once and tells the Mac if it can be reached; if not, the Mac hears next time.
    static func choose(_ id: String) async {
        Storage.update { state in
            state.currentID = id
            state.currentBy = "phone"
            state.currentAt = Date()
            state.pendingChoice = id
        }
        await push()
    }

    static func like(_ id: String, _ liked: Bool) async {
        Storage.update { state in
            if let index = state.pictures.firstIndex(where: { $0.id == id }) { state.pictures[index].liked = liked }
            state.pendingLikes[id] = liked
        }
        await push()
    }

    /// Tells the Mac about any waiting choice or hearts. Does nothing, and does not search, when there are none.
    /// Returns whether everything waiting reached the Mac (true too when nothing was waiting).
    @discardableResult
    static func push() async -> Bool {
        let state = Storage.state()
        guard state.pendingChoice != nil || !state.pendingLikes.isEmpty else { return true }
        guard let link = try? await session(overall: 12, findTimeout: 3) else { return false }
        defer { link.connection.cancel() }
        let sent = (try? await flush(link)) != nil
        try? await link.send(PhoneMessage(type: "bye"))
        return sent
    }
}

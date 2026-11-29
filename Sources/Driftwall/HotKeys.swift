import AppKit
import Carbon.HIToolbox

/// System-wide keyboard shortcuts: Control + Option + Command + a letter. No special permission needed.
final class HotKeys {
    static let shared = HotKeys()

    private var refs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private var actions: [UInt32: () -> Void] = [:]

    static let codes: [String: UInt32] = [
        "A": 0, "S": 1, "D": 2, "F": 3, "H": 4, "G": 5, "Z": 6, "X": 7, "C": 8, "V": 9, "B": 11,
        "Q": 12, "W": 13, "E": 14, "R": 15, "Y": 16, "T": 17, "O": 31, "U": 32, "I": 34, "P": 35,
        "L": 37, "J": 38, "K": 40, "N": 45, "M": 46,
    ]
    static var letters: [String] { codes.keys.sorted() }

    /// Returns false if a key is already taken by another app.
    @discardableResult
    func update(enabled: Bool, next: String, like: String) -> Bool {
        unregister()
        guard enabled else { return true }
        installHandlerIfNeeded()
        let nextOK = register(next, id: 1) { Task { @MainActor in await Engine.shared.next() } }
        let likeOK = register(like, id: 2) { Task { @MainActor in Engine.shared.likeCurrent() } }
        return nextOK && likeOK
    }

    private func register(_ letter: String, id: UInt32, action: @escaping () -> Void) -> Bool {
        guard let code = Self.codes[letter.uppercased()] else { return false }
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4457_4C4C), id: id)   // "DWLL"
        let status = RegisterEventHotKey(code, UInt32(controlKey | optionKey | cmdKey), hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs.append(ref)
        actions[id] = action
        return true
    }

    private func unregister() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs = []
        actions = [:]
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let which = hotKeyID.id
            DispatchQueue.main.async { HotKeys.shared.fire(which) }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }

    fileprivate func fire(_ id: UInt32) { actions[id]?() }
}

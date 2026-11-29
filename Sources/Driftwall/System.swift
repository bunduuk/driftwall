import AppKit
import IOKit.ps

/// A connected display, with a stable id.
struct DisplayInfo: Identifiable {
    let id: String
    let name: String
    let size: String
}

enum Displays {
    static func id(_ screen: NSScreen) -> String {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? screen.localizedName
    }

    static func all() -> [DisplayInfo] {
        NSScreen.screens.map { screen in
            DisplayInfo(
                id: id(screen),
                name: screen.localizedName,
                size: "\(Int(screen.frame.width * screen.backingScaleFactor)) x \(Int(screen.frame.height * screen.backingScaleFactor))"
            )
        }
    }
}

/// Sets the desktop picture on the given screens.
enum WallpaperSetter {
    static func set(_ url: URL, on screens: [NSScreen] = NSScreen.screens) throws {
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue),
            .allowClipping: NSNumber(value: true),
        ]
        for screen in screens {
            try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
        }
    }
}

/// Watches for the charger being plugged in or unplugged.
enum PowerMonitor {
    static var handler: ((Bool) -> Void)?   // true = now on AC power
    private static var last = onACPower()

    private static var started = false

    /// Desktop Macs, and Macs where the battery cannot be read, count as plugged in.
    static func onACPower() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return true }
        return (type as String) == "AC Power"
    }

    static func start() {
        guard !started else { return }
        started = true
        last = onACPower()
        let callback: IOPowerSourceCallbackType = { _ in
            let now = PowerMonitor.onACPower()
            if now != PowerMonitor.last {
                PowerMonitor.last = now
                PowerMonitor.handler?(now)
            }
        }
        guard let source = IOPSNotificationCreateRunLoopSource(callback, nil)?.takeRetainedValue() else { return }
        // Common modes, so it still arrives while a menu is open.
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
}

/// Tells us when the Mac wakes from sleep or the screen is unlocked.
enum WakeMonitor {
    static var handler: (() -> Void)?
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in handler?() }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { _ in handler?() }
    }
}

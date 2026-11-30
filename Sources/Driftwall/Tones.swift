import SwiftUI
import ImageIO

/// Colour families for the library filter, and how bright a picture is.
enum Tones {
    struct Family: Identifiable {
        let id: String
        let label: String
        let swatch: Color
    }

    static let families: [Family] = [
        Family(id: "red", label: "Red", swatch: WallColors.color("cc0000")),
        Family(id: "orange", label: "Orange", swatch: WallColors.color("ff9900")),
        Family(id: "yellow", label: "Yellow", swatch: WallColors.color("ffcc33")),
        Family(id: "green", label: "Green", swatch: WallColors.color("77cc33")),
        Family(id: "teal", label: "Teal", swatch: WallColors.color("66cccc")),
        Family(id: "blue", label: "Blue", swatch: WallColors.color("0066cc")),
        Family(id: "purple", label: "Purple", swatch: WallColors.color("663399")),
        Family(id: "pink", label: "Pink", swatch: WallColors.color("ea4c88")),
        Family(id: "dark", label: "Dark", swatch: WallColors.color("222222")),
        Family(id: "light", label: "Light", swatch: WallColors.color("eeeeee")),
        Family(id: "grey", label: "Grey", swatch: WallColors.color("999999")),
    ]

    /// Which family one of Wallhaven's colours belongs to.
    static func family(ofHex hex: String) -> String {
        let c = WallColors.rgb(hex)
        let r = c.r / 255, g = c.g / 255, b = c.b / 255
        let high = max(r, g, b), low = min(r, g, b)
        let delta = high - low
        let saturation = high == 0 ? 0 : delta / high
        if high < 0.22 { return "dark" }
        if saturation < 0.16 {
            if high > 0.82 { return "light" }
            return high < 0.35 ? "dark" : "grey"
        }
        var hue = 0.0
        if delta > 0 {
            if high == r {
                hue = 60 * ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if high == g {
                hue = 60 * ((b - r) / delta + 2)
            } else {
                hue = 60 * ((r - g) / delta + 4)
            }
        }
        if hue < 0 { hue += 360 }
        switch hue {
        case 15..<45: return "orange"
        case 45..<70: return "yellow"
        case 70..<165: return "green"
        case 165..<200: return "teal"
        case 200..<255: return "blue"
        case 255..<305: return "purple"
        case 305..<345: return "pink"
        default: return "red"
        }
    }

    /// Average brightness of a picture, 0 (black) to 1 (white). Reads a tiny copy, so it is quick.
    static func luma(of url: URL) -> Double? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 24,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = data.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var total = 0.0
        for i in 0..<(w * h) {
            total += 0.2126 * Double(data[i * 4]) + 0.7152 * Double(data[i * 4 + 1]) + 0.0722 * Double(data[i * 4 + 2])
        }
        return total / Double(w * h) / 255
    }
}

/// A small text box in an alert, for naming things.
enum TextPrompt {
    @MainActor
    static func ask(_ title: String, detail: String = "", placeholder: String = "", button: String = "OK") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

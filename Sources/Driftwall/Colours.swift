import SwiftUI
import ImageIO

/// Wallhaven's colour filter only knows these colours.
enum WallColors {
    static let hexes = [
        "660000", "990000", "cc0000", "cc3333", "ea4c88", "993399", "663399", "333399", "0066cc", "0099cc",
        "66cccc", "77cc33", "669900", "336600", "666600", "999900", "cccc33", "ffff00", "ffcc33", "ff9900",
        "ff6600", "cc6633", "996633", "663300", "000000", "999999", "cccccc", "ffffff", "424153",
    ]

    static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double) {
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        return (Double((value >> 16) & 255), Double((value >> 8) & 255), Double(value & 255))
    }

    static func color(_ hex: String) -> Color {
        let c = rgb(hex)
        return Color(red: c.r / 255, green: c.g / 255, blue: c.b / 255)
    }

    /// The Wallhaven colour closest to this one (0 to 255 per channel).
    private static let table: [(hex: String, r: Double, g: Double, b: Double)] = hexes.map {
        let c = rgb($0)
        return ($0, c.r, c.g, c.b)
    }

    static func nearest(r: Double, g: Double, b: Double) -> String {
        var best = hexes[0]
        var bestDistance = Double.greatestFiniteMagnitude
        for c in table {
            let hex = c.hex
            let d = (c.r - r) * (c.r - r) + (c.g - g) * (c.g - g) + (c.b - b) * (c.b - b)
            if d < bestDistance { bestDistance = d; best = hex }
        }
        return best
    }

    /// The main colour of a picture, as one of Wallhaven's colours. Vivid pixels count for more than dull ones.
    static func dominant(of url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 32,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = data.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }

        var weights: [String: Double] = [:]
        for i in 0..<(w * h) {
            let r = Double(data[i * 4]), g = Double(data[i * 4 + 1]), b = Double(data[i * 4 + 2])
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high == 0 ? 0 : (high - low) / high
            weights[nearest(r: r, g: g, b: b), default: 0] += 0.3 + saturation
        }
        return weights.max { $0.value < $1.value }?.key
    }
}

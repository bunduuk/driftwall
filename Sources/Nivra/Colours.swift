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
    /// Main colour and brightness (0 to 1) from a single small decode of the picture.
    static func analyse(_ url: URL) -> (String, Double)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 32,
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
        var weights: [String: Double] = [:]
        var total = 0.0
        for i in 0..<(w * h) {
            let r = Double(data[i * 4]), g = Double(data[i * 4 + 1]), b = Double(data[i * 4 + 2])
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high == 0 ? 0 : (high - low) / high
            weights[nearest(r: r, g: g, b: b), default: 0] += 0.3 + saturation
            total += 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        guard let hex = weights.max(by: { $0.value < $1.value })?.key else { return nil }
        return (hex, total / Double(w * h) / 255)
    }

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

extension WallColors {
    /// Plain names for Wallhaven's colours, so nobody has to read a hex code.
    static func name(_ hex: String) -> String {
        let names: [String: String] = [
            "660000": "Maroon", "990000": "Dark red", "cc0000": "Red", "cc3333": "Light red", "ea4c88": "Pink",
            "993399": "Purple", "663399": "Violet", "333399": "Indigo", "0066cc": "Blue", "0099cc": "Sky blue",
            "66cccc": "Aqua", "77cc33": "Lime", "669900": "Green", "336600": "Forest", "666600": "Olive",
            "999900": "Moss", "cccc33": "Lemon", "ffff00": "Yellow", "ffcc33": "Gold", "ff9900": "Orange",
            "ff6600": "Deep orange", "cc6633": "Copper", "996633": "Brown", "663300": "Dark brown",
            "000000": "Black", "999999": "Grey", "cccccc": "Silver", "ffffff": "White", "424153": "Slate",
        ]
        return names[hex] ?? "Custom"
    }
}

/// A colour button that opens a grid of round swatches. Hover one to see its name.
struct ColourPicker: View {
    @Binding var selection: String?
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(selection.map { WallColors.color($0) } ?? Color.white.opacity(0.15))
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                Text(selection.map { WallColors.name($0) } ?? "Any colour").font(Typo.small)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    selection = nil
                    open = false
                } label: {
                    Label("Any colour", systemImage: selection == nil ? "checkmark" : "circle.dashed")
                        .font(Typo.small)
                }
                .buttonStyle(.plain)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 8), count: 7), spacing: 8) {
                    ForEach(WallColors.hexes, id: \.self) { hex in
                        Button {
                            selection = hex
                            open = false
                        } label: {
                            Circle()
                                .fill(WallColors.color(hex))
                                .frame(width: 26, height: 26)
                                .overlay(Circle().stroke(Color.white.opacity(selection == hex ? 0.95 : 0.25),
                                                         lineWidth: selection == hex ? 2.5 : 1))
                        }
                        .buttonStyle(.plain)
                        .help(WallColors.name(hex))
                    }
                }
            }
            .padding(16)
        }
    }
}

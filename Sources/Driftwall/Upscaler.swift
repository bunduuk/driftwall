import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO

enum Images {
    static func pixelSize(_ url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }

    static func fileSize(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static let minWidth = 3840
    static let minHeight = 2160
}

/// Makes smaller pictures 4K, using only what macOS provides: a high quality resize and a light sharpen.
/// Nothing to install. It works well up to about double the size, which covers 1080p and 1440p sources.
enum Upscaler {
    /// Made once and reused. Intermediate results are not cached, which keeps memory low.
    static let context = CIContext(options: [.cacheIntermediates: false])

    enum UpscaleError: Error {
        case failed
        case tooSmall
    }

    /// The most a picture is enlarged. Beyond this it would look soft, so it is not used.
    static let maxScale = 2.1

    /// With the AI model a picture can be enlarged to four times its size and still look good.
    static let maxScaleWithAI = 4.1

    /// The extra sharpening chosen in Settings, added after a picture has been enlarged.
    static func extraSharpen(_ image: CIImage) -> CIImage {
        let amount = Enlarger.sharpness.value
        guard amount > 0 else { return image }
        let filter = CIFilter.unsharpMask()
        filter.inputImage = image
        filter.radius = 1.8
        filter.intensity = Float(amount)
        return filter.outputImage?.cropped(to: image.extent) ?? image
    }

    /// Upscales `input` so it is at least 3840 x 2160. Returns the new file; the input is removed.
    static func upscaleTo4K(_ input: URL, size: (width: Int, height: Int), model: String = "") async throws -> URL {
        try await Task.detached(priority: .utility) { () async throws -> URL in
            let needed = max(Double(Images.minWidth) / Double(size.width),
                             Double(Images.minHeight) / Double(size.height))
            let ai = Enlarger.active.value
            guard needed <= (ai == nil ? Upscaler.maxScale : Upscaler.maxScaleWithAI) else { throw UpscaleError.tooSmall }
            guard let image = CIImage(contentsOf: input, options: [.applyOrientationProperty: true]) else { throw UpscaleError.failed }

            // Slightly more than needed, so rounding never leaves it a pixel short.
            let scale = max(1, needed * 1.001)
            var enlarged: CIImage?
            if let ai {
                // The AI model if it is switched on. If it fails, the built-in enlarging takes over.
                enlarged = try? await AIEnlarger.shared.enlarge(image, with: ai, scaleTo: scale)
            }
            let result: CIImage
            if let enlarged {
                result = enlarged
            } else {
                guard needed <= Upscaler.maxScale else { throw UpscaleError.tooSmall }
                let resize = CIFilter.lanczosScaleTransform()
                resize.inputImage = image
                resize.scale = Float(scale)
                resize.aspectRatio = 1
                guard let large = resize.outputImage else { throw UpscaleError.failed }

                // Resizing softens edges a little: bring them back, gently.
                let sharpen = CIFilter.unsharpMask()
                sharpen.inputImage = large
                sharpen.radius = 1.6
                sharpen.intensity = 0.5
                guard let sharpened = sharpen.outputImage?.cropped(to: large.extent) else { throw UpscaleError.failed }
                result = sharpened
            }

            let output = input.deletingPathExtension().appendingPathExtension("4k.jpg")
            let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            try Upscaler.context.writeJPEGRepresentation(of: Upscaler.extraSharpen(result), to: output, colorSpace: space,
                                                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.93])

            guard let done = Images.pixelSize(output), done.width >= Images.minWidth, done.height >= Images.minHeight else {
                try? FileManager.default.removeItem(at: output)
                throw UpscaleError.tooSmall
            }
            try? FileManager.default.removeItem(at: input)
            return output
        }.value
    }
}

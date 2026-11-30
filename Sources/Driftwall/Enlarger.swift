import Foundation
import CoreML
import CoreImage
import CoreImage.CIFilterBuiltins

// The optional AI enlarger. Real-ESRGAN, converted to Core ML, downloaded once on request.
// Source: huggingface.co/VincentGOURBIN/RealESRGAN-CoreML (BSD-3-Clause, same licence as Real-ESRGAN).
// Nothing here is used unless the person switches it on. Without it, Driftwall enlarges as it always did.

enum EnlargeModel: String, CaseIterable, Identifiable {
    case fast, best

    var id: String { rawValue }
    var title: String { self == .fast ? "Fast" : "Best" }
    var sizeText: String { self == .fast ? "about 2 MB" : "about 31 MB" }
    var detail: String {
        self == .fast ? "Small and quick. A good all-round choice."
                      : "Sharper and slower. Best for the 4K look."
    }
    var expectedBytes: Int64 { self == .fast ? 2_400_000 : 32_500_000 }

    /// The files are pinned to the exact version that was checked, so they cannot change underneath the app.
    private var commit: String {
        self == .fast ? "f6a27905aacd7d04e6f47f15cc332059ce0970ba" : "f0923a5cda0ab504fb92e065341d475e840f5fe6"
    }
    private var fileName: String {
        self == .fast ? "RealESRGAN-x4v3.mlpackage.zip" : "RealESRGAN-x4plus.mlpackage.zip"
    }
    var downloadURL: URL {
        URL(string: "https://huggingface.co/VincentGOURBIN/RealESRGAN-CoreML/resolve/\(commit)/\(fileName)")!
    }
}

enum EnlargeError: LocalizedError {
    case download, tooBig, unzip, noPackage, unsupported(String)

    var errorDescription: String? {
        switch self {
        case .download: return "The download did not work. Check your connection and try again."
        case .tooBig: return "The file was bigger than expected, so it was not used."
        case .unzip: return "Could not unpack the download."
        case .noPackage: return "The download did not contain a model."
        case .unsupported(let why): return "This model cannot be used here. \(why)"
        }
    }
}

/// Read from any thread by the code that enlarges pictures.
final class ActiveModelBox: @unchecked Sendable {
    private let lock = NSLock()
    private var model: EnlargeModel?
    var value: EnlargeModel? {
        get { lock.lock(); defer { lock.unlock() }; return model }
        set { lock.lock(); model = newValue; lock.unlock() }
    }
}

/// How much extra sharpening to add after enlarging, readable from any thread.
final class SharpenBox: @unchecked Sendable {
    private let lock = NSLock()
    private var amount = 0.0
    var value: Double {
        get { lock.lock(); defer { lock.unlock() }; return amount }
        set { lock.lock(); amount = newValue; lock.unlock() }
    }
}

enum Enlarger {
    /// The model in use right now, or nil for the built-in enlarging.
    static let active = ActiveModelBox()

    /// Extra sharpening after enlarging. 0 is off.
    static let sharpness = SharpenBox()

    static let sharpenLevels: [(id: String, title: String, amount: Double)] = [
        ("off", "Off", 0), ("light", "Light", 0.4), ("medium", "Medium", 0.8), ("strong", "Strong", 1.3),
    ]

    static let folder: URL = {
        let dir = Store.root.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func compiledURL(_ model: EnlargeModel) -> URL {
        folder.appendingPathComponent(model.rawValue + ".mlmodelc", isDirectory: true)
    }

    static func isInstalled(_ model: EnlargeModel) -> Bool {
        FileManager.default.fileExists(atPath: compiledURL(model).path)
    }

    /// Works out which model, if any, should be used from the settings and what is downloaded.
    static func refresh(_ settings: AppSettings) {
        let chosen = EnlargeModel(rawValue: settings.enlargeModel) ?? .fast
        let model: EnlargeModel? = (settings.aiEnlarge && isInstalled(chosen)) ? chosen : nil
        active.value = model
        sharpness.value = sharpenLevels.first { $0.id == settings.enlargeSharpen }?.amount ?? 0
        Wallhaven.aiEnlarge.value = model != nil
    }
}

// MARK: - Downloading

/// Downloads one file and reports progress.
final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Double) -> Void
    private let limit: Int64
    private var continuation: CheckedContinuation<URL, Error>?
    private var task: URLSessionDownloadTask?
    private var session: URLSession?

    init(limit: Int64, progress: @escaping @Sendable (Double) -> Void) {
        self.limit = limit
        self.progress = progress
    }

    func download(_ url: URL) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
                continuation = cont
                let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
                self.session = session
                let task = session.downloadTask(with: url)
                self.task = task
                task.resume()
            }
        } onCancel: {
            self.task?.cancel()
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard let cont = continuation else { return }
        continuation = nil
        session?.finishTasksAndInvalidate()
        cont.resume(with: result)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > limit {
            downloadTask.cancel()
            return
        }
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : limit
        progress(min(1, Double(totalBytesWritten) / Double(total)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else {
            finish(.failure(EnlargeError.download))
            return
        }
        // The system deletes the file when this returns, so keep it somewhere of our own.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        do {
            try FileManager.default.moveItem(at: location, to: kept)
            finish(.success(kept))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as? URLError)?.code == .cancelled, task.countOfBytesReceived > limit {
            finish(.failure(EnlargeError.tooBig))
        } else {
            finish(.failure(error))
        }
    }
}

@MainActor
final class EnlargerModels: ObservableObject {
    static let shared = EnlargerModels()

    enum State: Equatable {
        case missing
        case downloading(Double)
        case preparing
        case installed
        case failed(String)
    }

    @Published private(set) var states: [EnlargeModel: State] = [:]
    private var jobs: [EnlargeModel: Task<Void, Never>] = [:]

    func state(for model: EnlargeModel) -> State {
        states[model] ?? (Enlarger.isInstalled(model) ? .installed : .missing)
    }

    func install(_ model: EnlargeModel) {
        guard jobs[model] == nil else { return }
        states[model] = .downloading(0)
        jobs[model] = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.run(model)
                self.states[model] = .installed
                // Having just asked for it, switch it on.
                Engine.shared.settings.enlargeModel = model.rawValue
                Engine.shared.settings.aiEnlarge = true
                Enlarger.refresh(Engine.shared.settings)
            } catch is CancellationError {
                self.states[model] = Enlarger.isInstalled(model) ? .installed : .missing
            } catch {
                if (error as? URLError)?.code == .cancelled {
                    self.states[model] = .missing
                } else {
                    self.states[model] = .failed(error.localizedDescription)
                }
            }
            self.jobs[model] = nil
        }
    }

    func cancel(_ model: EnlargeModel) {
        jobs[model]?.cancel()
    }

    func remove(_ model: EnlargeModel) {
        try? FileManager.default.removeItem(at: Enlarger.compiledURL(model))
        states[model] = .missing
        Task { await AIEnlarger.shared.forget(model) }
        Enlarger.refresh(Engine.shared.settings)
    }

    private func run(_ model: EnlargeModel) async throws {
        let fm = FileManager.default
        let work = Enlarger.folder.appendingPathComponent("work-" + model.rawValue, isDirectory: true)
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        // 1. Download.
        let downloader = FileDownloader(limit: model.expectedBytes * 3) { fraction in
            Task { @MainActor in EnlargerModels.shared.states[model] = .downloading(fraction) }
        }
        let zip = try await downloader.download(model.downloadURL)
        defer { try? fm.removeItem(at: zip) }
        try Task.checkCancellation()

        // 2. Unpack and turn it into a model this Mac can run.
        states[model] = .preparing
        let unpacked = work.appendingPathComponent("unpacked", isDirectory: true)
        try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
        try await Self.unzip(zip, to: unpacked)
        guard let package = Self.findPackage(in: unpacked) else { throw EnlargeError.noPackage }
        let compiled = try await MLModel.compileModel(at: package)
        let destination = Enlarger.compiledURL(model)
        try? fm.removeItem(at: destination)
        try fm.moveItem(at: compiled, to: destination)

        // 3. Make sure it really works before keeping it.
        do {
            try await AIEnlarger.shared.validate(model)
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
    }

    private static func unzip(_ zip: URL, to folder: URL) async throws {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", zip.path, folder.path]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw EnlargeError.unzip }
        }.value
    }

    private static func findPackage(in folder: URL) -> URL? {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in walker where url.pathExtension == "mlpackage" && !url.path.contains("__MACOSX") {
            return url
        }
        return nil
    }
}

// MARK: - Enlarging

/// Runs the model over a picture in overlapping tiles and puts the result back together.
/// Kept as an actor so only one picture is processed at a time, which keeps memory low.
actor AIEnlarger {
    static let shared = AIEnlarger()

    private enum Kind { case nchw, nhwc, chw }

    private struct Layout {
        let kind: Kind

        init?(shape: [Int]) {
            if shape.count == 4, shape[0] == 1, shape[1] == 3 { kind = .nchw }
            else if shape.count == 4, shape[0] == 1, shape[3] == 3 { kind = .nhwc }
            else if shape.count == 3, shape[0] == 3 { kind = .chw }
            else { return nil }
        }

        func size(_ shape: [Int]) -> (h: Int, w: Int) {
            switch kind {
            case .nchw: return (shape[2], shape[3])
            case .nhwc: return (shape[1], shape[2])
            case .chw: return (shape[1], shape[2])
            }
        }

        func offset(_ strides: [Int], c: Int, y: Int, x: Int) -> Int {
            switch kind {
            case .nchw: return c * strides[1] + y * strides[2] + x * strides[3]
            case .nhwc: return y * strides[1] + x * strides[2] + c * strides[3]
            case .chw: return c * strides[0] + y * strides[1] + x * strides[2]
            }
        }
    }

    private struct Loaded {
        let model: MLModel
        let inName: String
        let outName: String
        let inShape: [Int]
        let inLayout: Layout
        let dtype: MLMultiArrayDataType
        let tileH: Int
        let tileW: Int
        var scale: Int
    }

    private var cache: [EnlargeModel: Loaded] = [:]

    func forget(_ model: EnlargeModel) { cache[model] = nil }

    func validate(_ model: EnlargeModel) throws {
        cache[model] = nil
        _ = try load(model)
    }

    private func load(_ choice: EnlargeModel) throws -> Loaded {
        if let hit = cache[choice] { return hit }
        let config = MLModelConfiguration()
        config.computeUnits = .all
        let model = try MLModel(contentsOf: Enlarger.compiledURL(choice), configuration: config)
        let description = model.modelDescription
        let inputs = description.inputDescriptionsByName.keys.sorted()
        let outputs = description.outputDescriptionsByName.keys.sorted()
        guard inputs.count == 1, let inName = inputs.first, let outName = outputs.first,
              let inDescription = description.inputDescriptionsByName[inName] else {
            throw EnlargeError.unsupported("It does not have one input and one output.")
        }
        guard inDescription.type == .multiArray, let constraint = inDescription.multiArrayConstraint else {
            throw EnlargeError.unsupported("It takes an image, not numbers.")
        }
        let shape = constraint.shape.map { $0.intValue }
        guard let layout = Layout(shape: shape) else {
            throw EnlargeError.unsupported("Unexpected input shape \(shape).")
        }
        let (th, tw) = layout.size(shape)
        guard th >= 32, tw >= 32, th <= 1024, tw <= 1024 else {
            throw EnlargeError.unsupported("Unexpected tile size.")
        }
        var loaded = Loaded(model: model, inName: inName, outName: outName, inShape: shape, inLayout: layout,
                            dtype: constraint.dataType, tileH: th, tileW: tw, scale: 0)

        // One blank tile tells us how much bigger the answer is.
        let blank = [UInt8](repeating: 0, count: th * tw * 4)
        let output = try blank.withUnsafeBufferPointer { buffer -> MLMultiArray in
            let input = try makeInput(loaded, source: buffer.baseAddress!, width: tw, height: th, x0: 0, y0: 0)
            return try predict(loaded, input)
        }
        let outShape = output.shape.map { $0.intValue }
        guard let outLayout = Layout(shape: outShape) else {
            throw EnlargeError.unsupported("Unexpected output shape \(outShape).")
        }
        let (oh, _) = outLayout.size(outShape)
        guard oh % th == 0, (2...8).contains(oh / th) else {
            throw EnlargeError.unsupported("Unexpected output size.")
        }
        loaded.scale = oh / th
        cache[choice] = loaded
        return loaded
    }

    // Conversions for 16-bit floats, which Core ML models often use.
    /// Every 16-bit value turned into a normal number once, so reading the model's answer is a lookup.
    private static let halfTable: [Float] = (0...0xffff).map { halfToFloat(UInt16($0)) }

    private static func halfToFloat(_ h: UInt16) -> Float {
        let sign = UInt32(h & 0x8000) << 16
        let exponent = UInt32(h >> 10) & 0x1f
        let mantissa = UInt32(h & 0x3ff)
        var bits: UInt32
        if exponent == 0 {
            if mantissa == 0 {
                bits = sign
            } else {
                var m = mantissa
                var e: UInt32 = 113
                while m & 0x400 == 0 { m <<= 1; e -= 1 }
                m &= 0x3ff
                bits = sign | (e << 23) | (m << 13)
            }
        } else if exponent == 31 {
            bits = sign | 0x7f800000 | (mantissa << 13)
        } else {
            bits = sign | ((exponent + 112) << 23) | (mantissa << 13)
        }
        return Float(bitPattern: bits)
    }

    /// Only used for values from 0 to 1.
    private static func floatToHalf(_ f: Float) -> UInt16 {
        let bits = f.bitPattern
        let sign = UInt16((bits >> 16) & 0x8000)
        let exponent = Int((bits >> 23) & 0xff) - 127 + 15
        let mantissa = bits & 0x7fffff
        if exponent <= 0 { return sign }
        if exponent >= 31 { return sign | 0x7c00 }
        return sign | UInt16(exponent << 10) | UInt16(mantissa >> 13)
    }

    /// Fills one input tile from the picture. Places beyond the edge repeat the edge pixels.
    private func makeInput(_ m: Loaded, source: UnsafePointer<UInt8>, width: Int, height: Int,
                           x0: Int, y0: Int) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: m.inShape.map { NSNumber(value: $0) }, dataType: m.dtype)
        let strides = array.strides.map { $0.intValue }
        let count = array.count
        let layout = m.inLayout
        // One pointer for the whole tile, rather than looking it up for every value.
        let f32 = m.dtype == .float32 ? array.dataPointer.bindMemory(to: Float.self, capacity: count) : nil
        let f16 = m.dtype == .float16 ? array.dataPointer.bindMemory(to: UInt16.self, capacity: count) : nil
        let f64 = (f32 == nil && f16 == nil) ? array.dataPointer.bindMemory(to: Double.self, capacity: count) : nil
        let scale: Float = 1 / 255
        for y in 0..<m.tileH {
            let sy = min(max(y0 + y, 0), height - 1)
            let row = sy * width
            for x in 0..<m.tileW {
                let sx = min(max(x0 + x, 0), width - 1)
                let base = (row + sx) * 4
                for c in 0..<3 {
                    let value = Float(source[base + c]) * scale
                    let index = layout.offset(strides, c: c, y: y, x: x)
                    if let f32 { f32[index] = value }
                    else if let f16 { f16[index] = Self.floatToHalf(value) }
                    else if let f64 { f64[index] = Double(value) }
                }
            }
        }
        return array
    }

    private func predict(_ m: Loaded, _ input: MLMultiArray) throws -> MLMultiArray {
        let provider = try MLDictionaryFeatureProvider(dictionary: [m.inName: MLFeatureValue(multiArray: input)])
        let result = try m.model.prediction(from: provider)
        guard let output = result.featureValue(for: m.outName)?.multiArrayValue else {
            throw EnlargeError.unsupported("It did not give a picture back.")
        }
        return output
    }

    /// Enlarges `image` with the model, then resizes to `scale` times the original size.
    func enlarge(_ image: CIImage, with choice: EnlargeModel, scaleTo target: Double) throws -> CIImage {
        let m = try load(choice)
        let extent = image.extent.integral
        let w = Int(extent.width), h = Int(extent.height)
        guard w >= 16, h >= 16 else { throw EnlargeError.unsupported("The picture is too small.") }
        let s = m.scale
        guard w * s * h * s * 4 <= 700_000_000 else { throw EnlargeError.unsupported("The picture is too large.") }

        // The picture as plain pixels, top row first.
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        Upscaler.context.render(image, toBitmap: &pixels, rowBytes: w * 4, bounds: extent, format: .RGBA8, colorSpace: space)

        let outW = w * s, outH = h * s
        // Written straight into the buffer the picture is made from, so the large result is never copied.
        var result = Data(repeating: 255, count: outW * outH * 4)
        let pad = 12
        let stepX = m.tileW - 2 * pad, stepY = m.tileH - 2 * pad

        try pixels.withUnsafeBufferPointer { sourceBuffer in
            guard let source = sourceBuffer.baseAddress else { throw EnlargeError.unsupported("The picture is empty.") }
            try result.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
                guard let dest = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { throw EnlargeError.unsupported("Out of memory.") }
                var ty = 0
                while ty < h {
                    var tx = 0
                    while tx < w {
                        try Task.checkCancellation()
                        let coreW = min(stepX, w - tx), coreH = min(stepY, h - ty)
                        try autoreleasepool {
                            let input = try makeInput(m, source: source, width: w, height: h, x0: tx - pad, y0: ty - pad)
                            let output = try predict(m, input)
                            let outShape = output.shape.map { $0.intValue }
                            guard let outLayout = Layout(shape: outShape) else { throw EnlargeError.unsupported("Unexpected output.") }
                            let strides = output.strides.map { $0.intValue }
                            let count = output.count
                            let type = output.dataType
                            let f32 = type == .float32 ? output.dataPointer.bindMemory(to: Float.self, capacity: count) : nil
                            let f16 = type == .float16 ? output.dataPointer.bindMemory(to: UInt16.self, capacity: count) : nil
                            let f64 = (f32 == nil && f16 == nil) ? output.dataPointer.bindMemory(to: Double.self, capacity: count) : nil

                            for oy in 0..<(coreH * s) {
                                let rowStart = ((ty * s + oy) * outW + tx * s) * 4
                                for ox in 0..<(coreW * s) {
                                    let d = rowStart + ox * 4
                                    for c in 0..<3 {
                                        let index = outLayout.offset(strides, c: c, y: pad * s + oy, x: pad * s + ox)
                                        let value: Float
                                        if let f32 { value = f32[index] }
                                        else if let f16 { value = Self.halfTable[Int(f16[index])] }
                                        else { value = Float(f64![index]) }
                                        dest[d + c] = UInt8(min(max(value, 0), 1) * 255 + 0.5)
                                    }
                                }
                            }
                        }
                        tx += stepX
                    }
                    ty += stepY
                }
            }
        }
        pixels = []

        var big = CIImage(bitmapData: result, bytesPerRow: outW * 4,
                          size: CGSize(width: outW, height: outH), format: .RGBA8, colorSpace: space)
        let factor = target / Double(s)
        if abs(factor - 1) > 0.0005 {
            let resize = CIFilter.lanczosScaleTransform()
            resize.inputImage = big
            resize.scale = Float(factor)
            resize.aspectRatio = 1
            guard let scaled = resize.outputImage else { throw EnlargeError.unsupported("Could not resize.") }
            big = scaled
        }
        return big
    }
}

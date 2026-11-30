import SwiftUI
import Foundation
import CoreML
import CryptoKit
import ImageIO

// The optional "On this Mac" picture maker. SD-Turbo, converted to Core ML, downloaded once on request.
// Source: huggingface.co/keijiro-tk/coreml-sd-turbo (Apple's Core ML conversion of stabilityai/sd-turbo).
// Nothing here is used unless the person downloads it and picks "On this Mac" in Create.

// MARK: - The files

struct LocalFile {
    let path: String
    let size: Int64
    let sha: String?
}

enum LocalModel {
    /// Pinned to the exact version that was checked, so the files cannot change underneath the app.
    static let repo = "keijiro-tk/coreml-sd-turbo"
    static let commit = "8ab3c0d1cfde9324c46b59e6cede7e4acb50b451"
    private static let base = "original/compiled/"

    /// Sizes and checksums come from the repository listing at that version.
    static let files: [LocalFile] = [
        LocalFile(path: "TextEncoder.mlmodelc/analytics/coremldata.bin", size: 243, sha: "920ce4c4b8e64b36950857debdfb2c770c3cbfccdde2c7b5088411f96163e1e2"),
        LocalFile(path: "TextEncoder.mlmodelc/coremldata.bin", size: 933, sha: "74e23873394ad211ea22dcd3653e626f57353af8b938ffc07899daf1e44596a4"),
        LocalFile(path: "TextEncoder.mlmodelc/metadata.json", size: 2903, sha: nil),
        LocalFile(path: "TextEncoder.mlmodelc/model.mil", size: 361_735, sha: nil),
        LocalFile(path: "TextEncoder.mlmodelc/weights/weight.bin", size: 680_811_520, sha: "8d908cb3e7b049a90cc7034a3cb0401e0e39dddbf809c7d80dd8b4c717f62336"),
        LocalFile(path: "Unet.mlmodelc/analytics/coremldata.bin", size: 243, sha: "46784d0d79d744b18b3c6dbc0f0c96d240d21a89a61ff37ca11114a48bf8f855"),
        LocalFile(path: "Unet.mlmodelc/coremldata.bin", size: 1_366, sha: "f5798236e063a304a3ac0cfa3aea151db8ef75eca82cda9304da96e28f558636"),
        LocalFile(path: "Unet.mlmodelc/metadata.json", size: 3_858, sha: nil),
        LocalFile(path: "Unet.mlmodelc/model.mil", size: 927_168, sha: nil),
        LocalFile(path: "Unet.mlmodelc/weights/weight.bin", size: 1_731_897_216, sha: "bb20f6bf1733f790d19887ad6254714eeca950528b42d48b583f5c54320543fe"),
        LocalFile(path: "VAEDecoder.mlmodelc/analytics/coremldata.bin", size: 243, sha: "6ba66996567b4c732d4c966b356dc9f02b9a1d864ac07fd27298c0f32928c4ee"),
        LocalFile(path: "VAEDecoder.mlmodelc/coremldata.bin", size: 860, sha: "d1d8d86168bf12660dafd6a0c17ebba7ea909d78c149ba367aabbd2f4740a79d"),
        LocalFile(path: "VAEDecoder.mlmodelc/metadata.json", size: 2_665, sha: nil),
        LocalFile(path: "VAEDecoder.mlmodelc/model.mil", size: 186_497, sha: nil),
        LocalFile(path: "VAEDecoder.mlmodelc/weights/weight.bin", size: 98_993_280, sha: "e56ea51637e17c1b8cdf4264e8f08314a38ff199ea77ea19f305d307632b553c"),
        LocalFile(path: "vocab.json", size: 862_328, sha: nil),
        LocalFile(path: "merges.txt", size: 524_657, sha: nil),
    ]

    static var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }

    static func url(_ file: LocalFile) -> URL {
        URL(string: "https://huggingface.co/\(repo)/resolve/\(commit)/\(base)\(file.path)")!
    }

    static var folder: URL { Enlarger.folder.appendingPathComponent("SDTurbo", isDirectory: true) }
    static var partFolder: URL { Enlarger.folder.appendingPathComponent("SDTurbo-download", isDirectory: true) }

    /// The folder only exists once every file has arrived and been checked.
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent("merges.txt").path)
    }
}

enum LocalError: LocalizedError {
    case notInstalled, space, badFile(String), tokenizer, failed(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled: return "Download the picture model first. It is in Create, under AI wallpapers."
        case .space: return "There is not enough free space for the download (about 2.5 GB)."
        case .badFile(let name): return "A downloaded file did not check out (\(name)). Press Download to try again."
        case .tokenizer: return "Could not read the word lists that came with the model."
        case .failed(let why): return "Could not make the picture. \(why)"
        }
    }
}

// MARK: - Downloading

@MainActor
final class LocalModels: ObservableObject {
    static let shared = LocalModels()

    enum State: Equatable {
        case missing
        case downloading(Double)
        case installed
        case failed(String)
    }

    @Published private(set) var state: State = LocalModel.isInstalled ? .installed : .missing
    private var job: Task<Void, Never>?

    func install() {
        guard job == nil else { return }
        state = .downloading(0)
        job = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.run()
                self.state = .installed
                // Having just asked for it, use it.
                Engine.shared.settings.aiEngine = AIEngine.local.rawValue
            } catch is CancellationError {
                self.state = LocalModel.isInstalled ? .installed : .missing
            } catch {
                if (error as? URLError)?.code == .cancelled {
                    self.state = LocalModel.isInstalled ? .installed : .missing
                } else {
                    self.state = .failed(error.localizedDescription)
                }
            }
            self.job = nil
        }
    }

    func cancel() { job?.cancel() }

    func remove() {
        job?.cancel()
        Task { await LocalPainter.shared.forget() }
        try? FileManager.default.removeItem(at: LocalModel.folder)
        try? FileManager.default.removeItem(at: LocalModel.partFolder)
        state = .missing
    }

    private static func size(of url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return (attributes[.size] as? NSNumber)?.int64Value
    }

    nonisolated private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 8 * 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func run() async throws {
        let fm = FileManager.default
        let part = LocalModel.partFolder
        try fm.createDirectory(at: part, withIntermediateDirectories: true)
        let total = LocalModel.totalBytes

        // Files that arrived on an earlier try (and passed their checks then) are kept, so a broken download can carry on.
        var have: Int64 = 0
        for file in LocalModel.files where Self.size(of: part.appendingPathComponent(file.path)) == file.size { have += file.size }

        let free = (try? Enlarger.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
        if let free, free < (total - have) + 600_000_000 { throw LocalError.space }

        var done: Int64 = 0
        for file in LocalModel.files {
            try Task.checkCancellation()
            let destination = part.appendingPathComponent(file.path)
            if Self.size(of: destination) == file.size {
                done += file.size
                state = .downloading(min(1, Double(done) / Double(total)))
                continue
            }
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

            let before = done
            let downloader = FileDownloader(limit: file.size + 2_000_000) { fraction in
                let overall = (Double(before) + fraction * Double(file.size)) / Double(total)
                Task { @MainActor in
                    if case .downloading = LocalModels.shared.state { LocalModels.shared.state = .downloading(min(1, overall)) }
                }
            }
            let temp = try await downloader.download(LocalModel.url(file))
            defer { try? fm.removeItem(at: temp) }
            try Task.checkCancellation()

            guard Self.size(of: temp) == file.size else { throw LocalError.badFile(file.path) }
            if let expected = file.sha {
                let actual = try await Task.detached(priority: .utility) { try LocalModels.sha256(of: temp) }.value
                guard actual == expected else { throw LocalError.badFile(file.path) }
            }
            try? fm.removeItem(at: destination)
            try fm.moveItem(at: temp, to: destination)
            done += file.size
        }

        // Everything is here and checked: put it where the app looks.
        try? fm.removeItem(at: LocalModel.folder)
        try fm.moveItem(at: part, to: LocalModel.folder)
    }
}

// MARK: - Half precision numbers (the model uses them)

enum Half {
    static func toFloat(_ h: UInt16) -> Float {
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

    /// Any value, rounded to the nearest.
    static func fromFloat(_ f: Float) -> UInt16 {
        let bits = f.bitPattern
        let sign = UInt16((bits >> 16) & 0x8000)
        let rawExponent = Int((bits >> 23) & 0xff)
        var mantissa = bits & 0x7fffff
        if rawExponent == 0xff { return sign | 0x7c00 | (mantissa != 0 ? 0x200 : 0) }
        let exponent = rawExponent - 127 + 15
        if exponent >= 31 { return sign | 0x7c00 }
        if exponent <= 0 {
            if exponent < -10 { return sign }
            mantissa |= 0x800000
            let shift = UInt32(14 - exponent)
            var half = UInt16(mantissa >> shift)
            if (mantissa >> (shift - 1)) & 1 == 1 { half += 1 }
            return sign | half
        }
        var half = sign | UInt16(exponent << 10) | UInt16(mantissa >> 13)
        if mantissa & 0x1000 != 0 { half += 1 }
        return half
    }
}

// MARK: - Turning words into numbers

/// The CLIP word splitter the model was trained with (byte-pair encoding).
struct ClipTokenizer {
    private let vocab: [String: Int]
    private let ranks: [String: Int]
    private let byteMap: [UInt8: String]
    private let regex: NSRegularExpression
    private let start: Int
    private let end: Int
    private let pad: Int

    init(vocab vocabURL: URL, merges mergesURL: URL) throws {
        guard let table = try? JSONDecoder().decode([String: Int].self, from: Data(contentsOf: vocabURL)),
              let text = try? String(contentsOf: mergesURL, encoding: .utf8),
              let regex = try? NSRegularExpression(
                pattern: "<\\|startoftext\\|>|<\\|endoftext\\|>|'s|'t|'re|'ve|'m|'ll|'d|[\\p{L}]+|[\\p{N}]|[^\\s\\p{L}\\p{N}]+")
        else { throw LocalError.tokenizer }
        vocab = table
        self.regex = regex
        var ranks: [String: Int] = [:]
        for line in text.split(separator: "\n") where !line.hasPrefix("#version") {
            let pair = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !pair.isEmpty, ranks[pair] == nil { ranks[pair] = ranks.count }
        }
        self.ranks = ranks
        byteMap = Self.makeByteMap()
        start = table["<|startoftext|>"] ?? 49406
        end = table["<|endoftext|>"] ?? 49407
        // This model's text encoder pads with "!".
        pad = table["!"] ?? 0
    }

    /// Plain letters and symbols stand for themselves; every other byte gets a printable stand-in.
    private static func makeByteMap() -> [UInt8: String] {
        var bytes = Array(33...126) + Array(161...172) + Array(174...255)
        var chars = bytes
        var extra = 0
        for b in 0..<256 where !bytes.contains(b) {
            bytes.append(b)
            chars.append(256 + extra)
            extra += 1
        }
        var map: [UInt8: String] = [:]
        for (b, c) in zip(bytes, chars) {
            if let scalar = UnicodeScalar(UInt32(c)) { map[UInt8(b)] = String(Character(scalar)) }
        }
        return map
    }

    private func bpe(_ token: String) -> [String] {
        var word = token.unicodeScalars.map { String($0) }
        guard !word.isEmpty else { return [] }
        word[word.count - 1] += "</w>"
        while word.count > 1 {
            var best: (rank: Int, index: Int)?
            for i in 0..<(word.count - 1) {
                if let rank = ranks[word[i] + " " + word[i + 1]], best == nil || rank < best!.rank {
                    best = (rank, i)
                }
            }
            guard let pair = best else { break }
            let first = word[pair.index], second = word[pair.index + 1]
            var merged: [String] = []
            var i = 0
            while i < word.count {
                if i < word.count - 1, word[i] == first, word[i + 1] == second {
                    merged.append(first + second)
                    i += 2
                } else {
                    merged.append(word[i])
                    i += 1
                }
            }
            word = merged
        }
        return word
    }

    /// The numbers for a prompt, always `length` of them.
    func encode(_ text: String, length: Int = 77) -> [Int] {
        let cleaned = text.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let ns = cleaned as NSString
        var ids: [Int] = []
        for match in regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length)) {
            let piece = ns.substring(with: match.range)
            let mapped = piece.utf8.map { byteMap[$0] ?? "" }.joined()
            for token in bpe(mapped) {
                if let id = vocab[token] { ids.append(id) }
            }
        }
        var out = [start] + Array(ids.prefix(length - 2)) + [end]
        while out.count < length { out.append(pad) }
        return out
    }
}

// MARK: - Making a picture

/// One step of SD-Turbo: words to numbers, noise to a picture, numbers to pixels.
/// An actor, so only one picture is made at a time, which keeps memory low.
actor LocalPainter {
    static let shared = LocalPainter()

    private var tokenizer: ClipTokenizer?

    /// The three models stay loaded for a short while after a picture, so making several in a row does not
    /// read 2.5 GB from disk each time. After that they are let go, so the memory comes back.
    private var models: [String: MLModel] = [:]
    private var unload: Task<Void, Never>?
    private static let keepLoaded: UInt64 = 90

    private func keepForAWhile() {
        unload?.cancel()
        unload = Task {
            try? await Task.sleep(nanoseconds: Self.keepLoaded * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self.releaseModels()
        }
    }

    private func releaseModels() {
        models = [:]
        unload = nil
    }

    /// Lets go of everything at once, for example when the download is removed.
    func forget() {
        unload?.cancel()
        releaseModels()
        tokenizer = nil
    }

    private static let side = 512
    private static let latent = 64

    /// The noise level at the one step SD-Turbo takes.
    private static let sigma: Double = {
        let low = 0.00085.squareRoot(), high = 0.012.squareRoot()
        var cumulative = 1.0
        for i in 0..<1000 {
            let root = low + (high - low) * Double(i) / 999
            cumulative *= 1 - root * root
        }
        return ((1 - cumulative) / cumulative).squareRoot()
    }()

    /// A 512 x 512 PNG for the prompt.
    func image(prompt: String) throws -> Data {
        guard LocalModel.isInstalled else { throw LocalError.notInstalled }
        let folder = LocalModel.folder
        if tokenizer == nil {
            tokenizer = try ClipTokenizer(vocab: folder.appendingPathComponent("vocab.json"),
                                          merges: folder.appendingPathComponent("merges.txt"))
        }
        guard let tokenizer else { throw LocalError.tokenizer }
        let ids = tokenizer.encode(prompt)
        unload?.cancel()
        defer { keepForAWhile() }

        do {
            let hidden = try textStates(ids, folder: folder)
            try Task.checkCancellation()
            let clean = try denoise(hidden, folder: folder)
            try Task.checkCancellation()
            let pixels = try decode(clean, folder: folder)
            return try Self.png(pixels, side: Self.side)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as LocalError {
            throw error
        } catch {
            throw LocalError.failed(error.localizedDescription)
        }
    }

    // MARK: Pieces

    private func load(_ name: String, in folder: URL) throws -> MLModel {
        if let hit = models[name] { return hit }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndGPU
        let model = try MLModel(contentsOf: folder.appendingPathComponent(name + ".mlmodelc", isDirectory: true),
                                configuration: configuration)
        models[name] = model
        return model
    }

    /// Reads any number type from an array by its position in memory.
    private static func reader(_ array: MLMultiArray) -> (Int) -> Float {
        let count = max(array.count, 1)
        switch array.dataType {
        case .float32:
            let p = array.dataPointer.bindMemory(to: Float.self, capacity: count)
            return { p[$0] }
        case .float16:
            let p = array.dataPointer.bindMemory(to: UInt16.self, capacity: count)
            return { Half.toFloat(p[$0]) }
        default:
            let p = array.dataPointer.bindMemory(to: Double.self, capacity: count)
            return { Float(p[$0]) }
        }
    }

    private static func strides(_ array: MLMultiArray) -> [Int] { array.strides.map { $0.intValue } }

    /// 77 word numbers in, 77 x 1024 numbers out, one row per word.
    private func textStates(_ ids: [Int], folder: URL) throws -> [Float] {
        let model = try load("TextEncoder", in: folder)
        let input = try MLMultiArray(shape: [1, 77], dataType: .float32)
        let inStrides = Self.strides(input)
        let pointer = input.dataPointer.bindMemory(to: Float.self, capacity: input.count)
        for i in 0..<77 { pointer[i * inStrides[1]] = Float(ids[i]) }

        let result = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_ids": MLFeatureValue(multiArray: input)]))
        guard let output = result.featureValue(for: "last_hidden_state")?.multiArrayValue,
              output.shape.map({ $0.intValue }) == [1, 77, 1024] else { throw LocalError.failed("The text model answered in a shape I did not expect.") }
        let read = Self.reader(output)
        let s = Self.strides(output)
        var values = [Float](repeating: 0, count: 77 * 1024)
        for word in 0..<77 {
            for d in 0..<1024 { values[word * 1024 + d] = read(word * s[1] + d * s[2]) }
        }
        return values
    }

    /// Normal random numbers, two at a time.
    private static func noise(_ count: Int) -> [Float] {
        var generator = SystemRandomNumberGenerator()
        var out: [Float] = []
        out.reserveCapacity(count + 1)
        while out.count < count {
            let u1 = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &generator)
            let u2 = Double.random(in: 0..<1, using: &generator)
            let r = (-2 * log(u1)).squareRoot()
            out.append(Float(r * cos(2 * Double.pi * u2)))
            out.append(Float(r * sin(2 * Double.pi * u2)))
        }
        return Array(out.prefix(count))
    }

    /// Starts from pure noise and takes the single step that SD-Turbo needs. Returns the clean latent.
    private func denoise(_ hidden: [Float], folder: URL) throws -> [Float] {
        let model = try load("Unet", in: folder)
        let n = Self.latent
        let sigma = Float(Self.sigma)
        let cells = 4 * n * n
        let start = Self.noise(cells).map { $0 * sigma }
        let inputScale = 1 / (sigma * sigma + 1).squareRoot()

        // Both rows of the batch hold the same thing: SD-Turbo does not need the second one.
        let sample = try MLMultiArray(shape: [2, 4, NSNumber(value: n), NSNumber(value: n)], dataType: .float16)
        let ss = Self.strides(sample)
        let samplePointer = sample.dataPointer.bindMemory(to: UInt16.self, capacity: sample.count)
        for b in 0..<2 {
            for c in 0..<4 {
                for y in 0..<n {
                    for x in 0..<n {
                        samplePointer[b * ss[0] + c * ss[1] + y * ss[2] + x * ss[3]] = Half.fromFloat(start[(c * n + y) * n + x] * inputScale)
                    }
                }
            }
        }

        let time = try MLMultiArray(shape: [2], dataType: .float16)
        let ts = Self.strides(time)
        let timePointer = time.dataPointer.bindMemory(to: UInt16.self, capacity: time.count)
        for b in 0..<2 { timePointer[b * ts[0]] = Half.fromFloat(999) }

        let states = try MLMultiArray(shape: [2, 1024, 1, 77], dataType: .float16)
        let hs = Self.strides(states)
        let statePointer = states.dataPointer.bindMemory(to: UInt16.self, capacity: states.count)
        for b in 0..<2 {
            for d in 0..<1024 {
                for word in 0..<77 {
                    statePointer[b * hs[0] + d * hs[1] + word * hs[3]] = Half.fromFloat(hidden[word * 1024 + d])
                }
            }
        }

        let result = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "sample": MLFeatureValue(multiArray: sample),
            "timestep": MLFeatureValue(multiArray: time),
            "encoder_hidden_states": MLFeatureValue(multiArray: states),
        ]))
        guard let output = result.featureValue(for: "noise_pred")?.multiArrayValue else {
            throw LocalError.failed("The picture model gave no answer.")
        }
        let read = Self.reader(output)
        let os = Self.strides(output)
        // The clean picture is the noise with the predicted noise taken away. Then scaled for the decoder.
        var clean = [Float](repeating: 0, count: cells)
        for c in 0..<4 {
            for y in 0..<n {
                for x in 0..<n {
                    let predicted = read(c * os[1] + y * os[2] + x * os[3])
                    let index = (c * n + y) * n + x
                    clean[index] = (start[index] - sigma * predicted) / 0.18215
                }
            }
        }
        return clean
    }

    /// Latent numbers to RGBA pixels.
    private func decode(_ latent: [Float], folder: URL) throws -> [UInt8] {
        let model = try load("VAEDecoder", in: folder)
        let n = Self.latent
        let input = try MLMultiArray(shape: [1, 4, NSNumber(value: n), NSNumber(value: n)], dataType: .float16)
        let ins = Self.strides(input)
        let pointer = input.dataPointer.bindMemory(to: UInt16.self, capacity: input.count)
        for c in 0..<4 {
            for y in 0..<n {
                for x in 0..<n {
                    pointer[c * ins[1] + y * ins[2] + x * ins[3]] = Half.fromFloat(latent[(c * n + y) * n + x])
                }
            }
        }

        let result = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["z": MLFeatureValue(multiArray: input)]))
        guard let output = result.featureValue(for: "image")?.multiArrayValue else {
            throw LocalError.failed("The picture decoder gave no answer.")
        }
        let read = Self.reader(output)
        let os = Self.strides(output)
        let side = Self.side
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let base = (y * side + x) * 4
                for c in 0..<3 {
                    let value = read(c * os[1] + y * os[2] + x * os[3]) / 2 + 0.5
                    pixels[base + c] = UInt8(min(max(value, 0), 1) * 255 + 0.5)
                }
            }
        }
        return pixels
    }

    private static func png(_ pixels: [UInt8], side: Int) throws -> Data {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw LocalError.failed("Could not build the picture.")
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw LocalError.failed("Could not save the picture.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw LocalError.failed("Could not save the picture.") }
        return data as Data
    }
}

// MARK: - The row in Create

struct LocalModelRow: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var models = LocalModels.shared

    private var enlargerOn: Bool {
        engine.settings.aiEnlarge && Enlarger.isInstalled(EnlargeModel(rawValue: engine.settings.enlargeModel) ?? .fast)
    }

    private var status: String {
        switch models.state {
        case .missing: return "Not downloaded yet. It needs about 2.5 GB of free space."
        case .downloading: return "Downloading. Keep Driftwall open until it finishes."
        case .installed: return "Downloaded. Pictures are made on this Mac, then enlarged to 4K."
        case .failed(let message): return message
        }
    }

    @ViewBuilder private var control: some View {
        switch models.state {
        case .missing, .failed:
            Button("Download") { models.install() }
                .buttonStyle(PrimaryButtonStyle(compact: true))
        case .downloading(let fraction):
            HStack(spacing: 10) {
                ProgressView(value: fraction).frame(width: 90)
                Text("\(Int(fraction * 100))%").font(Typo.small).foregroundColor(Theme.text2)
                Button("Cancel") { models.cancel() }.buttonStyle(GhostButtonStyle())
            }
        case .installed:
            Button("Remove") { models.remove() }
                .buttonStyle(GhostButtonStyle())
                .tip("Deletes the download and frees about 2.5 GB")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingRow(title: "Picture model", detail: status) { control }
            HStack(spacing: 6) {
                Text("Made with SD-Turbo from Stability AI. Nothing leaves your Mac.")
                    .font(Typo.small).foregroundColor(Theme.text3)
                Button("Read the licence") {
                    if let url = URL(string: AIEngine.local.termsPage) { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.plain)
                .font(Typo.small).foregroundColor(Theme.text2)
                .tip("The licence for the SD-Turbo model")
                Spacer(minLength: 0)
            }
            if !enlargerOn {
                SettingsNote(text: "These pictures start small, so turn on AI enlarging in Settings to keep them sharp at 4K.",
                             icon: "exclamationmark.triangle")
            }
        }
    }
}

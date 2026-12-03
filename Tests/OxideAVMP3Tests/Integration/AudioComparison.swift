import Foundation
import XCTest
@testable import OxideAVMP3

struct IntegrationFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Compares decoded PCM in units of the least significant bit of a signed 16-bit sample.
struct AudioDifference {
    let maximum: Double
    let rms: Double
    let count: Int
    var acceptable: Bool { maximum <= 2 && rms <= (count >= 1000 ? 0.41 : 2) }

    static func measure(_ a: [Double], _ b: [Double], channels: Int, lag: Int,
                        from: Int, to: Int) -> AudioDifference? {
        let start = max(from, -lag)
        let end = min(to, min(b.count / channels, a.count / channels - lag))
        guard end > start else { return nil }
        var peak = 0.0
        var squares = 0.0
        let offset = lag * channels
        for i in start * channels ..< end * channels {
            let d = a[i + offset] - b[i]
            peak = max(peak, abs(d))
            squares += d * d
        }
        let count = (end - start) * channels
        return Self(maximum: peak, rms: sqrt(squares / Double(count)), count: count)
    }

    static func bestLag(_ a: [Double], _ b: [Double], channels: Int, span: Int, upto: Int = .max) -> Int {
        let frames = min(b.count / channels, upto)
        let window = min(frames, 1500)
        let from = (frames - window) / 2
        var best = (rms: Double.infinity, lag: 0)
        for lag in -span...span {
            if let d = measure(a, b, channels: channels, lag: lag, from: from, to: from + window),
               d.rms < best.rms { best = (d.rms, lag) }
        }
        return best.lag
    }
}

enum MatrixAudio {
    static let rates = [48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000]
    static func ladder(_ rate: Int, foreign: Bool = false) -> [Int] {
        if rate >= 32_000 { return [32,40,48,56,64,80,96,112,128,160,192,224,256,320] }
        let lower = [8,16,24,32,40,48,56,64,80,96,112,128,144,160]
        return foreign && rate < 16_000 ? Array(lower.prefix(8)) : lower
    }

    static func material(rate: Int, channels: Int, samples: Int, seed: Int) -> [Int16] {
        var state = 0x1234_5678 ^ (UInt32(truncatingIfNeeded: seed) &* 0x9e37_79b9)
        func noise() -> Double {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Double(state >> 8) / Double(1 << 24) * 2 - 1
        }
        let r = Double(rate), tau = 2 * Double.pi
        let period = Int(0.13 * r)
        let decay = pow(0.985, 44_100 / r)
        var envelope = [0.0, 0.0]
        var pcm = [Int16]()
        pcm.reserveCapacity(samples * channels)
        for i in 0..<samples {
            let t = Double(i) / r, z = noise(), z2 = noise()
            let level = i > samples / 3 && i < samples / 2 ? 0.08 : 1
            for ch in 0..<channels {
                if (i + ch * period / 2).isMultiple(of: period) { envelope[ch] = 1 }
                let f1 = ch == 0 ? 440.0 : 554.4
                let f2 = (0.11 + 0.05 * Double(ch)) * r
                let tone = 0.22 * sin(tau * f1 * t) + 0.12 * sin(tau * f2 * t)
                    + 0.05 * sin(tau * (0.31 * r) * t + Double(ch))
                let bed = 0.04 * (ch == 0 ? z : 0.5 * z + 0.5 * z2)
                let click = 0.45 * envelope[ch] * (ch == 0 ? z2 : z)
                envelope[ch] *= decay
                pcm.append(Int16(min(1, max(-1, level * (tone + bed) + click)) * 30_000))
            }
        }
        return pcm
    }

    static func ours(_ bytes: [UInt8]) throws -> (pcm: [Double], channels: Int) {
        let frames = try MP3Decoder.decode(data: Data(bytes))
        guard let channels = frames.first?.planes.count else { return ([], 0) }
        var pcm = [Double]()
        for frame in frames {
            for i in 0..<frame.sampleCount {
                for ch in 0..<channels {
                    pcm.append(Double(frame.planes[min(ch, frame.planes.count - 1)][i]))
                }
            }
        }
        return (pcm, channels)
    }
}

#if os(macOS) || os(Linux)
struct BlackBoxTools {
    let directory: URL
    private let programs: [String: URL]

    init(requiredPrograms: [String] = ["lame", "mpg123", "ffmpeg", "ffprobe"], explicitlyEnabled: Bool = false) throws {
        guard explicitlyEnabled || ProcessInfo.processInfo.environment["OXIDEAV_MP3_BLACKBOX"] == "1" else {
            throw XCTSkip("Set OXIDEAV_MP3_BLACKBOX=1 to run external codec comparisons.")
        }
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        var programs = [String: URL]()
        for name in requiredPrograms {
            guard let path = paths.map({ URL(fileURLWithPath: $0).appendingPathComponent(name) })
                .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
                throw IntegrationFailure("Required black-box executable missing: \(name)")
            }
            programs[name] = path
        }
        self.programs = programs
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("oxideav-mp3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func file(_ name: String) -> URL { directory.appendingPathComponent(name) }
    func cleanup() throws { try FileManager.default.removeItem(at: directory) }

    struct Output {
        let data: Data
        let diagnostic: String
        let status: Int32
    }

    func run(_ name: String, _ arguments: [String]) throws -> Output {
        let process = Process()
        process.executableURL = programs[name]
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let diagnostics = file("diagnostics.txt")
        try Data().write(to: diagnostics)
        let stderr = try FileHandle(forWritingTo: diagnostics)
        defer { stderr.closeFile() }
        process.standardError = stderr
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let diagnostic = String(decoding: try Data(contentsOf: diagnostics), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return .init(data: data, diagnostic: diagnostic, status: process.terminationStatus)
    }

    func decode(_ tool: String, channels: Int, gapless: Bool) throws -> (samples: [Double], diagnostic: String) {
        let mp3 = file("input.mp3").path
        var args: [String]
        if tool == "mpg123" {
            args = ["-q"] + (gapless ? [] : ["--no-gapless"])
            args += ["-e","f32","-s",channels == 1 ? "--mono" : "--stereo",mp3]
        } else {
            args = ["-v",gapless ? "warning" : "quiet","-nostdin","-i",mp3]
            if !gapless { args += ["-ac",String(channels)] }
            args += ["-f","f32le","-"]
        }
        let output = try run(tool, args)
        guard output.status == 0 else { throw IntegrationFailure("\(tool) failed: \(output.diagnostic)") }
        guard output.data.count.isMultiple(of: 4) else { throw IntegrationFailure("Truncated float output from \(tool)") }
        let bytes = output.data
        let values = stride(from: bytes.startIndex, to: bytes.endIndex, by: 4).map { offset in
            let bits = UInt32(bytes[offset])
                | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16)
                | (UInt32(bytes[offset + 3]) << 24)
            return Double(max(-32768, min(32767, Float(bitPattern: bits) * 32768)))
        }
        return (values, output.diagnostic)
    }

    func writeWAV(_ samples: [Int16], rate: Int, channels: Int) throws {
        var data = Data()
        func text(_ s: String) { data.append(contentsOf: s.utf8) }
        func integer<T: FixedWidthInteger>(_ x: T) {
            for shift in stride(from: 0, to: T.bitWidth, by: 8) {
                data.append(UInt8(truncatingIfNeeded: x >> shift))
            }
        }
        let length = UInt32(samples.count * 2)
        text("RIFF"); integer(36 + length); text("WAVEfmt ")
        integer(UInt32(16)); integer(UInt16(1)); integer(UInt16(channels))
        integer(UInt32(rate)); integer(UInt32(rate * channels * 2))
        integer(UInt16(channels * 2)); integer(UInt16(16))
        text("data"); integer(length)
        for sample in samples { integer(sample) }
        try data.write(to: file("source.wav"))
    }
}
#endif

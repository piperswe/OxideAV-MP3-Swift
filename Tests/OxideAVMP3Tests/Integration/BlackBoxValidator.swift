#if os(macOS) || os(Linux)
import Foundation
import XCTest
@testable import OxideAVMP3

private struct SweepCase {
    enum Stimulus { case tones, noise, attack, mixedAttack }
    let label: String, rate: Int, bitrate: Int, channels: Int
    let blocks: MP3BlockMode, signal: Stimulus, first: Double, second: Double
    init(_ label: String, _ rate: Int, _ bitrate: Int, _ channels: Int, _ blocks: MP3BlockMode,
         _ signal: Stimulus, _ first: Double = 440, _ second: Double = 1330) {
        self.label = label; self.rate = rate; self.bitrate = bitrate; self.channels = channels
        self.blocks = blocks; self.signal = signal; self.first = first; self.second = second
    }

    static let cases: [Self] = [
        .init("mpeg1-32000-mono-64", 32_000, 64, 1, .long, .tones),
        .init("mpeg1-44100-mono-128", 44_100, 128, 1, .long, .tones),
        .init("mpeg1-44100-stereo-192", 44_100, 192, 2, .long, .tones),
        .init("mpeg1-48000-stereo-128", 48_000, 128, 2, .long, .tones),
        .init("mpeg2-16000-mono-32", 16_000, 32, 1, .long, .tones),
        .init("mpeg2-22050-mono-48", 22_050, 48, 1, .long, .tones),
        .init("mpeg2-24000-stereo-64", 24_000, 64, 2, .long, .tones),
        .init("mpeg2-16000-mono-32-short", 16_000, 32, 1, .short, .tones),
        .init("mpeg2-22050-mono-48-short", 22_050, 48, 1, .short, .tones),
        .init("mpeg2-24000-mono-48-short", 24_000, 48, 1, .short, .tones),
        .init("mpeg1-44100-mono-128-short", 44_100, 128, 1, .short, .tones),
        .init("mpeg25-8000-mono-32", 8_000, 32, 1, .long, .tones),
        .init("mpeg25-8000-mono-32-short", 8_000, 32, 1, .short, .tones),
        .init("mpeg25-8000-stereo-64", 8_000, 64, 2, .long, .tones),
        .init("mpeg25-11025-mono-32", 11_025, 32, 1, .long, .tones),
        .init("mpeg25-11025-stereo-64", 11_025, 64, 2, .long, .tones),
        .init("mpeg25-11025-mono-32-short", 11_025, 32, 1, .short, .tones),
        .init("mpeg25-12000-mono-40", 12_000, 40, 1, .long, .tones),
        .init("mpeg25-12000-stereo-64", 12_000, 64, 2, .long, .tones),
        .init("mpeg25-12000-mono-40-short", 12_000, 40, 1, .short, .tones),
        .init("mpeg25-8000-noise-short", 8_000, 32, 1, .short, .noise),
        .init("mpeg25-11025-noise-short", 11_025, 32, 1, .short, .noise),
        .init("mpeg25-12000-noise-short", 12_000, 40, 1, .short, .noise),
        .init("mpeg2-22050-noise-short", 22_050, 48, 1, .short, .noise),
        .init("mpeg1-44100-noise-short", 44_100, 128, 1, .short, .noise),
        .init("mpeg1-44100-mixed", 44_100, 128, 1, .mixed, .tones),
        .init("mpeg1-32000-mixed", 32_000, 64, 1, .mixed, .tones),
        .init("mpeg2-22050-mixed", 22_050, 48, 1, .mixed, .tones),
        .init("mpeg25-11025-mixed", 11_025, 32, 1, .mixed, .tones),
        .init("mpeg25-12000-mixed", 12_000, 40, 1, .mixed, .tones),
        .init("mpeg25-8000-mixed", 8_000, 32, 1, .mixed, .tones, 101.0, 1103.0),
        .init("mpeg1-44100-auto", 44_100, 128, 1, .automatic(threshold: 2, mixedThreshold: nil), .attack),
        .init("mpeg2-22050-auto", 22_050, 48, 1, .automatic(threshold: 2, mixedThreshold: nil), .attack),
        .init("mpeg25-12000-auto", 12_000, 40, 1, .automatic(threshold: 2, mixedThreshold: nil), .attack),
        .init("mpeg25-8000-auto", 8_000, 32, 1, .automatic(threshold: 2, mixedThreshold: nil), .attack),
        .init("mpeg1-44100-automixed", 44_100, 128, 1, .automatic(threshold: 2, mixedThreshold: 8), .mixedAttack),
        .init("mpeg1-32000-automixed", 32_000, 64, 1, .automatic(threshold: 2, mixedThreshold: 8), .mixedAttack),
        .init("mpeg2-22050-automixed", 22_050, 48, 1, .automatic(threshold: 2, mixedThreshold: 8), .mixedAttack),
        .init("mpeg25-8000-automixed", 8_000, 32, 1, .automatic(threshold: 2, mixedThreshold: 8), .mixedAttack),
    ]

    func pcm() -> [Int16] {
        let n = rate * 12 / 10, r = Double(rate), tau = 2 * Double.pi, scale = Double(Int16.max)
        switch signal {
        case .noise:
            var state: UInt32 = 0x1234_5678
            return (0..<n * channels).map { _ in
                state = state &* 1_664_525 &+ 1_013_904_223
                return Int16(Double(Int(state >> 16) - 32768) / 32768 * 0.35 * scale)
            }
        case .mixedAttack:
            var samples = (0..<n).map { Int16(0.05 * sin(tau * 50 * (Double($0) / r)) * scale) }
            let period = Int(0.15 * r)
            for pos in stride(from: period,to: n - 64,by: period) {
                for j in 0..<64 {
                    samples[pos+j] = Int16(clamping: Int(samples[pos+j]) + (j.isMultiple(of: 2) ? 30000 : -30000))
                }
            }
            return samples
        case .attack:
            return (0..<n).map { i in
                let t = Double(i) / r, phase = i % Int(r * 0.09)
                var v = 0.08 * sin(tau * 330 * t)
                if phase < Int(r * 0.02) {
                    v += (1 - Double(phase) / (r * 0.02)) * 0.7 * sin(tau * 900 * t)
                }
                return Int16(v * scale)
            }
        case .tones:
            var samples = [Int16]()
            for i in 0..<n {
                let t = Double(i) / r
                samples.append(Int16((0.35 * sin(tau * first * t) + 0.15 * sin(tau * second * t)) * scale))
                if channels == 2 {
                    samples.append(Int16((0.35 * sin(tau * 554 * t) + 0.15 * sin(tau * 990 * t)) * scale))
                }
            }
            return samples
        }
    }
}

final class BlackBoxValidator: XCTestCase {
    // upstream-test: tests/validator_decode_sweep.rs::validator_decodes_encoder_output_at_every_rate
    func testValidatorDecodesEncoderOutputAtEveryRate() throws {
        let template = ProcessInfo.processInfo.environment["OXIDEAV_MP3_VALIDATOR_DECODE"]
        let tools = try BlackBoxTools(requiredPrograms: template == nil ? ["ffmpeg"] : [], explicitlyEnabled: template != nil)
        defer { try? tools.cleanup() }
        for cell in SweepCase.cases {
            var settings = EncoderConfig(sampleRate: cell.rate,bitrateKbps: cell.bitrate,
                                         channelMode: cell.channels == 1 ? .mono : .stereo)
            settings.blockMode = cell.blocks
            let bytes = try integrationEncode(cell.pcm(),with: settings)
            XCTAssertFalse(bytes.isEmpty, cell.label)
            let input = tools.file("input.mp3"), wav = tools.file("decoded.wav")
            try Data(bytes).write(to: input)
            if let template {
                let command = Process()
                command.executableURL = URL(fileURLWithPath: "/bin/sh")
                command.arguments = ["-c", template.replacingOccurrences(of: "{IN}", with: "\"$1\"")
                    .replacingOccurrences(of: "{OUT}", with: "\"$2\""), "validator", input.path, wav.path]
                if FileManager.default.fileExists(atPath: wav.path) { try FileManager.default.removeItem(at: wav) }
                try command.run()
                command.waitUntilExit()
                guard command.terminationStatus == 0 else { throw IntegrationFailure("\(cell.label): external validator failed") }
            } else {
                let result = try tools.run("ffmpeg", ["-v","error","-nostdin","-y","-i",input.path,"-c:a","pcm_s16le",wav.path])
                guard result.status == 0 else { throw IntegrationFailure("\(cell.label): \(result.diagnostic)") }
            }
            let reference = try decodeWave(wav)
            XCTAssertEqual(reference.rate,cell.rate,cell.label)
            XCTAssertEqual(reference.planes.count,cell.channels,cell.label)
            let score = try compareValidator(reference.planes, try integrationDecode(bytes))
            XCTAssertGreaterThan(score.ncc,0.999,"\(cell.label), lag \(score.lag)")
            XCTAssertLessThan(score.nrmse,1e-3,"\(cell.label), lag \(score.lag)")
        }
    }
}
#endif

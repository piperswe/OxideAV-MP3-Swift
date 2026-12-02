import Foundation
import XCTest
@testable import OxideAVMP3

enum JointStereoProbe {
    static let rate = 44_100
    static let warmup = 4 * 1152
    static let head = warmup + 1057

    static func signal(_ n: Int, _ make: (Int, Float) -> (Float, Float)) -> [Int16] {
        var pcm = [Int16]()
        pcm.reserveCapacity(n * 2)
        for i in 0..<n {
            let (left, right) = make(i, Float(i) / Float(rate))
            for value in [left, right] { pcm.append(Int16(clamping: Int((value * 32767).rounded()))) }
        }
        return pcm
    }

    static func tone(_ t: Float, _ hz: Float) -> Float { sin(2 * Float.pi * hz * t) }

    static func twoTone(_ n: Int, hz: Float = 6000, low: (Float, Float) = (0.35, 0.25),
                        high: (Float, Float) = (0.48, 0.12)) -> [Int16] {
        signal(n) { _, t in
            let a = tone(t, 440), b = tone(t, hz)
            return (a * low.0 + b * high.0, a * low.1 + b * high.1)
        }
    }

    static func encode(_ pcm: [Int16], stereo: MP3StereoCoding = .independent, intensity: Int? = nil,
                       block: MP3BlockMode = .long, adaptive: Double? = nil) throws -> [UInt8] {
        var config = EncoderConfig(sampleRate: rate, bitrateKbps: 192, channelMode: .stereo)
        config.stereo = stereo
        config.intensityStartBand = intensity
        config.blockMode = block
        config.intensityAutoThreshold = adaptive
        let encoder = try MP3Encoder(settings: config)
        XCTAssertEqual(encoder.settings.stereo, stereo)
        XCTAssertEqual(encoder.settings.intensityStartBand, intensity)
        XCTAssertEqual(encoder.settings.blockMode, block)
        XCTAssertEqual(encoder.settings.intensityAutoThreshold, adaptive)
        try encoder.pushSamples(pcm)
        return try encoder.finish()
    }

    static func power(_ samples: ArraySlice<Int16>, _ frequency: Double) -> Double {
        let coefficient = 2 * cos(2 * Double.pi * frequency / Double(rate))
        var a = 0.0, b = 0.0
        for sample in samples {
            let next = Double(sample) + coefficient * a - b
            b = a
            a = next
        }
        return a * a + b * b - coefficient * a * b
    }

    static func ratio(_ channels: [[Int16]], hz: Double, start: Int = head, floor: Double = 0) throws -> Double {
        guard channels.count == 2, channels.allSatisfy({ $0.count > start + 8192 }) else {
            throw IntegrationFailure("Too little stereo PCM for tone image comparison")
        }
        let range = start..<start + 8192
        let left = power(channels[0][range], hz)
        let right = power(channels[1][range], hz)
        XCTAssertGreaterThan(left, 0)
        return sqrt(left / max(right, floor))
    }

    static func psnr(_ original: [Int16], _ decoded: [[Int16]]) throws -> [Double] {
        XCTAssertEqual(decoded.count, 2)
        return try decoded.enumerated().map { ch, samples in
            let length = min(samples.count - head, original.count / 2 - warmup)
            guard length > 0 else { throw IntegrationFailure("Too little PCM for PSNR comparison") }
            var squares = 0.0
            for i in 0..<length {
                let error = Double(samples[head + i]) - Double(original[(warmup + i) * 2 + ch])
                squares += error * error
            }
            return 10 * log10(32767 * 32767 * Double(length) / squares)
        }
    }

    static func checkHeader(_ frame: EncodedFrame, mode: ChannelMode = .jointStereo, bits: Int) {
        XCTAssertEqual(frame.header.channelMode, mode)
        XCTAssertEqual(frame.header.channels, 2)
        XCTAssertEqual(frame.header.modeExtension, bits)
        let byte = frame.frame.data[frame.frame.data.startIndex + 3]
        XCTAssertEqual(Int(byte >> 6), mode.rawValue)
        XCTAssertEqual(Int((byte >> 4) & 3), bits)
        XCTAssertEqual(frame.side.byteLength, 32)
        XCTAssertEqual(frame.side.channels, 2)
    }
}

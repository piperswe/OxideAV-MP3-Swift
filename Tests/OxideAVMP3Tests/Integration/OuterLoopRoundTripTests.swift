import XCTest
@testable import OxideAVMP3

enum NoiseShapingFixture {
    static let frequencies: [Float] = [110, 440, 880, 1760, 3520, 7040]
    static func tones(_ frequencies: [Float] = frequencies, amplitude: Float = 0.12,
                      count: Int = 44_100) -> [Int16] {
        (0..<count).map { index in
            let t = Float(index) / 44_100
            let sum = frequencies.reduce(Float.zero) { $0 + sin(2 * Float.pi * $1 * t) }
            return Int16(clamping: Int((sum * amplitude * Float(Int16.max)).rounded()))
        }
    }

    static func settings(threshold: Double? = 1e6, mode: MP3BlockMode = .long) -> EncoderConfig {
        var config = EncoderConfig(sampleRate: 44_100, bitrateKbps: 128, channelMode: .mono)
        config.outerLoopThreshold = threshold
        config.blockMode = mode
        return config
    }

    static func alignedPSNR(_ input: [Int16], _ output: [Int16], omitFlush: Bool = false) throws -> Double {
        let warmup = 4 * 1152
        let decodedStart = warmup + 1057
        // The outer-loop reference excludes the flush frame from its steady-state comparison.
        let alignedEnd = omitFlush ? min(output.count, (input.count + 1151) / 1152 * 1152) : output.count
        let count = min(input.count - warmup, alignedEnd - decodedStart)
        guard count > 0 else { throw IntegrationFailure("Insufficient PCM for delay-aligned comparison") }
        var sum = 0.0
        for index in 0..<count {
            let delta = Double(input[warmup + index]) - Double(output[decodedStart + index])
            sum += delta * delta
        }
        return 10 * log10(Double(Int16.max) * Double(Int16.max) * Double(count) / sum)
    }

    static func decode(_ stream: [UInt8]) throws -> [Int16] {
        try XCTUnwrap(integrationDecode(stream).first)
    }
}

final class OuterLoopRoundTripTests: XCTestCase {
    private typealias Fixture = NoiseShapingFixture

    // upstream-test: tests/outer_loop_roundtrip.rs::fixed_gain_sine_decodes_through_new_decode_path
    func test_fixed_gain_sine_decodes_through_new_decode_path() throws {
        let pcm = integrationSine(44_100)
        let bytes = try integrationEncode(pcm, with: Fixture.settings(threshold: nil))
        XCTAssertGreaterThan(try Fixture.alignedPSNR(pcm, Fixture.decode(bytes), omitFlush: true), 20)
    }

    // upstream-test: tests/outer_loop_roundtrip.rs::outer_loop_sine_self_decode_psnr_above_floor
    func test_outer_loop_sine_self_decode_psnr_above_floor() throws {
        let pcm = integrationSine(44_100)
        let bytes = try integrationEncode(pcm, with: Fixture.settings())
        XCTAssertGreaterThan(bytes.count, 1000)
        XCTAssertFalse(try integrationPackets(bytes).isEmpty)
        XCTAssertGreaterThan(try Fixture.alignedPSNR(pcm, Fixture.decode(bytes), omitFlush: true), 20)
    }

    // upstream-test: tests/outer_loop_roundtrip.rs::outer_loop_strictly_higher_psnr_than_fixed_gain_on_multi_tone
    func test_outer_loop_strictly_higher_psnr_than_fixed_gain_on_multi_tone() throws {
        let pcm = Fixture.tones()
        let fixed = try integrationEncode(pcm, with: Fixture.settings(threshold: nil))
        let shaped = try integrationEncode(pcm, with: Fixture.settings(threshold: 5e-8))
        XCTAssertGreaterThan(try Fixture.alignedPSNR(pcm, Fixture.decode(shaped), omitFlush: true),
                             try Fixture.alignedPSNR(pcm, Fixture.decode(fixed), omitFlush: true))
    }

    // upstream-test: tests/outer_loop_roundtrip.rs::outer_loop_tight_threshold_emits_valid_stream
    func test_outer_loop_tight_threshold_emits_valid_stream() throws {
        let pcm = integrationSine(44_100, frequencies: [1760], amplitude: 0.4)
        let bytes = try integrationEncode(pcm, with: Fixture.settings(threshold: 1e-30))
        let score = try Fixture.alignedPSNR(pcm, Fixture.decode(bytes), omitFlush: true)
        XCTAssertTrue(score.isFinite)
        XCTAssertGreaterThan(score, 0)
    }

    // upstream-test: tests/outer_loop_roundtrip.rs::outer_loop_silence_decodes_to_near_zero
    func test_outer_loop_silence_decodes_to_near_zero() throws {
        let bytes = try integrationEncode(Array(repeating: 0, count: 3 * 1152), with: Fixture.settings())
        let peak = try Fixture.decode(bytes).dropFirst(2 * 1152).map(\.magnitude).max()
        XCTAssertLessThanOrEqual(try XCTUnwrap(peak), 16)
    }

    // upstream-test: tests/outer_loop_roundtrip.rs::outer_loop_preflag_fires_on_hf_heavy_content
    func test_outer_loop_preflag_fires_on_hf_heavy_content() throws {
        let pcm = Fixture.tones([10_000, 14_000, 17_000], amplitude: 0.25)
        let bytes = try integrationEncode(pcm, with: Fixture.settings(threshold: 1e-30))
        let frames = try EncodedFrame.walk(bytes)
        XCTAssertTrue(frames.flatMap(\.granules).joined().contains(where: \.preflag))
    }
}

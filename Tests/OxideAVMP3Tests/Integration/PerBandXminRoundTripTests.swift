import XCTest
@testable import OxideAVMP3

final class PerBandXminRoundTripTests: XCTestCase {
    private typealias Fixture = NoiseShapingFixture

    private func encode(_ pcm: [Int16], mode: MP3BlockMode = .long, scalar: Double = 1e6,
                        bands: XminThresholds? = nil) throws -> [UInt8] {
        let encoder = try MP3Encoder(settings: Fixture.settings(threshold: scalar, mode: mode))
        if let bands {
            try encoder.setPerBandThresholds(bands)
            XCTAssertNotNil(encoder.installedThresholds)
        }
        try encoder.pushSamples(pcm)
        return try encoder.finish()
    }

    private func quiet(_ mode: MP3BlockMode, fallback: Double = 1e6) -> XminThresholds {
        if mode == .long {
            return .thresholdInQuietLong(sampleRate: 44_100, version: .mpeg1, bitrateKbpsPerChannel: 128,
                                         shortUniformFallback: fallback)
        }
        return .thresholdInQuiet(sampleRate: 44_100, version: .mpeg1, bitrateKbpsPerChannel: 128)
    }

    private func checkUniform(_ mode: MP3BlockMode) throws {
        let threshold = 5e-8, pcm = Fixture.tones()
        let scalar = try encode(pcm, mode: mode, scalar: threshold)
        let uniform = try encode(pcm, mode: mode, scalar: threshold, bands: .uniform(threshold))
        XCTAssertTrue(scalar == uniform)
    }

    private func checkDifferent(_ mode: MP3BlockMode) throws {
        let threshold = 5e-8, pcm = Fixture.tones()
        let scalar = try encode(pcm, mode: mode, scalar: threshold)
        let shaped = try encode(pcm, mode: mode, scalar: threshold, bands: quiet(mode, fallback: threshold))
        XCTAssertTrue(scalar != shaped)
    }

    private func checkDecode(_ pcm: [Int16], mode: MP3BlockMode, floor: Double?) throws {
        let bytes = try encode(pcm, mode: mode, bands: quiet(mode))
        XCTAssertGreaterThan(bytes.count, 1000)
        let decoded = try Fixture.decode(bytes)
        let energy = decoded.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(decoded.count)
        XCTAssertTrue(energy.isFinite)
        XCTAssertGreaterThan(energy, 0)
        let psnr = try Fixture.alignedPSNR(pcm, decoded)
        XCTAssertTrue(psnr.isFinite)
        if let floor { XCTAssertGreaterThan(psnr, floor) }
    }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_uniform_is_bit_identical_to_scalar_uniform
    func test_per_band_uniform_is_bit_identical_to_scalar_uniform() throws { try checkUniform(.long) }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_threshold_in_quiet_long_self_decode_psnr_above_floor
    func test_per_band_threshold_in_quiet_long_self_decode_psnr_above_floor() throws {
        try checkDecode(Fixture.tones(), mode: .long, floor: 20)
    }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_threshold_changes_byte_stream_vs_uniform
    func test_per_band_threshold_changes_byte_stream_vs_uniform() throws { try checkDifferent(.long) }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::set_per_band_xmin_without_outer_loop_is_rejected
    func test_set_per_band_xmin_without_outer_loop_is_rejected() throws {
        let encoder = try MP3Encoder(settings: Fixture.settings(threshold: nil))
        XCTAssertThrowsError(try encoder.setPerBandThresholds(.uniform(1e6)))
        XCTAssertNil(encoder.installedThresholds)
    }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_silence_decodes_to_near_zero
    func test_per_band_silence_decodes_to_near_zero() throws {
        let bytes = try encode(Array(repeating: 0, count: 3456), bands: quiet(.long))
        let peak = try Fixture.decode(bytes).dropFirst(2304).map(\.magnitude).max()
        XCTAssertLessThanOrEqual(try XCTUnwrap(peak), 16)
    }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_sine_self_decode_psnr_above_floor
    func test_per_band_sine_self_decode_psnr_above_floor() throws {
        try checkDecode(integrationSine(44_100), mode: .long, floor: 20)
    }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_short_uniform_is_bit_identical_to_scalar_uniform
    func test_per_band_short_uniform_is_bit_identical_to_scalar_uniform() throws { try checkUniform(.short) }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_threshold_in_quiet_short_self_decode_is_finite_non_silent
    func test_per_band_threshold_in_quiet_short_self_decode_is_finite_non_silent() throws {
        try checkDecode(Fixture.tones(), mode: .short, floor: 0)
    }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_short_threshold_changes_byte_stream_vs_uniform
    func test_per_band_short_threshold_changes_byte_stream_vs_uniform() throws { try checkDifferent(.short) }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_mixed_uniform_is_bit_identical_to_scalar_uniform
    func test_per_band_mixed_uniform_is_bit_identical_to_scalar_uniform() throws { try checkUniform(.mixed) }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_threshold_in_quiet_mixed_self_decode_is_finite_non_silent
    func test_per_band_threshold_in_quiet_mixed_self_decode_is_finite_non_silent() throws {
        try checkDecode(Fixture.tones(), mode: .mixed, floor: nil)
    }

    // upstream-test: tests/per_band_xmin_roundtrip.rs::per_band_mixed_threshold_changes_byte_stream_vs_uniform
    func test_per_band_mixed_threshold_changes_byte_stream_vs_uniform() throws { try checkDifferent(.mixed) }
}

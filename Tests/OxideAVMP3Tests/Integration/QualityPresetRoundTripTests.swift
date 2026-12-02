import XCTest
@testable import OxideAVMP3

final class QualityPresetRoundTripTests: XCTestCase {
    private typealias Fixture = NoiseShapingFixture

    private func apply(_ preset: QualityPreset, rate: Int = 44_100) throws -> MP3Encoder {
        var settings = Fixture.settings()
        settings.sampleRate = rate
        let encoder = try MP3Encoder(settings: settings)
        try encoder.setQualityPreset(preset)
        XCTAssertEqual(encoder.settings.qualityPreset, preset)
        return encoder
    }

    private func verifyScore(_ pcm: [Int16], bytes: [UInt8]) throws {
        let score = try Fixture.alignedPSNR(pcm, Fixture.decode(bytes))
        XCTAssertTrue(score.isFinite)
        XCTAssertGreaterThan(score, 15)
    }

    // upstream-test: tests/quality_preset_roundtrip.rs::every_preset_round_trips_at_annex_d_rate
    func test_every_preset_round_trips_at_annex_d_rate() throws {
        let pcm = Fixture.tones(amplitude: 0.10)
        for preset in QualityPreset.allCases {
            let encoder = try apply(preset)
            try encoder.pushSamples(pcm)
            try verifyScore(pcm, bytes: encoder.finish())
        }
    }

    // upstream-test: tests/quality_preset_roundtrip.rs::annex_d_rate_arms_model2_for_model2_presets
    func test_annex_d_rate_arms_model2_for_model2_presets() throws {
        let pcm = Fixture.tones([440, 3520], amplitude: 0.15)
        for preset in QualityPreset.allCases {
            let encoder = try apply(preset)
            XCTAssertEqual(encoder.settings.model2Psychoacoustics, preset != .fast)
            try encoder.pushSamples(pcm)
            XCTAssertFalse(try encoder.finish().isEmpty)
        }
    }

    // upstream-test: tests/quality_preset_roundtrip.rs::non_annex_d_rate_falls_back_to_signal_independent
    func test_non_annex_d_rate_falls_back_to_signal_independent() throws {
        let encoder = try apply(.high, rate: 24_000)
        XCTAssertFalse(encoder.settings.model2Psychoacoustics)
        XCTAssertNotNil(encoder.installedThresholds)
        try encoder.pushSamples(Fixture.tones([440, 1760], amplitude: 0.12, count: 8 * 1152))
        XCTAssertFalse(try encoder.finish().isEmpty)
    }

    // upstream-test: tests/quality_preset_roundtrip.rs::preset_offset_orders_installed_threshold_on_fallback
    func test_preset_offset_orders_installed_threshold_on_fallback() throws {
        let tight = try XCTUnwrap(apply(.transparent, rate: 24_000).installedThresholds).long
        let mid = try XCTUnwrap(apply(.standard, rate: 24_000).installedThresholds).long
        let loose = try XCTUnwrap(apply(.fast, rate: 24_000).installedThresholds).long
        for index in tight.indices {
            XCTAssertLessThan(tight[index], mid[index])
            XCTAssertLessThan(mid[index], loose[index])
        }
    }

    // upstream-test: tests/quality_preset_roundtrip.rs::one_call_constructor_round_trips
    func test_one_call_constructor_round_trips() throws {
        var settings = Fixture.settings(threshold: nil)
        settings.qualityPreset = .high
        let encoder = try MP3Encoder(settings: settings)
        XCTAssertEqual(encoder.settings.qualityPreset, .high)
        XCTAssertTrue(encoder.settings.model2Psychoacoustics)
        let pcm = Fixture.tones([440, 1760, 5280], amplitude: 0.10)
        try encoder.pushSamples(pcm)
        try verifyScore(pcm, bytes: encoder.finish())
    }

    // upstream-test: tests/quality_preset_roundtrip.rs::preset_without_outer_loop_is_rejected
    func test_preset_without_outer_loop_is_rejected() throws {
        let encoder = try MP3Encoder(settings: Fixture.settings(threshold: nil))
        XCTAssertThrowsError(try encoder.setQualityPreset(.high))
        XCTAssertNil(encoder.settings.qualityPreset)
    }

    // upstream-test: tests/quality_preset_roundtrip.rs::registry_factory_round_trips
    func test_registry_factory_round_trips() throws {
        let encoder = try MP3PacketEncoder(sampleRate: 44_100, channels: 1, bitrate: 128_000, configuration: .quality(.high))
        let pcm = Fixture.tones([440, 1760, 7040])
        try encoder.sendSamples(pcm)
        try encoder.flush()
        var bytes = [UInt8]()
        do { while true { bytes += try encoder.receivePacket().data } }
        catch MP3EncoderError.endOfStream {}
        try verifyScore(pcm, bytes: bytes)
    }
}

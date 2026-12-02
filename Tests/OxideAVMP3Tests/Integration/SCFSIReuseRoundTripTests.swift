import XCTest
@testable import OxideAVMP3

final class SCFSIReuseRoundTripTests: XCTestCase {
    private func encoded(_ enabled: Bool?, outer: Bool = false, frequency: Float = 440,
                         amplitude: Float = 0.5) throws -> [UInt8] {
        let config = NoiseShapingFixture.settings(threshold: outer ? 1e6 : nil)
        let enc = try MP3Encoder(settings: config)
        if let enabled { enc.setSCFSIReuse(enabled) }
        try enc.pushSamples(integrationSine(44_100, frequencies: [frequency], amplitude: amplitude))
        return try enc.finish()
    }

    private func counts(_ bytes: [UInt8]) throws -> [Int] {
        try EncodedFrame.walk(bytes).map { frame in
            frame.side.scfsi.prefix(frame.side.channels).joined().filter { $0 }.count
        }
    }

    // upstream-test: tests/scfsi_reuse_roundtrip.rs::scfsi_disarmed_emits_no_reuse_flags
    func test_scfsi_disarmed_emits_no_reuse_flags() throws {
        XCTAssertTrue(try counts(encoded(false)).allSatisfy { $0 == 0 })
    }

    // upstream-test: tests/scfsi_reuse_roundtrip.rs::scfsi_auto_armed_by_default_sets_reuse_flags
    func test_scfsi_auto_armed_by_default_sets_reuse_flags() throws {
        let armed = try encoded(nil), disarmed = try encoded(false)
        XCTAssertTrue(try counts(armed).contains { $0 > 0 })
        XCTAssertLessThanOrEqual(armed.count, disarmed.count)
        XCTAssertTrue(try integrationDecode(armed) == integrationDecode(disarmed))
    }

    // upstream-test: tests/scfsi_reuse_roundtrip.rs::scfsi_armed_sets_reuse_on_fixed_gain_stream
    func test_scfsi_armed_sets_reuse_on_fixed_gain_stream() throws {
        let reused = try counts(encoded(true)).filter { $0 > 0 }
        XCTAssertFalse(reused.isEmpty)
        XCTAssertGreaterThanOrEqual(reused.reduce(0, +), 4 * reused.count)
    }

    // upstream-test: tests/scfsi_reuse_roundtrip.rs::scfsi_armed_decode_is_bit_identical_to_disarmed
    func test_scfsi_armed_decode_is_bit_identical_to_disarmed() throws {
        XCTAssertTrue(try integrationDecode(encoded(true)) == integrationDecode(encoded(false)))
    }

    // upstream-test: tests/scfsi_reuse_roundtrip.rs::scfsi_armed_outer_loop_decode_is_bit_identical
    func test_scfsi_armed_outer_loop_decode_is_bit_identical() throws {
        let armed = try encoded(true, outer: true, frequency: 1234, amplitude: 0.6)
        let disarmed = try encoded(false, outer: true, frequency: 1234, amplitude: 0.6)
        XCTAssertTrue(try integrationDecode(armed) == integrationDecode(disarmed))
    }

    // upstream-test: tests/scfsi_reuse_roundtrip.rs::scfsi_reuse_shrinks_granule1_part2_on_outer_loop
    func test_scfsi_reuse_shrinks_granule1_part2_on_outer_loop() throws {
        let armed = try encoded(true, outer: true), disarmed = try encoded(false, outer: true)
        func secondGranuleBits(_ bytes: [UInt8]) throws -> Int {
            try EncodedFrame.walk(bytes).reduce(0) { $0 + $1.granules[1].reduce(0) { $0 + $1.part23Length } }
        }
        XCTAssertLessThanOrEqual(armed.count, disarmed.count)
        XCTAssertTrue(try counts(armed).contains { $0 > 0 })
        XCTAssertLessThan(try secondGranuleBits(armed), try secondGranuleBits(disarmed))
    }
}

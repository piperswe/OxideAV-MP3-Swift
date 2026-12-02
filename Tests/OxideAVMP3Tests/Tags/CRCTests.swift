import XCTest
@testable import OxideAVMP3

final class CRCTests: XCTestCase {
    // upstream-test: src/crc.rs::empty_input_returns_initial_state
    func test_empty_input_returns_initial_state() { XCTAssertEqual(crc16Bits([]), 0xFFFF) }

    // upstream-test: src/crc.rs::known_test_vector_polynomial_step
    func test_known_test_vector_polynomial_step() {
        XCTAssertEqual(crc16Bits([0]), 0x7FFB)
        XCTAssertEqual(crc16Bits([1]), 0xFFFE)
    }

    // upstream-test: src/crc.rs::deterministic_over_assorted_inputs
    func test_deterministic_over_assorted_inputs() {
        let bits = (0..<40).map { UInt8($0 % 2) }
        XCTAssertEqual(crc16Bits(bits), crc16Bits(bits))
        XCTAssertNotEqual(crc16Bits(bits), crc16Bits(bits.map { 1 - $0 }))
    }

    // upstream-test: src/crc.rs::layer3_crc_mono_matches_byte_oriented_recomputation
    func test_layer3_crc_mono_matches_byte_oriented_recomputation() {
        let header: [UInt8] = [255,251,144,196]
        var side: [UInt8] = Array(0..<17)
        side[16] = 0xA5
        let bits = (header.suffix(2) + side).flatMap { byte in
            (0..<8).reversed().map { (byte >> $0) & 1 }
        }
        XCTAssertEqual(crc16Layer3(header: header, sideInfo: side), crc16Bits(bits.prefix(151)))
    }

    // upstream-test: src/crc.rs::layer3_crc_stereo_uses_256_bits
    func test_layer3_crc_stereo_uses_256_bits() {
        let header: [UInt8] = [255,251,144,4]
        var side = Array(repeating: UInt8(0x5A), count: 32)
        let base = crc16Layer3(header: header, sideInfo: side)
        side[31] ^= 1
        XCTAssertNotEqual(crc16Layer3(header: header, sideInfo: side), base)
        side[31] ^= 1
        XCTAssertEqual(crc16Layer3(header: header, sideInfo: side + [255]), base)
    }

    // upstream-test: src/crc.rs::layer3_crc_independent_of_header_bits_0_15
    func test_layer3_crc_independent_of_header_bits_0_15() {
        var h: [UInt8] = [255,251,144,196]
        let side = Array(repeating: UInt8(0x33), count: 17)
        let base = crc16Layer3(header: h, sideInfo: side)
        h[1] ^= 1
        XCTAssertEqual(crc16Layer3(header: h, sideInfo: side), base)
        h[1] ^= 1
        h[2] ^= 1
        XCTAssertNotEqual(crc16Layer3(header: h, sideInfo: side), base)
    }
}

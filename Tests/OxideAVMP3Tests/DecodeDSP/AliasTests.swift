import Foundation
import XCTest
@testable import OxideAVMP3

func dspGranule(_ type: BlockType = .long, mixed: Bool = false) -> GranuleChannel {
    var gc = GranuleChannel()
    gc.blockType = type
    gc.windowSwitchingFlag = type != .long
    gc.mixedBlockFlag = mixed
    return gc
}

func dspImpulse(_ count: Int, _ index: Int) -> [Float] {
    var result = [Float](repeating: 0, count: count)
    result[index] = 1
    return result
}

struct DSPRandom {
    var state: UInt32

    mutating func next() -> UInt32 {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return state
    }

    mutating func value() -> Double {
        let a = next()
        let magnitude = Double(a & 0xffffff) / Double(0xffffff)
        let exponent = Double((a >> 24) % 24) - 12
        let value = magnitude * exp2(exponent)
        return a & 0x8000 == 0 ? value : -value
    }

    mutating func vector(_ n: Int, zeroModulus: UInt32) -> [Double] {
        (0..<n).map { _ in next() % zeroModulus == 0 ? 0 : value() }
    }
}

final class AliasTests: XCTestCase {
    // upstream-test: src/alias_tests.rs::table_b9_raw_coefficients
    func test_table_b9_raw_coefficients() {
        XCTAssertEqual(aliasCoefficients, [-0.6, -0.535, -0.33, -0.185, -0.095, -0.041, -0.0142, -0.0037])
    }

    // upstream-test: src/alias_tests.rs::butterfly_coefficients_match_derivation
    func test_butterfly_coefficients_match_derivation() {
        for (i, c) in aliasCoefficients.enumerated() {
            let cs = Double(aliasCS[i]), ca = Double(aliasCA[i])
            let denominator = sqrt(1 + c * c)
            XCTAssertEqual(cs, 1 / denominator, accuracy: 1e-6)
            XCTAssertEqual(ca, c / denominator, accuracy: 1e-6)
            XCTAssertEqual(cs * cs + ca * ca, 1, accuracy: 1e-6)
            XCTAssertEqual(ca / cs, c, accuracy: 1e-6)
        }
    }

    // upstream-test: src/alias_tests.rs::cs0_ca0_known_values
    func test_cs0_ca0_known_values() {
        XCTAssertEqual(aliasCS[0], 0.8574933, accuracy: 1e-5)
        XCTAssertEqual(aliasCA[0], -0.5144958, accuracy: 1e-5)
    }

    // upstream-test: src/alias_tests.rs::short_block_passes_through_unchanged
    func test_short_block_passes_through_unchanged() {
        let input = (0..<576).map { Float($0) * 0.5 - 100 }
        XCTAssertEqual(aliasReduce(input, dspGranule(.short)), input)
    }

    // upstream-test: src/alias_tests.rs::mixed_block_gets_single_sb1_butterfly
    func test_mixed_block_gets_single_sb1_butterfly() {
        let input = (0..<576).map { sin(Float($0)) }
        let out = aliasReduce(input, dspGranule(.short, mixed: true))
        for i in input.indices where !(10..<26).contains(i) { XCTAssertEqual(out[i], input[i]) }
        for i in 0..<8 {
            let lo = 17 - i, hi = 18 + i
            XCTAssertEqual(out[lo], input[lo] * aliasCS[i] - input[hi] * aliasCA[i], accuracy: 1e-6)
            XCTAssertEqual(out[hi], input[hi] * aliasCS[i] + input[lo] * aliasCA[i], accuracy: 1e-6)
        }
    }

    // upstream-test: src/alias_tests.rs::long_block_first_boundary_butterfly
    func test_long_block_first_boundary_butterfly() {
        var x = dspImpulse(576, 17)
        x[18] = 2
        let y = aliasReduce(x, dspGranule())
        XCTAssertEqual(y[17], aliasCS[0] - 2 * aliasCA[0], accuracy: 1e-6)
        XCTAssertEqual(y[18], 2 * aliasCS[0] + aliasCA[0], accuracy: 1e-6)
        XCTAssertEqual(y[0], 0)
    }

    // upstream-test: src/alias_tests.rs::long_block_butterflies_use_original_inputs
    func test_long_block_butterflies_use_original_inputs() {
        var x = [Float](repeating: 0, count: 576)
        x[14] = 3
        x[21] = -5
        let y = aliasReduce(x, dspGranule())
        XCTAssertEqual(y[14], 3 * aliasCS[3] + 5 * aliasCA[3], accuracy: 1e-6)
        XCTAssertEqual(y[21], -5 * aliasCS[3] + 3 * aliasCA[3], accuracy: 1e-6)
    }

    // upstream-test: src/alias_tests.rs::long_block_all_31_boundaries_processed
    func test_long_block_all_31_boundaries_processed() {
        let y = aliasReduce(.init(repeating: 1, count: 576), dspGranule())
        XCTAssertEqual(y[557], aliasCS[0] - aliasCA[0], accuracy: 1e-6)
        XCTAssertEqual(y[558], aliasCS[0] + aliasCA[0], accuracy: 1e-6)
        XCTAssertEqual(y[9], 1)
    }

    // upstream-test: src/alias_tests.rs::long_block_no_boundary_below_subband0
    func test_long_block_no_boundary_below_subband0() {
        var x = [Float](repeating: 0, count: 576)
        x[5] = 7
        XCTAssertEqual(aliasReduce(x, dspGranule())[5], 7)
    }
}

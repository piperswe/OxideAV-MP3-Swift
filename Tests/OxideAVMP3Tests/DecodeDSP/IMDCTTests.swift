import Foundation
import XCTest
@testable import OxideAVMP3

final class IMDCTTests: XCTestCase {
    private typealias H = HybridTransform

    private func reference(_ x: [Double]) -> [Double] {
        let n = x.count * 2
        let scale = Double.pi / (2 * Double(n))
        return (0..<n).map { i in
            x.indices.reduce(0.0) { acc, k in
                let angle = scale * Double(2 * i + 1 + n / 2) * Double(2 * k + 1)
                return acc + x[k] * cos(angle)
            }
        }
    }

    // upstream-test: src/imdct_tests.rs::imdct_n12_impulse_closed_form
    func test_imdct_n12_impulse_closed_form() {
        let out = H.imdct(dspImpulse(6, 0).map(Double.init))
        XCTAssertEqual(out.count, 12)
        for i in 0..<12 { XCTAssertEqual(out[i], cos(.pi / 24 * Double(2 * i + 7)), accuracy: 1e-10) }
        XCTAssertEqual(out[0], 0.608761429, accuracy: 1e-8)
        XCTAssertEqual(out[11], -0.793353340, accuracy: 1e-8)
    }

    // upstream-test: src/imdct_tests.rs::imdct_n36_all_ones_reference_values
    func test_imdct_n36_all_ones_reference_values() {
        let out = H.imdct(Array(repeating: 1, count: 18))
        XCTAssertEqual(out.count, 36)
        XCTAssertEqual(out[0], -0.678170847, accuracy: 1e-8)
        XCTAssertEqual(out[18], -0.740093618, accuracy: 1e-8)
    }

    // upstream-test: src/imdct_tests.rs::imdct_linearity
    func test_imdct_linearity() {
        let x = (0..<18).map { sin(Double($0)) }, y = (0..<18).map { cos(Double($0) + 1.5) }
        let z = H.imdct(zip(x,y).map { 0.7 * $0 - 1.3 * $1 })
        let a = H.imdct(x), b = H.imdct(y)
        for i in z.indices { XCTAssertEqual(z[i], 0.7 * a[i] - 1.3 * b[i], accuracy: 1e-10) }
    }

    private func assertWindow(_ w: [Double], edge: Double, middle: Double) {
        let half = w.count / 2
        XCTAssertEqual(w[0], edge, accuracy: 1e-9)
        XCTAssertEqual(w[half - 1], middle, accuracy: 1e-9)
        XCTAssertEqual(w[half], middle, accuracy: 1e-9)
        for i in 0..<half { XCTAssertEqual(w[i], w[w.count - i - 1], accuracy: 1e-12) }
    }

    // upstream-test: src/imdct_tests.rs::long_window_table_byte_exact
    func test_long_window_table_byte_exact() {
        assertWindow(H.longWindow, edge: 0.043619387, middle: 0.999048221)
    }

    // upstream-test: src/imdct_tests.rs::short_window_table_byte_exact
    func test_short_window_table_byte_exact() {
        assertWindow(H.shortWindow, edge: 0.130526192, middle: 0.991444861)
    }

    private func assertCosines(_ table: SIMDTransformMatrix, n: Int) {
        for k in 0..<n/2 {
            for i in 0..<n {
                let angle = Double.pi / Double(2 * n) * Double(2 * i + 1 + n/2) * Double(2 * k + 1)
                let packed = table.coefficients[(i / 4) * (n / 2) + k]
                XCTAssertEqual(packed[i % 4].bitPattern, cos(angle).bitPattern)
            }
        }
    }

    // upstream-test: src/imdct_tests.rs::imdct_long_cos_table_is_bit_exact_vs_inline
    func test_imdct_long_cos_table_is_bit_exact_vs_inline() {
        assertCosines(H.longCosines, n: 36)
    }

    // upstream-test: src/imdct_tests.rs::imdct_short_cos_table_is_bit_exact_vs_inline
    func test_imdct_short_cos_table_is_bit_exact_vs_inline() {
        assertCosines(H.shortCosines, n: 12)
    }

    // upstream-test: src/imdct_tests.rs::imdct_window_tables_are_bit_exact_vs_inline
    func test_imdct_window_tables_are_bit_exact_vs_inline() {
        for window in [H.longWindow, H.shortWindow] {
            for i in window.indices {
                let expected = sin(Double.pi / Double(window.count) * (Double(i) + 0.5))
                XCTAssertEqual(window[i].bitPattern, expected.bitPattern)
            }
        }
    }

    // upstream-test: src/imdct_tests.rs::imdct_table_path_matches_direct_cosine_bit_for_bit
    func test_imdct_table_path_matches_direct_cosine_bit_for_bit() {
        for n in [36, 12] {
            let x = (0..<n / 2).map { sin(Double($0) * 0.618033988 - 3) * (Double($0) + 1) }
            XCTAssertEqual(H.imdct(x).map(\.bitPattern), reference(x).map(\.bitPattern))
        }
    }

    // upstream-test: src/imdct_tests.rs::long_window_squared_sum_two_halves_is_18
    func test_long_window_squared_sum_two_halves_is_18() {
        XCTAssertEqual(H.longWindow.reduce(0) { $0 + $1 * $1 }, 18, accuracy: 1e-12)
    }

    // upstream-test: src/imdct_tests.rs::long_window_family_normal_matches_spec
    func test_long_window_family_normal_matches_spec() {
        let window = H.windowLong(.init(repeating: 1, count: 36), .long)
        for i in window.indices { XCTAssertEqual(window[i], H.longWindow[i], accuracy: 1e-12) }
    }

    // upstream-test: src/imdct_tests.rs::start_block_window_shape_per_spec
    func test_start_block_window_shape_per_spec() {
        let z = H.windowLong(.init(repeating: 1, count: 36), .start)
        let expected = Array(H.longWindow.prefix(18)) + Array(repeating: 1.0, count: 6)
            + (24..<30).map { sin(Double.pi / 12 * (Double($0 - 18) + 0.5)) } + Array(repeating: 0.0, count: 6)
        for i in z.indices { XCTAssertEqual(z[i], expected[i], accuracy: 1e-12) }
        XCTAssertTrue(z[30..<36].allSatisfy { $0 == 0 })
    }

    // upstream-test: src/imdct_tests.rs::stop_block_window_shape_per_spec
    func test_stop_block_window_shape_per_spec() {
        let z = H.windowLong(.init(repeating: 1, count: 36), .end)
        let expected = Array(repeating: 0.0, count: 6)
            + (6..<12).map { sin(Double.pi / 12 * (Double($0 - 6) + 0.5)) }
            + Array(repeating: 1.0, count: 6) + H.longWindow.suffix(18)
        for i in z.indices { XCTAssertEqual(z[i], expected[i], accuracy: 1e-12) }
        XCTAssertTrue(z.prefix(6).allSatisfy { $0 == 0 })
    }

    // upstream-test: src/imdct_tests.rs::short_block_concatenation_table_matches_spec
    func test_short_block_concatenation_table_matches_spec() {
        let z = H.windowShort(.init(repeating: Array(repeating: 1, count: 12), count: 3))
        for i in 0..<36 {
            var expected = 0.0
            for offset in [6, 12, 18] where (0..<12).contains(i - offset) { expected += H.shortWindow[i - offset] }
            XCTAssertEqual(z[i], expected, accuracy: 1e-12)
        }
        XCTAssertTrue(z.prefix(6).allSatisfy { $0 == 0 })
        XCTAssertTrue(z.suffix(6).allSatisfy { $0 == 0 })
    }

    // upstream-test: src/imdct_tests.rs::short_block_middle_overlap_sums_two_sub_blocks
    func test_short_block_middle_overlap_sums_two_sub_blocks() {
        let z = H.windowShort([1.0, 2, 3].map { Array(repeating: $0, count: 12) })
        for i in 12..<18 { XCTAssertEqual(z[i], H.shortWindow[i - 6] + 2 * H.shortWindow[i - 12], accuracy: 1e-12) }
        for i in 18..<24 { XCTAssertEqual(z[i], 2 * H.shortWindow[i - 12] + 3 * H.shortWindow[i - 18], accuracy: 1e-12) }
    }

    // upstream-test: src/imdct_tests.rs::overlap_state_starts_zero
    func test_overlap_state_starts_zero() {
        let state = IMDCTState()
        for sb in 0..<32 { XCTAssertEqual(state.overlap(sb), Array(repeating: 0, count: 18)) }
    }

    private func windowedImpulse(_ k: Int) -> [Float] {
        let x = H.imdct(dspImpulse(18, k).map(Double.init))
        return zip(x, H.longWindow).map { Float($0 * $1) }
    }

    // upstream-test: src/imdct_tests.rs::overlap_first_granule_uses_zero_prev
    func test_overlap_first_granule_uses_zero_prev() {
        var state = IMDCTState()
        let out = imdctGranule(dspImpulse(576, 0), dspGranule(), &state)
        let z = windowedImpulse(0)
        for i in 0..<18 {
            XCTAssertEqual(out[0][i], z[i], accuracy: 1e-5)
            XCTAssertEqual(state.overlap(0)[i], z[i + 18], accuracy: 1e-5)
        }
    }

    // upstream-test: src/imdct_tests.rs::overlap_second_granule_adds_saved_first_half
    func test_overlap_second_granule_adds_saved_first_half() {
        var state = IMDCTState()
        let x = dspImpulse(576, 0)
        _ = imdctGranule(x, dspGranule(), &state)
        let saved = state.overlap(0)
        let out = imdctGranule(x, dspGranule(), &state)
        let z = windowedImpulse(0)
        for i in 0..<18 { XCTAssertEqual(out[0][i], z[i] + saved[i], accuracy: 1e-5) }
    }

    // upstream-test: src/imdct_tests.rs::overlap_per_subband_isolation
    func test_overlap_per_subband_isolation() {
        var state = IMDCTState()
        _ = imdctGranule(dspImpulse(576, 5 * 18), dspGranule(), &state)
        let out = imdctGranule(.init(repeating: 0, count: 576), dspGranule(), &state)
        for i in out.indices { XCTAssertEqual(out[i].contains { $0 != 0 }, i == 5) }
    }

    // upstream-test: src/imdct_tests.rs::frequency_inversion_odd_subbands_odd_times
    func test_frequency_inversion_odd_subbands_odd_times() {
        var state = IMDCTState()
        let y = imdctGranule(.init(repeating: 1, count: 576), dspGranule(), &state)
        for t in 0..<18 {
            XCTAssertEqual(y[1][t], t % 2 == 1 ? -y[0][t] : y[0][t], accuracy: 1e-5)
            XCTAssertEqual(y[2][t], y[0][t], accuracy: 1e-5)
        }
    }

    // upstream-test: src/imdct_tests.rs::frequency_inversion_even_subband_unaffected
    func test_frequency_inversion_even_subband_unaffected() {
        var state = IMDCTState()
        let y = imdctGranule(dspImpulse(576, 4 * 18 + 3), dspGranule(), &state)
        let z = windowedImpulse(3)
        for i in 0..<18 { XCTAssertEqual(y[4][i], z[i], accuracy: 1e-5) }
    }

    // upstream-test: src/imdct_tests.rs::short_block_three_sub_imdcts_per_subband
    func test_short_block_three_sub_imdcts_per_subband() {
        var state = IMDCTState()
        let y = imdctGranule(dspImpulse(576, 1), dspGranule(.short), &state)
        let raw = H.imdct(dspImpulse(6, 0).map(Double.init))
        let window = zip(raw, H.shortWindow).map { Float($0 * $1) }
        XCTAssertTrue(y[0][..<12].allSatisfy { $0 == 0 })
        for i in 0..<6 {
            XCTAssertEqual(y[0][12 + i], window[i], accuracy: 1e-5)
            XCTAssertEqual(state.overlap(0)[i], window[6 + i], accuracy: 1e-5)
        }
        XCTAssertTrue(state.overlap(0)[6...].allSatisfy { $0 == 0 })
    }

    // upstream-test: src/imdct_tests.rs::mixed_block_lower_two_subbands_use_long_window
    func test_mixed_block_lower_two_subbands_use_long_window() {
        let z = windowedImpulse(0)
        for sb in 0..<2 {
            var state = IMDCTState()
            let y = imdctGranule(dspImpulse(576, sb * 18), dspGranule(.short, mixed: true), &state)
            for t in 0..<18 { XCTAssertEqual(y[sb][t], sb * t % 2 == 0 ? z[t] : -z[t], accuracy: 1e-5) }
        }
    }

    // upstream-test: src/imdct_tests.rs::start_block_through_granule_uses_start_window
    func test_start_block_through_granule_uses_start_window() {
        var state = IMDCTState()
        let x = [Float](repeating: 1, count: 18) + [Float](repeating: 0, count: 558)
        _ = imdctGranule(x, dspGranule(.start), &state)
        XCTAssertTrue(state.overlap(0)[12...].allSatisfy { $0 == 0 })
    }

    // upstream-test: src/imdct_tests.rs::stop_block_through_granule_uses_stop_window
    func test_stop_block_through_granule_uses_stop_window() {
        var state = IMDCTState()
        let x = [Float](repeating: 1, count: 18) + [Float](repeating: 0, count: 558)
        let y = imdctGranule(x, dspGranule(.end), &state)
        XCTAssertTrue(y[0][..<6].allSatisfy { $0 == 0 })
    }

    // upstream-test: src/imdct_tests.rs::zero_input_zero_output
    func test_zero_input_zero_output() {
        var state = IMDCTState()
        let out = imdctGranule(.init(repeating: 0, count: 576), dspGranule(), &state)
        for i in 0..<32 {
            XCTAssertTrue(out[i].allSatisfy { $0 == 0 })
            XCTAssertEqual(state.overlap(i), Array(repeating: 0, count: 18))
        }
    }

    // upstream-test: src/imdct_tests.rs::mixed_flag_on_start_end_uses_normal_window_in_low_subbands
    func test_mixed_flag_on_start_end_uses_normal_window_in_low_subbands() {
        for type in [BlockType.start, .end] {
            var mixed = IMDCTState(), long = IMDCTState(), plain = IMDCTState()
            let x: [Float] = (0..<576).map { $0 < 54 ? (Float($0 % 18) + 1) * 0.05 : 0 }
            let m = imdctGranule(x, dspGranule(type, mixed: true), &mixed)
            let l = imdctGranule(x, dspGranule(), &long)
            let p = imdctGranule(x, dspGranule(type), &plain)
            for t in 0..<18 {
                XCTAssertEqual(m[0][t], l[0][t], accuracy: 1e-5)
                XCTAssertEqual(m[1][t], l[1][t], accuracy: 1e-5)
                XCTAssertEqual(m[2][t], p[2][t], accuracy: 1e-5)
            }
            XCTAssertTrue((0..<18).contains { t in
                abs(mixed.overlap(0)[t] - plain.overlap(0)[t]) > 1e-5 || abs(m[0][t] - p[0][t]) > 1e-5
            })
        }
    }

    // upstream-test: src/imdct_tests.rs::interchanged_imdct_matches_reference
    func test_interchanged_imdct_matches_reference() {
        var rng = DSPRandom(state: 0x0409_2026)
        for _ in 0..<256 {
            for n in [36, 12] {
                let x = rng.vector(n / 2, zeroModulus: 7)
                XCTAssertEqual(H.imdct(x).map(\.bitPattern), reference(x).map(\.bitPattern))
            }
        }
    }
}

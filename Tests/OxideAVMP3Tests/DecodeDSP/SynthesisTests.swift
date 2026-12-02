import Foundation
import XCTest
@testable import OxideAVMP3

final class SynthesisTests: XCTestCase {
    private let silentRow = [Double](repeating: 0, count: 32)
    private let silentGranule = [[Float]](repeating: Array(repeating: 0, count: 18), count: 32)

    // upstream-test: src/synth_tests.rs::d_table_length_is_512
    func test_d_table_length_is_512() {
        XCTAssertEqual(synthesisWindow.count, 512)
    }

    // upstream-test: src/synth_tests.rs::d_table_boundary_values_match_spec
    func test_d_table_boundary_values_match_spec() {
        XCTAssertEqual([0, 1, 255, 256, 257, 511].map { synthesisWindow[$0] },
                       [0, -0.000015259, -1.144287109, 1.144989014, 1.144287109, 0.000015259])
    }

    // upstream-test: src/synth_tests.rs::d_table_d256_is_global_maximum
    func test_d_table_d256_is_global_maximum() {
        XCTAssertEqual(synthesisWindow.max(), 1.144989014)
        XCTAssertEqual(synthesisWindow.firstIndex(of: 1.144989014), 256)
    }

    // upstream-test: src/synth_tests.rs::d_table_d255_is_global_minimum
    func test_d_table_d255_is_global_minimum() {
        XCTAssertEqual(synthesisWindow.min(), -1.144287109)
        XCTAssertEqual(synthesisWindow.firstIndex(of: -1.144287109), 255)
    }

    // upstream-test: src/synth_tests.rs::d_table_mirror_symmetry_pairs_match_table_values
    func test_d_table_mirror_symmetry_pairs_match_table_values() {
        for i in [64, 128, 192] { XCTAssertEqual(synthesisWindow[i], synthesisWindow[512 - i]) }
    }

    // upstream-test: src/synth_tests.rs::n_coefficient_matches_spec_formula
    func test_n_coefficient_matches_spec_formula() {
        XCTAssertEqual(synthesisCoefficient(0, 0), sqrt(0.5), accuracy: 1e-12)
        XCTAssertEqual(synthesisCoefficient(0, 31), sqrt(0.5), accuracy: 1e-12)
        XCTAssertEqual(synthesisCoefficient(48, 0), -1, accuracy: 1e-12)
        XCTAssertEqual(synthesisCoefficient(16, 0), 0, accuracy: 1e-12)
    }

    // upstream-test: src/synth_tests.rs::synth_state_default_is_zero
    func test_synth_state_default_is_zero() {
        let state = SynthState()
        XCTAssertTrue((0..<1024).allSatisfy { state.v($0) == 0 })
    }

    // upstream-test: src/synth_tests.rs::synth_state_v_out_of_range_returns_zero
    func test_synth_state_v_out_of_range_returns_zero() {
        let state = SynthState()
        XCTAssertEqual(state.v(1024), 0)
        XCTAssertEqual(state.v(2048), 0)
    }

    // upstream-test: src/synth_tests.rs::zero_input_produces_zero_output
    func test_zero_input_produces_zero_output() {
        var state = SynthState()
        for _ in 0..<32 { XCTAssertEqual(synthRow(silentRow, &state), silentRow) }
        XCTAssertTrue((0..<1024).allSatisfy { state.v($0) == 0 })
    }

    private func assertImpulse(_ k: Int) -> SynthState {
        var state = SynthState()
        let output = synthRow(dspImpulse(32, k).map(Double.init), &state)
        for i in 0..<32 {
            XCTAssertEqual(output[i], synthesisCoefficient(i, k) * synthesisWindow[i], accuracy: 1e-12)
        }
        return state
    }

    // upstream-test: src/synth_tests.rs::impulse_in_subband_0_produces_d_times_n_column
    func test_impulse_in_subband_0_produces_d_times_n_column() {
        let state = assertImpulse(0)
        for i in 0..<64 { XCTAssertEqual(state.v(i), synthesisCoefficient(i, 0), accuracy: 1e-12) }
        XCTAssertTrue((64..<1024).allSatisfy { state.v($0) == 0 })
    }

    // upstream-test: src/synth_tests.rs::impulse_in_subband_5_after_first_iteration_matches_formula
    func test_impulse_in_subband_5_after_first_iteration_matches_formula() {
        _ = assertImpulse(5)
    }

    // upstream-test: src/synth_tests.rs::synth_row_is_linear_in_input
    func test_synth_row_is_linear_in_input() {
        var a = SynthState(), b = SynthState(), c = SynthState()
        let x = dspImpulse(32, 2).map(Double.init), y = dspImpulse(32, 7).map(Double.init)
        let combined = zip(x, y).map { 0.375 * $0 - 1.25 * $1 }
        let left = synthRow(x, &a), right = synthRow(y, &b), sum = synthRow(combined, &c)
        for i in 0..<32 { XCTAssertEqual(sum[i], 0.375 * left[i] - 1.25 * right[i], accuracy: 1e-12) }
    }

    // upstream-test: src/synth_tests.rs::shift_register_propagates_v_across_iterations
    func test_shift_register_propagates_v_across_iterations() {
        var state = assertImpulse(0)
        let snapshot = (0..<64).map(state.v)
        _ = synthRow(silentRow, &state)
        for i in 0..<64 {
            XCTAssertEqual(state.v(i), 0)
            XCTAssertEqual(state.v(i + 64), snapshot[i], accuracy: 1e-12)
        }
    }

    // upstream-test: src/synth_tests.rs::synth_granule_zero_input_yields_zero_pcm
    func test_synth_granule_zero_input_yields_zero_pcm() {
        var state = SynthState()
        XCTAssertEqual(synthGranule(silentGranule, &state), Array(repeating: 0, count: 576))
    }

    // upstream-test: src/synth_tests.rs::synth_granule_first_row_matches_synth_row
    func test_synth_granule_first_row_matches_synth_row() {
        var a = SynthState(), b = SynthState(), block = silentGranule
        block[0][0] = 1
        let pcm = synthGranule(block, &a)
        let row = synthRow(dspImpulse(32, 0).map(Double.init), &b)
        for i in 0..<32 { XCTAssertEqual(Double(pcm[i]), row[i], accuracy: 1e-5) }
    }

    private func filter(_ input: [Float]) -> [Float] {
        var hybrid = IMDCTState(), synth = SynthState()
        return synthGranule(imdctGranule(input, dspGranule(), &hybrid), &synth)
    }

    // upstream-test: src/synth_tests.rs::end_to_end_zero_imdct_to_synth_yields_zero_pcm
    func test_end_to_end_zero_imdct_to_synth_yields_zero_pcm() {
        XCTAssertTrue(filter(.init(repeating: 0, count: 576)).allSatisfy { $0 == 0 })
    }

    // upstream-test: src/synth_tests.rs::end_to_end_synthetic_dc_frequency_in_imdct_produces_finite_pcm
    func test_end_to_end_synthetic_dc_frequency_in_imdct_produces_finite_pcm() {
        let pcm = filter(dspImpulse(576, 0))
        XCTAssertTrue(pcm.allSatisfy { $0.isFinite })
        XCTAssertTrue(pcm.contains { abs($0) > 1e-6 })
    }

    // upstream-test: src/synth_tests.rs::d_table_tail_values_match_table_b3
    func test_d_table_tail_values_match_table_b3() {
        for i in 504..<512 { XCTAssertEqual(synthesisWindow[i], i < 506 ? 0.000030518 : 0.000015259) }
    }

    // upstream-test: src/synth_tests.rs::d_table_first_values_match_table_b3
    func test_d_table_first_values_match_table_b3() {
        XCTAssertEqual(synthesisWindow[0], 0)
        for i in 1..<11 { XCTAssertEqual(synthesisWindow[i], i < 7 ? -0.000015259 : -0.000030518) }
    }

    // upstream-test: src/synth_tests.rs::pcm_zero_maps_to_zero
    func test_pcm_zero_maps_to_zero() {
        XCTAssertEqual(pcmFloatToInt16(0), 0)
    }

    // upstream-test: src/synth_tests.rs::pcm_full_scale_endpoints_map_to_16bit_range
    func test_pcm_full_scale_endpoints_map_to_16bit_range() {
        XCTAssertEqual(pcmFloatToInt16(-1), .min)
        XCTAssertEqual(pcmFloatToInt16(1), .max)
    }

    // upstream-test: src/synth_tests.rs::pcm_scales_by_32768_not_32767
    func test_pcm_scales_by_32768_not_32767() {
        XCTAssertEqual([0.5, -0.5, 0.25].map(pcmFloatToInt16), [16384, -16384, 8192])
    }

    // upstream-test: src/synth_tests.rs::pcm_rounds_to_nearest_not_truncates
    func test_pcm_rounds_to_nearest_not_truncates() {
        let value = Float(100.8 / 32768.0)
        let rounded = Int16((Double(value) * 32768).rounded())
        XCTAssertNotEqual(rounded, Int16(Double(value) * 32768))
        XCTAssertEqual(pcmFloatToInt16(value), rounded)
        XCTAssertEqual(pcmFloatToInt16(value), 101)
    }

    // upstream-test: src/synth_tests.rs::pcm_rounds_half_away_from_zero
    func test_pcm_rounds_half_away_from_zero() {
        XCTAssertEqual(pcmFloatToInt16(100.5 / 32768), 101)
        XCTAssertEqual(pcmFloatToInt16(-100.5 / 32768), -101)
    }

    // upstream-test: src/synth_tests.rs::pcm_clips_out_of_range_inputs
    func test_pcm_clips_out_of_range_inputs() {
        XCTAssertEqual(pcmFloatToInt16(2), .max)
        XCTAssertEqual(pcmFloatToInt16(-2), .min)
    }

    // upstream-test: src/synth_tests.rs::synth_row_interchanged_matrixing_matches_reference
    func test_synth_row_interchanged_matrixing_matches_reference() {
        var rng = DSPRandom(state: 0x5e17_b09a), state = SynthState()
        var reference = [Double](repeating: 0, count: 1024)
        for row in 0..<200 {
            let samples = rng.vector(32, zeroModulus: 6)
            let got = synthRow(samples, &state)
            let first = (0..<64).map { i in
                samples.indices.reduce(0.0) { $0 + synthesisCoefficient(i, $1) * samples[$1] }
            }
            reference = first + reference.prefix(960)
            let wanted = (0..<32).map { j in
                (0..<16).reduce(0.0) { acc, i in
                    let source = 128 * (i / 2) + 96 * (i % 2) + j
                    return acc + reference[source] * synthesisWindow[i * 32 + j]
                }
            }
            XCTAssertEqual(got.map(\.bitPattern), wanted.map(\.bitPattern), "row \(row)")
            XCTAssertEqual((0..<1024).map { state.v($0).bitPattern }, reference.map(\.bitPattern), "row \(row)")
        }
    }
}

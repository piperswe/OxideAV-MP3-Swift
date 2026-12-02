import Foundation
import XCTest
@testable import OxideAVMP3

final class AnalysisFilterbankTests: XCTestCase {

    // upstream-test: src/analysis.rs::c_table_length_is_512
    func testCTableLengthIs512() {
        XCTAssertEqual(AnalysisState.window.count, 512)
    }

    // upstream-test: src/analysis.rs::c_table_boundary_values_match_spec
    func testCTableBoundaryValuesMatchSpec() {
        for (index, value) in [(0, 0.0), (1, -0.000000477), (255, -0.035758972), (256, 0.035780907), (257, 0.035758972), (511, 0.000000477)] {
            XCTAssertEqual(AnalysisState.window[index], value)
        }
    }

    // upstream-test: src/analysis.rs::c_table_c256_is_global_maximum
    func testCTableC256IsGlobalMaximum() {
        let maximum = AnalysisState.window.max()
        XCTAssertEqual(maximum, 0.035780907)
        XCTAssertEqual(AnalysisState.window.firstIndex(of: 0.035780907), 256)
    }

    // upstream-test: src/analysis.rs::c_table_satisfies_polyphase_symmetry
    func testCTableSatisfiesPolyphaseSymmetry() {
        let c = AnalysisState.window
        for i in 1..<256 {
            XCTAssertLessThan(abs(c[512 - i] - (i % 64 == 0 ? c[i] : -c[i])), 1e-12)
        }
    }

    // upstream-test: src/analysis.rs::m_coefficient_k16_is_unity
    func testMCoefficientK16IsUnity() {
        for i in 0..<32 { XCTAssertLessThan(abs(AnalysisState.coefficient(i, 16) - 1), 1e-12) }
    }

    // upstream-test: src/analysis.rs::m_coefficient_i0_specific_values
    func testMCoefficientI0SpecificValues() {
        for k in 0..<64 {
            XCTAssertLessThan(abs(AnalysisState.coefficient(0, k) - cos(Double(k - 16) * .pi / 64)), 1e-12)
        }
    }

    // upstream-test: src/analysis.rs::m_coefficient_matches_spec_formula_full_range
    func testMCoefficientMatchesSpecFormulaFullRange() {
        for i in 0..<32 {
            for k in 0..<64 {
                let expected = cos(Double(2 * i + 1) * Double(k - 16) * .pi / 64)
                XCTAssertLessThan(abs(AnalysisState.coefficient(i, k) - expected), 1e-12)
            }
        }
    }

    // upstream-test: src/analysis.rs::analysis_state_default_is_all_zero
    func testAnalysisStateDefaultIsAllZero() {
        XCTAssertEqual(AnalysisState().samples, Array(repeating: 0, count: 512))
    }

    // upstream-test: src/analysis.rs::analyze_row_zero_input_yields_zero_output_at_start
    func testAnalyzeRowZeroInputYieldsZeroOutputAtStart() {
        var state = AnalysisState()
        let zero = [Double](repeating: 0, count: 32)
        XCTAssertEqual(state.analyzeRow(zero), zero)
    }

    // upstream-test: src/analysis.rs::analyze_row_input_shift_places_pcm_in_low_indices
    func testAnalyzeRowInputShiftPlacesPcmInLowIndices() {
        var state = AnalysisState()
        let input = (1...32).map(Double.init)
        _ = state.analyzeRow(input)
        XCTAssertEqual(state.samples, input.reversed() + Array(repeating: 0, count: 480))
    }

    // upstream-test: src/analysis.rs::analyze_row_second_call_shifts_previous_block_to_positions_32_to_63
    func testAnalyzeRowSecondCallShiftsPreviousBlockToPositions32To63() {
        var state = AnalysisState()
        let a = (1...32).map(Double.init)
        let b = a.map { -$0 * 0.5 }
        _ = state.analyzeRow(a)
        _ = state.analyzeRow(b)
        XCTAssertEqual(state.samples, Array(b.reversed()) + Array(a.reversed()) + Array(repeating: 0, count: 448))
    }

    // upstream-test: src/analysis.rs::analyze_row_is_linear_in_input
    func testAnalyzeRowIsLinearInInput() {
        let a = (0..<32).map { sin(Double($0) * 0.13) }
        let b = (0..<32).map { cos(Double($0) * 0.27 + 0.4) }
        var x = AnalysisState(), y = AnalysisState(), z = AnalysisState()
        let ax = x.analyzeRow(a), by = y.analyzeRow(b)
        let out = z.analyzeRow(zip(a, b).map { 0.6 * $0 - 1.3 * $1 })
        for i in out.indices { XCTAssertLessThan(abs(out[i] - (0.6 * ax[i] - 1.3 * by[i])), 64e-12) }
    }

    // upstream-test: src/analysis.rs::pcm_round_trip_steady_state_delay_481_rms_under_1e_minus_4
    func testPcmRoundTripSteadyStateDelay481RmsUnder1eMinus4() {
        let pcm = (0..<6400).map { i -> Double in
            let t = Double(i)
            return 0.4 * sin(t * 0.02) + 0.3 * cos(t * 0.13 + 1) + 0.2 * sin(t * 0.37)
        }
        var analysis = AnalysisState(), synth = SynthState()
        var recovered = [Double]()
        for i in stride(from: 0, to: pcm.count, by: 32) {
            recovered += synthRow(analysis.analyzeRow(Array(pcm[i..<i + 32])), &synth)
        }
        let errors = (1024..<pcm.count).map { recovered[$0] - pcm[$0 - 481] }
        XCTAssertLessThan(sqrt(errors.reduce(0) { $0 + $1 * $1 } / Double(errors.count)), 1e-4)
    }

    // upstream-test: src/analysis.rs::synth_then_analyze_per_subband_dc_tone_round_trip_ripple_under_1e_minus_12
    func testSynthThenAnalyzePerSubbandDcToneRoundTripRippleUnder1eMinus12() {
        for subband in 0..<32 {
            var analysis = AnalysisState(), synth = SynthState()
            var signal = [Double](repeating: 0, count: 32)
            signal[subband] = 1
            let recovered = (0..<48).map { _ in analysis.analyzeRow(synthRow(signal, &synth))[subband] }.suffix(16)
            let mean = recovered.reduce(0, +) / 16
            let sum = recovered.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
            XCTAssertLessThan(sqrt(sum / 16), 1e-12)
        }
    }

    // upstream-test: src/analysis.rs::analyze_row_interchanged_matrixing_matches_reference
    func testAnalyzeRowInterchangedMatrixingMatchesReference() {
        var state = AnalysisState(), seed: UInt32 = 0xa11a1f5e
        var history = [Double](repeating: 0, count: 512)
        for _ in 0..<200 {
            let pcm: [Double] = (0..<32).map { _ in
                seed ^= seed << 13
                seed ^= seed >> 17
                seed ^= seed << 5
                if seed % 6 == 0 { return 0 }
                let magnitude = Double(seed & 0xffffff) / Double(0xffffff)
                let exponent = Double((seed >> 24) % 16) - 8
                return magnitude * exp2(exponent) * (seed & 0x8000 == 0 ? 1 : -1)
            }
            let got = state.analyzeRow(pcm)
            history = Array(pcm.reversed()) + history.prefix(480)
            let folded = (0..<64).map { i in
                (0..<8).reduce(0.0) { acc, j in
                    let idx = i + 64 * j
                    return acc + AnalysisState.window[idx] * history[idx]
                }
            }
            for i in 0..<32 {
                let expected = (0..<64).reduce(0.0) { $0 + AnalysisState.coefficient(i, $1) * folded[$1] }
                XCTAssertEqual(got[i].bitPattern, expected.bitPattern)
            }
            XCTAssertEqual(state.samples.map(\.bitPattern), history.map(\.bitPattern))
        }
    }

    // upstream-test: src/analysis.rs::analyze_granule_zero_input_yields_zero_subband_block
    func testAnalyzeGranuleZeroInputYieldsZeroSubbandBlock() {
        var state = AnalysisState()
        XCTAssertEqual(state.analyzeGranule(Array(repeating: 0, count: 576)), Array(repeating: Array(repeating: 0, count: 18), count: 32))
    }

    // upstream-test: src/analysis.rs::analyze_granule_first_row_matches_analyze_row
    func testAnalyzeGranuleFirstRowMatchesAnalyzeRow() {
        var blockState = AnalysisState(), rowState = AnalysisState()
        var pcm = [Float](repeating: 0, count: 576)
        for i in 0..<32 { pcm[i] = Float(i + 1) * 0.01 }
        let block = blockState.analyzeGranule(pcm)
        let row = rowState.analyzeRow(pcm.prefix(32).map(Double.init)).map(Float.init)
        for i in 0..<32 { XCTAssertLessThanOrEqual(abs(row[i] - block[i][0]), Float.ulpOfOne * max(64, abs(row[i]) * 16)) }
    }
}

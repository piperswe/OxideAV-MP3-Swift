import Foundation
import XCTest
@testable import OxideAVMP3

final class ForwardMDCTTests: XCTestCase {
    private func reference(_ input: [Double]) -> [Double] {
        let n = input.count
        let scale = Double.pi / (2 * Double(n))
        return (0..<n / 2).map { k in
            input.enumerated().reduce(0) { sum, element in
                let a = Double(2 * element.offset + 1 + n / 2)
                return sum + element.element * cos(scale * a * Double(2 * k + 1))
            }
        }
    }

    private func checkReference(_ input: [Double], tolerance: Double, file: StaticString = #filePath, line: UInt = #line) {
        for (actual, expected) in zip(ForwardMDCT.transform(input), reference(input)) {
            XCTAssertLessThan(abs(actual - expected), tolerance, file: file, line: line)
        }
    }
    // upstream-test: src/mdct.rs::mdct_n12_impulse_closed_form_first_sample
    func testMdctN12ImpulseClosedFormFirstSample() {
        var input = [Double](repeating: 0, count: 12)
        input[0] = 1
        let bins = ForwardMDCT.transform(input)
        XCTAssertEqual(bins.count, 6)
        for k in bins.indices {
            XCTAssertLessThan(abs(bins[k] - cos(Double.pi / 24 * 7 * Double(2 * k + 1))), 1e-10)
        }
    }

    // upstream-test: src/mdct.rs::mdct_n12_impulse_last_sample
    func testMdctN12ImpulseLastSample() {
        var input = [Double](repeating: 0, count: 12)
        input[11] = 1
        let bins = ForwardMDCT.transform(input)
        XCTAssertEqual(bins.count, 6)
        for k in bins.indices {
            XCTAssertLessThan(abs(bins[k] - cos(Double.pi / 24 * 29 * Double(2 * k + 1))), 1e-10)
        }
    }

    // upstream-test: src/mdct.rs::mdct_n36_impulse_closed_form
    func testMdctN36ImpulseClosedForm() {
        var input = [Double](repeating: 0, count: 36)
        input[5] = 1
        let bins = ForwardMDCT.transform(input)
        XCTAssertEqual(bins.count, 18)
        for k in bins.indices {
            XCTAssertLessThan(abs(bins[k] - cos(Double.pi / 72 * 29 * Double(2 * k + 1))), 1e-10)
        }
    }

    // upstream-test: src/mdct.rs::mdct_n12_linearity
    func testMdctN12Linearity() {
        let x = (0..<12).map { sin(Double($0)) }
        let y = (0..<12).map { cos(Double($0) + 0.3) }
        let a = 0.6, b = -1.4
        let combined = ForwardMDCT.transform(zip(x, y).map { a * $0 + b * $1 })
        let xk = ForwardMDCT.transform(x), yk = ForwardMDCT.transform(y)
        for k in combined.indices { XCTAssertLessThan(abs(combined[k] - (a * xk[k] + b * yk[k])), 1e-10) }
    }

    // upstream-test: src/mdct.rs::mdct_imdct_roundtrip_n12_tone
    func testMdctImdctRoundtripN12Tone() {
        for k in 0..<6 {
            var bins = [Double](repeating: 0, count: 6)
            bins[k] = 1
            let reconstructed = ForwardMDCT.transform(HybridTransform.imdct(bins))
            for i in bins.indices {
                XCTAssertLessThan(abs(reconstructed[i] - bins[i] * 6), 1e-10)
            }
        }
    }

    // upstream-test: src/mdct.rs::mdct_imdct_roundtrip_n12_mixed_spectrum
    func testMdctImdctRoundtripN12MixedSpectrum() {
        let bins = (0..<6).map { i -> Double in
            let k = Double(i)
            return cos(k + 0.7) - 0.3 * sin(k * 2.1)
        }
        let reconstructed = ForwardMDCT.transform(HybridTransform.imdct(bins))
        for k in bins.indices { XCTAssertLessThan(abs(reconstructed[k] - 6 * bins[k]), 8e-10) }
    }

    // upstream-test: src/mdct.rs::analysis_short_window_matches_synthesis_short_window_byte_for_byte
    func testAnalysisShortWindowMatchesSynthesisShortWindowByteForByte() {
        let samples = ForwardMDCT.shortSines
        for i in 0..<12 {
            let expected = sin((Double.pi / 12) * (Double(i) + 0.5))
            XCTAssertLessThan(abs(samples[i] - expected), 1e-10)
            XCTAssertLessThan(abs(samples[i] - samples[11 - i]), 1e-10)
        }
        let energy = samples.reduce(0) { $0 + $1 * $1 }
        XCTAssertLessThan(abs(energy - 6), 16e-10)
    }

    // upstream-test: src/mdct.rs::mdct_n36_linearity
    func testMdctN36Linearity() {
        let x = (0..<36).map { sin(Double($0) * 0.31) }
        let y = (0..<36).map { cos(Double($0) * 0.17 + 1.1) }
        let a = 0.9, b = 0.4
        let combined = ForwardMDCT.transform(zip(x, y).map { a * $0 + b * $1 })
        let xk = ForwardMDCT.transform(x), yk = ForwardMDCT.transform(y)
        for k in combined.indices { XCTAssertLessThan(abs(combined[k] - (a * xk[k] + b * yk[k])), 1e-10) }
    }

    // upstream-test: src/mdct.rs::mdct_imdct_roundtrip_n36_tone
    func testMdctImdctRoundtripN36Tone() {
        for k in 0..<18 {
            var bins = [Double](repeating: 0, count: 18)
            bins[k] = 1
            let reconstructed = ForwardMDCT.transform(HybridTransform.imdct(bins))
            for i in bins.indices {
                XCTAssertLessThan(abs(reconstructed[i] - bins[i] * 18), 18e-10)
            }
        }
    }

    // upstream-test: src/mdct.rs::mdct_imdct_roundtrip_n36_mixed_spectrum
    func testMdctImdctRoundtripN36MixedSpectrum() {
        let bins = (0..<18).map { i -> Double in
            let k = Double(i)
            return sin(k * 0.41) + 0.5 * cos(k * 1.7 - 0.3)
        }
        let reconstructed = ForwardMDCT.transform(HybridTransform.imdct(bins))
        for k in bins.indices { XCTAssertLessThan(abs(reconstructed[k] - 18 * bins[k]), 32e-10) }
    }

    // upstream-test: src/mdct.rs::analysis_long_window_matches_synthesis_long_window_byte_for_byte
    func testAnalysisLongWindowMatchesSynthesisLongWindowByteForByte() {
        let samples = ForwardMDCT.longSines
        for i in 0..<36 {
            let expected = sin((Double.pi / 36) * (Double(i) + 0.5))
            XCTAssertLessThan(abs(samples[i] - expected), 1e-10)
            XCTAssertLessThan(abs(samples[i] - samples[35 - i]), 1e-10)
        }
        let energy = samples.reduce(0) { $0 + $1 * $1 }
        XCTAssertLessThan(abs(energy - 18), 32e-10)
    }

    // upstream-test: src/mdct.rs::mdct_n36_constant_one_bin_zero_spot_checks
    func testMdctN36ConstantOneBinZeroSpotChecks() {
        checkReference(Array(repeating: 1, count: 36), tolerance: 36e-10)
    }

    // upstream-test: src/mdct.rs::mdct_n12_matches_spec_sum_on_arbitrary_input
    func testMdctN12MatchesSpecSumOnArbitraryInput() {
        checkReference([0.5, -0.2, 0.7, 0.1, -0.4, 0.9, 0.3, -0.6, 0.15, 0.8, -0.25, 0.55], tolerance: 12e-10)
    }

    // upstream-test: src/mdct.rs::mdct_output_length_is_half_n
    func testMdctOutputLengthIsHalfN() {
        for n in [12, 36] { XCTAssertEqual(ForwardMDCT.transform(Array(repeating: 0, count: n)).count, n / 2) }
    }

    // upstream-test: src/mdct.rs::window_long_family_analysis_long_block_is_plain_sine_window
    func testWindowLongFamilyAnalysisLongBlockIsPlainSineWindow() {
        let out = ForwardMDCT.longWindow(Array(repeating: 1, count: 36), type: .long)
        for i in out.indices { XCTAssertLessThan(abs(out[i] - ForwardMDCT.longSines[i]), 1e-10) }
    }

    // upstream-test: src/mdct.rs::window_long_family_analysis_start_block_matches_spec_partition
    func testWindowLongFamilyAnalysisStartBlockMatchesSpecPartition() {
        let input = (1...36).map { Double($0) * 0.1 }
        let out = ForwardMDCT.longWindow(input, type: .start)
        let weights = Array(ForwardMDCT.longSines.prefix(18)) + Array(repeating: 1, count: 6)
            + ForwardMDCT.shortSines.suffix(6) + Array(repeating: 0, count: 6)
        for i in out.indices { XCTAssertLessThan(abs(out[i] - input[i] * weights[i]), 1e-10) }
    }

    // upstream-test: src/mdct.rs::window_long_family_analysis_end_block_matches_spec_partition
    func testWindowLongFamilyAnalysisEndBlockMatchesSpecPartition() {
        let input = (1...36).map { Double($0) * 0.1 }
        let out = ForwardMDCT.longWindow(input, type: .end)
        let weights = Array(repeating: 0.0, count: 6) + ForwardMDCT.shortSines.prefix(6)
            + Array(repeating: 1, count: 6) + ForwardMDCT.longSines.suffix(18)
        for i in out.indices { XCTAssertLessThan(abs(out[i] - input[i] * weights[i]), 1e-10) }
    }

    // upstream-test: src/mdct.rs::window_long_family_analysis_start_then_end_complementary_zero_regions
    func testWindowLongFamilyAnalysisStartThenEndComplementaryZeroRegions() {
        let input = [Double](repeating: 1, count: 36)
        let start = ForwardMDCT.longWindow(input, type: .start)
        let end = ForwardMDCT.longWindow(input, type: .end)
        for i in 30..<36 {
            XCTAssertEqual(start[i], 0)
            XCTAssertNotEqual(end[i], 0)
        }
        for i in 0..<6 {
            XCTAssertNotEqual(start[i], 0)
            XCTAssertEqual(end[i], 0)
        }
    }

    // upstream-test: src/mdct.rs::window_short_analysis_extracts_three_sub_blocks_with_correct_overlap
    func testWindowShortAnalysisExtractsThreeSubBlocksWithCorrectOverlap() {
        let input = (1...36).map(Double.init)
        let windows = ForwardMDCT.shortWindows(input)
        for j in 0..<3 {
            for k in 0..<12 {
                let expected = input[6 + 6 * j + k] * ForwardMDCT.shortSines[k]
                XCTAssertLessThan(abs(windows[j][k] - expected), 1e-10)
            }
        }
        for j in 0..<2 {
            for k in 0..<6 {
                let value = Double(12 + 6 * j + k + 1)
                XCTAssertLessThan(abs(windows[j][6 + k] / ForwardMDCT.shortSines[6 + k] - value), 1e-10)
                XCTAssertLessThan(abs(windows[j + 1][k] / ForwardMDCT.shortSines[k] - value), 1e-10)
            }
        }
    }

    // upstream-test: src/mdct.rs::mdct_state_default_is_all_zero
    func testMdctStateDefaultIsAllZero() {
        XCTAssertEqual(MDCTState().saved, Array(repeating: 0, count: 18))
    }

    // upstream-test: src/mdct.rs::forward_overlap_first_granule_head_is_zero_tail_is_input
    func testForwardOverlapFirstGranuleHeadIsZeroTailIsInput() {
        var state = MDCTState()
        let input = (1...18).map { Double($0) * 0.5 }
        XCTAssertEqual(state.forwardOverlap(input), Array(repeating: 0, count: 18) + input)
        XCTAssertEqual(state.saved, input)
    }

    // upstream-test: src/mdct.rs::forward_overlap_second_granule_head_is_prev_tail_is_current
    func testForwardOverlapSecondGranuleHeadIsPrevTailIsCurrent() {
        var state = MDCTState()
        let first = (0..<18).map { Double($0) * 0.25 }
        let next = (0..<18).map { Double($0 + 100) * 0.25 }
        _ = state.forwardOverlap(first)
        XCTAssertEqual(state.forwardOverlap(next), first + next)
        XCTAssertEqual(state.saved, next)
    }

    // upstream-test: src/mdct.rs::forward_overlap_then_imdct_state_zero_input_zero_output
    func testForwardOverlapThenImdctStateZeroInputZeroOutput() {
        var state = MDCTState()
        let zero = [Double](repeating: 0, count: 18)
        XCTAssertEqual(state.forwardOverlap(zero), zero + zero)
        XCTAssertEqual(state.saved, zero)
    }

    // upstream-test: src/mdct.rs::analysis_synthesis_long_block_tdac_recovery
    func testAnalysisSynthesisLongBlockTdacRecovery() {
        var inputs = [[Double]](), state = MDCTState()
        var tail = [Double](repeating: 0, count: 18)
        for j in 0..<3 {
            let signal = (0..<18).map { i -> Double in
                sin(Double(j * 17 + i) * 0.31) + 0.3 * cos(Double(i) * 0.7 + Double(j))
            }
            inputs.append(signal)
            let frame = ForwardMDCT.longWindow(state.forwardOverlap(signal), type: .long)
            let bins = ForwardMDCT.transform(frame)
            let synthesis = zip(HybridTransform.imdct(bins), ForwardMDCT.longSines).map(*)
            if j == 2 {
                for i in 0..<18 { XCTAssertLessThan(abs((synthesis[i] + tail[i]) - 9 * inputs[1][i]), 64e-10) }
            }
            tail = Array(synthesis.suffix(18))
        }
    }

    // upstream-test: src/mdct.rs::mdct_imdct_time_roundtrip_factor_is_n_quarter_for_n12_impulse
    func testMdctImdctTimeRoundtripFactorIsNQuarterForN12Impulse() {
        var impulse = [Double](repeating: 0, count: 12)
        impulse[0] = 1
        let output = HybridTransform.imdct(ForwardMDCT.transform(impulse))
        for (index, expected) in [(0, 3.0), (5, -3.0), (6, 0.0), (11, 0.0)] {
            XCTAssertLessThan(abs(output[index] - expected), 1e-10)
        }
    }

    // upstream-test: src/mdct.rs::mdct_fast_paths_match_generic_form
    func testMdctFastPathsMatchGenericForm() {
        var seed: UInt32 = 0x3dc70409
        for _ in 0..<256 {
            for n in [36, 12] {
                let input = (0..<n).map { _ -> Double in
                    seed ^= seed << 13
                    seed ^= seed >> 17
                    seed ^= seed << 5
                    if seed % 7 == 0 { return 0 }
                    let mag = Double(seed & 0xffffff) / Double(0xffffff)
                    let exponent = Double((seed >> 24) % 24) - 12
                    return mag * exp2(exponent) * (seed & 0x8000 != 0 ? -1 : 1)
                }
                let bins = ForwardMDCT.transform(input)
                let expected = reference(input)
                XCTAssertEqual(bins.map(\.bitPattern), expected.map(\.bitPattern))
            }
        }
        for window in [ForwardMDCT.longSines, ForwardMDCT.shortSines] {
            for i in window.indices {
                let sine = sin((Double.pi / Double(window.count)) * (Double(i) + 0.5))
                XCTAssertEqual(window[i].bitPattern, sine.bitPattern)
            }
        }
    }
}

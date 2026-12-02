import Foundation
import XCTest

@testable import OxideAVMP3

final class OuterLoopTests: XCTestCase {

    private enum Family { case long, start, end, short, mixed }
    private let tone = (0..<576).map { sin(Float($0) * 0.013) * 100 }
    private func loaded(_ range: Range<Int>) -> [Float] {
        var xr = [Float](repeating: 0, count: 576)
        for i in range { xr[i] = 500 + Float(i - range.lowerBound) * 7.3 }
        return xr
    }
    private func template(_ family: Family) -> GranuleChannel {
        var gc = GranuleChannel()
        gc.windowSwitchingFlag = family != .long
        gc.blockType = family == .long ? .long : family == .start ? .start : family == .end ? .end : .short
        gc.mixedBlockFlag = family == .mixed
        return gc
    }
    private func longThresholds(_ value: Double) -> [Double] { Array(repeating: value, count: 21) }
    private func shortThresholds(_ value: Double) -> [[Double]] {
        Array(repeating: [value, value, value], count: 12)
    }
    private func run(_ family: Family, _ xr: [Float], _ threshold: Double) -> OuterLoopResult {
        let search =
            family == .mixed ? outerLoopSearchMixed : family == .short ? outerLoopSearchShort : outerLoopSearchLong
        return search(xr, template(family), 44100, .mpeg1, 2000, threshold, 64)
    }
    private func perBand(_ family: Family, _ xr: [Float], _ long: [Double], _ short: [[Double]]) -> OuterLoopResult
    {
        if family == .short {
            return outerLoopSearchShortPerBand(xr, template(family), 44100, .mpeg1, 2000, short, 64)
        }
        return outerLoopSearchMixedPerBand(xr, template(family), 44100, .mpeg1, 2000, long, short, 64)
    }
    private func checkFirst(_ r: OuterLoopResult) {
        XCTAssertTrue(r.stats.converged)
        XCTAssertEqual(r.stats.iterations, 1)
        XCTAssertEqual(r.stats.bandsAmplified, 0)
        XCTAssertEqual(r.subblockGain, [0, 0, 0])
        XCTAssertEqual(r.scalefactors, ScaleFactors())
    }
    private func checkEqual(_ a: OuterLoopResult, _ b: OuterLoopResult) {
        XCTAssertEqual(a.stats, b.stats)
        XCTAssertEqual(a.scalefactors, b.scalefactors)
        XCTAssertEqual(a.globalGain, b.globalGain)
        XCTAssertEqual(a.scalefacScale, b.scalefacScale)
        XCTAssertEqual(a.subblockGain, b.subblockGain)
        XCTAssertEqual(a.lines, b.lines)
    }
    private func checkCaps(_ r: OuterLoopResult) {
        for (b, v) in r.scalefactors.long.enumerated() { XCTAssertLessThanOrEqual(v, scalefacLongUpperLimit(b)) }
        for (b, row) in r.scalefactors.short.enumerated() {
            XCTAssertTrue(row.allSatisfy { $0 <= scalefacShortUpperLimit(b) })
        }
    }

    // upstream-test: src/outer_loop.rs::upper_limits_match_spec
    func test_upper_limits_match_spec() throws {
        XCTAssertEqual(
            (0..<21).map(scalefacLongUpperLimit), Array(repeating: 15, count: 11) + Array(repeating: 7, count: 10))
    }

    // upstream-test: src/outer_loop.rs::band_distortion_zero_when_perfect
    func test_band_distortion_zero_when_perfect() throws {
        XCTAssertTrue(bandDistortionLong(tone, tone, ScaleFactors(), false, 44100, .mpeg1).allSatisfy { $0 == 0 })
    }

    // upstream-test: src/outer_loop.rs::outer_loop_terminates_with_huge_threshold
    func test_outer_loop_terminates_with_huge_threshold() throws {
        let r = run(.long, tone, 1e30)
        checkFirst(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_terminates_with_tiny_threshold
    func test_outer_loop_terminates_with_tiny_threshold() throws {
        let r = run(.long, tone, 0)
        XCTAssertFalse(r.stats.converged)
        XCTAssertGreaterThan(r.stats.bandsAmplified, 0)
        XCTAssertGreaterThanOrEqual(r.stats.iterations, 2)
        checkCaps(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_does_not_escalate_when_threshold_easily_met
    func test_outer_loop_does_not_escalate_when_threshold_easily_met() throws {
        let r = run(.long, tone, 1e30)
        checkFirst(r)
        XCTAssertFalse(r.scalefacScale)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_escalates_scalefac_scale_when_cap_would_terminate
    func test_outer_loop_escalates_scalefac_scale_when_cap_would_terminate() throws {
        let r = run(.long, loaded(288..<342), 1e-16)
        XCTAssertTrue(r.scalefacScale)
        checkCaps(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_amplifies_only_offending_bands
    func test_outer_loop_amplifies_only_offending_bands() throws {
        let r = run(.long, loaded(4..<8), 0)
        var factors = r.scalefactors
        XCTAssertGreaterThan(factors.long[1], 0)
        factors.long[1] = 0
        XCTAssertEqual(factors, ScaleFactors())
    }

    // upstream-test: src/outer_loop.rs::outer_loop_long_gain_fits_band_aligned_wire_partition
    func test_outer_loop_long_gain_fits_band_aligned_wire_partition() throws {
        let r = run(.long, tone, 1e-9)
        let c = try XCTUnwrap(exactBitCountBandAligned(r.lines, GranuleChannel(), 44100, .mpeg1))
        XCTAssertLessThanOrEqual(c.bits, 2000)
        let sb = subdivideBands(44100, .mpeg1, c.split.bigPairs)
        XCTAssertTrue(c.regionEnds == sb.regionEnds)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_default_preflag_off_when_threshold_easily_met
    func test_outer_loop_default_preflag_off_when_threshold_easily_met() throws {
        XCTAssertFalse(run(.long, tone, 1e30).preflag)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_default_preflag_off_when_only_low_bands_over_threshold
    func test_outer_loop_default_preflag_off_when_only_low_bands_over_threshold() throws {
        XCTAssertFalse(run(.long, loaded(5..<6), 1e-30).preflag)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_preflag_fires_when_all_upper_four_over_threshold
    func test_outer_loop_preflag_fires_when_all_upper_four_over_threshold() throws {
        XCTAssertTrue(run(.long, loaded(196..<418), 1e-30).preflag)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_preflag_off_when_only_three_upper_bands_over
    func test_outer_loop_preflag_off_when_only_three_upper_bands_over() throws {
        XCTAssertFalse(run(.long, loaded(238..<418), 1e-30).preflag)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_start_template_terminates_with_huge_threshold
    func test_outer_loop_start_template_terminates_with_huge_threshold() throws {
        let r = run(.start, tone, 1e30)
        checkFirst(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_end_template_terminates_with_huge_threshold
    func test_outer_loop_end_template_terminates_with_huge_threshold() throws {
        let r = run(.end, tone, 1e30)
        checkFirst(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_start_template_matches_long_template_on_identical_xr
    func test_outer_loop_start_template_matches_long_template_on_identical_xr() throws {
        checkEqual(run(.long, tone, 1e-3), run(.start, tone, 1e-3))
    }

    // upstream-test: src/outer_loop.rs::outer_loop_end_template_matches_long_template_on_identical_xr
    func test_outer_loop_end_template_matches_long_template_on_identical_xr() throws {
        checkEqual(run(.long, tone, 1e-3), run(.end, tone, 1e-3))
    }

    // upstream-test: src/outer_loop.rs::outer_loop_start_template_amplifies_under_tiny_threshold
    func test_outer_loop_start_template_amplifies_under_tiny_threshold() throws {
        let r = run(.start, tone, 0)
        XCTAssertFalse(r.stats.converged)
        XCTAssertGreaterThan(r.stats.bandsAmplified, 0)
        XCTAssertGreaterThanOrEqual(r.stats.iterations, 2)
        checkCaps(r)
    }

    // upstream-test: src/outer_loop.rs::short_upper_limits_match_spec
    func test_short_upper_limits_match_spec() throws {
        XCTAssertEqual(
            (0..<12).map(scalefacShortUpperLimit), Array(repeating: 15, count: 6) + Array(repeating: 7, count: 6))
    }

    // upstream-test: src/outer_loop.rs::short_band_distortion_zero_when_perfect
    func test_short_band_distortion_zero_when_perfect() throws {
        XCTAssertTrue(
            bandDistortionShort(tone, tone, ScaleFactors(), false, 44100, .mpeg1).joined().allSatisfy { $0 == 0 })
    }

    // upstream-test: src/outer_loop.rs::outer_loop_short_terminates_with_huge_threshold
    func test_outer_loop_short_terminates_with_huge_threshold() throws {
        let r = run(.short, tone, 1e30)
        checkFirst(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_short_terminates_with_tiny_threshold
    func test_outer_loop_short_terminates_with_tiny_threshold() throws {
        let r = run(.short, tone, 0)
        XCTAssertFalse(r.stats.converged)
        XCTAssertGreaterThan(r.stats.bandsAmplified, 0)
        XCTAssertGreaterThanOrEqual(r.stats.iterations, 2)
        checkCaps(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_short_amplifies_only_offending_cells
    func test_outer_loop_short_amplifies_only_offending_cells() throws {
        let r = run(.short, loaded(16..<20), 0)
        var factors = r.scalefactors
        XCTAssertGreaterThan(factors.short[1][1], 0)
        factors.short[1][1] = 0
        XCTAssertEqual(factors, ScaleFactors())
    }

    // upstream-test: src/outer_loop.rs::outer_loop_short_raises_subblock_gain_on_extreme_window
    func test_outer_loop_short_raises_subblock_gain_on_extreme_window() throws {
        var xr = [Float](repeating: 0, count: 576)
        for i in [0, 1, 2, 3, 12, 13, 14, 15] { xr[i] = 5e9 }
        let gain = run(.short, xr, 1e30).subblockGain
        XCTAssertTrue((1...7).contains(gain[0]))
        XCTAssertEqual(Array(gain.dropFirst()), [0, 0])
    }

    // upstream-test: src/outer_loop.rs::outer_loop_short_subblock_gain_stays_zero_on_quiet_input
    func test_outer_loop_short_subblock_gain_stays_zero_on_quiet_input() throws {
        XCTAssertEqual(run(.short, tone, 1e30).subblockGain, [0, 0, 0])
    }

    // upstream-test: src/outer_loop.rs::outer_loop_short_default_preflag_off
    func test_outer_loop_short_default_preflag_off() throws {
        XCTAssertFalse(run(.short, tone, 1e30).preflag)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_short_escalates_scalefac_scale_when_cap_would_terminate
    func test_outer_loop_short_escalates_scalefac_scale_when_cap_would_terminate() throws {
        let r = run(.short, loaded(348..<378), 1e-16)
        XCTAssertTrue(r.scalefacScale)
        checkCaps(r)
    }

    // upstream-test: src/outer_loop.rs::short_per_band_uniform_matches_scalar_bit_for_bit
    func test_short_per_band_uniform_matches_scalar_bit_for_bit() throws {
        checkEqual(run(.short, tone, 1e-3), perBand(.short, tone, longThresholds(1e-3), shortThresholds(1e-3)))
    }

    // upstream-test: src/outer_loop.rs::short_per_band_tighter_one_cell_amplifies_only_that_cell
    func test_short_per_band_tighter_one_cell_amplifies_only_that_cell() throws {
        var short = shortThresholds(1e30)
        short[1][1] = 0
        let r = perBand(.short, loaded(16..<20), longThresholds(1e30), short)
        var factors = r.scalefactors
        XCTAssertGreaterThan(factors.short[1][1], 0)
        factors.short[1][1] = 0
        XCTAssertEqual(factors, ScaleFactors())
    }

    // upstream-test: src/outer_loop.rs::short_per_band_huge_threshold_matrix_terminates_iter1
    func test_short_per_band_huge_threshold_matrix_terminates_iter1() throws {
        checkFirst(perBand(.short, tone, longThresholds(1e30), shortThresholds(1e30)))
    }

    // upstream-test: src/outer_loop.rs::short_per_band_per_cell_thresholds_diverge_from_uniform
    func test_short_per_band_per_cell_thresholds_diverge_from_uniform() throws {
        var short = shortThresholds(1e30)
        for b in 0..<3 { short[b] = [0, 0, 0] }
        let r = perBand(.short, tone, longThresholds(1e30), short)
        XCTAssertGreaterThan(r.stats.bandsAmplified, 0)
        XCTAssertTrue(r.scalefactors.short.dropFirst(3).joined().allSatisfy { $0 == 0 })
        checkFirst(perBand(.short, tone, longThresholds(1e30), shortThresholds(1e30)))
    }

    // upstream-test: src/outer_loop.rs::mixed_first_short_sfb_aligns_with_partition
    func test_mixed_first_short_sfb_aligns_with_partition() throws {
        for rate in [32000, 44100, 48000] { XCTAssertEqual(3 * shortBandStarts(rate, .mpeg1)[3], 36) }
    }

    // upstream-test: src/outer_loop.rs::mixed_long_last_sfb_covers_36_lines
    func test_mixed_long_last_sfb_covers_36_lines() throws {
        for rate in [32000, 44100, 48000] { XCTAssertEqual(longBandStarts(rate, .mpeg1)[8], 36) }
    }

    // upstream-test: src/outer_loop.rs::mixed_band_distortion_zero_when_perfect
    func test_mixed_band_distortion_zero_when_perfect() throws {
        XCTAssertTrue(
            bandDistortionMixedLong(tone, tone, ScaleFactors(), false, 44100, .mpeg1).allSatisfy { $0 == 0 })
        XCTAssertTrue(
            bandDistortionMixedShort(tone, tone, ScaleFactors(), false, 44100, .mpeg1).joined().allSatisfy {
                $0 == 0
            })
    }

    // upstream-test: src/outer_loop.rs::mixed_band_distortion_skips_absorbed_short_bands
    func test_mixed_band_distortion_skips_absorbed_short_bands() throws {
        let xr = loaded(0..<36)
        let d = bandDistortionMixedShort(
            xr, [Float](repeating: 0, count: 576), ScaleFactors(), false, 44100, .mpeg1)
        XCTAssertTrue(d.prefix(3).joined().allSatisfy { $0 == 0 })
    }

    // upstream-test: src/outer_loop.rs::outer_loop_mixed_terminates_with_huge_threshold
    func test_outer_loop_mixed_terminates_with_huge_threshold() throws {
        let r = run(.mixed, tone, 1e30)
        checkFirst(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_mixed_terminates_with_tiny_threshold
    func test_outer_loop_mixed_terminates_with_tiny_threshold() throws {
        let r = run(.mixed, tone, 0)
        XCTAssertFalse(r.stats.converged)
        XCTAssertGreaterThan(r.stats.bandsAmplified, 0)
        XCTAssertGreaterThanOrEqual(r.stats.iterations, 2)
        checkCaps(r)
    }

    // upstream-test: src/outer_loop.rs::outer_loop_mixed_amplifies_long_region_when_only_long_band_loaded
    func test_outer_loop_mixed_amplifies_long_region_when_only_long_band_loaded() throws {
        let r = run(.mixed, loaded(4..<8), 0)
        var factors = r.scalefactors
        XCTAssertGreaterThan(factors.long[1], 0)
        factors.long[1] = 0
        XCTAssertEqual(factors, ScaleFactors())
    }

    // upstream-test: src/outer_loop.rs::outer_loop_mixed_amplifies_short_region_when_only_short_cell_loaded
    func test_outer_loop_mixed_amplifies_short_region_when_only_short_cell_loaded() throws {
        let r = run(.mixed, loaded(54..<60), 0)
        var factors = r.scalefactors
        XCTAssertGreaterThan(factors.short[4][1], 0)
        factors.short[4][1] = 0
        XCTAssertEqual(factors, ScaleFactors())
    }

    // upstream-test: src/outer_loop.rs::outer_loop_mixed_subblock_gain_stays_zero_on_quiet_input
    func test_outer_loop_mixed_subblock_gain_stays_zero_on_quiet_input() throws {
        XCTAssertEqual(run(.mixed, tone, 1e30).subblockGain, [0, 0, 0])
    }

    // upstream-test: src/outer_loop.rs::outer_loop_mixed_raises_subblock_gain_on_extreme_window
    func test_outer_loop_mixed_raises_subblock_gain_on_extreme_window() throws {
        var xr = [Float](repeating: 0, count: 576)
        for i in [12, 13, 14, 15, 36, 37, 38, 39] { xr[i] = 5e9 }
        let gain = run(.mixed, xr, 1e30).subblockGain
        XCTAssertTrue((1...7).contains(gain[0]))
        XCTAssertEqual(Array(gain.dropFirst()), [0, 0])
    }

    // upstream-test: src/outer_loop.rs::outer_loop_mixed_escalates_scalefac_scale_when_cap_would_terminate
    func test_outer_loop_mixed_escalates_scalefac_scale_when_cap_would_terminate() throws {
        let r = run(.mixed, loaded(348..<378), 1e-16)
        XCTAssertTrue(r.scalefacScale)
        checkCaps(r)
    }

    // upstream-test: src/outer_loop.rs::mixed_per_band_uniform_matches_scalar_bit_for_bit
    func test_mixed_per_band_uniform_matches_scalar_bit_for_bit() throws {
        checkEqual(run(.mixed, tone, 1e-3), perBand(.mixed, tone, longThresholds(1e-3), shortThresholds(1e-3)))
    }

    // upstream-test: src/outer_loop.rs::mixed_per_band_huge_threshold_matrix_terminates_iter1
    func test_mixed_per_band_huge_threshold_matrix_terminates_iter1() throws {
        checkFirst(perBand(.mixed, tone, longThresholds(1e30), shortThresholds(1e30)))
    }

    // upstream-test: src/outer_loop.rs::mixed_per_band_tighter_long_band_amplifies_only_long_region
    func test_mixed_per_band_tighter_long_band_amplifies_only_long_region() throws {
        var long = longThresholds(1e30)
        long[1] = 0
        let r = perBand(.mixed, loaded(4..<8), long, shortThresholds(1e30))
        var factors = r.scalefactors
        XCTAssertGreaterThan(factors.long[1], 0)
        factors.long[1] = 0
        XCTAssertEqual(factors, ScaleFactors())
    }

    // upstream-test: src/outer_loop.rs::mixed_per_band_tighter_short_cell_amplifies_only_that_cell
    func test_mixed_per_band_tighter_short_cell_amplifies_only_that_cell() throws {
        var short = shortThresholds(1e30)
        short[4][1] = 0
        let r = perBand(.mixed, loaded(54..<60), longThresholds(1e30), short)
        var factors = r.scalefactors
        XCTAssertGreaterThan(factors.short[4][1], 0)
        factors.short[4][1] = 0
        XCTAssertEqual(factors, ScaleFactors())
    }

    // upstream-test: src/outer_loop.rs::mixed_per_band_ignores_out_of_range_entries
    func test_mixed_per_band_ignores_out_of_range_entries() throws {
        var long = longThresholds(1e30)
        var short = shortThresholds(1e30)
        for b in 8..<21 { long[b] = 0 }
        for b in 0..<3 { short[b] = [0, 0, 0] }
        checkFirst(perBand(.mixed, tone, long, short))
    }

    // upstream-test: src/outer_loop.rs::mixed_per_band_skewed_long_region_diverges_from_uniform
    func test_mixed_per_band_skewed_long_region_diverges_from_uniform() throws {
        var long = longThresholds(1e30)
        for b in 0..<4 { long[b] = 0 }
        let r = perBand(.mixed, tone, long, shortThresholds(1e30))
        XCTAssertGreaterThan(r.stats.bandsAmplified, 0)
        XCTAssertTrue(r.scalefactors.long.dropFirst(4).allSatisfy { $0 == 0 })
        checkFirst(perBand(.mixed, tone, longThresholds(1e30), shortThresholds(1e30)))
    }
}

import Foundation
import XCTest

@testable import OxideAVMP3

final class InnerLoopTests: XCTestCase {

    private let gc = GranuleChannel(), sf = ScaleFactors()
    private func flat(_ x: Float) -> [Float] { Array(repeating: x, count: 576) }
    private func quantizer(_ xr: [Float]) -> SpectralQuantizer { .init(xr, gc, sf, 44100, .mpeg1) }
    private func clamp(_ xr: [Float]) -> InnerLoopResult { searchMagnitudeClamp(xr, gc, sf, 44100, .mpeg1) }
    private func acceleratedSpectrum(_ seed: Int, _ level: Float) -> [Float] {
        var s = UInt32(seed) &* 0x9e37_79b9 | 1
        return (0..<576).map { i in
            s = s &* 1_664_525 &+ 1_013_904_223
            let u = Float(s >> 8) / Float(1 << 24) - 0.5
            let tilt: Float = 1 / (1 + Float(i) / 40)
            return s & 0x700 == 0 ? 0 : u * level * tilt
        }
    }

    private func randomSpectrum(_ rng: inout UInt32, _ exponent: Int) -> [Float] {
        (0..<576).map { i in
            let r = encoderRandom(&rng)
            if r % 4 == 0 || (i > 400 && r % 2 == 0) { return 0 }
            let level = Float((r >> 8) & 0xffff) / 65536
            return level * exp2(Float(Int(r % 31) - 12 + exponent)) * (r & 1 == 0 ? 1 : -1)
        }
    }

    private func compareToScan(
        _ xr: [Float], _ g: GranuleChannel, _ sf: ScaleFactors,
        _ rate: Int, _ version: MPEGVersion, _ budgets: [Int], aligned: Bool
    ) {
        let q = SpectralQuantizer(xr, g, sf, rate, version)
        let costs = (0...255).map { gain in
            let lines = q.lines(at: gain)
            let cost = aligned ? exactBitCountBandAligned(lines, g, rate, version) : exactBitCount(lines, g)
            return cost?.bits ?? Int.max
        }
        for budget in budgets {
            let expected = costs.firstIndex { $0 <= budget }
            let r = (aligned ? searchBitBudgetBandAligned : searchBitBudget)(xr, g, sf, rate, version, budget)
            XCTAssertEqual(r.satisfied, expected != nil)
            XCTAssertEqual(r.globalGain, expected ?? 255)
            XCTAssertEqual(r.lines, q.lines(at: expected ?? 255))
            XCTAssertEqual(r.maxAbs, maxAbs(r.lines))
        }
    }
    private func checkClamp(_ xr: [Float], _ gc: GranuleChannel, _ sf: ScaleFactors) throws {
        let r = searchMagnitudeClamp(xr, gc, sf, 44100, .mpeg1)
        let q = SpectralQuantizer(xr, gc, sf, 44100, .mpeg1)
        XCTAssertTrue(r.satisfied)
        XCTAssertLessThanOrEqual(r.maxAbs, 8191)
        XCTAssertEqual(r.lines, q.lines(at: r.globalGain))
        if r.globalGain > 0 { XCTAssertGreaterThan(maxAbs(q.lines(at: r.globalGain - 1)), 8191) }
    }
    private func checkBudget(_ xr: [Float], _ budget: Int, _ aligned: Bool) throws -> InnerLoopResult {
        let r = (aligned ? searchBitBudgetBandAligned : searchBitBudget)(xr, gc, sf, 44100, .mpeg1, budget)
        func bits(_ lines: [Int]) -> Int {
            (aligned ? exactBitCountBandAligned(lines, gc, 44100, .mpeg1) : exactBitCount(lines, gc))?.bits ?? .max
        }
        XCTAssertTrue(r.satisfied)
        XCTAssertEqual(r.lines, quantizer(xr).lines(at: r.globalGain))
        XCTAssertLessThanOrEqual(bits(r.lines), budget)
        if r.globalGain > 0 { XCTAssertGreaterThan(bits(quantizer(xr).lines(at: r.globalGain - 1)), budget) }
        return r
    }

    // upstream-test: src/inner_loop_tests.rs::max_abs_basics
    func test_max_abs_basics() throws {
        XCTAssertEqual(maxAbs(paddedLines([])), 0)
        XCTAssertEqual(maxAbs([-7, 3, -100]), 100)
    }

    // upstream-test: src/inner_loop_tests.rs::coarse_bit_estimate_zero_for_silence
    func test_coarse_bit_estimate_zero_for_silence() throws {
        XCTAssertEqual(coarseBitEstimate(paddedLines([])), 0)
    }

    // upstream-test: src/inner_loop_tests.rs::coarse_bit_estimate_counts_magnitude_plus_sign
    func test_coarse_bit_estimate_counts_magnitude_plus_sign() throws {
        XCTAssertEqual(coarseBitEstimate([1, -1, 7, 8]), 13)
    }

    // upstream-test: src/inner_loop_tests.rs::max_abs_monotone_in_global_gain
    func test_max_abs_monotone_in_global_gain() throws {
        let q = quantizer(flat(30))
        let counts = (0...255).map { maxAbs(q.lines(at: $0)) }
        XCTAssertEqual(counts, counts.sorted(by: >))
    }

    // upstream-test: src/inner_loop_tests.rs::coarse_bits_monotone_in_global_gain
    func test_coarse_bits_monotone_in_global_gain() throws {
        let q = quantizer(flat(30))
        let counts = (0...255).map { coarseBitEstimate(q.lines(at: $0)) }
        XCTAssertEqual(counts, counts.sorted(by: >))
    }

    // upstream-test: src/inner_loop_tests.rs::magnitude_clamp_is_under_limit_and_minimal
    func test_magnitude_clamp_is_under_limit_and_minimal() throws {
        for amp: Float in [0, 0.5, 5, 50, 500, 5000, 50000] { try checkClamp(flat(amp), gc, sf) }
    }

    func testMagnitudeClampPreservesFiniteLinesInBandWithOverflow() throws {
        var spectrum = flat(0)
        spectrum[0] = -1
        spectrum[1] = .greatestFiniteMagnitude
        spectrum[2] = .infinity
        spectrum[3] = .nan
        try checkClamp(spectrum, gc, sf)
    }

    // upstream-test: src/inner_loop_tests.rs::larger_target_yields_larger_gain
    func test_larger_target_yields_larger_gain() throws {
        let gains = [1, 10, 100, 1000, 10000, 100000, 1e6].map { clamp(flat($0)).globalGain }
        XCTAssertEqual(gains, gains.sorted())
        XCTAssertGreaterThan(gains.last!, gains.first!)
    }

    // upstream-test: src/inner_loop_tests.rs::requantize_approximates_target
    func test_requantize_approximates_target() throws {
        for amp: Float in [100, 1000, 8000] {
            let r = clamp(flat(amp))
            let back = requantize(r.lines, quantizationTemplate(gain: r.globalGain), sf, 44100, .mpeg1)
            XCTAssertTrue(back.allSatisfy { abs($0 - amp) <= 0.25 * amp })
        }
    }

    // upstream-test: src/inner_loop_tests.rs::zero_target_picks_min_gain
    func test_zero_target_picks_min_gain() throws {
        let r = clamp(flat(0))
        XCTAssertEqual(r.globalGain, 0)
        XCTAssertTrue(r.satisfied)
        XCTAssertEqual(r.lines, paddedLines([]))
    }

    // upstream-test: src/inner_loop_tests.rs::bit_budget_tighter_means_coarser
    func test_bit_budget_tighter_means_coarser() throws {
        let xr = flat(200)
        let loose = try checkBudget(xr, 4000, false)
        let tight = try checkBudget(xr, 1000, false)
        XCTAssertGreaterThanOrEqual(tight.globalGain, loose.globalGain)
    }

    // upstream-test: src/inner_loop_tests.rs::bit_budget_zero_drives_to_silence
    func test_bit_budget_zero_drives_to_silence() throws {
        let r = try checkBudget(flat(100), 0, false)
        XCTAssertEqual(r.lines, paddedLines([]))
    }

    // upstream-test: src/inner_loop_tests.rs::scalefac_scale_config_held_fixed
    func test_scalefac_scale_config_held_fixed() throws {
        var factors = sf
        factors.long = (0..<21).map { $0 % 4 }
        try checkClamp(flat(300), quantizationTemplate(scale: true), factors)
    }

    // upstream-test: src/inner_loop_tests.rs::short_block_magnitude_clamp
    func test_short_block_magnitude_clamp() throws {
        try checkClamp(flat(400), quantizationTemplate(windows: [0, 1, 2]), sf)
    }

    // upstream-test: src/inner_loop_tests.rs::clamp_reach_is_bounded_by_max_gain
    func test_clamp_reach_is_bounded_by_max_gain() throws {
        let reach = exp2(Float(45) / 4) * pow(Float(8191), 4 / 3)
        XCTAssertTrue(clamp(flat(reach / 2)).satisfied)
        let r = clamp(flat(reach * 100))
        XCTAssertFalse(r.satisfied)
        XCTAssertEqual(r.globalGain, 255)
        XCTAssertGreaterThan(r.maxAbs, 8191)
    }

    // upstream-test: src/inner_loop_tests.rs::exact_count_silence_is_zero
    func test_exact_count_silence_is_zero() throws {
        let c = try XCTUnwrap(exactBitCount(paddedLines([]), gc))
        XCTAssertEqual(c.bits, 0)
        XCTAssertEqual(c.split, PartitionSplit(bigPairs: 0, count1Quads: 0))
    }

    // upstream-test: src/inner_loop_tests.rs::count_huffman_bits_single_table1_pair
    func test_count_huffman_bits_single_table1_pair() throws {
        XCTAssertEqual(countHuffmanBits([1, 0], 1, (2, 2), [1, 0, 0], 0, false), 3)
    }

    // upstream-test: src/inner_loop_tests.rs::count_huffman_bits_table1_pair_two_signs
    func test_count_huffman_bits_table1_pair_two_signs() throws {
        XCTAssertEqual(countHuffmanBits([-1, 1], 1, (2, 2), [1, 0, 0], 0, false), 5)
    }

    // upstream-test: src/inner_loop_tests.rs::count_huffman_bits_linbits_escape_table16
    func test_count_huffman_bits_linbits_escape_table16() throws {
        func cost(_ x: Int, _ t: Int) -> Int { countHuffmanBits([x, 0], 1, (2, 2), [t, 0, 0], 0, false)! }
        XCTAssertEqual(cost(15, 16), cost(20, 16))
        XCTAssertEqual(cost(15, 17), cost(15, 16) + 1)
    }

    // upstream-test: src/inner_loop_tests.rs::count1_bits_quad_a_all_ones
    func test_count1_bits_quad_a_all_ones() throws {
        XCTAssertEqual(count1Bits([-1, -1, -1, -1], 0, 4, false), 10)
    }

    // upstream-test: src/inner_loop_tests.rs::count1_bits_quad_a_zero_pattern
    func test_count1_bits_quad_a_zero_pattern() throws {
        XCTAssertEqual(count1Bits([0, 0, 0, 0], 0, 4, false), 1)
    }

    // upstream-test: src/inner_loop_tests.rs::count1_bits_quad_b_pattern
    func test_count1_bits_quad_b_pattern() throws {
        XCTAssertEqual(count1Bits([1, 0, 1, 0], 0, 4, true), 6)
    }

    // upstream-test: src/inner_loop_tests.rs::choose_count1_table_prefers_smaller
    func test_choose_count1_table_prefers_smaller() throws {
        XCTAssertTrue(chooseBestCount1Table([1, 1, 1, 1], 0, 4) == (true, 8))
        XCTAssertTrue(chooseBestCount1Table([0, 0, 0, 0], 0, 4) == (false, 1))
    }

    // upstream-test: src/inner_loop_tests.rs::choose_region_table_is_minimal
    func test_choose_region_table_is_minimal() throws {
        let lines = [3, 2, -1, 0, 1, 1]
        let chosen = try XCTUnwrap(chooseBestTableForRegion(lines, 0, 6))
        XCTAssertEqual(
            chosen.1,
            selectableBigTables.filter { bigTableReach($0) >= 3 }.compactMap {
                regionBitsWithTable(lines, 0, 6, $0)
            }.min())
    }

    // upstream-test: src/inner_loop_tests.rs::count_huffman_bits_multi_region_sum
    func test_count_huffman_bits_multi_region_sum() throws {
        let lines = [1, 0, 2, -1, 4, 3, 1, 0, -1, 1]
        let sum =
            try XCTUnwrap(regionBitsWithTable(lines, 0, 2, 1)) + XCTUnwrap(regionBitsWithTable(lines, 2, 4, 2))
            + XCTUnwrap(regionBitsWithTable(lines, 4, 6, 7))
        XCTAssertEqual(countHuffmanBits(lines, 3, (2, 4), [1, 2, 7], 1, true), sum + 7)
    }

    // upstream-test: src/inner_loop_tests.rs::partition_split_separates_bigvalues_and_count1
    func test_partition_split_separates_bigvalues_and_count1() throws {
        XCTAssertEqual(
            partitionSplit(paddedLines([5, 2, -2, 3, 1, -1, 0, 1])), PartitionSplit(bigPairs: 2, count1Quads: 1))
    }

    // upstream-test: src/inner_loop_tests.rs::exact_bits_not_strictly_monotone_but_well_defined
    func test_exact_bits_not_strictly_monotone_but_well_defined() throws {
        let q = quantizer(flat(30))
        let start = clamp(flat(30)).globalGain
        let counts = try (start...255).map { try XCTUnwrap(exactBitCount(q.lines(at: $0), gc)).bits }
        XCTAssertTrue(zip(counts, counts.dropFirst()).contains { $0 < $1 })
        XCTAssertEqual(counts.last, 0)
    }

    // upstream-test: src/inner_loop_tests.rs::bit_budget_finer_gain_overflows
    func test_bit_budget_finer_gain_overflows() throws {
        _ = try checkBudget(flat(180), 1800, false)
    }

    // upstream-test: src/inner_loop_tests.rs::exact_count_equals_region_plus_count1_decomposition
    func test_exact_count_equals_region_plus_count1_decomposition() throws {
        let lines = paddedLines((0..<160).map { $0 % 9 } + [1, -1, 0, 1])
        let c = try XCTUnwrap(exactBitCount(lines, gc))
        XCTAssertEqual(c.split, partitionSplit(lines))
        XCTAssertEqual(
            c.bits,
            countHuffmanBits(
                lines, c.split.bigPairs, c.regionEnds, c.tableSelect, c.split.count1Quads, c.count1tableB))
    }

    // upstream-test: src/inner_loop_tests.rs::subdivide_bands_empty_is_zero
    func test_subdivide_bands_empty_is_zero() throws {
        let s = subdivideBands(44100, .mpeg1, 0)
        XCTAssertTrue(s.regionEnds == (0, 0))
        XCTAssertEqual(s.region0Count + s.region1Count, 0)
    }

    // upstream-test: src/inner_loop_tests.rs::subdivide_bands_aligns_to_band_edges_44k
    func test_subdivide_bands_aligns_to_band_edges_44k() throws {
        let s = subdivideBands(44100, .mpeg1, 288)
        XCTAssertTrue(s.regionEnds == (162, 418))
        XCTAssertEqual(s.region0Count, 15)
        XCTAssertEqual(s.region1Count, 4)
    }

    // upstream-test: src/inner_loop_tests.rs::subdivide_bands_field_bounds_and_ordering
    func test_subdivide_bands_field_bounds_and_ordering() throws {
        for rate in [32000, 44100, 48000] {
            for n in 0...288 {
                let s = subdivideBands(rate, .mpeg1, n)
                XCTAssertLessThanOrEqual(s.region0Count, 15)
                XCTAssertLessThanOrEqual(s.region1Count, 7)
                XCTAssertLessThanOrEqual(s.regionEnds.0, s.regionEnds.1)
                XCTAssertLessThanOrEqual(s.regionEnds.1, 2 * n)
            }
        }
    }

    // upstream-test: src/inner_loop_tests.rs::subdivide_bands_round_trips_through_region_counts_44k
    func test_subdivide_bands_round_trips_through_region_counts_44k() throws {
        let s = subdivideBands(44100, .mpeg1, 288)
        var g = gc
        g.region0Count = s.region0Count
        g.region1Count = s.region1Count
        XCTAssertTrue(huffmanRegionBoundaries(g, 44100, .mpeg1) == s.regionEnds)
    }

    // upstream-test: src/inner_loop_tests.rs::exact_band_aligned_is_codable_and_self_consistent
    func test_exact_band_aligned_is_codable_and_self_consistent() throws {
        let lines = paddedLines((0..<160).map { $0 % 9 } + [1, -1, 0, 1])
        let c = try XCTUnwrap(exactBitCountBandAligned(lines, gc, 44100, .mpeg1))
        XCTAssertEqual(c.split, partitionSplit(lines))
        XCTAssertEqual(
            c.bits,
            countHuffmanBits(
                lines, c.split.bigPairs, c.regionEnds, c.tableSelect, c.split.count1Quads, c.count1tableB))
    }

    // upstream-test: src/inner_loop_tests.rs::exact_band_aligned_short_matches_default
    func test_exact_band_aligned_short_matches_default() throws {
        let lines = quantizer(flat(120)).lines(at: 210)
        let g = quantizationTemplate(windows: [0, 1, 2])
        let a = try XCTUnwrap(exactBitCount(lines, g))
        let b = try XCTUnwrap(exactBitCountBandAligned(lines, g, 44100, .mpeg1))
        XCTAssertEqual(a.bits, b.bits)
        XCTAssertEqual(a.tableSelect, b.tableSelect)
        XCTAssertTrue(a.regionEnds == b.regionEnds)
    }

    // upstream-test: src/inner_loop_tests.rs::band_aligned_bit_budget_zero_drives_to_silence
    func test_band_aligned_bit_budget_zero_drives_to_silence() throws {
        let r = try checkBudget(flat(100), 0, true)
        XCTAssertEqual(r.lines, paddedLines([]))
    }

    // upstream-test: src/inner_loop_tests.rs::band_aligned_bit_budget_is_minimal
    func test_band_aligned_bit_budget_is_minimal() throws {
        _ = try checkBudget(flat(180), 1800, true)
    }

    // upstream-test: src/inner_loop_tests.rs::band_aligned_bit_budget_tighter_means_coarser
    func test_band_aligned_bit_budget_tighter_means_coarser() throws {
        let xr = flat(200)
        let loose = try checkBudget(xr, 4000, true)
        let tight = try checkBudget(xr, 1000, true)
        XCTAssertGreaterThanOrEqual(tight.globalGain, loose.globalGain)
    }

    // upstream-test: src/inner_loop_tests.rs::band_aligned_search_matches_default_on_short_block
    func test_band_aligned_search_matches_default_on_short_block() throws {
        let g = quantizationTemplate(windows: [0, 1, 2])
        let xr = flat(200)
        let a = searchBitBudget(xr, g, sf, 44100, .mpeg1, 1800)
        let b = searchBitBudgetBandAligned(xr, g, sf, 44100, .mpeg1, 1800)
        XCTAssertEqual(a.globalGain, b.globalGain)
        XCTAssertEqual(a.lines, b.lines)
    }

    // upstream-test: src/inner_loop_tests.rs::band_aligned_search_gates_on_wire_partition
    func test_band_aligned_search_gates_on_wire_partition() throws {
        _ = try checkBudget(flat(180), 1800, true)
    }

    // upstream-test: src/inner_loop_tests.rs::search_bit_budget_matches_straightforward_scan
    func test_search_bit_budget_matches_straightforward_scan() throws {
        var rng: UInt32 = 0x0409_2026
        let rates: [(Int, MPEGVersion)] = [(44100, .mpeg1), (32000, .mpeg1), (22050, .mpeg2), (11025, .mpeg25)]
        for (rate, version) in rates {
            for n in 0..<6 {
                let g: GranuleChannel
                switch n % 3 {
                case 1: g = quantizationTemplate(windows: [0, 1, 2])
                case 2: g = quantizationTemplate(windows: [1, 0, 2], mixed: true)
                default: g = quantizationTemplate(scale: n % 2 == 1)
                }
                var factors = ScaleFactors()
                factors.long = factors.long.map { _ in Int(encoderRandom(&rng) % 8) }
                factors.short = factors.short.map { row in row.map { _ in Int(encoderRandom(&rng) % 8) } }
                factors.preflag = n % 2 == 0 && !g.windowSwitchingFlag
                let xr = randomSpectrum(&rng, (n % 3) * 6)
                for aligned in [false, true] {
                    compareToScan(xr, g, factors, rate, version, [0, 200, 1500, 6000], aligned: aligned)
                }
            }
        }
    }

    // upstream-test: src/inner_loop_tests.rs::probe_skip_only_fires_on_truly_uncodable_gains
    func test_probe_skip_only_fires_on_truly_uncodable_gains() throws {
        var rng: UInt32 = 0xc0da_b111
        for n in 0..<8 {
            let g = n % 2 == 0 ? gc : quantizationTemplate(windows: [0, 2, 1])
            let q = SpectralQuantizer(randomSpectrum(&rng, 8), g, sf, 44100, .mpeg1)
            let search = GainSearch(q)
            for gain in 0...255 where search.overReach(at: gain, limit: 8206) {
                let lines = q.lines(at: gain)
                XCTAssertGreaterThan(maxAbs(lines), 8206)
                XCTAssertNil(exactBitCount(lines, g))
                XCTAssertNil(exactBitCountBandAligned(lines, g, 44100, .mpeg1))
            }
        }
    }

    // upstream-test: src/inner_loop_tests.rs::max_selectable_reach_is_8206
    func test_max_selectable_reach_is_8206() throws {
        XCTAssertEqual(selectableBigTables.map(bigTableReach).max(), 8206)
    }

    // upstream-test: src/inner_loop_tests.rs::scaled_quantizer_matches_the_quantizer
    func test_scaled_quantizer_matches_the_quantizer() throws {
        var hits = 0
        for seed in 0..<40 {
            let xr = acceleratedSpectrum(seed, [1e-4, 0.01, 0.3, 4][seed % 4])
            var factors = ScaleFactors()
            factors.long = (0..<21).map { ($0 * 7 + seed) % 4 }
            let q = SpectralQuantizer(xr, quantizationTemplate(scale: seed % 2 == 1), factors, 44100, .mpeg1)
            let search = GainSearch(q)
            for gain in stride(from: 60, through: 255, by: 3) {
                if let lines = search.scaledLines(at: gain) {
                    hits += 1
                    XCTAssertEqual(lines, q.lines(at: gain))
                }
            }
        }
        XCTAssertGreaterThan(hits, 1000)
    }

    // upstream-test: src/inner_loop_tests.rs::bit_floor_is_a_lower_bound_and_monotone
    func test_bit_floor_is_a_lower_bound_and_monotone() throws {
        for seed in 0..<24 {
            let q = quantizer(acceleratedSpectrum(seed + 100, [0.002, 0.05, 1][seed % 3]))
            let search = GainSearch(q)
            var previous = Int.max
            for gain in 0...255 {
                let floor = search.bitFloor(at: gain)
                XCTAssertLessThanOrEqual(floor, previous)
                previous = floor
                if let c = exactBitCountBandAligned(q.lines(at: gain), gc, 44100, .mpeg1) {
                    XCTAssertLessThanOrEqual(floor, c.bits)
                }
            }
        }
    }

    // upstream-test: src/inner_loop_tests.rs::accelerated_search_matches_the_plain_scan
    func test_accelerated_search_matches_the_plain_scan() throws {
        for seed in 0..<12 {
            let xr = acceleratedSpectrum(seed + 500, [0.004, 0.2, 2][seed % 3])
            compareToScan(xr, gc, sf, 44100, .mpeg1, [0, 37, 300, 1200, 2500, 4095], aligned: true)
        }
    }
}

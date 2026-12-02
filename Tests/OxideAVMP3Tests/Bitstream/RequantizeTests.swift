import XCTest
@testable import OxideAVMP3

private func longGranule(_ gain: Int, _ scale: Bool) -> GranuleChannel {
    GranuleChannel(globalGain: gain, scalefacScale: scale)
}

private func shortGranule(_ gain: Int, _ windows: [Int], _ scale: Bool) -> GranuleChannel {
    GranuleChannel(globalGain: gain, windowSwitchingFlag: true, blockType: .short, subblockGain: windows, scalefacScale: scale)
}

private func approx(_ value: Float, _ expected: Float, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(value, expected, accuracy: 1e-4 * max(1, abs(expected)), file: file, line: line)
}

private func checkStarts(_ starts: [Int], count: Int, limit: Int, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(starts.count, count, file: file, line: line)
    XCTAssertEqual(starts.first, 0, file: file, line: line)
    XCTAssertTrue(zip(starts, starts.dropFirst()).allSatisfy(<), file: file, line: line)
    XCTAssertLessThan(starts.last!, limit, file: file, line: line)
}

final class RequantizeTests: XCTestCase {
    // upstream-test: src/requantize_tests.rs::pretab_matches_table_b6
    func testPretabMatchesTableB6() throws {
        XCTAssertEqual(pretab, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 3, 3, 3, 2])
        XCTAssertEqual(pretab.count, 21)

        XCTAssertEqual(pretab[10], 0)
        XCTAssertEqual(pretab[11], 1)
        XCTAssertEqual(pretab.max(), 3)
    }

    // upstream-test: src/requantize_tests.rs::scalefac_multiplier_table
    func testScalefacMultiplierTable() throws {
        XCTAssertEqual(scalefactorMultiplier(false), 0.5)
        XCTAssertEqual(scalefactorMultiplier(true), 1.0)
    }

    // upstream-test: src/requantize_tests.rs::long_block_unit_gain_identity
    func testLongBlockUnitGainIdentity() throws {
        let gc = longGranule(210, false)
        let sf = ScaleFactors()
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        lines[1] = -8
        lines[2] = 27
        lines[3] = 0
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[0], 1.0)
        approx(xr[1], -16.0)
        approx(xr[2], 81.0)
        XCTAssertEqual(xr[3], 0.0)
    }

    // upstream-test: src/requantize_tests.rs::long_block_global_gain_step
    func testLongBlockGlobalGainStep() throws {
        let sf = ScaleFactors()
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        let base = requantize(lines, longGranule(210, false), sf, 44100, .mpeg1)
        let up4 = requantize(lines, longGranule(214, false), sf, 44100, .mpeg1)
        approx(up4[0], base[0] * 2.0)

        let down4 = requantize(lines, longGranule(206, false), sf, 44100, .mpeg1)
        approx(down4[0], base[0] * 0.5)
    }

    // upstream-test: src/requantize_tests.rs::long_block_scalefactor_term
    func testLongBlockScalefactorTerm() throws {
        let gc = longGranule(210, false)
        var sf = ScaleFactors()
        sf.long[0] = 2
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        lines[4] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[0], 0.5)
        approx(xr[4], 1.0)
    }

    // upstream-test: src/requantize_tests.rs::long_block_scalefac_scale_one_doubles_exponent
    func testLongBlockScalefacScaleOneDoublesExponent() throws {
        let gc = longGranule(210, true)
        var sf = ScaleFactors()
        sf.long[0] = 2
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[0], 0.25)
    }

    // upstream-test: src/requantize_tests.rs::long_block_preflag_adds_pretab
    func testLongBlockPreflagAddsPretab() throws {
        let gc = longGranule(210, false)
        let sf = ScaleFactors(preflag: true)

        var lines = Array(repeating: 0, count: 576)
        lines[62] = 1

        lines[0] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[62], exp2(-0.5))
        approx(xr[0], 1.0)
    }

    // upstream-test: src/requantize_tests.rs::long_block_preflag_off_ignores_pretab
    func testLongBlockPreflagOffIgnoresPretab() throws {
        let gc = longGranule(210, false)
        let sf = ScaleFactors()
        var lines = Array(repeating: 0, count: 576)
        lines[62] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[62], 1.0)
    }

    // upstream-test: src/requantize_tests.rs::short_block_subblock_gain_per_window
    func testShortBlockSubblockGainPerWindow() throws {
        let gc = shortGranule(210, [0, 1, 0], false)
        let sf = ScaleFactors()
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        lines[4] = 1
        lines[8] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[0], 1.0)
        approx(xr[4], 0.25)
        approx(xr[8], 1.0)
    }

    // upstream-test: src/requantize_tests.rs::short_block_scalefactor_per_window
    func testShortBlockScalefactorPerWindow() throws {
        let gc = shortGranule(210, [0, 0, 0], false)
        var sf = ScaleFactors()
        sf.short[0][0] = 2
        sf.short[0][2] = 4
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        lines[4] = 1
        lines[8] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[0], 0.5)
        approx(xr[4], 1.0)
        approx(xr[8], 0.25)
    }

    // upstream-test: src/requantize_tests.rs::short_block_band_one_interleave
    func testShortBlockBandOneInterleave() throws {
        let gc = shortGranule(210, [0, 0, 0], false)
        var sf = ScaleFactors()
        sf.short[1][2] = 2
        var lines = Array(repeating: 0, count: 576)
        lines[20] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[20], 0.5)
    }

    // upstream-test: src/requantize_tests.rs::mixed_block_long_then_short
    func testMixedBlockLongThenShort() throws {
        var gc = shortGranule(210, [0, 0, 0], false)
        gc.mixedBlockFlag = true
        var sf = ScaleFactors()
        sf.long[0] = 2
        sf.short[3][0] = 2
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1

        lines[36] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[0], 0.5)
        approx(xr[36], 0.5)
    }

    // upstream-test: src/requantize_tests.rs::mixed_block_short_portion_skips_low_bands
    func testMixedBlockShortPortionSkipsLowBands() throws {
        var gc = shortGranule(210, [0, 0, 0], false)
        gc.mixedBlockFlag = true
        var sf = ScaleFactors()

        sf.long[0] = 4
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[0], 0.25)
    }

    // upstream-test: src/requantize_tests.rs::lsf_uses_same_formula
    func testLsfUsesSameFormula() throws {
        let gc = longGranule(210, false)
        var sf = ScaleFactors()
        sf.long[0] = 2
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        let xr = requantize(lines, gc, sf, 24000, .mpeg2)
        approx(xr[0], 0.5)
    }

    // upstream-test: src/requantize_tests.rs::lsf_preflag_amplifies_high_bands
    func testLsfPreflagAmplifiesHighBands() throws {
        let gc = longGranule(210, false)
        let sf = ScaleFactors(preflag: true)

        var lines = Array(repeating: 0, count: 576)
        lines[278] = 1
        let xr = requantize(lines, gc, sf, 24000, .mpeg2)
        approx(xr[278], exp2(-1.5))
    }

    // upstream-test: src/requantize_tests.rs::sign_is_preserved_through_power_law
    func testSignIsPreservedThroughPowerLaw() throws {
        let gc = longGranule(210, false)
        let sf = ScaleFactors()
        var lines = Array(repeating: 0, count: 576)
        lines[0] = -1
        lines[1] = -27
        lines[2] = 27
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[0], -1.0)
        approx(xr[1], -81.0)
        approx(xr[2], 81.0)
    }

    // upstream-test: src/requantize_tests.rs::all_zero_input_yields_all_zero_output
    func testAllZeroInputYieldsAllZeroOutput() throws {
        let gc = longGranule(123, true)
        let sf = ScaleFactors()
        let lines = Array(repeating: 0, count: 576)
        let xr = requantize(lines, gc, sf, 48000, .mpeg1)
        XCTAssertTrue(xr.allSatisfy { $0 == 0 })
    }

    // upstream-test: src/requantize_tests.rs::band_boundaries_select_correct_scalefactor_44k
    func testBandBoundariesSelectCorrectScalefactor44k() throws {
        let gc = longGranule(210, false)
        var sf = ScaleFactors()
        sf.long[1] = 2
        sf.long[2] = 4
        var lines = Array(repeating: 0, count: 576)
        lines[3] = 1
        lines[4] = 1
        lines[7] = 1
        lines[8] = 1
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        approx(xr[3], 1.0)
        approx(xr[4], 0.5)
        approx(xr[7], 0.5)
        approx(xr[8], 0.25)
    }

    // upstream-test: src/requantize_tests.rs::power_law_magnitude_8191_finite
    func testPowerLawMagnitude8191Finite() throws {
        let gc = longGranule(255, true)
        let sf = ScaleFactors()
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 8191
        let xr = requantize(lines, gc, sf, 44100, .mpeg1)
        XCTAssertTrue(xr[0].isFinite)
        XCTAssertTrue(xr[0] > 0.0)

        let expected = pow(Float(8191), 4.0 / 3.0) * exp2(Float(45) / 4)
        approx(xr[0], expected)
    }

    // upstream-test: src/requantize_tests.rs::mpeg25_8khz_long_table_exact
    func testMpeg258khzLongTableExact() throws {
        let starts = longBandStarts(8000, .mpeg25)
        XCTAssertEqual(starts, [        0, 12, 24, 36, 48, 60, 72, 88, 108, 132, 160, 192, 232, 280, 336, 400, 476, 566, 568, 570, 572, 574, ])
        checkStarts(starts, count: 22, limit: 576)

        for sfb in 17..<21 {
            XCTAssertEqual(starts[sfb + 1] - starts[sfb], 2, "band \(sfb) width 2")
        }
        XCTAssertEqual(576 - starts[21], 2, "band 21 width 2")
    }

    // upstream-test: src/requantize_tests.rs::mpeg25_8khz_short_table_exact
    func testMpeg258khzShortTableExact() throws {
        let starts = shortBandStarts(8000, .mpeg25)
        XCTAssertEqual(starts, [0, 8, 16, 24, 36, 52, 72, 96, 124, 160, 162, 164, 166])
        checkStarts(starts, count: 13, limit: 192)
        for sfb in 9..<12 {
            XCTAssertEqual(starts[sfb + 1] - starts[sfb], 2, "band \(sfb) width 2")
        }
        XCTAssertEqual(192 - starts[12], 26, "band 12 width 26")
    }

    // upstream-test: src/requantize_tests.rs::mpeg25_low_rates_share_deployed_table_pair
    func testMpeg25LowRatesShareDeployedTablePair() throws {
        for rate in [11_025, 12_000] {
            XCTAssertEqual(longBandStarts(rate, .mpeg25), longBandStarts(16000, .mpeg2), "\(rate) Hz long == 16 kHz LSF long")
            XCTAssertEqual(shortBandStarts(rate, .mpeg25), shortBandStarts(16000, .mpeg2), "\(rate) Hz short == 16 kHz LSF short")
        }

        XCTAssertNotEqual(longBandStarts(12000, .mpeg25), longBandStarts(24000, .mpeg2), "12 kHz long must not use the 24 kHz LSF long table")
        XCTAssertNotEqual(shortBandStarts(12000, .mpeg25), shortBandStarts(24000, .mpeg2), "12 kHz short must not use the 24 kHz LSF short table")
        XCTAssertNotEqual(shortBandStarts(11025, .mpeg25), shortBandStarts(22050, .mpeg2), "11.025 kHz short must not use the 22.05 kHz LSF short table")
    }

    // upstream-test: src/requantize_tests.rs::mpeg25_all_rates_satisfy_band_invariants
    func testMpeg25AllRatesSatisfyBandInvariants() throws {
        for rate in [8000, 11025, 12000] {
            checkStarts(longBandStarts(rate, .mpeg25), count: 22, limit: 576)
            checkStarts(shortBandStarts(rate, .mpeg25), count: 13, limit: 192)
        }
    }

    // upstream-test: src/requantize_tests.rs::mpeg25_8khz_no_longer_aliases_mpeg1_32k
    func testMpeg258khzNoLongerAliasesMpeg132k() throws {
        XCTAssertNotEqual(longBandStarts(8000, .mpeg25), longBandStarts(32000, .mpeg1), "8 kHz long must not reuse the 32 kHz placeholder")
        XCTAssertNotEqual(shortBandStarts(8000, .mpeg25), shortBandStarts(32000, .mpeg1), "8 kHz short must not reuse the 32 kHz placeholder")
    }

    // upstream-test: src/requantize_tests.rs::mpeg25_8khz_band_boundaries_select_correct_scalefactor
    func testMpeg258khzBandBoundariesSelectCorrectScalefactor() throws {
        let gc = longGranule(210, false)
        var sf = ScaleFactors()
        sf.long[1] = 2
        sf.long[2] = 4
        var lines = Array(repeating: 0, count: 576)
        lines[0] = 1
        lines[12] = 1
        lines[23] = 1
        lines[24] = 1
        let xr = requantize(lines, gc, sf, 8000, .mpeg25)
        approx(xr[0], 1.0)
        approx(xr[12], 0.5)
        approx(xr[23], 0.5)
        approx(xr[24], 0.25)
    }

    // upstream-test: src/requantize_tests.rs::mixed_coding_split_is_band_relative
    func testMixedCodingSplitIsBandRelative() throws {
        XCTAssertEqual(mixedLongLines(44_100, .mpeg1), 36)
        XCTAssertEqual(mixedLongLines(32_000, .mpeg1), 36)
        XCTAssertEqual(mixedLongLines(48_000, .mpeg1), 36)
        XCTAssertEqual(mixedLongLines(16_000, .mpeg2), 36)
        XCTAssertEqual(mixedLongLines(22_050, .mpeg2), 36)
        XCTAssertEqual(mixedLongLines(24_000, .mpeg2), 36)
        XCTAssertEqual(mixedLongLines(11_025, .mpeg25), 36)
        XCTAssertEqual(mixedLongLines(12_000, .mpeg25), 36)
        XCTAssertEqual(mixedLongLines(8_000, .mpeg25), 72)

        XCTAssertEqual(longBandStarts(8_000, .mpeg25)[6], mixedLongLines(8_000, .mpeg25))
        XCTAssertEqual(longBandStarts(44_100, .mpeg1)[8], mixedLongLines(44_100, .mpeg1))
        XCTAssertEqual(longBandStarts(22_050, .mpeg2)[6], mixedLongLines(22_050, .mpeg2))
    }

    // upstream-test: src/requantize_tests.rs::mpeg25_8khz_mixed_lines_36_to_72_use_long_bands_and_gain
    func testMpeg258khzMixedLines36To72UseLongBandsAndGain() throws {
        var gc = shortGranule(210, [0, 5, 0], false)
        gc.mixedBlockFlag = true
        var sf = ScaleFactors()
        sf.long[3] = 2
        sf.long[5] = 4
        sf.short[3] = [2, 0, 0]
        var lines = Array(repeating: 0, count: 576)
        lines[30] = 1
        lines[40] = 1
        lines[47] = 1
        lines[50] = 1
        lines[64] = 1
        lines[71] = 1
        lines[72] = 1
        let xr = requantize(lines, gc, sf, 8000, .mpeg25)
        approx(xr[30], 1.0)
        approx(xr[40], 0.5)
        approx(xr[47], 0.5)
        approx(xr[50], 1.0)
        approx(xr[64], 0.25)
        approx(xr[71], 0.25)

        approx(xr[72], 0.5)

        var lines2 = Array(repeating: 0, count: 576)
        lines2[84] = 1
        let xr2 = requantize(lines2, gc, sf, 8000, .mpeg25)
        approx(xr2[84], exp2(-10))
    }

    // upstream-test: src/requantize_tests.rs::standard_rate_mixed_split_unchanged_at_36
    func testStandardRateMixedSplitUnchangedAt36() throws {
        var gc = shortGranule(210, [0, 0, 0], false)
        gc.mixedBlockFlag = true
        var sf = ScaleFactors()
        sf.long[3] = 2
        sf.short[3] = [2, 0, 0]
        var lines = Array(repeating: 0, count: 576)
        lines[13] = 1
        lines[35] = 1
        lines[36] = 1
        let xr = requantize(lines, gc, sf, 44_100, .mpeg1)
        approx(xr[13], 0.5)
        approx(xr[35], 1.0)
        approx(xr[36], 0.5)
    }

    // upstream-test: src/requantize_tests.rs::signed_pow43_table_matches_direct_powf
    func testSignedPow43TableMatchesDirectPowf() throws {
        for magnitude in Array(0..<8207) + [8207, 20_000, 1 << 20] {
            let direct = pow(Float(magnitude), Float(4) / 3)
            XCTAssertEqual(signedPow43(magnitude).bitPattern, direct.bitPattern)
            if magnitude > 0 { XCTAssertEqual(signedPow43(-magnitude).bitPattern, (-direct).bitPattern) }
        }
    }

    // upstream-test: src/requantize_tests.rs::requantize_hoisted_band_term_matches_per_line
    func testRequantizeHoistedBandTermMatchesPerLine() throws {
        let rates: [(Int, MPEGVersion)] = [(32000, .mpeg1), (44100, .mpeg1), (48000, .mpeg1),
                                         (16000, .mpeg2), (22050, .mpeg2), (24000, .mpeg2),
                                         (8000, .mpeg25), (11025, .mpeg25), (12000, .mpeg25)]
        var rng: UInt32 = 0x4e9a0409
        func next() -> Int {
            rng ^= rng << 13
            rng ^= rng >> 17
            rng ^= rng << 5
            return Int(rng)
        }
        for (rate, version) in rates {
            let starts = longBandStarts(rate, version)
            for trial in 0..<8 {
                var sf = ScaleFactors(preflag: trial % 2 == 1)
                sf.long = (0..<21).map { _ in next() % 16 }
                let scale = trial % 3 == 1
                let gain = next() % 256
                let lines = (0..<576).map { _ -> Int in
                    let r = next()
                    switch r % 5 {
                    case 0: return 0
                    case 1: return (r >> 8) % 3 - 1
                    case 2: return (r >> 8) % 30 - 15
                    case 3: return (r >> 8) % 500 - 250
                    default: return (r >> 8) % 16413 - 8206
                    }
                }
                for range in [0..<576, 0..<72, 36..<400] {
                    var output = Array(repeating: Float.zero, count: 576)
                    requantizeLongRange(&output, lines, sf, range, gain, scalefactorMultiplier(scale), starts)
                    for i in output.indices {
                        var expected: Float = 0
                        if range.contains(i) {
                            let band = starts.lastIndex { $0 <= i }!
                            let effective = band == 21 ? 0 : sf.long[band] + (sf.preflag ? pretab[band] : 0)
                            let attenuation = exp2(-Float(effective) * (scale ? 1 : 0.5))
                            expected = signedPow43(lines[i]) * exp2(Float(gain - 210) / 4) * attenuation
                        }
                        XCTAssertEqual(output[i].bitPattern, expected.bitPattern)
                    }
                }
            }
        }
    }

}

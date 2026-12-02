import XCTest
@testable import OxideAVMP3

private func shortReorderGranule(_ mixed: Bool) -> GranuleChannel {
    GranuleChannel(windowSwitchingFlag: true, blockType: .short, mixedBlockFlag: mixed)
}

final class ReorderTests: XCTestCase {
    // upstream-test: src/reorder_tests.rs::long_block_passes_through_unchanged
    func testLongBlockPassesThroughUnchanged() throws {
        let gc = GranuleChannel()
        var xr = [Float](repeating: 0, count: 576)
        for i in xr.indices {
            xr[i] = Float(i)
        }
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(out, xr)
    }

    // upstream-test: src/reorder_tests.rs::band0_44k_three_windows_interleaved
    func testBand044kThreeWindowsInterleaved() throws {
        let gc = shortReorderGranule(false)
        var xr = [Float](repeating: 0, count: 576)

        for win in 0..<3 {
            for k in 0..<4 {
                xr[win * 4 + k] = Float((10 * win + k + 1))
            }
        }
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)

        for win in 0..<3 {
            for k in 0..<4 {
                let expected = Float((10 * win + k + 1))
                XCTAssertEqual(out[3 * k + win], expected, "freqline \(k) window \(win) mislanded")
            }
        }
    }

    // upstream-test: src/reorder_tests.rs::first_subband_is_six_freqlines_by_three_windows
    func testFirstSubbandIsSixFreqlinesByThreeWindows() throws {
        let gc = shortReorderGranule(false)
        var xr = [Float](repeating: 0, count: 576)

        for i in xr.indices.prefix(24) {
            xr[i] = Float((i + 1))
        }
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)

        for f in 0..<6 {
            for w in 0..<3 {
                let native: Int = if f < 4 {
                    w * 4 + f
                } else {
                    12 + w * 4 + (f - 4)
                }
                XCTAssertEqual(out[3 * f + w], Float((native + 1)), "subband0 freqline \(f) window \(w)")
            }
        }
    }

    // upstream-test: src/reorder_tests.rs::reorder_is_a_permutation_pure_short_44k
    func testReorderIsAPermutationPureShort44k() throws {
        let gc = shortReorderGranule(false)
        var xr = [Float](repeating: 0, count: 576)
        for i in xr.indices {
            xr[i] = Float((i + 1));
        }
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)
        var sorted_in: [Float] = xr
        var sorted_out: [Float] = out
        sorted_in.sort()
        sorted_out.sort()
        XCTAssertEqual(sorted_in, sorted_out, "reorder dropped or duplicated a line")
    }

    // upstream-test: src/reorder_tests.rs::band_width_change_at_44k
    func testBandWidthChangeAt44k() throws {
        let gc = shortReorderGranule(false)
        var xr = [Float](repeating: 0, count: 576)
        let base = 3 * 30;
        let w = 10
        for win in 0..<3 {
            for k in 0..<w {
                xr[base + win * w + k] = Float((100 * win + k + 1))
            }
        }
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)
        for win in 0..<3 {
            for k in 0..<w {
                XCTAssertEqual(out[base + 3 * k + win], Float((100 * win + k + 1)), "band6 freqline \(k) window \(win)")
            }
        }
    }

    // upstream-test: src/reorder_tests.rs::mixed_block_long_region_untouched
    func testMixedBlockLongRegionUntouched() throws {
        let gc = shortReorderGranule(true)
        var xr = [Float](repeating: 0, count: 576)
        for i in xr.indices.prefix(36) {
            xr[i] = Float((i + 1))
        }
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)
        for (i, v) in out.prefix(36).enumerated() {
            XCTAssertEqual(v, Float((i + 1)), "mixed long line \(i) changed")
        }
    }

    // upstream-test: src/reorder_tests.rs::mixed_block_short_region_reordered_from_band3
    func testMixedBlockShortRegionReorderedFromBand3() throws {
        let gc = shortReorderGranule(true)
        var xr = [Float](repeating: 0, count: 576)
        let base = 3 * 12;
        let w = 4
        for win in 0..<3 {
            for k in 0..<w {
                xr[base + win * w + k] = Float((10 * win + k + 1))
            }
        }
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)
        for win in 0..<3 {
            for k in 0..<w {
                XCTAssertEqual(out[base + 3 * k + win], Float((10 * win + k + 1)), "mixed short band3 freqline \(k) window \(win)")
            }
        }
    }

    // upstream-test: src/reorder_tests.rs::mixed_block_does_not_reorder_below_band3
    func testMixedBlockDoesNotReorderBelowBand3() throws {
        let gc = shortReorderGranule(true)
        var xr = [Float](repeating: 0, count: 576)

        xr[1] = 11.0
        xr[4] = 44.0
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(out[1], 11.0)
        XCTAssertEqual(out[4], 44.0)
    }

    // upstream-test: src/reorder_tests.rs::reorder_permutation_48k_and_32k
    func testReorderPermutation48kAnd32k() throws {
        for sr in [48000, 32000] {
            let gc = shortReorderGranule(false)
            var xr = [Float](repeating: 0, count: 576)
            for i in xr.indices {
                xr[i] = Float((i + 1))
            }
            let out = reorder(xr, gc, sr, MPEGVersion.mpeg1)
            var a: [Float] = xr
            var b: [Float] = out
            a.sort()
            b.sort()
            XCTAssertEqual(a, b, "non-bijective reorder at \(sr) Hz")
        }
    }

    // upstream-test: src/reorder_tests.rs::highest_short_band_top_lines_preserved
    func testHighestShortBandTopLinesPreserved() throws {
        let gc = shortReorderGranule(false)
        var xr = [Float](repeating: 0, count: 576)
        xr[408] = 7.0
        xr[575] = 9.0
        let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(out[408], 7.0)
        XCTAssertEqual(out[575], 9.0)
    }

    // upstream-test: src/reorder_tests.rs::start_and_end_blocks_pass_through
    func testStartAndEndBlocksPassThrough() throws {
        for bt in [BlockType.start, BlockType.end] {
            var gc = GranuleChannel()
            gc.windowSwitchingFlag = true
            gc.blockType = bt
            var xr = [Float](repeating: 0, count: 576)
            for i in xr.indices {
                xr[i] = Float(i)
            }
            let out = reorder(xr, gc, 44100, MPEGVersion.mpeg1)
            XCTAssertEqual(out, xr, "\(bt) block was reordered")
        }
    }

}

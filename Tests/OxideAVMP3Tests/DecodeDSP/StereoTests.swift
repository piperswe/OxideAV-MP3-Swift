import Foundation
import XCTest
@testable import OxideAVMP3

final class StereoTests: XCTestCase {
    private let zero = [Float](repeating: 0, count: 576)
    private let root2 = sqrt(Float(2))
    private var bands: [Int] { longBandStarts(44100, .mpeg1) }

    private func assertClose(_ actual: Float, _ expected: Float, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual, expected, accuracy: 1e-5 * (1 + abs(actual) + abs(expected)), file: file, line: line)
    }

    private func factors(_ band: Int, _ position: Int) -> ScaleFactors {
        var sf = ScaleFactors()
        sf.long[band] = position
        return sf
    }

    // upstream-test: src/stereo_tests.rs::neither_method_passes_through
    func test_neither_method_passes_through() {
        let x = (0..<576).map(Float.init), y = x.map { -$0 }
        var left = x, right = y
        processStereo(&left, &right, ScaleFactors(), dspGranule(), 0, 44100, .mpeg1)
        XCTAssertEqual(left, x)
        XCTAssertEqual(right, y)
    }

    private func assertMS(_ mid: [Float], _ side: [Float], type: BlockType) {
        var left = mid, right = side
        processStereo(&left, &right, ScaleFactors(), dspGranule(type), 2, 44100, .mpeg1)
        for i in mid.indices {
            assertClose(left[i], (mid[i] + side[i]) / root2)
            assertClose(right[i], (mid[i] - side[i]) / root2)
        }
    }

    // upstream-test: src/stereo_tests.rs::ms_only_whole_spectrum
    func test_ms_only_whole_spectrum() {
        assertMS((0..<576).map { 2 + Float($0) }, (0..<576).map { 1 - Float($0) }, type: .long)
    }

    // upstream-test: src/stereo_tests.rs::ms_inverse_is_invertible
    func test_ms_inverse_is_invertible() {
        var left = dspImpulse(576, 0), right = dspImpulse(576, 1)
        processStereo(&left, &right, ScaleFactors(), dspGranule(), 2, 44100, .mpeg1)
        assertClose(left[0], 1 / root2)
        assertClose(right[0], 1 / root2)
        assertClose(left[1], 1 / root2)
        assertClose(right[1], -1 / root2)
    }

    // upstream-test: src/stereo_tests.rs::intensity_only_mpeg1_long
    func test_intensity_only_mpeg1_long() {
        var left = zero, right = zero
        let b = bands[1]
        left[0] = 5
        right[0] = 3
        left[b] = 8
        processStereo(&left, &right, factors(1, 3), dspGranule(), 1, 44100, .mpeg1)
        assertClose(left[0], 5)
        assertClose(right[0], 3)
        assertClose(left[b], 4)
        assertClose(right[b], 4)
    }

    // upstream-test: src/stereo_tests.rs::intensity_mpeg1_is_pos_zero_full_pan_left
    func test_intensity_mpeg1_is_pos_zero_full_pan_left() {
        var left = zero, right = zero
        left[bands[1]] = 9
        processStereo(&left, &right, factors(1, 0), dspGranule(), 1, 44100, .mpeg1)
        assertClose(left[bands[1]], 0)
        assertClose(right[bands[1]], 9)
    }

    // upstream-test: src/stereo_tests.rs::intensity_mpeg1_illegal_is_pos_with_ms
    func test_intensity_mpeg1_illegal_is_pos_with_ms() {
        var left = zero, right = zero
        let b = bands[1]
        left[0] = 1
        right[0] = 1
        left[b] = 4
        right[b] = 2
        processStereo(&left, &right, factors(1, 7), dspGranule(), 3, 44100, .mpeg1)
        assertClose(left[0], 2 / root2)
        assertClose(right[0], 0)
        assertClose(left[b], 6 / root2)
        assertClose(right[b], 2 / root2)
    }

    // upstream-test: src/stereo_tests.rs::intensity_mpeg1_illegal_is_pos_no_ms_independent
    func test_intensity_mpeg1_illegal_is_pos_no_ms_independent() {
        var left = zero, right = zero
        left[bands[1]] = 4
        right[bands[1]] = 2
        processStereo(&left, &right, factors(1, 7), dspGranule(), 1, 44100, .mpeg1)
        assertClose(left[bands[1]], 4)
        assertClose(right[bands[1]], 2)
    }

    // upstream-test: src/stereo_tests.rs::both_ms_below_intensity_above
    func test_both_ms_below_intensity_above() {
        var left = zero, right = zero
        let b = bands[3]
        left[0] = 6
        right[0] = 2
        left[b - 1] = 10
        right[b - 1] = -4
        left[b] = 12
        processStereo(&left, &right, factors(3, 6), dspGranule(), 3, 44100, .mpeg1)
        assertClose(left[0], 8 / root2)
        assertClose(right[0], 4 / root2)
        assertClose(left[b - 1], 6 / root2)
        assertClose(right[b - 1], 14 / root2)
        let ratio = tan(6 * Float(Double.pi) / 12)
        assertClose(left[b], 12 * (ratio / (1 + ratio)))
        assertClose(right[b], 12 * (1 / (1 + ratio)))
    }

    // upstream-test: src/stereo_tests.rs::intensity_lsf_pos_zero_unity
    func test_intensity_lsf_pos_zero_unity() {
        let b = longBandStarts(24000, .mpeg2)[1]
        var left = zero, right = zero
        left[b] = 7
        processStereo(&left, &right, factors(1, 0), dspGranule(), 1, 24000, .mpeg2)
        assertClose(left[b], 7)
        assertClose(right[b], 7)
    }

    // upstream-test: src/stereo_tests.rs::intensity_lsf_odd_even_scale1
    func test_intensity_lsf_odd_even_scale1() {
        let b = longBandStarts(24000, .mpeg2)
        var left = zero, right = zero, sf = factors(1, 1)
        left[b[1]] = 4
        left[b[2]] = 6
        sf.long[2] = 2
        sf.intensityScale = true
        processStereo(&left, &right, sf, dspGranule(), 1, 24000, .mpeg2)
        assertClose(left[b[1]], 4 / root2)
        assertClose(right[b[1]], 4)
        assertClose(left[b[2]], 6)
        assertClose(right[b[2]], 6 / root2)
    }

    // upstream-test: src/stereo_tests.rs::intensity_lsf_scale0_quarter_root
    func test_intensity_lsf_scale0_quarter_root() {
        let b = longBandStarts(24000, .mpeg2)[1]
        var left = zero, right = zero
        left[b] = 8
        processStereo(&left, &right, factors(1, 2), dspGranule(), 1, 24000, .mpeg2)
        assertClose(left[b], 8)
        assertClose(right[b], 8 * sqrt(1 / root2))
    }

    // upstream-test: src/stereo_tests.rs::short_block_ms_only_whole_spectrum
    func test_short_block_ms_only_whole_spectrum() {
        assertMS((0..<576).map { Float($0) * 0.5 }, (0..<576).map { Float($0) * 0.25 }, type: .short)
    }

    // upstream-test: src/stereo_tests.rs::short_block_intensity_per_window
    func test_short_block_intensity_per_window() {
        var left = zero, right = zero, sf = ScaleFactors()
        let i = 3 * shortBandStarts(44100, .mpeg1)[1] + 2
        left[0] = 5
        right[0] = 2
        left[1] = 10
        left[i] = 12
        sf.short[0][1] = 3
        sf.short[1][2] = 0
        processStereo(&left, &right, sf, dspGranule(.short), 1, 44100, .mpeg1)
        assertClose(left[0], 5)
        assertClose(right[0], 2)
        assertClose(left[1], 5)
        assertClose(right[1], 5)
        assertClose(left[i], 0)
        assertClose(right[i], 12)
    }

    // upstream-test: src/stereo_tests.rs::long_top_band_takes_the_position_of_band_20
    func test_long_top_band_takes_the_position_of_band_20() {
        var left = [Float](repeating: 1, count: 576), right = zero, sf = ScaleFactors()
        right[bands[3]] = 0.25
        sf.long = Array(repeating: 3, count: 21)
        sf.long[20] = 2
        processStereo(&left, &right, sf, dspGranule(), 1, 44100, .mpeg1)
        for index in [bands[19], bands[20], bands[21], bands[21] + 7, 575] {
            let pos: Float = index == bands[19] ? 3 : 2
            let ratio = tan(pos * Float(Double.pi) / 12)
            XCTAssertEqual(left[index], ratio / (1 + ratio), accuracy: 1e-6)
            XCTAssertEqual(right[index], 1 / (1 + ratio), accuracy: 1e-6)
        }
        left = Array(repeating: 1, count: 576)
        right = zero
        right[575] = 0.5
        processStereo(&left, &right, sf, dspGranule(), 1, 44100, .mpeg1)
        XCTAssertEqual(left[bands[20]], 1)
        XCTAssertEqual(right[bands[20]], 0)
    }

    // upstream-test: src/stereo_tests.rs::short_top_band_takes_the_position_of_band_11_of_its_window
    func test_short_top_band_takes_the_position_of_band_11_of_its_window() {
        var left = [Float](repeating: 1, count: 576), right = zero, sf = ScaleFactors()
        sf.short = Array(repeating: [1, 1, 1], count: 12)
        sf.short[11] = [0, 3, 6]
        processStereo(&left, &right, sf, dspGranule(.short), 1, 44100, .mpeg1)
        let top = 3 * shortBandStarts(44100, .mpeg1)[12]
        for i in [top, top + 3, 573] {
            XCTAssertEqual(left[i], 0, accuracy: 1e-6)
            XCTAssertEqual(right[i], 1, accuracy: 1e-6)
            XCTAssertEqual(left[i + 1], 0.5, accuracy: 1e-6)
            XCTAssertEqual(right[i + 1], 0.5, accuracy: 1e-6)
            XCTAssertEqual(left[i + 2], 1, accuracy: 1e-3)
            XCTAssertEqual(right[i + 2], 0, accuracy: 1e-3)
        }
    }

    // upstream-test: src/stereo_tests.rs::lsf_illegal_position_is_the_largest_value_of_the_bands_slen
    func test_lsf_illegal_position_is_the_largest_value_of_the_bands_slen() {
        var gc = dspGranule()
        gc.scalefacCompress = 51 << 1
        let illegal = lsfIllegalIntensityPositions(gc)
        XCTAssertEqual(illegal.long, [1, 3, 7].flatMap { Array(repeating: $0, count: 7) })
        let b = longBandStarts(22050, .mpeg2)
        var left = [Float](repeating: 1, count: 576), right = zero, sf = ScaleFactors()
        sf.long[2] = 1
        sf.long[8] = 3
        sf.long[9] = 1
        sf.long[15] = 3
        processStereo(&left, &right, sf, gc, 1, 22050, .mpeg2)
        for i in [2, 8] {
            XCTAssertEqual(left[b[i]], 1)
            XCTAssertEqual(right[b[i]], 0)
        }
        let i0 = sqrt(Float(1 / sqrt(2.0)))
        XCTAssertEqual(left[b[9]], i0, accuracy: 1e-6)
        XCTAssertEqual(right[b[9]], 1, accuracy: 1e-6)
        XCTAssertEqual(left[b[15]], i0 * i0, accuracy: 1e-6)
        XCTAssertEqual(right[b[15]], 1, accuracy: 1e-6)
        XCTAssertEqual(left[0], 1)
        XCTAssertEqual(right[0], 1)
    }
}

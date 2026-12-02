import Foundation
import XCTest

@testable import OxideAVMP3

func quantizationTemplate(
    gain: Int = 210, scale: Bool = false, windows: [Int]? = nil,
    mixed: Bool = false
) -> GranuleChannel {
    var gc = GranuleChannel()
    gc.globalGain = gain
    gc.scalefacScale = scale
    if let windows {
        gc.windowSwitchingFlag = true
        gc.blockType = .short
        gc.subblockGain = windows
        gc.mixedBlockFlag = mixed
    }
    return gc
}

func paddedLines(_ values: [Int]) -> [Int] { values + Array(repeating: 0, count: 576 - values.count) }

func encoderRandom(_ seed: inout UInt32) -> UInt32 {
    seed ^= seed << 13
    seed ^= seed >> 17
    seed ^= seed << 5
    return seed
}

final class QuantizationTests: XCTestCase {
    private func roundTrip(
        _ lines: [Int], _ gc: GranuleChannel = quantizationTemplate(),
        _ sf: ScaleFactors = ScaleFactors(), rate: Int = 44100, version: MPEGVersion = .mpeg1,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let xr = requantize(lines, gc, sf, rate, version)
        let recovered = quantize(xr, gc, sf, rate, version)
        XCTAssertEqual(lines, recovered, file: file, line: line)
        let back = requantize(recovered, gc, sf, rate, version)
        let squareError = zip(xr, back).reduce(0.0) { $0 + pow(Double($1.0 - $1.1), 2) }
        XCTAssertLessThan(sqrt(squareError / 576), 1e-3, file: file, line: line)
    }

    // upstream-test: src/quantize_tests.rs::flat_unit_is_lossless_roundtrip_long_unit_gain
    func testFlatUnitGain() { roundTrip(Array(repeating: 1, count: 576)) }

    // upstream-test: src/quantize_tests.rs::varied_is_long_roundtrip
    func testVariedLong() {
        roundTrip((0..<576).map { ($0 % 3 == 0 ? -1 : 1) * ($0 % 7 + 1) }, quantizationTemplate(gain: 200))
    }

    // upstream-test: src/quantize_tests.rs::nonzero_global_gain_roundtrip
    func testGainSweep() {
        for gain in [180, 200, 210, 224, 240] {
            roundTrip(Array(repeating: 3, count: 576), quantizationTemplate(gain: gain))
        }
    }

    // upstream-test: src/quantize_tests.rs::long_block_scalefactor_roundtrip
    func testLongScalefactors() {
        var sf = ScaleFactors()
        sf.long = sf.long.indices.map { $0 % 4 }
        roundTrip(Array(repeating: 2, count: 576), quantizationTemplate(scale: true), sf)
    }

    // upstream-test: src/quantize_tests.rs::long_block_preflag_roundtrip
    func testLongPreflag() {
        var sf = ScaleFactors()
        sf.preflag = true
        roundTrip(Array(repeating: 2, count: 576), quantizationTemplate(), sf)
    }

    // upstream-test: src/quantize_tests.rs::sign_preserved
    func testSigns() { roundTrip(paddedLines([-1, -27, 27])) }

    // upstream-test: src/quantize_tests.rs::all_zero_is_remains_all_zero
    func testZeroSymbols() { roundTrip(paddedLines([]), quantizationTemplate(gain: 200)) }

    // upstream-test: src/quantize_tests.rs::all_zero_target_yields_all_zero_output
    func testZeroSpectrum() {
        XCTAssertEqual(
            quantize(
                Array(repeating: 0, count: 576), quantizationTemplate(gain: 200),
                ScaleFactors(), 44100, .mpeg1), paddedLines([]))
    }

    // upstream-test: src/quantize_tests.rs::short_block_roundtrip
    func testShortWindows() {
        roundTrip(paddedLines(Array(repeating: 2, count: 408)), quantizationTemplate(windows: [0, 1, 2]))
    }

    // upstream-test: src/quantize_tests.rs::short_block_per_window_scalefactor_roundtrip
    func testWindowScalefactors() {
        var sf = ScaleFactors()
        sf.short = (0..<12).map { band in (0..<3).map { (band + $0) % 5 } }
        roundTrip(
            paddedLines(Array(repeating: 3, count: 408)), quantizationTemplate(scale: true, windows: [0, 0, 0]), sf
        )
    }

    // upstream-test: src/quantize_tests.rs::mixed_block_roundtrip
    func testMixed() {
        var sf = ScaleFactors()
        sf.long[0] = 2
        sf.long[4] = 4
        sf.short[3][0] = 2
        sf.short[5][2] = 4
        roundTrip(
            paddedLines(Array(repeating: 2, count: 408)), quantizationTemplate(windows: [0, 1, 0], mixed: true), sf
        )
    }

    // upstream-test: src/quantize_tests.rs::lsf_long_block_roundtrip
    func testLSF() {
        var sf = ScaleFactors()
        sf.long[0] = 2
        sf.long[10] = 3
        roundTrip(Array(repeating: 2, count: 576), quantizationTemplate(), sf, rate: 24000, version: .mpeg2)
    }

    // upstream-test: src/quantize_tests.rs::varied_magnitude_is_roundtrip
    func testVaryingMagnitudes() {
        roundTrip(paddedLines((0..<128).map { ($0 % 3 == 0 ? -1 : 1) * ($0 % 16 + 1) }))
    }

    // upstream-test: src/quantize_tests.rs::arbitrary_target_quantization_error_is_bounded
    func testQuantizationError() {
        let xr = [Float](repeating: 1, count: 576)
        let gc = quantizationTemplate()
        let sf = ScaleFactors()
        let back = requantize(quantize(xr, gc, sf, 44100, .mpeg1), gc, sf, 44100, .mpeg1)
        XCTAssertTrue(back.allSatisfy { abs($0 - 1) <= 1 })
    }

    // upstream-test: src/quantize_tests.rs::quantize_hoisted_band_factor_matches_per_line
    func testPerLineReference() {
        let rates: [(Int, MPEGVersion)] = [
            (32000, .mpeg1), (44100, .mpeg1), (48000, .mpeg1), (16000, .mpeg2),
            (22050, .mpeg2), (24000, .mpeg2), (8000, .mpeg25), (11025, .mpeg25), (12000, .mpeg25),
        ]
        var rng: UInt32 = 0xdead_beef
        for (rate, version) in rates {
            for n in 0..<8 {
                var sf = ScaleFactors()
                sf.preflag = n % 2 == 1
                sf.long = sf.long.map { _ in Int(encoderRandom(&rng) % 16) }
                let gc = quantizationTemplate(gain: Int(encoderRandom(&rng) % 256), scale: n % 3 == 1)
                let xr: [Float] = (0..<576).map { _ in
                    let r = encoderRandom(&rng)
                    if r % 5 == 0 { return 0 }
                    return Float((r >> 8) & 0xffff) / 65536 * exp2(Float(Int(r % 41) - 20)) * (r & 1 == 0 ? 1 : -1)
                }
                let got = quantize(xr, gc, sf, rate, version)
                let starts = longBandStarts(rate, version)
                let reference: [Int] = xr.indices.map { i in
                    let band = starts.lastIndex(where: { $0 <= i })!
                    let factor = band < 21 ? sf.long[band] + (sf.preflag ? pretab[band] : 0) : 0
                    let step =
                        exp2(Float(gc.globalGain - 210) / 4) * exp2(Float(-factor) * (gc.scalefacScale ? 1 : 0.5))
                    return quantizeLine(xr[i], step)
                }
                for range in [0..<576, 0..<72, 36..<400] { XCTAssertEqual(got[range], reference[range]) }
            }
        }
    }

    // upstream-test: src/quantize_tests.rs::fast_three_quarter_power_rounds_like_powf
    func testThreeQuarterPower() {
        func check(_ q: Float) { XCTAssertEqual(quantizeLine(q, 1), Int(pow(q, 0.75).rounded())) }
        var s: UInt32 = 0x1357_9bdf
        for _ in 0..<400_000 {
            s = s &* 1_664_525 &+ 1_013_904_223
            let mantissa = 1 + Float(s >> 9) / Float(1 << 23)
            s = s &* 1_664_525 &+ 1_013_904_223
            check(mantissa * exp2(Float(Int(s >> 24) % 40 - 14)))
        }
        for k in 0..<8300 {
            let boundary = Float(pow(Double(k) + 0.5, 4.0 / 3))
            check(boundary)
            var below = boundary
            var above = boundary
            for _ in 0..<6 {
                below = below.nextDown
                above = above.nextUp
                check(below)
                check(above)
            }
        }
    }
}

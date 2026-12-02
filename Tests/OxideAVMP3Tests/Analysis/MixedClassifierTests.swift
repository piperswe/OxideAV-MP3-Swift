import Foundation
import XCTest
@testable import OxideAVMP3

final class MixedClassifierTests: XCTestCase {
    private var nyquist: [Float] { (0..<576).map { $0 % 2 == 0 ? 1 : -1 } }
    // upstream-test: src/mixed_classifier.rs::silent_granule_is_mixed_appropriate
    func testSilentGranuleIsMixedAppropriate() {
        let pcm = [Float](repeating: 0, count: 576)
        XCTAssertEqual(MixedClassifier.stability(pcm, previousLast: 0), 0)
        var classifier = MixedClassifier()
        XCTAssertTrue(classifier.classifyMixed(pcm))
    }

    // upstream-test: src/mixed_classifier.rs::dc_granule_low_band_is_stable
    func testDcGranuleLowBandIsStable() {
        let pcm = [Float](repeating: 1, count: 576)
        XCTAssertLessThan(abs(MixedClassifier.stability(pcm, previousLast: 1) - 1), 1e-9)
        var classifier = MixedClassifier()
        _ = classifier.classifyMixed(pcm)
        XCTAssertTrue(classifier.classifyMixed(pcm))
    }

    // upstream-test: src/mixed_classifier.rs::high_frequency_only_attack_is_mixed_appropriate
    func testHighFrequencyOnlyAttackIsMixedAppropriate() {
        let pcm = nyquist.map { $0 + 0.01 }
        XCTAssertLessThan(MixedClassifier.stability(pcm, previousLast: 0.01 - 1), 1.5)
        var classifier = MixedClassifier()
        _ = classifier.classifyMixed(pcm)
        XCTAssertTrue(classifier.classifyMixed(pcm))
    }

    // upstream-test: src/mixed_classifier.rs::cold_start_nyquist_classified_pure_short
    func testColdStartNyquistClassifiedPureShort() {
        var classifier = MixedClassifier()
        XCTAssertFalse(classifier.classifyMixed(nyquist))
    }

    // upstream-test: src/mixed_classifier.rs::broadband_attack_is_pure_short
    func testBroadbandAttackIsPureShort() {
        let pcm = (0..<576).map { Float($0 < 384 ? 0 : 0.5) }
        XCTAssertGreaterThan(MixedClassifier.stability(pcm, previousLast: 0), 40)
        var classifier = MixedClassifier()
        XCTAssertFalse(classifier.classifyMixed(pcm))
    }

    // upstream-test: src/mixed_classifier.rs::invalid_threshold_falls_back_to_default
    func testInvalidThresholdFallsBackToDefault() {
        for value in [Double.nan, .infinity, -.infinity, 0, -1] {
            XCTAssertEqual(MixedClassifier(threshold: value).threshold, 4)
        }
    }

    // upstream-test: src/mixed_classifier.rs::reset_clears_prev_last
    func testResetClearsPrevLast() {
        var classifier = MixedClassifier()
        _ = classifier.classifyMixed((0..<576).map { Float($0) / 576 - 0.5 })
        XCTAssertNotEqual(classifier.previousLast, 0)
        classifier.reset()
        XCTAssertEqual(classifier.previousLast, 0)
    }

    // upstream-test: src/mixed_classifier.rs::prev_last_tracks_last_sample
    func testPrevLastTracksLastSample() {
        var classifier = MixedClassifier()
        var pcm = [Float](repeating: 0, count: 576)
        pcm[575] = 0.7
        _ = classifier.classifyMixed(pcm)
        XCTAssertLessThan(abs(classifier.previousLast - 0.7), 1e-9)
    }

    // upstream-test: src/mixed_classifier.rs::low_pass_unity_dc_gain
    func testLowPassUnityDcGain() {
        let low = MixedClassifier.lowPass([Float](repeating: 0.3, count: 576), previousLast: 0.3)
        XCTAssertTrue(low.allSatisfy { abs($0 - 0.3) < 1e-9 })
    }

    // upstream-test: src/mixed_classifier.rs::low_pass_nulls_nyquist
    func testLowPassNullsNyquist() {
        let low = MixedClassifier.lowPass(nyquist, previousLast: -1)
        XCTAssertTrue(low.allSatisfy { abs($0) < 1e-9 })
    }
}

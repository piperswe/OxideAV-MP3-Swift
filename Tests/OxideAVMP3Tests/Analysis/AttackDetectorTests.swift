import Foundation
import XCTest
@testable import OxideAVMP3

final class AttackDetectorTests: XCTestCase {
    private var quiet: [Float] { (0..<576).map { $0 % 7 == 0 ? 1e-4 : -1e-4 } }
    private var loud: [Float] { (0..<576).map { $0 % 2 == 0 ? 0.5 : -0.5 } }
    private var invalid: [Double] { [.nan, .infinity, -.infinity, 0, -1] }
    // upstream-test: src/attack_detect.rs::silent_subframe_has_zero_energy
    func testSilentSubframeHasZeroEnergy() {
        XCTAssertEqual(AttackDetector.energy(Array(repeating: Float(0), count: 192)[...]), 0)
    }

    // upstream-test: src/attack_detect.rs::unit_dc_subframe_energy_is_n
    func testUnitDcSubframeEnergyIsN() {
        XCTAssertEqual(AttackDetector.energy(Array(repeating: Float(1), count: 192)[...]), 192)
    }

    // upstream-test: src/attack_detect.rs::dc_granule_subframe_energies_are_uniform
    func testDcGranuleSubframeEnergiesAreUniform() {
        XCTAssertEqual(AttackDetector.energies(Array(repeating: 1, count: 576)), [192, 192, 192])
    }

    // upstream-test: src/attack_detect.rs::pure_sine_not_flagged
    func testPureSineNotFlagged() {
        var detector = AttackDetector()
        let omega = 2 * Float.pi * 440 / 44100
        for g in 0..<8 {
            let pcm = (0..<576).map { 0.25 * sin(omega * Float(g * 576 + $0)) }
            let flagged = detector.classify(pcm)
            if g > 0 { XCTAssertFalse(flagged) }
        }
    }

    // upstream-test: src/attack_detect.rs::step_burst_is_flagged
    func testStepBurstIsFlagged() {
        var detector = AttackDetector()
        _ = detector.classify(quiet)
        XCTAssertTrue(detector.classify(Array(quiet[..<192]) + Array(loud[192...])))
    }

    // upstream-test: src/attack_detect.rs::pure_silence_not_flagged
    func testPureSilenceNotFlagged() {
        var detector = AttackDetector()
        XCTAssertFalse(detector.classify(Array(repeating: 0, count: 576)))
        XCTAssertGreaterThanOrEqual(detector.ambient, AttackDetector.silenceFloor)
        XCTAssertTrue(detector.ambient.isFinite)
    }

    // upstream-test: src/attack_detect.rs::detector_adapts_after_repeated_bursts
    func testDetectorAdaptsAfterRepeatedBursts() {
        var detector = AttackDetector()
        let fired = (0..<5).filter { _ in detector.classify(loud) }.count
        XCTAssertLessThanOrEqual(fired, 1)
    }

    // upstream-test: src/attack_detect.rs::click_after_silence_is_flagged
    func testClickAfterSilenceIsFlagged() {
        var detector = AttackDetector()
        var pcm = [Float](repeating: 0, count: 576)
        for _ in 0..<4 { _ = detector.classify(pcm) }
        pcm[192] = 0.9
        XCTAssertTrue(detector.classify(pcm))
    }

    // upstream-test: src/attack_detect.rs::invalid_threshold_falls_back_to_default
    func testInvalidThresholdFallsBackToDefault() {
        for t in invalid { XCTAssertEqual(AttackDetector(threshold: t).threshold, 10) }
    }

    // upstream-test: src/attack_detect.rs::reset_clears_ambient
    func testResetClearsAmbient() {
        var detector = AttackDetector()
        _ = detector.classify(Array(repeating: 0.1, count: 576))
        XCTAssertGreaterThan(detector.ambient, 0)
        detector.reset()
        XCTAssertEqual(detector.ambient, 0)
    }

    // upstream-test: src/attack_detect.rs::default_params_match_documented_constants
    func testDefaultParamsMatchDocumentedConstants() {
        let d = AttackDetector()
        XCTAssertEqual(d.threshold, 10)
        XCTAssertEqual(d.leak, 0.5)
    }

    // upstream-test: src/attack_detect.rs::with_params_round_trips_in_domain_values
    func testWithParamsRoundTripsInDomainValues() {
        let d = AttackDetector(threshold: 7.5, leak: 0.25)
        XCTAssertEqual(d.threshold, 7.5)
        XCTAssertEqual(d.leak, 0.25)
        XCTAssertEqual(d.ambient, 0)
    }

    // upstream-test: src/attack_detect.rs::with_params_validates_each_knob_independently
    func testWithParamsValidatesEachKnobIndependently() {
        for bad in [Double.nan, .infinity, -.infinity, 0, -0.1, 1, 1.5] {
            let d = AttackDetector(threshold: 4, leak: bad)
            XCTAssertEqual(d.threshold, 4)
            XCTAssertEqual(d.leak, 0.5)
        }
        for bad in invalid {
            let d = AttackDetector(threshold: bad, leak: 0.3)
            XCTAssertEqual(d.threshold, 10)
            XCTAssertEqual(d.leak, 0.3)
        }
    }

    // upstream-test: src/attack_detect.rs::with_threshold_uses_default_leak
    func testWithThresholdUsesDefaultLeak() {
        let d = AttackDetector(threshold: 5)
        XCTAssertEqual(d.threshold, 5)
        XCTAssertEqual(d.leak, 0.5)
    }

    // upstream-test: src/attack_detect.rs::slower_leak_keeps_firing_longer_than_faster_leak
    func testSlowerLeakKeepsFiringLongerThanFasterLeak() {
        func count(_ leak: Double) -> Int {
            var d = AttackDetector(leak: leak)
            _ = d.classify(quiet)
            return (0..<10).filter { _ in d.classify(loud) }.count
        }
        let slow = count(0.05), fast = count(0.95)
        XCTAssertGreaterThanOrEqual(slow, 1)
        XCTAssertGreaterThanOrEqual(slow, fast)
        XCTAssertLessThanOrEqual(fast, 3)
    }

    // upstream-test: src/attack_detect.rs::leak_boundary_values_are_rejected
    func testLeakBoundaryValuesAreRejected() {
        for v in [0.0, 1.0] { XCTAssertEqual(AttackDetector(leak: v).leak, 0.5) }
    }

    // upstream-test: src/attack_detect.rs::new_equivalent_to_with_params_default
    func testNewEquivalentToWithParamsDefault() {
        let a = AttackDetector()
        let b = AttackDetector(threshold: 10, leak: 0.5)
        XCTAssertEqual(a.threshold, b.threshold)
        XCTAssertEqual(a.leak, b.leak)
        XCTAssertEqual(a.ambient, b.ambient)
    }
}

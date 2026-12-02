import Foundation
import XCTest
@testable import OxideAVMP3

final class AttackCalibrationTests: XCTestCase {
    private static let leakSweep = [0.05, 0.1, 0.2, 0.3, 0.5, 0.7, 0.9, 0.95]
    private static let thresholdSweep: [Double] = [1, 3, 5, 7, 10, 15, 20, 30, 50, 100]
    private struct Row {
        let name: String
        let pcm: [Float]
        let expected: Int
        let tolerance: Int
        init(_ name: String, _ pcm: [Float], _ expected: Int, _ tolerance: Int) {
            self.name = name
            self.pcm = pcm
            self.expected = expected
            self.tolerance = tolerance
        }
    }

    private static let corpus: [Row] = {
        let n = 40
        let indices = 0..<n * 576
        let omega: Float = 2 * .pi * 440 / 44100
        let sine = indices.map { 0.25 * sin(omega * Float($0)) }
        var state: UInt32 = 0x12345678
        let noise: [Float] = indices.map { _ in
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            return Float(Int(state & 0xffff) - 0x8000) / 32768 * 0.01
        }
        let quiet: [Float] = indices.map { $0 % 7 == 0 ? 1e-4 : -1e-4 }
        let swell: [Float] = indices.map { i in
            let amplitude = 0.001 + (0.5 - 0.001) * (Float(i / 576) / Float(n - 1))
            return amplitude * sin(omega * Float(i))
        }
        var click = quiet, burst = quiet, swellClick = swell, shift = quiet, drums = quiet
        func hit(_ pcm: inout [Float], _ range: Range<Int>, _ amplitude: Float) {
            for i in range { pcm[i] = i % 2 == 0 ? amplitude : -amplitude }
        }
        let last = (n - 1) * 576
        hit(&click, (last + 192)..<(last + 384), 0.7)
        hit(&swellClick, (last + 192)..<(last + 384), 0.9)
        for g in stride(from: 4, to: n, by: 4) { hit(&burst, (g * 576 + 192)..<(g * 576 + 384), 0.5) }
        for g in [n / 6, 2 * n / 3] { hit(&drums, (g * 576)..<((g + 3) * 576), 0.6) }
        hit(&shift, (n / 4 * 576)..<(n * 576), 0.4)
        return [
            Row("steady_sine", sine, 0, 0), Row("steady_noise", noise, 0, 0),
            Row("isolated_click", click, 1, 0), Row("burst_train_period4", burst, (n - 1) / 4, 2),
            Row("slow_swell", swell, 0, 1), Row("swell_then_click", swellClick, 1, 1),
            Row("sustained_drum_pair", drums, 2, 1), Row("level_shift", shift, 1, 1),
        ]
    }()

    private static func fires(_ row: Row, leak: Double = 0.5, threshold: Double = 10) -> Int {
        var detector = AttackDetector(threshold: threshold, leak: leak)
        var count = 0
        for i in stride(from: 0, to: row.pcm.count, by: 576) {
            if detector.classify(Array(row.pcm[i..<i + 576])) && i > 0 { count += 1 }
        }
        return count
    }

    private static func error(leak: Double = 0.5, threshold: Double = 10) -> Int {
        corpus.reduce(0) { sum, row in
            let count = fires(row, leak: leak, threshold: threshold)
            return sum + max(0, abs(count - row.expected) - row.tolerance)
        }
    }
    // upstream-test: src/attack_detect.rs::calibration_sweep_is_well_formed
    func testCalibrationSweepIsWellFormed() {
        let sweep = Self.leakSweep
        XCTAssertTrue(zip(sweep, sweep.dropFirst()).allSatisfy { $0 < $1 })
        XCTAssertTrue(sweep.allSatisfy { $0 > 0 && $0 < 1 })
        XCTAssertTrue(sweep.contains(AttackDetector().leak))
        XCTAssertEqual(sweep.first, 0.05)
        XCTAssertEqual(sweep.last, 0.95)
    }

    // upstream-test: src/attack_detect.rs::default_leak_beats_slow_endpoint_and_ties_fast
    func testDefaultLeakBeatsSlowEndpointAndTiesFast() {
        let expected = Self.error(leak: 0.5)
        XCTAssertLessThan(expected, Self.error(leak: 0.05))
        XCTAssertLessThanOrEqual(expected, Self.error(leak: 0.95))
    }

    // upstream-test: src/attack_detect.rs::default_leak_is_an_argmin_over_the_sweep
    func testDefaultLeakIsAnArgminOverTheSweep() {
        let expected = Self.error(leak: 0.5)
        for value in Self.leakSweep { XCTAssertGreaterThanOrEqual(Self.error(leak: value), expected) }
    }

    // upstream-test: src/attack_detect.rs::default_leak_emits_zero_fires_on_steady_rows
    func testDefaultLeakEmitsZeroFiresOnSteadyRows() {
        for row in Self.corpus where row.expected == 0 && row.tolerance == 0 {
            XCTAssertEqual(Self.fires(row, leak: 0.5), 0)
        }
    }

    // upstream-test: src/attack_detect.rs::default_leak_catches_at_least_half_of_burst_train
    func testDefaultLeakCatchesAtLeastHalfOfBurstTrain() {
        let row = Self.corpus[3]
        XCTAssertEqual(row.name, "burst_train_period4")
        XCTAssertGreaterThanOrEqual(2 * Self.fires(row, leak: 0.5), row.expected)
    }

    // upstream-test: src/attack_detect.rs::threshold_sweep_is_well_formed
    func testThresholdSweepIsWellFormed() {
        let sweep = Self.thresholdSweep
        XCTAssertTrue(zip(sweep, sweep.dropFirst()).allSatisfy { $0 < $1 })
        XCTAssertTrue(sweep.allSatisfy { $0.isFinite && $0 > 0 })
        XCTAssertTrue(sweep.contains(AttackDetector().threshold))
        XCTAssertLessThanOrEqual(sweep[0], 3)
        XCTAssertGreaterThanOrEqual(sweep[sweep.count - 1], 30)
    }

    // upstream-test: src/attack_detect.rs::default_threshold_beats_overaggressive_endpoint_and_ties_conservative
    func testDefaultThresholdBeatsOveraggressiveEndpointAndTiesConservative() {
        let expected = Self.error(threshold: 10)
        XCTAssertLessThan(expected, Self.error(threshold: 1))
        XCTAssertLessThanOrEqual(expected, Self.error(threshold: 100))
    }

    // upstream-test: src/attack_detect.rs::default_threshold_is_an_argmin_over_the_sweep
    func testDefaultThresholdIsAnArgminOverTheSweep() {
        let expected = Self.error(threshold: 10)
        for value in Self.thresholdSweep { XCTAssertGreaterThanOrEqual(Self.error(threshold: value), expected) }
    }

    // upstream-test: src/attack_detect.rs::default_threshold_emits_zero_fires_on_steady_rows
    func testDefaultThresholdEmitsZeroFiresOnSteadyRows() {
        for row in Self.corpus where row.expected == 0 && row.tolerance == 0 {
            XCTAssertEqual(Self.fires(row, threshold: 10), 0)
        }
    }

    // upstream-test: src/attack_detect.rs::default_threshold_catches_at_least_half_of_burst_train
    func testDefaultThresholdCatchesAtLeastHalfOfBurstTrain() {
        let row = Self.corpus[3]
        XCTAssertEqual(row.name, "burst_train_period4")
        XCTAssertGreaterThanOrEqual(2 * Self.fires(row, threshold: 10), row.expected)
    }

    // upstream-test: src/attack_detect.rs::calibration_corpus_is_well_formed
    func testCalibrationCorpusIsWellFormed() {
        XCTAssertFalse(Self.corpus.isEmpty)
        for row in Self.corpus {
            XCTAssertFalse(row.pcm.isEmpty)
            XCTAssertEqual(row.pcm.count % 576, 0)
        }
    }
}

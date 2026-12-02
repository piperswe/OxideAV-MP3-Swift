import Foundation
import XCTest
@testable import OxideAVMP3

final class BlockTypeStateMachineTests: XCTestCase {
    private func check(_ sequence: [(Bool, Bool, BlockType)], file: StaticString = #filePath, line: UInt = #line) {
        var machine = BlockTypeStateMachine()
        for (current, next, expected) in sequence {
            XCTAssertEqual(machine.step(current, next), expected, file: file, line: line)
        }
    }

    private func checkMixed(_ sequence: [(Bool, Bool, Bool, BlockType, Bool)], file: StaticString = #filePath, line: UInt = #line) {
        var machine = BlockTypeStateMachine()
        for (current, next, mixed, type, flag) in sequence {
            let event = machine.step(current, next, mixed: mixed)
            XCTAssertEqual(event.0, type, file: file, line: line)
            XCTAssertEqual(event.1, flag, file: file, line: line)
        }
    }
    // upstream-test: src/block_type_sm.rs::single_burst_emits_start_short_stop_long
    func testSingleBurstEmitsStartShortStopLong() {
        check([(false, true, .start), (true, false, .short), (false, false, .end), (false, false, .long)])
    }

    // upstream-test: src/block_type_sm.rs::sustained_burst_holds_short
    func testSustainedBurstHoldsShort() {
        check([(false, true, .start), (true, true, .short), (true, true, .short), (true, false, .short), (false, false, .end), (false, false, .long)])
    }

    // upstream-test: src/block_type_sm.rs::two_bursts_with_long_gap_both_fire
    func testTwoBurstsWithLongGapBothFire() {
        check([(false, true, .start), (true, false, .short), (false, false, .end), (false, false, .long), (false, true, .start), (true, false, .short), (false, false, .end), (false, false, .long)])
    }

    // upstream-test: src/block_type_sm.rs::current_only_attack_without_lookahead_falls_back_to_long
    func testCurrentOnlyAttackWithoutLookaheadFallsBackToLong() {
        check([(true, false, .long), (false, false, .long)])
    }

    // upstream-test: src/block_type_sm.rs::start_always_followed_by_short
    func testStartAlwaysFollowedByShort() {
        check([(false, true, .start), (false, false, .short), (false, false, .end), (false, false, .long)])
    }

    // upstream-test: src/block_type_sm.rs::stop_always_followed_by_long_even_on_immediate_burst
    func testStopAlwaysFollowedByLongEvenOnImmediateBurst() {
        check([(false, true, .start), (true, false, .short), (false, false, .end), (false, true, .long), (false, true, .start)])
    }

    // upstream-test: src/block_type_sm.rs::all_calm_emits_only_long
    func testAllCalmEmitsOnlyLong() {
        check(Array(repeating: (false, false, .long), count: 10))
    }

    // upstream-test: src/block_type_sm.rs::reset_returns_to_long
    func testResetReturnsToLong() {
        var machine = BlockTypeStateMachine()
        _ = machine.step(false, true)
        _ = machine.step(true, false)
        XCTAssertEqual(machine.previous, .short)
        machine.reset()
        XCTAssertEqual(machine.previous, .long)
        XCTAssertEqual(machine.step(false, false), .long)
    }

    // upstream-test: src/block_type_sm.rs::step_with_mixed_false_matches_step
    func testStepWithMixedFalseMatchesStep() {
        var regular = BlockTypeStateMachine()
        var mixed = BlockTypeStateMachine()
        for (current, next) in [(false, true), (true, true), (true, false), (false, false), (false, false)] {
            let (type, flag) = mixed.step(current, next, mixed: false)
            XCTAssertEqual(regular.step(current, next), type)
            XCTAssertFalse(flag)
        }
    }

    // upstream-test: src/block_type_sm.rs::step_with_mixed_true_flags_whole_burst
    func testStepWithMixedTrueFlagsWholeBurst() {
        checkMixed([
            (false, true, true, .start, true),
            (true, false, false, .short, true),
            (false, false, false, .end, true),
            (false, false, false, .long, false)
        ])
    }

    // upstream-test: src/block_type_sm.rs::step_with_mixed_sustained_burst_flags_every_emission
    func testStepWithMixedSustainedBurstFlagsEveryEmission() {
        checkMixed([
            (false, true, true, .start, true),
            (true, true, true, .short, true),
            (true, true, true, .short, true),
            (true, true, true, .short, true),
            (true, false, true, .short, true),
            (false, false, true, .end, true)
        ])
    }

    // upstream-test: src/block_type_sm.rs::step_with_mixed_latches_at_start_commit
    func testStepWithMixedLatchesAtStartCommit() {
        checkMixed([
            (false, true, false, .start, false),
            (true, true, true, .short, false),
            (true, false, true, .short, false),
            (false, false, true, .end, false)
        ])
        checkMixed([
            (false, false, false, .long, false),
            (false, true, true, .start, true),
            (true, false, false, .short, true),
            (false, false, false, .end, true)
        ])
    }

    // upstream-test: src/block_type_sm.rs::step_with_mixed_relatch_per_burst
    func testStepWithMixedRelatchPerBurst() {
        checkMixed([
            (false, true, true, .start, true),
            (true, false, false, .short, true),
            (false, false, false, .end, true),
            (false, false, false, .long, false),
            (false, true, false, .start, false),
            (true, false, true, .short, false),
            (false, false, true, .end, false)
        ])
    }
}

import XCTest

@testable import OxideAVMP3

final class BitAllocationTests: XCTestCase {
  // upstream-test: src/psy.rs::promote_entry_advances_to_next_higher
  func testPromoteEntryAdvancesToNextHigher() {
    let got = bitAllocationPromoteEntry(3, 2, 16)
    XCTAssertEqual(got, BitAllocPromotion(subband: 3, entry: 3, advanced: true))
  }

  // upstream-test: src/psy.rs::promote_entry_from_bottom_entry
  func testPromoteEntryFromBottomEntry() {
    let got = bitAllocationPromoteEntry(0, 0, 4)
    XCTAssertEqual(got.entry, 1)
    XCTAssertTrue(got.advanced)
  }

  // upstream-test: src/psy.rs::promote_entry_saturates_at_top_entry
  func testPromoteEntrySaturatesAtTopEntry() {
    let got = bitAllocationPromoteEntry(7, 15, 16)
    XCTAssertEqual(got, BitAllocPromotion(subband: 7, entry: 15, advanced: false))
  }

  // upstream-test: src/psy.rs::promote_entry_single_entry_column_never_advances
  func testPromoteEntrySingleEntryColumnNeverAdvances() {
    let got = bitAllocationPromoteEntry(11, 0, 1)
    XCTAssertEqual(got.entry, 0)
    XCTAssertTrue(!got.advanced)
  }

  // upstream-test: src/psy.rs::promote_entry_zero_entry_count_never_advances
  func testPromoteEntryZeroEntryCountNeverAdvances() {
    let got = bitAllocationPromoteEntry(20, 0, 0)
    XCTAssertEqual(got.entry, 0)
    XCTAssertTrue(!got.advanced)
  }

  // upstream-test: src/psy.rs::promote_entry_echoes_subband_index
  func testPromoteEntryEchoesSubbandIndex() {
    XCTAssertEqual(bitAllocationPromoteEntry(29, 0, 8).subband, 29)
    XCTAssertEqual(bitAllocationPromoteEntry(29, 7, 8).subband, 29)
  }

  // upstream-test: src/psy.rs::promote_entry_last_room_advances_then_next_saturates
  func testPromoteEntryLastRoomAdvancesThenNextSaturates() {
    let first = bitAllocationPromoteEntry(5, 14, 16)
    XCTAssertEqual(first.entry, 15)
    XCTAssertTrue(first.advanced)
    let second = bitAllocationPromoteEntry(5, first.entry, 16)
    XCTAssertEqual(second.entry, 15)
    XCTAssertTrue(!second.advanced)
  }

  // upstream-test: src/psy.rs::promote_entry_repeated_walk_climbs_one_per_call
  func testPromoteEntryRepeatedWalkClimbsOnePerCall() {
    let entryCount = 6
    var entry = 0
    var steps = 0
    while true {
      let p = bitAllocationPromoteEntry(2, entry, entryCount)
      if !p.advanced {
        break
      }
      XCTAssertEqual(p.entry, entry + 1)
      entry = p.entry
      steps += 1
    }
    XCTAssertEqual(entry, entryCount - 1)
    XCTAssertEqual(steps, entryCount - 1)
  }

  // upstream-test: src/psy.rs::promote_entry_is_deterministic
  func testPromoteEntryIsDeterministic() {
    XCTAssertEqual(bitAllocationPromoteEntry(4, 9, 27), bitAllocationPromoteEntry(4, 9, 27))
  }

  // upstream-test: src/psy.rs::recompute_mnr_is_snr_for_advanced_entry_minus_smr
  func testRecomputeMnrIsSnrForAdvancedEntryMinusSmr() {
    let promotion = bitAllocationPromoteEntry(3, 2, 16)
    XCTAssertTrue(promotion.advanced)
    XCTAssertEqual(promotion.entry, 3)
    let snr = { (entry: Int) in 6.0 * Double(entry) }
    let got = bitAllocationRecomputeMnr(promotion, 10.0, snr)
    XCTAssertEqual(
      got, CoderPartitionD5RecomputedMnr(subband: 3, entry: 3, mnrDB: 6.0 * 3.0 - 10.0, smrDB: 10.0)
    )
  }

  // upstream-test: src/psy.rs::recompute_mnr_carries_smr_through_verbatim
  func testRecomputeMnrCarriesSmrThroughVerbatim() {
    let promotion = bitAllocationPromoteEntry(7, 0, 4)
    let got = bitAllocationRecomputeMnr(promotion, -3.5, { _ in 42.0 })
    XCTAssertEqual(got.smrDB, -3.5)
    XCTAssertEqual(got.mnrDB, 42.0 - (-3.5))
  }

  // upstream-test: src/psy.rs::recompute_mnr_echoes_subband_and_post_promotion_entry
  func testRecomputeMnrEchoesSubbandAndPostPromotionEntry() {
    let promotion = bitAllocationPromoteEntry(29, 5, 8)
    let got = bitAllocationRecomputeMnr(promotion, 0.0, Double.init)
    XCTAssertEqual(got.subband, 29)
    XCTAssertEqual(got.entry, promotion.entry)
  }

  // upstream-test: src/psy.rs::recompute_mnr_raises_mnr_for_monotone_snr_column
  func testRecomputeMnrRaisesMnrForMonotoneSnrColumn() {
    let smr = 20.0
    let snr = { (entry: Int) in 4.0 * Double(entry) }
    let prevEntry = 2
    let prevMnr = snr(prevEntry) - smr
    let promotion = bitAllocationPromoteEntry(1, prevEntry, 10)
    let got = bitAllocationRecomputeMnr(promotion, smr, snr)
    XCTAssertTrue(got.mnrDB > prevMnr)
  }

  // upstream-test: src/psy.rs::recompute_mnr_on_saturated_promotion_holds_entry
  func testRecomputeMnrOnSaturatedPromotionHoldsEntry() {
    let promotion = bitAllocationPromoteEntry(4, 15, 16)
    XCTAssertTrue(!promotion.advanced)
    let snr = { (entry: Int) in 5.0 * Double(entry) }
    let got = bitAllocationRecomputeMnr(promotion, 1.0, snr)
    XCTAssertEqual(got.entry, 15)
    XCTAssertEqual(got.mnrDB, 5.0 * 15.0 - 1.0)
  }

  // upstream-test: src/psy.rs::recompute_mnr_invokes_snr_callback_for_the_post_entry_only
  func testRecomputeMnrInvokesSnrCallbackForThePostEntryOnly() {
    var calls = 0
    var seen = Int(UInt16.max)
    let promotion = bitAllocationPromoteEntry(2, 3, 9)
    _ = bitAllocationRecomputeMnr(
      promotion, 0.0,
      { e in
        calls = calls + 1
        seen = e
        return 0.0
      })
    XCTAssertEqual(calls, 1)
    XCTAssertEqual(seen, promotion.entry)
  }

  // upstream-test: src/psy.rs::recompute_mnr_matches_step72_definition_cell_wise
  func testRecomputeMnrMatchesStep72DefinitionCellWise() {
    let smr = 33.3
    let snr = { (entry: Int) in 100.0 - 7.0 * Double(entry) }
    let promotion = bitAllocationPromoteEntry(6, 1, 12)
    let got = bitAllocationRecomputeMnr(promotion, smr, snr)
    XCTAssertTrue(abs((got.mnrDB - (snr(promotion.entry) - smr))) < 1e-12)
  }

  // upstream-test: src/psy.rs::recompute_mnr_is_deterministic
  func testRecomputeMnrIsDeterministic() {
    let promotion = bitAllocationPromoteEntry(8, 4, 20)
    let snr = { (e: Int) in 2.5 * Double(e) + 1.0 }
    XCTAssertEqual(
      bitAllocationRecomputeMnr(promotion, 9.0, snr), bitAllocationRecomputeMnr(promotion, 9.0, snr)
    )
  }

  // upstream-test: src/psy.rs::recompute_mnr_negative_smr_increases_mnr
  func testRecomputeMnrNegativeSmrIncreasesMnr() {
    let promotion = bitAllocationPromoteEntry(0, 0, 4)
    let got = bitAllocationRecomputeMnr(promotion, -12.0, { _ in 8.0 })
    XCTAssertEqual(got.mnrDB, 8.0 + 12.0)
  }

  // upstream-test: src/psy.rs::budget_update_adds_sample_bits_to_bspl
  func testBudgetUpdateAddsSampleBitsToBspl() {
    let prev = BitAllocBudget(bspl: 100, bsel: 8, bscf: 36, firstTime: false, adb: 0)
    let got = bitAllocationBudgetUpdate(prev, 40, false, 999, 999, overheadFixture())
    XCTAssertEqual(got.bspl, 140)
    XCTAssertEqual(got.bsel, 8)
    XCTAssertEqual(got.bscf, 36)
    XCTAssertTrue(!got.firstTime)
  }

  // upstream-test: src/psy.rs::budget_update_first_time_grows_bsel_and_bscf
  func testBudgetUpdateFirstTimeGrowsBselAndBscf() {
    let prev = BitAllocBudget(bspl: 0, bsel: 0, bscf: 0, firstTime: false, adb: 0)
    let got = bitAllocationBudgetUpdate(prev, 30, true, 2, 18, overheadFixture())
    XCTAssertEqual(got.bspl, 30)
    XCTAssertEqual(got.bsel, 2)
    XCTAssertEqual(got.bscf, 18)
    XCTAssertTrue(got.firstTime)
  }

  // upstream-test: src/psy.rs::budget_update_recomputes_adb_per_spec_formula
  func testBudgetUpdateRecomputesAdbPerSpecFormula() {
    let prev = BitAllocBudget(bspl: 50, bsel: 4, bscf: 20, firstTime: false, adb: 0)
    let oh = overheadFixture()
    let got = bitAllocationBudgetUpdate(prev, 10, false, 0, 0, oh)
    let expect = oh.cb - (oh.bhdr + oh.bcrc + oh.bbal + 4 + 20 + 60 + oh.banc)
    XCTAssertEqual(got.adb, expect)
    XCTAssertEqual(got.adb, 1000 - 180)
  }

  // upstream-test: src/psy.rs::budget_update_first_time_adb_includes_new_sel_scf
  func testBudgetUpdateFirstTimeAdbIncludesNewSelScf() {
    let prev = BitAllocBudget(bspl: 0, bsel: 0, bscf: 0, firstTime: false, adb: 0)
    let oh = overheadFixture()
    let got = bitAllocationBudgetUpdate(prev, 30, true, 2, 18, oh)
    XCTAssertEqual(got.adb, 1000 - 146)
  }

  // upstream-test: src/psy.rs::budget_update_adb_saturates_at_zero_on_overcommit
  func testBudgetUpdateAdbSaturatesAtZeroOnOvercommit() {
    let prev = BitAllocBudget(bspl: 900, bsel: 8, bscf: 36, firstTime: false, adb: 0)
    let got = bitAllocationBudgetUpdate(prev, 200, false, 0, 0, overheadFixture())
    XCTAssertEqual(got.adb, 0)
  }

  // upstream-test: src/psy.rs::budget_update_zero_extra_bits_is_idempotent_on_accumulators
  func testBudgetUpdateZeroExtraBitsIsIdempotentOnAccumulators() {
    let prev = BitAllocBudget(bspl: 120, bsel: 8, bscf: 36, firstTime: false, adb: 0)
    let got = bitAllocationBudgetUpdate(prev, 0, false, 5, 5, overheadFixture())
    XCTAssertTrue((got.bspl, got.bsel, got.bscf) == (120, 8, 36))
  }

  // upstream-test: src/psy.rs::budget_update_is_deterministic
  func testBudgetUpdateIsDeterministic() {
    let prev = BitAllocBudget(bspl: 10, bsel: 2, bscf: 6, firstTime: false, adb: 0)
    let oh = overheadFixture()
    XCTAssertEqual(
      bitAllocationBudgetUpdate(prev, 7, true, 2, 12, oh),
      bitAllocationBudgetUpdate(prev, 7, true, 2, 12, oh))
  }

  // upstream-test: src/psy.rs::budget_update_threads_across_iterations
  func testBudgetUpdateThreadsAcrossIterations() {
    let oh = overheadFixture()
    var b = BitAllocBudget(bspl: 0, bsel: 0, bscf: 0, firstTime: false, adb: oh.cb)
    var prevAdb = oh.cb
    for _ in 0..<3 {
      b = bitAllocationBudgetUpdate(b, 50, true, 2, 18, oh)
      XCTAssertTrue(b.adb < prevAdb)
      prevAdb = b.adb
    }
    XCTAssertTrue((b.bspl, b.bsel, b.bscf) == (150, 6, 54))
  }

  // upstream-test: src/psy.rs::should_iterate_true_while_adb_covers_largest_increase
  func testShouldIterateTrueWhileAdbCoversLargestIncrease() {
    XCTAssertTrue(bitAllocationShouldIterate(100, 40))
    XCTAssertTrue(bitAllocationShouldIterate(40, 40))
  }

  // upstream-test: src/psy.rs::should_iterate_false_when_adb_below_largest_increase
  func testShouldIterateFalseWhenAdbBelowLargestIncrease() {
    XCTAssertTrue(!bitAllocationShouldIterate(39, 40))
    XCTAssertTrue(!bitAllocationShouldIterate(0, 1))
  }

  // upstream-test: src/psy.rs::should_iterate_zero_increase_always_continues
  func testShouldIterateZeroIncreaseAlwaysContinues() {
    XCTAssertTrue(bitAllocationShouldIterate(0, 0))
    XCTAssertTrue(bitAllocationShouldIterate(500, 0))
  }

  // upstream-test: src/psy.rs::budget_then_iterate_terminates_when_budget_exhausted
  func testBudgetThenIterateTerminatesWhenBudgetExhausted() {
    let oh = overheadFixture()
    let prev = BitAllocBudget(bspl: 800, bsel: 8, bscf: 36, firstTime: false, adb: 0)
    let got = bitAllocationBudgetUpdate(prev, 30, false, 0, 0, oh)
    XCTAssertEqual(got.adb, 30)
    XCTAssertTrue(!bitAllocationShouldIterate(got.adb, 50))
    XCTAssertTrue(bitAllocationShouldIterate(got.adb, 20))
  }
}

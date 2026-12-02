import XCTest

@testable import OxideAVMP3

final class CoderPartitionBudgetTests: XCTestCase {
  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_lengths_are_twelve_and_twenty
  func testCoderPartitionD5LtminLinearRowOrderByWidthLengthsAreTwelveAndTwenty() {
    let split = coderPartitionD5LtminLinearRowOrderByWidth({ _ in 0.0 })
    XCTAssertEqual(split.narrowBand.count, 12)
    XCTAssertEqual(split.wideBand.count, 20)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_zero_db_is_unit_energy
  func testCoderPartitionD5LtminLinearRowOrderByWidthZeroDBIsUnitEnergy() {
    let split = coderPartitionD5LtminLinearRowOrderByWidth({ _ in 0.0 })
    for v in split.narrowBand {
      XCTAssertTrue(abs((v - 1.0)) < 1.0e-12)
    }
    for v in split.wideBand {
      XCTAssertTrue(abs((v - 1.0)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_strictly_positive
  func testCoderPartitionD5LtminLinearRowOrderByWidthStrictlyPositive() {
    let cb = { (omega: Int) in -50.0 + Double(omega) * 0.1 }
    let split = coderPartitionD5LtminLinearRowOrderByWidth(cb)
    for v in split.narrowBand {
      XCTAssertTrue(v > 0.0)
      XCTAssertTrue(v.isFinite)
    }
    for v in split.wideBand {
      XCTAssertTrue(v > 0.0)
      XCTAssertTrue(v.isFinite)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_matches_step63_pow10_div10
  func testCoderPartitionD5LtminLinearRowOrderByWidthMatchesStep63Pow10Div10() {
    let cb = { (omega: Int) in Double(omega) * 0.5 - 2.0 }
    let lin = coderPartitionD5LtminLinearRowOrderByWidth(cb)
    let db = coderPartitionD5LtminDBRowOrderByWidth(cb)
    for (_, (l, d)) in zip(lin.narrowBand, db.narrowBand).enumerated() {
      let expect = Foundation.pow((10.0), d / 10.0)
      XCTAssertTrue(abs((l - expect)) < 1.0e-12)
    }
    for (_, (l, d)) in zip(lin.wideBand, db.wideBand).enumerated() {
      let expect = Foundation.pow((10.0), d / 10.0)
      XCTAssertTrue(abs((l - expect)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_ten_db_is_factor_ten
  func testCoderPartitionD5LtminLinearRowOrderByWidthTenDBIsFactorTen() {
    let split = coderPartitionD5LtminLinearRowOrderByWidth({ _ in 10.0 })
    for v in split.narrowBand {
      XCTAssertTrue(abs((v - 10.0)) < 1.0e-12)
    }
    for v in split.wideBand {
      XCTAssertTrue(abs((v - 10.0)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_minus_ten_db_is_one_tenth
  func testCoderPartitionD5LtminLinearRowOrderByWidthMinusTenDBIsOneTenth() {
    let split = coderPartitionD5LtminLinearRowOrderByWidth({ _ in -10.0 })
    for v in split.narrowBand {
      XCTAssertTrue(abs((v - 0.1)) < 1.0e-12)
    }
    for v in split.wideBand {
      XCTAssertTrue(abs((v - 0.1)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_monotone_in_db_per_cell
  func testCoderPartitionD5LtminLinearRowOrderByWidthMonotoneInDBPerCell() {
    let cbHi = { (omega: Int) in Double(omega) * 0.25 + 3.0 }
    let cbLo = { (omega: Int) in Double(omega) * 0.25 + 2.0 }
    let hi = coderPartitionD5LtminLinearRowOrderByWidth(cbHi)
    let lo = coderPartitionD5LtminLinearRowOrderByWidth(cbLo)
    let ratio = Foundation.pow((10.0), -1.0 / 10.0)
    for (_, (h, l)) in zip(hi.narrowBand, lo.narrowBand).enumerated() {
      XCTAssertTrue(l < h)
      let r = l / h
      XCTAssertTrue(abs((r - ratio)) < 1.0e-12)
    }
    for (_, (h, l)) in zip(hi.wideBand, lo.wideBand).enumerated() {
      XCTAssertTrue(l < h)
      let r = l / h
      XCTAssertTrue(abs((r - ratio)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_is_idempotent_for_pure_callback
  func testCoderPartitionD5LtminLinearRowOrderByWidthIsIdempotentForPureCallback() {
    let cb = { (omega: Int) in sin(Double(omega)) * 6.0 + 0.5 }
    let a = coderPartitionD5LtminLinearRowOrderByWidth(cb)
    let b = coderPartitionD5LtminLinearRowOrderByWidth(cb)
    for i in 0..<12 {
      XCTAssertTrue(abs((a.narrowBand[i] - b.narrowBand[i])) < 1.0e-12)
    }
    for j in 0..<20 {
      XCTAssertTrue(abs((a.wideBand[j] - b.wideBand[j])) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_dip_in_narrow_only_affects_narrow
  func testCoderPartitionD5LtminLinearRowOrderByWidthDipInNarrowOnlyAffectsNarrow() {
    let baseline = coderPartitionD5LtminLinearRowOrderByWidth({ _ in 0.0 })
    let cb = { (omega: Int) in
      if omega == 50 {
        -20.0
      } else {
        0.0
      }
    }
    let split = coderPartitionD5LtminLinearRowOrderByWidth(cb)
    for j in 0..<20 {
      XCTAssertTrue(abs((split.wideBand[j] - baseline.wideBand[j])) < 1.0e-12)
    }
    var narrowDipped = 0
    for i in 0..<12 {
      if abs((split.narrowBand[i] - baseline.narrowBand[i])) > 1.0e-12 {
        narrowDipped += 1
        XCTAssertTrue(split.narrowBand[i] < baseline.narrowBand[i])
      }
    }
    XCTAssertEqual(narrowDipped, 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_dip_in_wide_only_affects_wide
  func testCoderPartitionD5LtminLinearRowOrderByWidthDipInWideOnlyAffectsWide() {
    let baseline = coderPartitionD5LtminLinearRowOrderByWidth({ _ in 0.0 })
    let cb = { (omega: Int) in
      if omega == 300 {
        -20.0
      } else {
        0.0
      }
    }
    let split = coderPartitionD5LtminLinearRowOrderByWidth(cb)
    for i in 0..<12 {
      XCTAssertTrue(abs((split.narrowBand[i] - baseline.narrowBand[i])) < 1.0e-12)
    }
    var wideDipped = 0
    for j in 0..<20 {
      if abs((split.wideBand[j] - baseline.wideBand[j])) > 1.0e-12 {
        wideDipped += 1
        XCTAssertTrue(split.wideBand[j] < baseline.wideBand[j])
      }
    }
    XCTAssertEqual(wideDipped, 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_linear_row_order_by_width_split_yields_a_partition_of_step59
  func testCoderPartitionD5LtminLinearRowOrderByWidthSplitYieldsAPartitionOfStep59() {
    let cb = { (omega: Int) in Double(omega) * 0.03 - 1.5 }
    let split = coderPartitionD5LtminLinearRowOrderByWidth(cb)
    let rowOrder = coderPartitionD5LtgMinRowOrder(cb)
    for (i, rowDB) in rowOrder.enumerated().prefix(12) {
      let recoveredDB = 10.0 * log10(split.narrowBand[i])
      XCTAssertTrue(abs((recoveredDB - rowDB)) < 1.0e-9)
    }
    for (j, rowDB) in rowOrder.enumerated().dropFirst(12) {
      let idx = j - 12
      let recoveredDB = 10.0 * log10(split.wideBand[idx])
      XCTAssertTrue(abs((recoveredDB - rowDB)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_lengths_are_twelve_and_twenty
  func testCoderPartitionD5LtminLog2RowOrderByWidthLengthsAreTwelveAndTwenty() {
    let split = coderPartitionD5LtminLog2RowOrderByWidth({ _ in 0.0 })
    XCTAssertEqual(split.narrowBand.count, 12)
    XCTAssertEqual(split.wideBand.count, 20)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_zero_db_is_zero_log2
  func testCoderPartitionD5LtminLog2RowOrderByWidthZeroDBIsZeroLog2() {
    let split = coderPartitionD5LtminLog2RowOrderByWidth({ _ in 0.0 })
    for v in split.narrowBand {
      XCTAssertTrue(abs(v) < 1.0e-12)
    }
    for v in split.wideBand {
      XCTAssertTrue(abs(v) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_finite_for_finite_callback
  func testCoderPartitionD5LtminLog2RowOrderByWidthFiniteForFiniteCallback() {
    let cb = { (omega: Int) in -25.0 + Double(omega) * 0.07 }
    let split = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    for v in split.narrowBand {
      XCTAssertTrue(v.isFinite)
    }
    for v in split.wideBand {
      XCTAssertTrue(v.isFinite)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_matches_step64_log2
  func testCoderPartitionD5LtminLog2RowOrderByWidthMatchesStep64Log2() {
    let cb = { (omega: Int) in Double(omega) * 0.3 - 1.5 }
    let log2 = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    let lin = coderPartitionD5LtminLinearRowOrderByWidth(cb)
    for (_, (l2, li)) in zip(log2.narrowBand, lin.narrowBand).enumerated() {
      let expect = Foundation.log2(li)
      XCTAssertTrue(abs((l2 - expect)) < 1.0e-12)
    }
    for (_, (l2, li)) in zip(log2.wideBand, lin.wideBand).enumerated() {
      let expect = Foundation.log2(li)
      XCTAssertTrue(abs((l2 - expect)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_three_db_is_pin
  func testCoderPartitionD5LtminLog2RowOrderByWidthThreeDBIsPin() {
    let split = coderPartitionD5LtminLog2RowOrderByWidth({ _ in 3.0 })
    let expect = 3.0 / 10.0 / log10(2.0)
    for v in split.narrowBand {
      XCTAssertTrue(abs((v - expect)) < 1.0e-12)
    }
    for v in split.wideBand {
      XCTAssertTrue(abs((v - expect)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_minus_three_db_is_sign_flipped
  func testCoderPartitionD5LtminLog2RowOrderByWidthMinusThreeDBIsSignFlipped() {
    let hi = coderPartitionD5LtminLog2RowOrderByWidth({ _ in 3.0 })
    let lo = coderPartitionD5LtminLog2RowOrderByWidth({ _ in -3.0 })
    for (_, (h, l)) in zip(hi.narrowBand, lo.narrowBand).enumerated() {
      XCTAssertTrue(abs((h + l)) < 1.0e-12)
    }
    for (_, (h, l)) in zip(hi.wideBand, lo.wideBand).enumerated() {
      XCTAssertTrue(abs((h + l)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_is_proportional_to_step63_db
  func testCoderPartitionD5LtminLog2RowOrderByWidthIsProportionalToStep63DB() {
    let cb = { (omega: Int) in Double(omega) * 0.42 + 1.7 }
    let log2 = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    let db = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let k = Foundation.log2(10.0) / 10.0
    for (_, (l2, d)) in zip(log2.narrowBand, db.narrowBand).enumerated() {
      let expect = d * k
      XCTAssertTrue(abs((l2 - expect)) < 1.0e-12)
    }
    for (_, (l2, d)) in zip(log2.wideBand, db.wideBand).enumerated() {
      let expect = d * k
      XCTAssertTrue(abs((l2 - expect)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_monotone_in_db_per_cell
  func testCoderPartitionD5LtminLog2RowOrderByWidthMonotoneInDBPerCell() {
    let cbHi = { (omega: Int) in Double(omega) * 0.5 + 3.0 }
    let cbLo = { (omega: Int) in Double(omega) * 0.5 + 2.0 }
    let hi = coderPartitionD5LtminLog2RowOrderByWidth(cbHi)
    let lo = coderPartitionD5LtminLog2RowOrderByWidth(cbLo)
    let shift = -Foundation.log2(10.0) / 10.0
    for (_, (h, l)) in zip(hi.narrowBand, lo.narrowBand).enumerated() {
      XCTAssertTrue(l < h)
      let diff = l - h
      XCTAssertTrue(abs((diff - shift)) < 1.0e-12)
    }
    for (_, (h, l)) in zip(hi.wideBand, lo.wideBand).enumerated() {
      XCTAssertTrue(l < h)
      let diff = l - h
      XCTAssertTrue(abs((diff - shift)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_is_idempotent_for_pure_callback
  func testCoderPartitionD5LtminLog2RowOrderByWidthIsIdempotentForPureCallback() {
    let cb = { (omega: Int) in cos(Double(omega)) * 5.0 - 0.25 }
    let a = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    let b = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    for i in 0..<12 {
      XCTAssertTrue(abs((a.narrowBand[i] - b.narrowBand[i])) < 1.0e-12)
    }
    for j in 0..<20 {
      XCTAssertTrue(abs((a.wideBand[j] - b.wideBand[j])) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_dip_in_narrow_only_affects_narrow
  func testCoderPartitionD5LtminLog2RowOrderByWidthDipInNarrowOnlyAffectsNarrow() {
    let baseline = coderPartitionD5LtminLog2RowOrderByWidth({ _ in 0.0 })
    let cb = { (omega: Int) in
      if omega == 50 {
        -20.0
      } else {
        0.0
      }
    }
    let split = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    for j in 0..<20 {
      XCTAssertTrue(abs((split.wideBand[j] - baseline.wideBand[j])) < 1.0e-12)
    }
    var narrowDipped = 0
    for i in 0..<12 {
      if abs((split.narrowBand[i] - baseline.narrowBand[i])) > 1.0e-12 {
        narrowDipped += 1
        XCTAssertTrue(split.narrowBand[i] < baseline.narrowBand[i])
      }
    }
    XCTAssertEqual(narrowDipped, 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_dip_in_wide_only_affects_wide
  func testCoderPartitionD5LtminLog2RowOrderByWidthDipInWideOnlyAffectsWide() {
    let baseline = coderPartitionD5LtminLog2RowOrderByWidth({ _ in 0.0 })
    let cb = { (omega: Int) in
      if omega == 300 {
        -20.0
      } else {
        0.0
      }
    }
    let split = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    for i in 0..<12 {
      XCTAssertTrue(abs((split.narrowBand[i] - baseline.narrowBand[i])) < 1.0e-12)
    }
    var wideDipped = 0
    for j in 0..<20 {
      if abs((split.wideBand[j] - baseline.wideBand[j])) > 1.0e-12 {
        wideDipped += 1
        XCTAssertTrue(split.wideBand[j] < baseline.wideBand[j])
      }
    }
    XCTAssertEqual(wideDipped, 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_row_order_by_width_split_yields_a_partition_of_step59
  func testCoderPartitionD5LtminLog2RowOrderByWidthSplitYieldsAPartitionOfStep59() {
    let cb = { (omega: Int) in Double(omega) * 0.04 - 1.0 }
    let split = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    let rowOrder = coderPartitionD5LtgMinRowOrder(cb)
    let k = 10.0 * log10(2.0)
    for (i, rowDB) in rowOrder.enumerated().prefix(12) {
      let recoveredDB = split.narrowBand[i] * k
      XCTAssertTrue(abs((recoveredDB - rowDB)) < 1.0e-9)
    }
    for (j, rowDB) in rowOrder.enumerated().dropFirst(12) {
      let idx = j - 12
      let recoveredDB = split.wideBand[idx] * k
      XCTAssertTrue(abs((recoveredDB - rowDB)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_zero_db_is_zero
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalZeroDBIsZero() {
    let total = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ _ in 0.0 })
    XCTAssertTrue(abs(total) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_finite_for_finite_callback
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalFiniteForFiniteCallback() {
    let cb = { (omega: Int) in -30.0 + Double(omega) * 0.05 }
    let total = coderPartitionD5LtminLog2WideBandBitBudgetTotal(cb)
    XCTAssertTrue(total.isFinite)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_matches_wide_band_sum
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalMatchesWideBandSum() {
    let cb = { (omega: Int) in Double(omega) * 0.25 - 4.5 }
    let total = coderPartitionD5LtminLog2WideBandBitBudgetTotal(cb)
    let split = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    let expect: Double = split.wideBand.reduce(0, +)
    XCTAssertTrue(abs((total - expect)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_ignores_narrow_band_contributions
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalIgnoresNarrowBandContributions() {
    let baseline = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ _ in 0.0 })
    let perturbNarrow = { (omega: Int) in
      if omega == 50 || omega == 30 || omega == 100 {
        -25.0
      } else {
        0.0
      }
    }
    let perturbed = coderPartitionD5LtminLog2WideBandBitBudgetTotal(perturbNarrow)
    XCTAssertTrue(abs((perturbed - baseline)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_three_db_is_pin
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalThreeDBIsPin() {
    let total = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ _ in 3.0 })
    let perCell = 3.0 / 10.0 / log10(2.0)
    let expect = 20.0 * perCell
    XCTAssertTrue(abs((total - expect)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_minus_three_db_is_sign_flipped
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalMinusThreeDBIsSignFlipped() {
    let hi = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ _ in 3.0 })
    let lo = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ _ in -3.0 })
    XCTAssertTrue(abs((hi + lo)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_uniform_db_scales_linearly
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalUniformDBScalesLinearly() {
    let one = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ _ in 5.0 })
    let two = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ _ in 10.0 })
    XCTAssertTrue(abs((two - 2.0 * one)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_is_idempotent_for_pure_callback
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalIsIdempotentForPureCallback() {
    let cb = { (omega: Int) in sin(Double(omega)) * 4.0 + 0.7 }
    let a = coderPartitionD5LtminLog2WideBandBitBudgetTotal(cb)
    let b = coderPartitionD5LtminLog2WideBandBitBudgetTotal(cb)
    XCTAssertTrue(abs((a - b)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_matches_weighted_full_sum_over_row_order
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalMatchesWeightedFullSumOverRowOrder() {
    let cb = { (omega: Int) in Double(omega) * 0.10 + 0.5 }
    let total = coderPartitionD5LtminLog2WideBandBitBudgetTotal(cb)
    let widths = coderPartitionD5WidthRowOrder()
    let rowOrderDB = coderPartitionD5LtgMinRowOrder(cb)
    let k = Foundation.log2(10.0) / 10.0
    var weighted = 0.0
    for (i, db) in rowOrderDB.enumerated() {
      weighted += Double(widths[i]) * (db * k)
    }
    XCTAssertTrue(abs((total - weighted)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_dip_in_wide_only_lowers_total
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalDipInWideOnlyLowersTotal() {
    let baseline = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ _ in 0.0 })
    let dipped = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ (omega: Int) in
      if omega == 300 {
        -20.0
      } else {
        0.0
      }
    })
    XCTAssertTrue(dipped < baseline)
    let expectedDrop = 2.0 * Foundation.log2(10.0)
    let actualDrop = baseline - dipped
    XCTAssertTrue(abs((actualDrop - expectedDrop)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_wide_band_bit_budget_total_proportional_to_step63_wide_sum
  func testCoderPartitionD5LtminLog2WideBandBitBudgetTotalProportionalToStep63WideSum() {
    let cb = { (omega: Int) in Double(omega) * 0.13 - 1.1 }
    let total = coderPartitionD5LtminLog2WideBandBitBudgetTotal(cb)
    let dbSplit = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let dbWideSum: Double = dbSplit.wideBand.reduce(0, +)
    let k = Foundation.log2(10.0) / 10.0
    let expect = dbWideSum * k
    XCTAssertTrue(abs((total - expect)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_zero_db_is_zero
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalZeroDBIsZero() {
    let total = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ _ in 0.0 })
    XCTAssertTrue(abs(total) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_finite_for_finite_callback
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalFiniteForFiniteCallback() {
    let cb = { (omega: Int) in -30.0 + Double(omega) * 0.05 }
    let total = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(cb)
    XCTAssertTrue(total.isFinite)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_matches_narrow_band_sum
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalMatchesNarrowBandSum() {
    let cb = { (omega: Int) in Double(omega) * 0.25 - 4.5 }
    let total = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(cb)
    let split = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    let expect: Double = split.narrowBand.reduce(0, +)
    XCTAssertTrue(abs((total - expect)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_ignores_wide_band_contributions
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalIgnoresWideBandContributions() {
    let baseline = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ _ in 0.0 })
    let perturbWide = { (omega: Int) in
      if omega == 300 || omega == 450 || omega == 500 {
        -25.0
      } else {
        0.0
      }
    }
    let perturbed = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(perturbWide)
    XCTAssertTrue(abs((perturbed - baseline)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_three_db_is_pin
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalThreeDBIsPin() {
    let total = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ _ in 3.0 })
    let perCell = 3.0 / 10.0 / log10(2.0)
    let expect = 12.0 * perCell
    XCTAssertTrue(abs((total - expect)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_minus_three_db_is_sign_flipped
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalMinusThreeDBIsSignFlipped() {
    let hi = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ _ in 3.0 })
    let lo = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ _ in -3.0 })
    XCTAssertTrue(abs((hi + lo)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_uniform_db_scales_linearly
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalUniformDBScalesLinearly() {
    let one = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ _ in 5.0 })
    let two = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ _ in 10.0 })
    XCTAssertTrue(abs((two - 2.0 * one)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_is_idempotent_for_pure_callback
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalIsIdempotentForPureCallback() {
    let cb = { (omega: Int) in sin(Double(omega)) * 4.0 + 0.7 }
    let a = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(cb)
    let b = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(cb)
    XCTAssertTrue(abs((a - b)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_matches_complementary_full_sum_over_row_order
  func
    testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalMatchesComplementaryFullSumOverRowOrder()
  {
    let cb = { (omega: Int) in Double(omega) * 0.10 + 0.5 }
    let total = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(cb)
    let widths = coderPartitionD5WidthRowOrder()
    let rowOrderDB = coderPartitionD5LtgMinRowOrder(cb)
    let k = Foundation.log2(10.0) / 10.0
    var weighted = 0.0
    for (i, db) in rowOrderDB.enumerated() {
      let comp = 1.0 - Double(widths[i])
      weighted += comp * (db * k)
    }
    XCTAssertTrue(abs((total - weighted)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_dip_in_narrow_only_lowers_total
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalDipInNarrowOnlyLowersTotal() {
    let baseline = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ _ in 0.0 })
    let dipped = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ (omega: Int) in
      if omega == 50 {
        -20.0
      } else {
        0.0
      }
    })
    XCTAssertTrue(dipped < baseline)
    let expectedDrop = 2.0 * Foundation.log2(10.0)
    let actualDrop = baseline - dipped
    XCTAssertTrue(abs((actualDrop - expectedDrop)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_bit_budget_total_proportional_to_step63_narrow_sum
  func testCoderPartitionD5LtminLog2NarrowBandBitBudgetTotalProportionalToStep63NarrowSum() {
    let cb = { (omega: Int) in Double(omega) * 0.13 - 1.1 }
    let total = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(cb)
    let dbSplit = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let dbNarrowSum: Double = dbSplit.narrowBand.reduce(0, +)
    let k = Foundation.log2(10.0) / 10.0
    let expect = dbNarrowSum * k
    XCTAssertTrue(abs((total - expect)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_narrow_band_plus_wide_band_recovers_full_row_order_sum
  func testCoderPartitionD5LtminLog2NarrowBandPlusWideBandRecoversFullRowOrderSum() {
    let cb = { (omega: Int) in Double(omega) * 0.07 - 2.3 }
    let narrow = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(cb)
    let wide = coderPartitionD5LtminLog2WideBandBitBudgetTotal(cb)
    let split = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    let full: Double = split.narrowBand.reduce(0, +) + split.wideBand.reduce(0, +)
    XCTAssertTrue(abs((narrow + wide - full)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_paired_totals_zero_db_is_zero_pair
  func testCoderPartitionD5LtminLog2PairedTotalsZeroDBIsZeroPair() {
    let (narrow, wide) = coderPartitionD5LtminLog2PairedBitBudgetTotals({ _ in 0.0 })
    XCTAssertEqual(narrow, 0.0)
    XCTAssertEqual(wide, 0.0)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_paired_totals_match_standalone_steps_67_and_66
  func testCoderPartitionD5LtminLog2PairedTotalsMatchStandaloneSteps67And66() {
    let cb = { (omega: Int) in Double(omega) * 0.13 - 5.5 }
    let (narrow, wide) = coderPartitionD5LtminLog2PairedBitBudgetTotals(cb)
    let narrowStd = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(cb)
    let wideStd = coderPartitionD5LtminLog2WideBandBitBudgetTotal(cb)
    XCTAssertEqual(narrow, narrowStd)
    XCTAssertEqual(wide, wideStd)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_paired_totals_invoke_callback_exactly_once_over_range
  func testCoderPartitionD5LtminLog2PairedTotalsInvokeCallbackExactlyOnceOverRange() {
    var fusedCalls = 0
    _ = coderPartitionD5LtminLog2PairedBitBudgetTotals({ (omega: Int) in
      fusedCalls = fusedCalls + 1
      return Double(omega) * 0.01
    })
    var splitCalls = 0
    _ = coderPartitionD5LtminLog2RowOrderByWidth({ (omega: Int) in
      splitCalls = splitCalls + 1
      return Double(omega) * 0.01
    })
    var narrowCalls = 0
    _ = coderPartitionD5LtminLog2NarrowBandBitBudgetTotal({ (omega: Int) in
      narrowCalls = narrowCalls + 1
      return Double(omega) * 0.01
    })
    var wideCalls = 0
    _ = coderPartitionD5LtminLog2WideBandBitBudgetTotal({ (omega: Int) in
      wideCalls = wideCalls + 1
      return Double(omega) * 0.01
    })
    let standaloneTotal = narrowCalls + wideCalls
    XCTAssertEqual(fusedCalls, splitCalls)
    XCTAssertEqual(standaloneTotal, 2 * fusedCalls)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_paired_totals_sum_recovers_full_row_order
  func testCoderPartitionD5LtminLog2PairedTotalsSumRecoversFullRowOrder() {
    let cb = { (omega: Int) in Double(omega) * 0.07 - 2.3 }
    let (narrow, wide) = coderPartitionD5LtminLog2PairedBitBudgetTotals(cb)
    let split = coderPartitionD5LtminLog2RowOrderByWidth(cb)
    let full: Double = split.narrowBand.reduce(0, +) + split.wideBand.reduce(0, +)
    XCTAssertTrue(abs((narrow + wide - full)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_paired_totals_blocks_are_independent
  func testCoderPartitionD5LtminLog2PairedTotalsBlocksAreIndependent() {
    let baseline = coderPartitionD5LtminLog2PairedBitBudgetTotals({ _ in 0.0 })
    let widePerturbed = coderPartitionD5LtminLog2PairedBitBudgetTotals({ (omega: Int) in
      if omega == 400 {
        -4.0
      } else {
        0.0
      }
    })
    XCTAssertEqual(widePerturbed.0, baseline.0)
    XCTAssertTrue(widePerturbed.1 != baseline.1)
    let narrowPerturbed = coderPartitionD5LtminLog2PairedBitBudgetTotals({ (omega: Int) in
      if omega == 100 {
        -4.0
      } else {
        0.0
      }
    })
    XCTAssertTrue(narrowPerturbed.0 != baseline.0)
    XCTAssertEqual(narrowPerturbed.1, baseline.1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_log2_paired_totals_is_idempotent_for_pure_callback
  func testCoderPartitionD5LtminLog2PairedTotalsIsIdempotentForPureCallback() {
    let cb = { (omega: Int) in sin((Double(omega) * 0.001)) }
    let a = coderPartitionD5LtminLog2PairedBitBudgetTotals(cb)
    let b = coderPartitionD5LtminLog2PairedBitBudgetTotals(cb)
    XCTAssertTrue(a == b)
  }
}

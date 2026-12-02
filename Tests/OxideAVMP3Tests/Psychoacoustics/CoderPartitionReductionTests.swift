import XCTest

@testable import OxideAVMP3

final class CoderPartitionReductionTests: XCTestCase {
  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_returns_none_for_partition_zero
  func testCoderPartitionD5LtgMinReturnsNoneForPartitionZero() {
    let v = coderPartitionD5LtgMin(0, { _ in 0.0 })
    XCTAssertTrue((v == nil))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_returns_none_for_partition_thirty_three
  func testCoderPartitionD5LtgMinReturnsNoneForPartitionThirtyThree() {
    let v = coderPartitionD5LtgMin(33, { _ in 0.0 })
    XCTAssertTrue((v == nil))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_returns_none_for_far_out_of_range_indices
  func testCoderPartitionD5LtgMinReturnsNoneForFarOutOfRangeIndices() {
    for n in [100, 1_000, Int(UInt16.max)] {
      let v = coderPartitionD5LtgMin(n, { _ in 0.0 })
      XCTAssertTrue((v == nil))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_constant_ltg_returns_that_constant
  func testCoderPartitionD5LtgMinConstantLtgReturnsThatConstant() {
    let C = -3.5
    for span in coderPartitionD5Spans() {
      let v = coderPartitionD5LtgMin(span.index, { _ in C })!
      XCTAssertTrue(abs((v - C)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_identity_ltg_returns_omega_low
  func testCoderPartitionD5LtgMinIdentityLtgReturnsOmegaLow() {
    for span in coderPartitionD5Spans() {
      let v = coderPartitionD5LtgMin(span.index, Double.init)!
      let expected = Double(span.omegaLow)
      XCTAssertTrue(abs((v - expected)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_negative_identity_returns_omega_high
  func testCoderPartitionD5LtgMinNegativeIdentityReturnsOmegaHigh() {
    for span in coderPartitionD5Spans() {
      let v = coderPartitionD5LtgMin(span.index, { omega in -Double(omega) })!
      let expected = -Double(span.omegaHigh)
      XCTAssertTrue(abs((v - expected)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_single_dip_pulls_partition_minimum
  func testCoderPartitionD5LtgMinSingleDipPullsPartitionMinimum() {
    let DIP_DB = -100.0
    for span in coderPartitionD5Spans() {
      let middle = (span.omegaLow + span.omegaHigh) / 2
      let v = coderPartitionD5LtgMin(
        span.index,
        { omega in
          if omega == middle {
            DIP_DB
          } else {
            0.0
          }
        })!
      XCTAssertTrue(abs((v - DIP_DB)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_matches_explicit_per_line_fold
  func testCoderPartitionD5LtgMinMatchesExplicitPerLineFold() {
    let ltg = { (omega: Int) in Double(omega) * 0.7 - 13.0 }
    for span in coderPartitionD5Spans() {
      let viaAccessor = coderPartitionD5LtgMin(span.index, ltg)!
      let viaExplicit = coderPartitionD5OmegaIter(span.index)!.map(ltg).reduce(Double.infinity, min)
      XCTAssertTrue(abs((viaAccessor - viaExplicit)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_shared_boundary_pulls_both_neighbours
  func testCoderPartitionD5LtgMinSharedBoundaryPullsBothNeighbours() {
    let DIP_DB = -50.0
    for spanN in coderPartitionD5Spans().filter({ s in s.index < 32 }) {
      let shared = spanN.omegaHigh
      let f = { (omega: Int) in
        if omega == shared {
          DIP_DB
        } else {
          0.0
        }
      }
      let ltminN = coderPartitionD5LtgMin(spanN.index, f)!
      let ltminNPlus1 = coderPartitionD5LtgMin(spanN.index + 1, f)!
      XCTAssertTrue(abs((ltminN - DIP_DB)) < 1.0e-12)
      XCTAssertTrue(abs((ltminNPlus1 - DIP_DB)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_composes_with_step_seven_global_threshold
  func testCoderPartitionD5LtgMinComposesWithStepSevenGlobalThreshold() {
    let masker = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 60.0)
    let maskers = [masker]
    let zOf = { (omega: Int) in Double(omega) * 0.05 }
    let ltg = { (omega: Int) in
      let zI = zOf(omega)
      return globalMaskingThresholdDB(maskers, zI, -5.0)
    }
    for span in coderPartitionD5Spans() {
      let viaStep58 = coderPartitionD5LtgMin(span.index, ltg)!
      let viaExplicit = coderPartitionD5OmegaIter(span.index)!.map(ltg).reduce(Double.infinity, min)
      XCTAssertTrue(abs((viaStep58 - viaExplicit)) < 1.0e-9)
      XCTAssertTrue(viaStep58.isFinite)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_constant_callback_fills_every_cell
  func testCoderPartitionD5LtgMinRowOrderConstantCallbackFillsEveryCell() {
    let C = -12.5
    let v = coderPartitionD5LtgMinRowOrder({ _ in C })
    XCTAssertEqual(v.count, 32)
    for x in v {
      XCTAssertTrue(abs((x - C)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_index_zero_holds_partition_one
  func testCoderPartitionD5LtgMinRowOrderIndexZeroHoldsPartitionOne() {
    let v = coderPartitionD5LtgMinRowOrder(Double.init)
    for (i, got) in v.enumerated() {
      let n = Int((i + 1))
      let expected = coderPartitionD5LtgMin(n, Double.init)!
      XCTAssertTrue(abs((got - expected)) < 1.0e-9)
    }
    let (lo1, _) = coderPartitionD5LineRange(1)!
    XCTAssertTrue(abs((v[0] - Double(lo1))) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_matches_per_partition_for_arbitrary_callback
  func testCoderPartitionD5LtgMinRowOrderMatchesPerPartitionForArbitraryCallback() {
    let ltg = { (omega: Int) in Double(omega) * 0.7 - 13.0 }
    let v = coderPartitionD5LtgMinRowOrder(ltg)
    for n in 1...32 {
      let expected = coderPartitionD5LtgMin(n, ltg)!
      let got = v[Int((n - 1))]
      XCTAssertTrue(abs((got - expected)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_returns_exactly_thirty_two_elements
  func testCoderPartitionD5LtgMinRowOrderReturnsExactlyThirtyTwoElements() {
    let v = coderPartitionD5LtgMinRowOrder({ _ in 0.0 })
    XCTAssertEqual(v.count, 32)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_all_cells_finite_for_finite_callback
  func testCoderPartitionD5LtgMinRowOrderAllCellsFiniteForFiniteCallback() {
    let v = coderPartitionD5LtgMinRowOrder({ omega in -Double(omega) })
    for x in v {
      XCTAssertTrue(x.isFinite)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_single_dip_only_affects_target_partition
  func testCoderPartitionD5LtgMinRowOrderSingleDipOnlyAffectsTargetPartition() {
    let BASELINE = 5.0
    let DIP = -100.0
    let target: Int = 5
    let (lo, hi) = coderPartitionD5LineRange(target)!
    let middle = lo + (hi - lo) / 2
    XCTAssertTrue(middle > lo && middle < hi)
    let v = coderPartitionD5LtgMinRowOrder({ omega in
      if omega == middle {
        DIP
      } else {
        BASELINE
      }
    })
    for (i, got) in v.enumerated() {
      let n = Int((i + 1))
      let expected =
        if n == target {
          DIP
        } else {
          BASELINE
        }
      XCTAssertTrue(abs((got - expected)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_shared_boundary_dip_pulls_both_neighbours
  func testCoderPartitionD5LtgMinRowOrderSharedBoundaryDipPullsBothNeighbours() {
    let BASELINE = 10.0
    let DIP = -50.0
    let target: Int = 5
    let (_, hiN) = coderPartitionD5LineRange(target)!
    let (loN1, _) = coderPartitionD5LineRange(target + 1)!
    XCTAssertEqual(hiN, loN1)
    let v = coderPartitionD5LtgMinRowOrder({ omega in
      if omega == hiN {
        DIP
      } else {
        BASELINE
      }
    })
    XCTAssertTrue(abs((v[Int((target - 1))] - DIP)) < 1.0e-9)
    XCTAssertTrue(abs((v[Int(target)] - DIP)) < 1.0e-9)
    for (i, got) in v.enumerated() {
      let n = Int((i + 1))
      if n == target || n == target + 1 {
        continue
      }
      XCTAssertTrue(abs((got - BASELINE)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_composes_with_step_seven_global_threshold
  func testCoderPartitionD5LtgMinRowOrderComposesWithStepSevenGlobalThreshold() {
    let masker = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 60.0)
    let maskers = [masker]
    let zOf = { (omega: Int) in Double(omega) * 0.05 }
    let ltg = { (omega: Int) in
      let zI = zOf(omega)
      return globalMaskingThresholdDB(maskers, zI, -5.0)
    }
    let v = coderPartitionD5LtgMinRowOrder(ltg)
    for n in 1...32 {
      let expected = coderPartitionD5OmegaIter(n)!.map(ltg).reduce(Double.infinity, min)
      let got = v[Int((n - 1))]
      XCTAssertTrue(abs((got - expected)) < 1.0e-9)
      XCTAssertTrue(got.isFinite)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_walks_partitions_in_ascending_order
  func testCoderPartitionD5LtgMinRowOrderWalksPartitionsInAscendingOrder() {
    let v = coderPartitionD5LtgMinRowOrder(Double.init)
    for w in neighboringPairs(v) {
      XCTAssertTrue(w[0] <= w[1])
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_endpoints_match_table_d5_edges
  func testCoderPartitionD5LtgMinRowOrderEndpointsMatchTableD5Edges() {
    let v = coderPartitionD5LtgMinRowOrder(Double.init)
    let (lo1, _) = coderPartitionD5LineRange(1)!
    let (lo32, _) = coderPartitionD5LineRange(32)!
    XCTAssertTrue(abs((v[0] - Double(lo1))) < 1.0e-9)
    XCTAssertTrue(abs((v[31] - Double(lo32))) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltg_min_row_order_negative_identity_returns_omega_high_per_row
  func testCoderPartitionD5LtgMinRowOrderNegativeIdentityReturnsOmegaHighPerRow() {
    let v = coderPartitionD5LtgMinRowOrder({ omega in -Double(omega) })
    for n in 1...32 {
      let (_, hi) = coderPartitionD5LineRange(n)!
      let got = v[Int((n - 1))]
      let expected = -Double(hi)
      XCTAssertTrue(abs((got - expected)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_returns_exactly_thirty_two_elements
  func testCoderPartitionD5WidthRowOrderReturnsExactlyThirtyTwoElements() {
    let v = coderPartitionD5WidthRowOrder()
    XCTAssertEqual(v.count, 32)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_lower_block_is_zero
  func testCoderPartitionD5WidthRowOrderLowerBlockIsZero() {
    let v = coderPartitionD5WidthRowOrder()
    for (_, w) in v.enumerated().prefix(12) {
      XCTAssertEqual(w, 0)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_upper_block_is_one
  func testCoderPartitionD5WidthRowOrderUpperBlockIsOne() {
    let v = coderPartitionD5WidthRowOrder()
    for (_, w) in v.enumerated().dropFirst(12) {
      XCTAssertEqual(w, 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_transition_is_a_single_step_at_index_twelve
  func testCoderPartitionD5WidthRowOrderTransitionIsASingleStepAtIndexTwelve() {
    let v = coderPartitionD5WidthRowOrder()
    XCTAssertEqual(v[11], 0)
    XCTAssertEqual(v[12], 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_every_cell_is_zero_or_one
  func testCoderPartitionD5WidthRowOrderEveryCellIsZeroOrOne() {
    let v = coderPartitionD5WidthRowOrder()
    for w in v {
      XCTAssertTrue(w == 0 || w == 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_matches_per_partition_lookup
  func testCoderPartitionD5WidthRowOrderMatchesPerPartitionLookup() {
    let v = coderPartitionD5WidthRowOrder()
    for n in 1...32 {
      let direct = coderPartitionD5Width(n)!
      let fromRow = v[Int((n - 1))]
      XCTAssertEqual(fromRow, direct)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_matches_full_table_literal
  func testCoderPartitionD5WidthRowOrderMatchesFullTableLiteral() {
    let v = coderPartitionD5WidthRowOrder()
    let expected: [Int] = [
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
      1,
    ]
    XCTAssertEqual(v, expected)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_endpoints_match_table_d5_edges
  func testCoderPartitionD5WidthRowOrderEndpointsMatchTableD5Edges() {
    let v = coderPartitionD5WidthRowOrder()
    XCTAssertEqual(v[0], 0)
    XCTAssertEqual(v[31], 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_sum_matches_upper_block_count
  func testCoderPartitionD5WidthRowOrderSumMatchesUpperBlockCount() {
    let v = coderPartitionD5WidthRowOrder()
    let total: Int = v.map({ w in Int(w) }).reduce(0, +)
    XCTAssertEqual(total, 20)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_is_idempotent_across_calls
  func testCoderPartitionD5WidthRowOrderIsIdempotentAcrossCalls() {
    let a = coderPartitionD5WidthRowOrder()
    let b = coderPartitionD5WidthRowOrder()
    XCTAssertEqual(a, b)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_is_non_decreasing
  func testCoderPartitionD5WidthRowOrderIsNonDecreasing() {
    let v = coderPartitionD5WidthRowOrder()
    for i in 1..<32 {
      XCTAssertTrue(v[i] >= v[i - 1])
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_row_order_walks_partitions_in_ascending_order
  func testCoderPartitionD5WidthRowOrderWalksPartitionsInAscendingOrder() {
    let v = coderPartitionD5WidthRowOrder()
    var manual = Array(repeating: 0, count: 32)
    for n in 1...32 {
      manual[Int((n - 1))] = coderPartitionD5Width(n)!
    }
    XCTAssertEqual(v, manual)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_returns_exactly_thirty_two_pairs
  func testCoderPartitionD5ReductionRowOrderReturnsExactlyThirtyTwoPairs() {
    let v = coderPartitionD5ReductionRowOrder({ _ in 0.0 })
    XCTAssertEqual(v.count, 32)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_constant_ltg_fills_ltmin_with_constant
  func testCoderPartitionD5ReductionRowOrderConstantLtgFillsLtminWithConstant() {
    let c = -7.25
    let v = coderPartitionD5ReductionRowOrder({ _ in c })
    for pair in v {
      XCTAssertTrue(abs((pair.ltminDB - c)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_ltmin_column_matches_step_59
  func testCoderPartitionD5ReductionRowOrderLtminColumnMatchesStep59() {
    let cb = { (omega: Int) in sin(Double(omega)) }
    let paired = coderPartitionD5ReductionRowOrder(cb)
    let step59 = coderPartitionD5LtgMinRowOrder(cb)
    for i in 0..<32 {
      XCTAssertTrue(abs((paired[i].ltminDB - step59[i])) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_width_column_matches_step_60
  func testCoderPartitionD5ReductionRowOrderWidthColumnMatchesStep60() {
    let widths = coderPartitionD5WidthRowOrder()
    let a = coderPartitionD5ReductionRowOrder({ _ in 0.0 })
    let b = coderPartitionD5ReductionRowOrder(Double.init)
    for i in 0..<32 {
      XCTAssertEqual(a[i].widthN, widths[i])
      XCTAssertEqual(b[i].widthN, widths[i])
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_width_invariant_across_callbacks
  func testCoderPartitionD5ReductionRowOrderWidthInvariantAcrossCallbacks() {
    let a = coderPartitionD5ReductionRowOrder({ _ in 0.0 })
    let b = coderPartitionD5ReductionRowOrder({ omega in Double(omega) * 3.0 - 1.0 })
    for i in 0..<32 {
      XCTAssertEqual(a[i].widthN, b[i].widthN)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_width_matches_full_table_literal
  func testCoderPartitionD5ReductionRowOrderWidthMatchesFullTableLiteral() {
    let v = coderPartitionD5ReductionRowOrder({ _ in 0.0 })
    let widths: [Int] = (0..<32).map({ i in v[i].widthN })
    let expected: [Int] = [
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
      1,
    ]
    XCTAssertEqual(widths, expected)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_identity_ltg_returns_omega_low_per_row
  func testCoderPartitionD5ReductionRowOrderIdentityLtgReturnsOmegaLowPerRow() {
    let v = coderPartitionD5ReductionRowOrder(Double.init)
    for n in 1...32 {
      let (lo, _) = coderPartitionD5LineRange(n)!
      let got = v[Int((n - 1))].ltminDB
      let expected = Double(lo)
      XCTAssertTrue(abs((got - expected)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_negative_identity_returns_omega_high_per_row
  func testCoderPartitionD5ReductionRowOrderNegativeIdentityReturnsOmegaHighPerRow() {
    let v = coderPartitionD5ReductionRowOrder({ omega in -Double(omega) })
    for n in 1...32 {
      let (_, hi) = coderPartitionD5LineRange(n)!
      let got = v[Int((n - 1))].ltminDB
      let expected = -Double(hi)
      XCTAssertTrue(abs((got - expected)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_transition_pair_at_index_twelve
  func testCoderPartitionD5ReductionRowOrderTransitionPairAtIndexTwelve() {
    let v = coderPartitionD5ReductionRowOrder({ _ in 0.0 })
    XCTAssertEqual(v[11].widthN, 0)
    XCTAssertEqual(v[12].widthN, 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_endpoints_match_table_d5_edges
  func testCoderPartitionD5ReductionRowOrderEndpointsMatchTableD5Edges() {
    let v = coderPartitionD5ReductionRowOrder({ _ in -3.5 })
    XCTAssertEqual(v[0].widthN, 0)
    XCTAssertEqual(v[31].widthN, 1)
    XCTAssertTrue(abs((v[0].ltminDB - -3.5)) < 1.0e-12)
    XCTAssertTrue(abs((v[31].ltminDB - -3.5)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_is_idempotent_for_pure_callback
  func testCoderPartitionD5ReductionRowOrderIsIdempotentForPureCallback() {
    let a = coderPartitionD5ReductionRowOrder({ omega in cos(Double(omega)) })
    let b = coderPartitionD5ReductionRowOrder({ omega in cos(Double(omega)) })
    for i in 0..<32 {
      XCTAssertTrue(abs((a[i].ltminDB - b[i].ltminDB)) < 1.0e-12)
      XCTAssertEqual(a[i].widthN, b[i].widthN)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_single_dip_only_affects_target_partition
  func testCoderPartitionD5ReductionRowOrderSingleDipOnlyAffectsTargetPartition() {
    let targetN: Int = 5
    let (lo, hi) = coderPartitionD5LineRange(targetN)!
    XCTAssertTrue(lo + 1 < hi)
    let dipLine = lo + 1
    let baseline = 0.0
    let dip = -100.0
    let v = coderPartitionD5ReductionRowOrder({ omega in
      if omega == dipLine {
        dip
      } else {
        baseline
      }
    })
    for n in 1...32 {
      let i = Int((n - 1))
      let expected =
        if n == targetN {
          dip
        } else {
          baseline
        }
      XCTAssertTrue(abs((v[i].ltminDB - expected)) < 1.0e-12)
    }
    let widthsDipped: [Int] = (0..<32).map({ i in v[i].widthN })
    let widthsStatic = coderPartitionD5WidthRowOrder()
    XCTAssertEqual(widthsDipped, widthsStatic)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_pairs_at_every_row_with_step_59_and_step_60
  func testCoderPartitionD5ReductionRowOrderPairsAtEveryRowWithStep59AndStep60() {
    let cb = { (omega: Int) in (Double(omega) - 256.0) * 0.5 }
    let paired = coderPartitionD5ReductionRowOrder(cb)
    let ltmin = coderPartitionD5LtgMinRowOrder(cb)
    let widths = coderPartitionD5WidthRowOrder()
    for i in 0..<32 {
      XCTAssertTrue(abs((paired[i].ltminDB - ltmin[i])) < 1.0e-12)
      XCTAssertEqual(paired[i].widthN, widths[i])
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_lengths_are_twelve_and_twenty
  func testCoderPartitionD5ReductionRowOrderByWidthLengthsAreTwelveAndTwenty() {
    let split = coderPartitionD5ReductionRowOrderByWidth({ _ in 0.0 })
    XCTAssertEqual(split.narrowBand.count, 12)
    XCTAssertEqual(split.wideBand.count, 20)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_narrow_carries_width_zero
  func testCoderPartitionD5ReductionRowOrderByWidthNarrowCarriesWidthZero() {
    let split = coderPartitionD5ReductionRowOrderByWidth({ _ in 0.0 })
    for pair in split.narrowBand {
      XCTAssertEqual(pair.widthN, 0)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_wide_carries_width_one
  func testCoderPartitionD5ReductionRowOrderByWidthWideCarriesWidthOne() {
    let split = coderPartitionD5ReductionRowOrderByWidth({ _ in 0.0 })
    for pair in split.wideBand {
      XCTAssertEqual(pair.widthN, 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_narrow_ltmin_matches_paired_prefix
  func testCoderPartitionD5ReductionRowOrderByWidthNarrowLtminMatchesPairedPrefix() {
    let cb = { (omega: Int) in sin(Double(omega)) }
    let split = coderPartitionD5ReductionRowOrderByWidth(cb)
    let paired = coderPartitionD5ReductionRowOrder(cb)
    for (i, p) in paired.enumerated().prefix(12) {
      XCTAssertTrue(abs((split.narrowBand[i].ltminDB - p.ltminDB)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_wide_ltmin_matches_paired_suffix
  func testCoderPartitionD5ReductionRowOrderByWidthWideLtminMatchesPairedSuffix() {
    let cb = { (omega: Int) in cos(Double(omega)) }
    let split = coderPartitionD5ReductionRowOrderByWidth(cb)
    let paired = coderPartitionD5ReductionRowOrder(cb)
    for j in 0..<20 {
      XCTAssertTrue(abs((split.wideBand[j].ltminDB - paired[j + 12].ltminDB)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_concatenates_to_paired_vector
  func testCoderPartitionD5ReductionRowOrderByWidthConcatenatesToPairedVector() {
    let cb = { (omega: Int) in (Double(omega) - 100.0) * 0.25 }
    let split = coderPartitionD5ReductionRowOrderByWidth(cb)
    let paired = coderPartitionD5ReductionRowOrder(cb)
    for (i, p) in paired.enumerated().prefix(12) {
      XCTAssertTrue(abs((split.narrowBand[i].ltminDB - p.ltminDB)) < 1.0e-12)
      XCTAssertEqual(split.narrowBand[i].widthN, p.widthN)
    }
    for (j, p) in paired.enumerated().dropFirst(12) {
      let k = j - 12
      XCTAssertTrue(abs((split.wideBand[k].ltminDB - p.ltminDB)) < 1.0e-12)
      XCTAssertEqual(split.wideBand[k].widthN, p.widthN)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_constant_callback_carries_constant
  func testCoderPartitionD5ReductionRowOrderByWidthConstantCallbackCarriesConstant() {
    let c = -11.5
    let split = coderPartitionD5ReductionRowOrderByWidth({ _ in c })
    for pair in split.narrowBand {
      XCTAssertTrue(abs((pair.ltminDB - c)) < 1.0e-12)
    }
    for pair in split.wideBand {
      XCTAssertTrue(abs((pair.ltminDB - c)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_endpoints_match_table_d5_edges
  func testCoderPartitionD5ReductionRowOrderByWidthEndpointsMatchTableD5Edges() {
    let split = coderPartitionD5ReductionRowOrderByWidth({ _ in -2.0 })
    XCTAssertEqual(split.narrowBand[0].widthN, 0)
    XCTAssertEqual(split.narrowBand[11].widthN, 0)
    XCTAssertEqual(split.wideBand[0].widthN, 1)
    XCTAssertEqual(split.wideBand[19].widthN, 1)
    XCTAssertTrue(abs((split.narrowBand[0].ltminDB - -2.0)) < 1.0e-12)
    XCTAssertTrue(abs((split.narrowBand[11].ltminDB - -2.0)) < 1.0e-12)
    XCTAssertTrue(abs((split.wideBand[0].ltminDB - -2.0)) < 1.0e-12)
    XCTAssertTrue(abs((split.wideBand[19].ltminDB - -2.0)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_split_point_is_at_partition_thirteen
  func testCoderPartitionD5ReductionRowOrderByWidthSplitPointIsAtPartitionThirteen() {
    let split = coderPartitionD5ReductionRowOrderByWidth(Double.init)
    let (lo12, _) = coderPartitionD5LineRange(12)!
    XCTAssertTrue(abs((split.narrowBand[11].ltminDB - Double(lo12))) < 1.0e-9)
    let (lo13, _) = coderPartitionD5LineRange(13)!
    XCTAssertTrue(abs((split.wideBand[0].ltminDB - Double(lo13))) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_widths_invariant_across_callbacks
  func testCoderPartitionD5ReductionRowOrderByWidthWidthsInvariantAcrossCallbacks() {
    let a = coderPartitionD5ReductionRowOrderByWidth({ _ in 0.0 })
    let b = coderPartitionD5ReductionRowOrderByWidth({ omega in Double(omega) * 3.0 - 1.0 })
    for i in 0..<12 {
      XCTAssertEqual(a.narrowBand[i].widthN, b.narrowBand[i].widthN)
    }
    for j in 0..<20 {
      XCTAssertEqual(a.wideBand[j].widthN, b.wideBand[j].widthN)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_is_idempotent_for_pure_callback
  func testCoderPartitionD5ReductionRowOrderByWidthIsIdempotentForPureCallback() {
    let a = coderPartitionD5ReductionRowOrderByWidth({ omega in cos(Double(omega)) })
    let b = coderPartitionD5ReductionRowOrderByWidth({ omega in cos(Double(omega)) })
    for i in 0..<12 {
      XCTAssertTrue(abs((a.narrowBand[i].ltminDB - b.narrowBand[i].ltminDB)) < 1.0e-12)
      XCTAssertEqual(a.narrowBand[i].widthN, b.narrowBand[i].widthN)
    }
    for j in 0..<20 {
      XCTAssertTrue(abs((a.wideBand[j].ltminDB - b.wideBand[j].ltminDB)) < 1.0e-12)
      XCTAssertEqual(a.wideBand[j].widthN, b.wideBand[j].widthN)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_total_length_matches_paired_vector
  func testCoderPartitionD5ReductionRowOrderByWidthTotalLengthMatchesPairedVector() {
    let split = coderPartitionD5ReductionRowOrderByWidth({ _ in 0.0 })
    XCTAssertEqual(split.narrowBand.count + split.wideBand.count, 32)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_dip_in_narrow_only_affects_narrow
  func testCoderPartitionD5ReductionRowOrderByWidthDipInNarrowOnlyAffectsNarrow() {
    let targetN: Int = 5
    let (lo, hi) = coderPartitionD5LineRange(targetN)!
    XCTAssertTrue(lo + 1 < hi)
    let dipLine = lo + 1
    let baseline = 0.0
    let dip = -100.0
    let split = coderPartitionD5ReductionRowOrderByWidth({ omega in
      if omega == dipLine {
        dip
      } else {
        baseline
      }
    })
    for (i, pair) in split.narrowBand.enumerated() {
      let expected =
        if i + 1 == Int(targetN) {
          dip
        } else {
          baseline
        }
      XCTAssertTrue(abs((pair.ltminDB - expected)) < 1.0e-12)
    }
    for pair in split.wideBand {
      XCTAssertTrue(abs((pair.ltminDB - baseline)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_reduction_row_order_by_width_dip_in_wide_only_affects_wide
  func testCoderPartitionD5ReductionRowOrderByWidthDipInWideOnlyAffectsWide() {
    let targetN: Int = 20
    let (lo, hi) = coderPartitionD5LineRange(targetN)!
    XCTAssertTrue(lo + 1 < hi)
    let dipLine = lo + 1
    let baseline = 0.0
    let dip = -100.0
    let split = coderPartitionD5ReductionRowOrderByWidth({ omega in
      if omega == dipLine {
        dip
      } else {
        baseline
      }
    })
    for pair in split.narrowBand {
      XCTAssertTrue(abs((pair.ltminDB - baseline)) < 1.0e-12)
    }
    let expectedIndex = (Int(targetN)) - 13
    for (j, pair) in split.wideBand.enumerated() {
      let expected =
        if j == expectedIndex {
          dip
        } else {
          baseline
        }
      XCTAssertTrue(abs((pair.ltminDB - expected)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_lengths_are_twelve_and_twenty
  func testCoderPartitionD5LtminDBRowOrderByWidthLengthsAreTwelveAndTwenty() {
    let split = coderPartitionD5LtminDBRowOrderByWidth({ _ in 0.0 })
    XCTAssertEqual(split.narrowBand.count, 12)
    XCTAssertEqual(split.wideBand.count, 20)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_total_length_matches_paired_vector
  func testCoderPartitionD5LtminDBRowOrderByWidthTotalLengthMatchesPairedVector() {
    let split = coderPartitionD5LtminDBRowOrderByWidth({ _ in 0.0 })
    XCTAssertEqual(split.narrowBand.count + split.wideBand.count, 32)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_constant_callback_carries_constant
  func testCoderPartitionD5LtminDBRowOrderByWidthConstantCallbackCarriesConstant() {
    let c = -3.5
    let split = coderPartitionD5LtminDBRowOrderByWidth({ _ in c })
    for v in split.narrowBand {
      XCTAssertTrue(abs((v - c)) < 1.0e-12)
    }
    for v in split.wideBand {
      XCTAssertTrue(abs((v - c)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_narrow_matches_step_62_narrow_field
  func testCoderPartitionD5LtminDBRowOrderByWidthNarrowMatchesStep62NarrowField() {
    let cb = { (omega: Int) in sin((Double(omega) * 0.011)) }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let pairedSplit = coderPartitionD5ReductionRowOrderByWidth(cb)
    for i in 0..<12 {
      XCTAssertTrue(abs((split.narrowBand[i] - pairedSplit.narrowBand[i].ltminDB)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_wide_matches_step_62_wide_field
  func testCoderPartitionD5LtminDBRowOrderByWidthWideMatchesStep62WideField() {
    let cb = { (omega: Int) in cos((Double(omega) * 0.013)) }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let pairedSplit = coderPartitionD5ReductionRowOrderByWidth(cb)
    for j in 0..<20 {
      XCTAssertTrue(abs((split.wideBand[j] - pairedSplit.wideBand[j].ltminDB)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_narrow_matches_paired_prefix
  func testCoderPartitionD5LtminDBRowOrderByWidthNarrowMatchesPairedPrefix() {
    let cb = { (omega: Int) in Double(omega) * 0.5 - 2.0 }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let paired = coderPartitionD5ReductionRowOrder(cb)
    for (i, pairedCell) in paired.enumerated().prefix(12) {
      XCTAssertTrue(abs((split.narrowBand[i] - pairedCell.ltminDB)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_wide_matches_paired_suffix
  func testCoderPartitionD5LtminDBRowOrderByWidthWideMatchesPairedSuffix() {
    let cb = { (omega: Int) in -Double(omega) * 0.25 + 1.0 }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let paired = coderPartitionD5ReductionRowOrder(cb)
    for j in 0..<20 {
      XCTAssertTrue(abs((split.wideBand[j] - paired[j + 12].ltminDB)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_concatenates_to_step_59_vector
  func testCoderPartitionD5LtminDBRowOrderByWidthConcatenatesToStep59Vector() {
    let cb = { (omega: Int) in tan((Double(omega) * 0.017)) }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let rowOrder = coderPartitionD5LtgMinRowOrder(cb)
    for (i, row) in rowOrder.enumerated().prefix(12) {
      XCTAssertTrue(abs((split.narrowBand[i] - row)) < 1.0e-12)
    }
    for (j, row) in rowOrder.enumerated().dropFirst(12) {
      let idx = j - 12
      XCTAssertTrue(abs((split.wideBand[idx] - row)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_endpoints_match_table_d5_edges
  func testCoderPartitionD5LtminDBRowOrderByWidthEndpointsMatchTableD5Edges() {
    let cb = { (omega: Int) in Double(omega) }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let (lo1, _) = coderPartitionD5LineRange(1)!
    let (lo12, _) = coderPartitionD5LineRange(12)!
    let (lo13, _) = coderPartitionD5LineRange(13)!
    let (lo32, _) = coderPartitionD5LineRange(32)!
    XCTAssertTrue(abs((split.narrowBand[0] - Double(lo1))) < 1.0e-12)
    XCTAssertTrue(abs((split.narrowBand[11] - Double(lo12))) < 1.0e-12)
    XCTAssertTrue(abs((split.wideBand[0] - Double(lo13))) < 1.0e-12)
    XCTAssertTrue(abs((split.wideBand[19] - Double(lo32))) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_split_point_is_at_partition_thirteen
  func testCoderPartitionD5LtminDBRowOrderByWidthSplitPointIsAtPartitionThirteen() {
    let cb = { (omega: Int) in Double(omega) }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let (lo12, _) = coderPartitionD5LineRange(12)!
    let (lo13, _) = coderPartitionD5LineRange(13)!
    XCTAssertTrue(abs((split.narrowBand[11] - Double(lo12))) < 1.0e-12)
    XCTAssertTrue(abs((split.wideBand[0] - Double(lo13))) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_is_idempotent_for_pure_callback
  func testCoderPartitionD5LtminDBRowOrderByWidthIsIdempotentForPureCallback() {
    let cb = { (omega: Int) in cos(Double(omega)) }
    let a = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let b = coderPartitionD5LtminDBRowOrderByWidth(cb)
    for i in 0..<12 {
      XCTAssertTrue(abs((a.narrowBand[i] - b.narrowBand[i])) < 1.0e-12)
    }
    for j in 0..<20 {
      XCTAssertTrue(abs((a.wideBand[j] - b.wideBand[j])) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_dip_in_narrow_only_affects_narrow
  func testCoderPartitionD5LtminDBRowOrderByWidthDipInNarrowOnlyAffectsNarrow() {
    let baseline = 5.0
    let dip = -25.0
    let targetN: Int = 6
    let (lo, hi) = coderPartitionD5LineRange(targetN)!
    let interior = lo + (hi - lo) / 2
    XCTAssertTrue(interior > lo && interior < hi)
    let split = coderPartitionD5LtminDBRowOrderByWidth({ omega in
      if omega == interior {
        dip
      } else {
        baseline
      }
    })
    let expectedIndex = (Int(targetN)) - 1
    for (i, v) in split.narrowBand.enumerated() {
      let expected =
        if i == expectedIndex {
          dip
        } else {
          baseline
        }
      XCTAssertTrue(abs((v - expected)) < 1.0e-12)
    }
    for v in split.wideBand {
      XCTAssertTrue(abs((v - baseline)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_dip_in_wide_only_affects_wide
  func testCoderPartitionD5LtminDBRowOrderByWidthDipInWideOnlyAffectsWide() {
    let baseline = 5.0
    let dip = -25.0
    let targetN: Int = 22
    let (lo, hi) = coderPartitionD5LineRange(targetN)!
    let interior = lo + (hi - lo) / 2
    XCTAssertTrue(interior > lo && interior < hi)
    let split = coderPartitionD5LtminDBRowOrderByWidth({ omega in
      if omega == interior {
        dip
      } else {
        baseline
      }
    })
    for v in split.narrowBand {
      XCTAssertTrue(abs((v - baseline)) < 1.0e-12)
    }
    let expectedIndex = (Int(targetN)) - 13
    for (j, v) in split.wideBand.enumerated() {
      let expected =
        if j == expectedIndex {
          dip
        } else {
          baseline
        }
      XCTAssertTrue(abs((v - expected)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_split_yields_a_partition_of_step_59
  func testCoderPartitionD5LtminDBRowOrderByWidthSplitYieldsAPartitionOfStep59() {
    let cb = { (omega: Int) in abs(sin((Double(omega) * 0.019))) }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let rowOrder = coderPartitionD5LtgMinRowOrder(cb)
    var concat = Array(repeating: 0.0, count: 32)
    concat.replaceSubrange(..<12, with: split.narrowBand)
    concat.replaceSubrange(12..., with: split.wideBand)
    for i in 0..<32 {
      XCTAssertTrue(abs((concat[i] - rowOrder[i])) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_ltmin_db_row_order_by_width_independent_of_width_column
  func testCoderPartitionD5LtminDBRowOrderByWidthIndependentOfWidthColumn() {
    let cb = { (omega: Int) in cos((Double(omega) * 0.023)) * 4.0 - 1.0 }
    let split = coderPartitionD5LtminDBRowOrderByWidth(cb)
    let paired = coderPartitionD5ReductionRowOrder(cb)
    for (i, pairedCell) in paired.enumerated().prefix(12) {
      XCTAssertTrue(abs((split.narrowBand[i] - pairedCell.ltminDB)) < 1.0e-12)
    }
    for (j, pairedCell) in paired.enumerated().dropFirst(12) {
      let idx = j - 12
      XCTAssertTrue(abs((split.wideBand[idx] - pairedCell.ltminDB)) < 1.0e-12)
    }
  }
}

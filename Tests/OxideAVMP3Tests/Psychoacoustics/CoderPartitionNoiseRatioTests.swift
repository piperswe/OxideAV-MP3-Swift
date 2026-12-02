import XCTest

@testable import OxideAVMP3

final class CoderPartitionNoiseRatioTests: XCTestCase {
  // upstream-test: src/psy.rs::coder_partition_d5_smr_zero_callbacks_yield_zero_everywhere
  func testCoderPartitionD5SmrZeroCallbacksYieldZeroEverywhere() {
    let smr = coderPartitionD5SmrDBRowOrderByWidth({ _ in 0.0 }, { _ in 0.0 })
    XCTAssertTrue(smr.narrowBand.allSatisfy({ v in v == 0.0 }))
    XCTAssertTrue(smr.wideBand.allSatisfy({ v in v == 0.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_uniform_pin
  func testCoderPartitionD5SmrUniformPin() {
    let smr = coderPartitionD5SmrDBRowOrderByWidth({ _ in 96.0 }, { _ in 20.0 })
    XCTAssertTrue(smr.narrowBand.allSatisfy({ v in v == 76.0 }))
    XCTAssertTrue(smr.wideBand.allSatisfy({ v in v == 76.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_matches_step63_difference_cell_wise
  func testCoderPartitionD5SmrMatchesStep63DifferenceCellWise() {
    let lsb = { (n: Int) in Double(n) * 1.75 + 40.0 }
    let ltg = { (omega: Int) in sin((Double(omega) * 0.01)) * 12.0 + 30.0 }
    let smr = coderPartitionD5SmrDBRowOrderByWidth(lsb, ltg)
    let ltmin = coderPartitionD5LtminDBRowOrderByWidth(ltg)
    for i in 0..<12 {
      let expect = lsb(Int(i) + 1) - ltmin.narrowBand[i]
      XCTAssertTrue(abs((smr.narrowBand[i] - expect)) < 1.0e-12)
    }
    for j in 0..<20 {
      let expect = lsb(Int(j) + 13) - ltmin.wideBand[j]
      XCTAssertTrue(abs((smr.wideBand[j] - expect)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_partition_index_mapping_row_order
  func testCoderPartitionD5SmrPartitionIndexMappingRowOrder() {
    let smr = coderPartitionD5SmrDBRowOrderByWidth(Double.init, { _ in 0.0 })
    for (i, v) in smr.narrowBand.enumerated() {
      XCTAssertEqual(v, Double((i + 1)))
    }
    for (j, v) in smr.wideBand.enumerated() {
      XCTAssertEqual(v, Double((j + 13)))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_sign_semantics
  func testCoderPartitionD5SmrSignSemantics() {
    let masked = coderPartitionD5SmrDBRowOrderByWidth({ _ in 10.0 }, { _ in 25.0 })
    XCTAssertTrue(masked.narrowBand.allSatisfy({ v in v == -15.0 }))
    XCTAssertTrue(masked.wideBand.allSatisfy({ v in v == -15.0 }))
    let audible = coderPartitionD5SmrDBRowOrderByWidth({ _ in 60.0 }, { _ in 25.0 })
    XCTAssertTrue(audible.narrowBand.allSatisfy({ v in v == 35.0 }))
    XCTAssertTrue(audible.wideBand.allSatisfy({ v in v == 35.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_lsb_fanout_once_per_partition_ascending
  func testCoderPartitionD5SmrLsbFanoutOncePerPartitionAscending() {
    var seen = [Int]()
    var ltgCalls = 0
    _ = coderPartitionD5SmrDBRowOrderByWidth(
      { (n: Int) in
        seen.append(n)
        return 0.0
      },
      { (Omega: Int) in
        ltgCalls = ltgCalls + 1
        return 0.0
      })
    let expected: [Int] = Array((1...32))
    XCTAssertEqual(seen, expected)
    var direct = 0
    _ = coderPartitionD5LtminDBRowOrderByWidth({ (Omega: Int) in
      direct = direct + 1
      return 0.0
    })
    XCTAssertEqual(ltgCalls, direct)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_ltg_dip_raises_exactly_one_interior_partition
  func testCoderPartitionD5SmrLtgDipRaisesExactlyOneInteriorPartition() {
    let n = firstPartitionContainingLine(300)!
    XCTAssertTrue((13...32).contains(n))
    let baseline = coderPartitionD5SmrDBRowOrderByWidth({ _ in 50.0 }, { _ in 0.0 })
    let dipped = coderPartitionD5SmrDBRowOrderByWidth(
      { _ in 50.0 },
      { (omega: Int) in
        if omega == 300 {
          -30.0
        } else {
          0.0
        }
      })
    for i in 0..<12 {
      XCTAssertEqual(dipped.narrowBand[i], baseline.narrowBand[i])
    }
    for j in 0..<20 {
      let expect =
        if Int(j) + 13 == n {
          baseline.wideBand[j] + 30.0
        } else {
          baseline.wideBand[j]
        }
      XCTAssertEqual(dipped.wideBand[j], expect)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_is_idempotent_for_pure_callbacks
  func testCoderPartitionD5SmrIsIdempotentForPureCallbacks() {
    let lsb = { (n: Int) in Double(n) * 0.5 + 30.0 }
    let ltg = { (omega: Int) in cos((Double(omega) * 0.002)) * 8.0 }
    let a = coderPartitionD5SmrDBRowOrderByWidth(lsb, ltg)
    let b = coderPartitionD5SmrDBRowOrderByWidth(lsb, ltg)
    XCTAssertEqual(a.narrowBand, b.narrowBand)
    XCTAssertEqual(a.wideBand, b.wideBand)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_zero_callbacks_yield_zero_everywhere
  func testCoderPartitionD5SmrRowOrderZeroCallbacksYieldZeroEverywhere() {
    let smr = coderPartitionD5SmrDBRowOrder({ _ in 0.0 }, { _ in 0.0 })
    XCTAssertTrue(smr.allSatisfy({ v in v == 0.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_uniform_pin
  func testCoderPartitionD5SmrRowOrderUniformPin() {
    let smr = coderPartitionD5SmrDBRowOrder({ _ in 96.0 }, { _ in 20.0 })
    XCTAssertTrue(smr.allSatisfy({ v in v == 76.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_matches_step59_difference_cell_wise
  func testCoderPartitionD5SmrRowOrderMatchesStep59DifferenceCellWise() {
    let lsb = { (n: Int) in Double(n) * 1.75 + 40.0 }
    let ltg = { (omega: Int) in sin((Double(omega) * 0.01)) * 12.0 + 30.0 }
    let smr = coderPartitionD5SmrDBRowOrder(lsb, ltg)
    let ltmin = coderPartitionD5LtgMinRowOrder(ltg)
    for i in 0..<32 {
      let expect = lsb(Int(i) + 1) - ltmin[i]
      XCTAssertTrue(abs((smr[i] - expect)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_partition_index_mapping
  func testCoderPartitionD5SmrRowOrderPartitionIndexMapping() {
    let smr = coderPartitionD5SmrDBRowOrder(Double.init, { _ in 0.0 })
    for (i, v) in smr.enumerated() {
      XCTAssertEqual(v, Double((i + 1)))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_sign_semantics
  func testCoderPartitionD5SmrRowOrderSignSemantics() {
    let masked = coderPartitionD5SmrDBRowOrder({ _ in 10.0 }, { _ in 25.0 })
    XCTAssertTrue(masked.allSatisfy({ v in v == -15.0 }))
    let audible = coderPartitionD5SmrDBRowOrder({ _ in 60.0 }, { _ in 25.0 })
    XCTAssertTrue(audible.allSatisfy({ v in v == 35.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_lsb_fanout_once_per_partition_ascending
  func testCoderPartitionD5SmrRowOrderLsbFanoutOncePerPartitionAscending() {
    var seen = [Int]()
    var ltgCalls = 0
    _ = coderPartitionD5SmrDBRowOrder(
      { (n: Int) in
        seen.append(n)
        return 0.0
      },
      { (Omega: Int) in
        ltgCalls = ltgCalls + 1
        return 0.0
      })
    let expected: [Int] = Array((1...32))
    XCTAssertEqual(seen, expected)
    var direct = 0
    _ = coderPartitionD5LtgMinRowOrder({ (Omega: Int) in
      direct = direct + 1
      return 0.0
    })
    XCTAssertEqual(ltgCalls, direct)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_bit_identical_to_step69_split
  func testCoderPartitionD5SmrRowOrderBitIdenticalToStep69Split() {
    let lsb = { (n: Int) in Double(n) * 2.25 + 17.0 }
    let ltg = { (omega: Int) in cos((Double(omega) * 0.007)) * 9.0 + 41.0 }
    let row = coderPartitionD5SmrDBRowOrder(lsb, ltg)
    let split = coderPartitionD5SmrDBRowOrderByWidth(lsb, ltg)
    XCTAssertEqual(Array(row[..<12]), split.narrowBand)
    XCTAssertEqual(Array(row[12...]), split.wideBand)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_ltg_dip_raises_exactly_one_interior_partition
  func testCoderPartitionD5SmrRowOrderLtgDipRaisesExactlyOneInteriorPartition() {
    let n = firstPartitionContainingLine(300)!
    let baseline = coderPartitionD5SmrDBRowOrder({ _ in 50.0 }, { _ in 0.0 })
    let dipped = coderPartitionD5SmrDBRowOrder(
      { _ in 50.0 },
      { (omega: Int) in
        if omega == 300 {
          -30.0
        } else {
          0.0
        }
      })
    for i in 0..<32 {
      let expect =
        if Int(i) + 1 == n {
          baseline[i] + 30.0
        } else {
          baseline[i]
        }
      XCTAssertEqual(dipped[i], expect)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_row_order_is_idempotent_for_pure_callbacks
  func testCoderPartitionD5SmrRowOrderIsIdempotentForPureCallbacks() {
    let lsb = { (n: Int) in Double(n) * 0.5 + 30.0 }
    let ltg = { (omega: Int) in cos((Double(omega) * 0.002)) * 8.0 }
    let a = coderPartitionD5SmrDBRowOrder(lsb, ltg)
    let b = coderPartitionD5SmrDBRowOrder(lsb, ltg)
    XCTAssertEqual(a, b)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_returns_exactly_thirty_two_pairs
  func testCoderPartitionD5SmrPairReturnsExactlyThirtyTwoPairs() {
    let v = coderPartitionD5SmrRowOrder({ _ in 0.0 }, { _ in 0.0 })
    XCTAssertEqual(v.count, 32)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_zero_callbacks_yield_zero_smr_everywhere
  func testCoderPartitionD5SmrPairZeroCallbacksYieldZeroSmrEverywhere() {
    let v = coderPartitionD5SmrRowOrder({ _ in 0.0 }, { _ in 0.0 })
    XCTAssertTrue(v.allSatisfy({ r in r.smrDB == 0.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_uniform_pin
  func testCoderPartitionD5SmrPairUniformPin() {
    let v = coderPartitionD5SmrRowOrder({ _ in 96.0 }, { _ in 20.0 })
    XCTAssertTrue(v.allSatisfy({ r in r.smrDB == 76.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_smr_column_matches_step70_cell_wise
  func testCoderPartitionD5SmrPairSmrColumnMatchesStep70CellWise() {
    let lsb = { (n: Int) in Double(n) * 1.75 + 40.0 }
    let ltg = { (omega: Int) in sin((Double(omega) * 0.01)) * 12.0 + 30.0 }
    let v = coderPartitionD5SmrRowOrder(lsb, ltg)
    let smr = coderPartitionD5SmrDBRowOrder(lsb, ltg)
    for i in 0..<32 {
      XCTAssertEqual(v[i].smrDB, smr[i])
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_width_column_matches_step60
  func testCoderPartitionD5SmrPairWidthColumnMatchesStep60() {
    let widths = coderPartitionD5WidthRowOrder()
    let a = coderPartitionD5SmrRowOrder({ _ in 0.0 }, { _ in 0.0 })
    let b = coderPartitionD5SmrRowOrder(Double.init, { omega in Double(omega) * 0.3 })
    for i in 0..<32 {
      XCTAssertEqual(a[i].widthN, widths[i])
      XCTAssertEqual(b[i].widthN, widths[i])
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_width_column_is_twelve_zeros_then_twenty_ones
  func testCoderPartitionD5SmrPairWidthColumnIsTwelveZerosThenTwentyOnes() {
    let v = coderPartitionD5SmrRowOrder({ _ in 0.0 }, { _ in 0.0 })
    for r in Array(v[..<12]) {
      XCTAssertEqual(r.widthN, 0)
    }
    for r in Array(v[12...]) {
      XCTAssertEqual(r.widthN, 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_partition_index_mapping
  func testCoderPartitionD5SmrPairPartitionIndexMapping() {
    let v = coderPartitionD5SmrRowOrder(Double.init, { _ in 0.0 })
    for (i, r) in v.enumerated() {
      XCTAssertEqual(r.smrDB, Double((i + 1)))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_sign_semantics
  func testCoderPartitionD5SmrPairSignSemantics() {
    let masked = coderPartitionD5SmrRowOrder({ _ in 10.0 }, { _ in 25.0 })
    XCTAssertTrue(masked.allSatisfy({ r in r.smrDB == -15.0 }))
    let audible = coderPartitionD5SmrRowOrder({ _ in 60.0 }, { _ in 25.0 })
    XCTAssertTrue(audible.allSatisfy({ r in r.smrDB == 35.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_matches_paired_step61_pattern
  func testCoderPartitionD5SmrPairMatchesPairedStep61Pattern() {
    let lsb = { (n: Int) in Double(n) * 2.25 + 17.0 }
    let ltg = { (omega: Int) in cos((Double(omega) * 0.007)) * 9.0 + 41.0 }
    let smrPair = coderPartitionD5SmrRowOrder(lsb, ltg)
    let ltminPair = coderPartitionD5ReductionRowOrder(ltg)
    for i in 0..<32 {
      XCTAssertEqual(smrPair[i].widthN, ltminPair[i].widthN)
      let expect = lsb(Int(i) + 1) - ltminPair[i].ltminDB
      XCTAssertTrue(abs((smrPair[i].smrDB - expect)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_lsb_fanout_once_per_partition_ascending
  func testCoderPartitionD5SmrPairLsbFanoutOncePerPartitionAscending() {
    var seen = [Int]()
    var ltgCalls = 0
    _ = coderPartitionD5SmrRowOrder(
      { (n: Int) in
        seen.append(n)
        return 0.0
      },
      { (Omega: Int) in
        ltgCalls = ltgCalls + 1
        return 0.0
      })
    let expected: [Int] = Array((1...32))
    XCTAssertEqual(seen, expected)
    var direct = 0
    _ = coderPartitionD5LtgMinRowOrder({ (Omega: Int) in
      direct = direct + 1
      return 0.0
    })
    XCTAssertEqual(ltgCalls, direct)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_ltg_dip_raises_exactly_one_interior_partition
  func testCoderPartitionD5SmrPairLtgDipRaisesExactlyOneInteriorPartition() {
    let n = firstPartitionContainingLine(300)!
    let baseline = coderPartitionD5SmrRowOrder({ _ in 50.0 }, { _ in 0.0 })
    let dipped = coderPartitionD5SmrRowOrder(
      { _ in 50.0 },
      { (omega: Int) in
        if omega == 300 {
          -30.0
        } else {
          0.0
        }
      })
    for i in 0..<32 {
      let expect =
        if Int(i) + 1 == n {
          baseline[i].smrDB + 30.0
        } else {
          baseline[i].smrDB
        }
      XCTAssertEqual(dipped[i].smrDB, expect)
      XCTAssertEqual(dipped[i].widthN, baseline[i].widthN)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_smr_pair_is_idempotent_for_pure_callbacks
  func testCoderPartitionD5SmrPairIsIdempotentForPureCallbacks() {
    let lsb = { (n: Int) in Double(n) * 0.5 + 30.0 }
    let ltg = { (omega: Int) in cos((Double(omega) * 0.002)) * 8.0 }
    let a = coderPartitionD5SmrRowOrder(lsb, ltg)
    let b = coderPartitionD5SmrRowOrder(lsb, ltg)
    XCTAssertEqual(a, b)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_returns_exactly_thirty_two_rows
  func testCoderPartitionD5MnrReturnsExactlyThirtyTwoRows() {
    let v = coderPartitionD5MnrRowOrder({ _ in 0.0 }, { _ in 0.0 }, { _ in 0.0 })
    XCTAssertEqual(v.count, 32)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_zero_callbacks_yield_zero_everywhere
  func testCoderPartitionD5MnrZeroCallbacksYieldZeroEverywhere() {
    let v = coderPartitionD5MnrRowOrder({ _ in 0.0 }, { _ in 0.0 }, { _ in 0.0 })
    XCTAssertTrue(v.allSatisfy({ r in r.mnrDB == 0.0 && r.smrDB == 0.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_uniform_pin
  func testCoderPartitionD5MnrUniformPin() {
    let v = coderPartitionD5MnrRowOrder({ _ in 30.0 }, { _ in 96.0 }, { _ in 20.0 })
    XCTAssertTrue(v.allSatisfy({ r in r.smrDB == 76.0 && r.mnrDB == -46.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_is_snr_minus_smr_cell_wise
  func testCoderPartitionD5MnrIsSnrMinusSmrCellWise() {
    let snr = { (n: Int) in Double(n) * 1.5 + 12.0 }
    let lsb = { (n: Int) in Double(n) * 1.75 + 40.0 }
    let ltg = { (omega: Int) in sin((Double(omega) * 0.01)) * 12.0 + 30.0 }
    let mnr = coderPartitionD5MnrRowOrder(snr, lsb, ltg)
    let smr = coderPartitionD5SmrRowOrder(lsb, ltg)
    for i in 0..<32 {
      let n = Int(i) + 1
      XCTAssertEqual(mnr[i].smrDB, smr[i].smrDB)
      XCTAssertTrue(abs((mnr[i].mnrDB - (snr(n) - smr[i].smrDB))) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_smr_and_width_columns_pass_through_step71
  func testCoderPartitionD5MnrSmrAndWidthColumnsPassThroughStep71() {
    let lsb = { (n: Int) in Double(n) * 2.25 + 17.0 }
    let ltg = { (omega: Int) in cos((Double(omega) * 0.007)) * 9.0 + 41.0 }
    let step71 = coderPartitionD5SmrRowOrder(lsb, ltg)
    let mnr = coderPartitionD5MnrRowOrder({ n in Double(n) * 3.1 }, lsb, ltg)
    for i in 0..<32 {
      XCTAssertEqual(mnr[i].smrDB, step71[i].smrDB)
      XCTAssertEqual(mnr[i].widthN, step71[i].widthN)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_width_column_is_twelve_zeros_then_twenty_ones
  func testCoderPartitionD5MnrWidthColumnIsTwelveZerosThenTwentyOnes() {
    let v = coderPartitionD5MnrRowOrder({ _ in 0.0 }, { _ in 0.0 }, { _ in 0.0 })
    for r in Array(v[..<12]) {
      XCTAssertEqual(r.widthN, 0)
    }
    for r in Array(v[12...]) {
      XCTAssertEqual(r.widthN, 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_partition_index_mapping
  func testCoderPartitionD5MnrPartitionIndexMapping() {
    let v = coderPartitionD5MnrRowOrder(Double.init, { _ in 0.0 }, { _ in 0.0 })
    for (i, r) in v.enumerated() {
      XCTAssertEqual(r.mnrDB, Double((i + 1)))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_minimum_marks_greatest_benefit_subband
  func testCoderPartitionD5MnrMinimumMarksGreatestBenefitSubband() {
    let n = firstPartitionContainingLine(300)!
    let v = coderPartitionD5MnrRowOrder(
      { _ in 20.0 }, { _ in 50.0 },
      { (omega: Int) in
        if omega == 300 {
          -30.0
        } else {
          0.0
        }
      })
    let argmin = v.enumerated().min { $0.1.mnrDB < $1.1.mnrDB }.map({ (i, _) in Int(i) + 1 })!
    XCTAssertEqual(argmin, n)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_snr_fanout_once_per_partition_ascending
  func testCoderPartitionD5MnrSnrFanoutOncePerPartitionAscending() {
    var seen = [Int]()
    _ = coderPartitionD5MnrRowOrder(
      { (n: Int) in
        seen.append(n)
        return 0.0
      }, { _ in 0.0 }, { _ in 0.0 })
    let expected: [Int] = Array((1...32))
    XCTAssertEqual(seen, expected)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_sign_semantics
  func testCoderPartitionD5MnrSignSemantics() {
    let needs = coderPartitionD5MnrRowOrder({ _ in 5.0 }, { _ in 60.0 }, { _ in 25.0 })
    XCTAssertTrue(needs.allSatisfy({ r in r.smrDB == 35.0 && r.mnrDB == -30.0 }))
    let protected = coderPartitionD5MnrRowOrder({ _ in 80.0 }, { _ in 10.0 }, { _ in 25.0 })
    XCTAssertTrue(protected.allSatisfy({ r in r.smrDB == -15.0 && r.mnrDB == 95.0 }))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_mnr_is_idempotent_for_pure_callbacks
  func testCoderPartitionD5MnrIsIdempotentForPureCallbacks() {
    let snr = { (n: Int) in Double(n) * 0.9 + 11.0 }
    let lsb = { (n: Int) in Double(n) * 0.5 + 30.0 }
    let ltg = { (omega: Int) in cos((Double(omega) * 0.002)) * 8.0 }
    let a = coderPartitionD5MnrRowOrder(snr, lsb, ltg)
    let b = coderPartitionD5MnrRowOrder(snr, lsb, ltg)
    XCTAssertEqual(a, b)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_selects_unique_minimum
  func testCoderPartitionD5MinMnrSelectsUniqueMinimum() {
    let n = firstPartitionContainingLine(300)!
    let mnr = coderPartitionD5MnrRowOrder(
      { _ in 20.0 }, { _ in 50.0 },
      { (omega: Int) in
        if omega == 300 {
          -30.0
        } else {
          0.0
        }
      })
    let sel = coderPartitionD5MinMnr(mnr)
    XCTAssertEqual(sel.partitionN, n)
    XCTAssertEqual(sel.mnrDB, mnr[Int((n - 1))].mnrDB)
    XCTAssertEqual(sel.smrDB, mnr[Int((n - 1))].smrDB)
    XCTAssertEqual(sel.widthN, mnr[Int((n - 1))].widthN)
    XCTAssertTrue(sel.mnrDB < mnr[0].mnrDB)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_partition_index_mapping
  func testCoderPartitionD5MinMnrPartitionIndexMapping() {
    let mnr = coderPartitionD5MnrRowOrder(Double.init, { _ in 0.0 }, { _ in 0.0 })
    let sel = coderPartitionD5MinMnr(mnr)
    XCTAssertEqual(sel.partitionN, 1)
    XCTAssertEqual(sel.mnrDB, 1.0)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_high_index_minimum
  func testCoderPartitionD5MinMnrHighIndexMinimum() {
    let mnr = coderPartitionD5MnrRowOrder({ n in 100.0 - Double(n) }, { _ in 0.0 }, { _ in 0.0 })
    let sel = coderPartitionD5MinMnr(mnr)
    XCTAssertEqual(sel.partitionN, 32)
    XCTAssertEqual(sel.mnrDB, 68.0)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_ties_resolve_to_lowest_index
  func testCoderPartitionD5MinMnrTiesResolveToLowestIndex() {
    let mnr = coderPartitionD5MnrRowOrder({ _ in 7.0 }, { _ in 7.0 }, { _ in 0.0 })
    XCTAssertTrue(mnr.allSatisfy({ r in r.mnrDB == 0.0 }))
    let sel = coderPartitionD5MinMnr(mnr)
    XCTAssertEqual(sel.partitionN, 1)
    XCTAssertEqual(sel.mnrDB, 0.0)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_carries_width_and_smr_of_winner
  func testCoderPartitionD5MinMnrCarriesWidthAndSmrOfWinner() {
    let n = firstPartitionContainingLine(300)!
    XCTAssertTrue(n >= 13)
    let mnr = coderPartitionD5MnrRowOrder(
      { _ in 0.0 }, { _ in 40.0 },
      { (omega: Int) in
        if omega == 300 {
          -30.0
        } else {
          0.0
        }
      })
    let sel = coderPartitionD5MinMnr(mnr)
    XCTAssertEqual(sel.partitionN, n)
    XCTAssertEqual(sel.widthN, 1)
    XCTAssertEqual(sel.smrDB, mnr[Int((n - 1))].smrDB)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_negative_minimum_is_selected
  func testCoderPartitionD5MinMnrNegativeMinimumIsSelected() {
    var mnr = coderPartitionD5MnrRowOrder({ _ in 10.0 }, { _ in 0.0 }, { _ in 0.0 })
    mnr[19].mnrDB = -5.0
    let sel = coderPartitionD5MinMnr(mnr)
    XCTAssertEqual(sel.partitionN, 20)
    XCTAssertEqual(sel.mnrDB, -5.0)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_nan_rows_are_skipped
  func testCoderPartitionD5MinMnrNanRowsAreSkipped() {
    var mnr = coderPartitionD5MnrRowOrder({ _ in 10.0 }, { _ in 0.0 }, { _ in 0.0 })
    mnr[5].mnrDB = Double.nan
    mnr[18].mnrDB = 2.0
    let sel = coderPartitionD5MinMnr(mnr)
    XCTAssertEqual(sel.partitionN, 19)
    XCTAssertEqual(sel.mnrDB, 2.0)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_is_idempotent
  func testCoderPartitionD5MinMnrIsIdempotent() {
    let snr = { (n: Int) in sin((Double(n) * 1.7)) * 10.0 + 30.0 }
    let lsb = { (n: Int) in Double(n) * 0.5 + 30.0 }
    let ltg = { (omega: Int) in cos((Double(omega) * 0.002)) * 8.0 }
    let mnr = coderPartitionD5MnrRowOrder(snr, lsb, ltg)
    XCTAssertEqual(coderPartitionD5MinMnr(mnr), coderPartitionD5MinMnr(mnr))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_min_mnr_matches_brute_force_argmin
  func testCoderPartitionD5MinMnrMatchesBruteForceArgmin() {
    let snr = { (n: Int) in cos((Double(n) * 2.3)) * 13.0 + 25.0 }
    let lsb = { (n: Int) in Double(n) * 0.37 + 28.0 }
    let ltg = { (omega: Int) in sin((Double(omega) * 0.0017)) * 6.0 }
    let mnr = coderPartitionD5MnrRowOrder(snr, lsb, ltg)
    let expected = mnr.enumerated().min { $0.1.mnrDB < $1.1.mnrDB }.map({ (i, _) in Int(i) + 1 })!
    XCTAssertEqual(coderPartitionD5MinMnr(mnr).partitionN, expected)
  }
}

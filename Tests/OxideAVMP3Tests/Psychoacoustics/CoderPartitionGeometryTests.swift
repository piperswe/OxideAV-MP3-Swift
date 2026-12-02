import XCTest

@testable import OxideAVMP3

final class CoderPartitionGeometryTests: XCTestCase {
  // upstream-test: src/psy.rs::coder_partition_d5_has_33_rows
  func testCoderPartitionD5Has33Rows() {
    XCTAssertEqual(CODER_PARTITION_TABLE_D5.count, 33)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_indices_are_contiguous_zero_based
  func testCoderPartitionD5IndicesAreContiguousZeroBased() {
    for (pos, row) in CODER_PARTITION_TABLE_D5.enumerated() {
      XCTAssertEqual(Int(UInt16(exactly: pos)!), row.index)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_anchor_rows_match_spec
  func testCoderPartitionD5AnchorRowsMatchSpec() {
    XCTAssertEqual(
      CODER_PARTITION_TABLE_D5[0], CoderPartitionD5(index: 0, omegaBoundary: 1, width: 0))
    XCTAssertEqual(
      CODER_PARTITION_TABLE_D5[12], CoderPartitionD5(index: 12, omegaBoundary: 193, width: 0))
    XCTAssertEqual(
      CODER_PARTITION_TABLE_D5[13], CoderPartitionD5(index: 13, omegaBoundary: 209, width: 1))
    XCTAssertEqual(
      CODER_PARTITION_TABLE_D5[32], CoderPartitionD5(index: 32, omegaBoundary: 513, width: 1))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_boundary_is_strictly_monotonic
  func testCoderPartitionD5OmegaBoundaryIsStrictlyMonotonic() {
    for pair in neighboringPairs(CODER_PARTITION_TABLE_D5) {
      XCTAssertTrue(pair[0].omegaBoundary < pair[1].omegaBoundary)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_stride_is_uniform_16_lines
  func testCoderPartitionD5StrideIsUniform16Lines() {
    XCTAssertEqual(CODER_PARTITION_D5_STRIDE, 16)
    for pair in neighboringPairs(CODER_PARTITION_TABLE_D5) {
      XCTAssertEqual(pair[1].omegaBoundary - pair[0].omegaBoundary, CODER_PARTITION_D5_STRIDE)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_field_partitions_at_row_13
  func testCoderPartitionD5WidthFieldPartitionsAtRow13() {
    for row in Array(CODER_PARTITION_TABLE_D5[0...12]) {
      XCTAssertEqual(row.width, 0)
    }
    for row in Array(CODER_PARTITION_TABLE_D5[13...32]) {
      XCTAssertEqual(row.width, 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_lookup_returns_each_row_by_index
  func testCoderPartitionD5LookupReturnsEachRowByIndex() {
    for row in CODER_PARTITION_TABLE_D5 {
      XCTAssertEqual(coderPartitionD5(row.index), row)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_lookup_rejects_out_of_range_indices
  func testCoderPartitionD5LookupRejectsOutOfRangeIndices() {
    XCTAssertEqual(coderPartitionD5(33), nil)
    XCTAssertEqual(coderPartitionD5(64), nil)
    XCTAssertEqual(coderPartitionD5(Int(UInt16.max)), nil)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_first_row_omega_is_one_based
  func testCoderPartitionD5FirstRowOmegaIsOneBased() {
    XCTAssertEqual(CODER_PARTITION_TABLE_D5[0].omegaBoundary, 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_top_partition_boundary_is_513
  func testCoderPartitionD5TopPartitionBoundaryIs513() {
    XCTAssertEqual(CODER_PARTITION_TABLE_D5[32].omegaBoundary, 513)
    let span =
      CODER_PARTITION_TABLE_D5[32].omegaBoundary
      - CODER_PARTITION_TABLE_D5[0].omegaBoundary
    XCTAssertEqual(span, 32 * CODER_PARTITION_D5_STRIDE)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_high_method_renames_omega_boundary
  func testCoderPartitionD5OmegaHighMethodRenamesOmegaBoundary() {
    for row in CODER_PARTITION_TABLE_D5 {
      XCTAssertEqual(row.omegaHigh, row.omegaBoundary)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_low_of_next_method_renames_omega_boundary
  func testCoderPartitionD5OmegaLowOfNextMethodRenamesOmegaBoundary() {
    for row in CODER_PARTITION_TABLE_D5 {
      XCTAssertEqual(row.omegaLowOfNext, row.omegaBoundary)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_dual_role_methods_return_same_value
  func testCoderPartitionD5DualRoleMethodsReturnSameValue() {
    for row in CODER_PARTITION_TABLE_D5 {
      XCTAssertEqual(row.omegaHigh, row.omegaLowOfNext)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_high_table_accessor_anchor_rows
  func testCoderPartitionD5OmegaHighTableAccessorAnchorRows() {
    XCTAssertEqual(coderPartitionD5OmegaHigh(0), 1)
    XCTAssertEqual(coderPartitionD5OmegaHigh(12), 193)
    XCTAssertEqual(coderPartitionD5OmegaHigh(13), 209)
    XCTAssertEqual(coderPartitionD5OmegaHigh(32), 513)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_high_table_accessor_matches_omega_boundary_for_all_rows
  func testCoderPartitionD5OmegaHighTableAccessorMatchesOmegaBoundaryForAllRows() {
    for row in CODER_PARTITION_TABLE_D5 {
      XCTAssertEqual(coderPartitionD5OmegaHigh(row.index), row.omegaBoundary)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_high_table_accessor_rejects_out_of_range
  func testCoderPartitionD5OmegaHighTableAccessorRejectsOutOfRange() {
    XCTAssertEqual(coderPartitionD5OmegaHigh(33), nil)
    XCTAssertEqual(coderPartitionD5OmegaHigh(64), nil)
    XCTAssertEqual(coderPartitionD5OmegaHigh(Int(UInt16.max)), nil)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_low_table_accessor_anchor_rows
  func testCoderPartitionD5OmegaLowTableAccessorAnchorRows() {
    XCTAssertEqual(coderPartitionD5OmegaLow(1), 1)
    XCTAssertEqual(coderPartitionD5OmegaLow(13), 193)
    XCTAssertEqual(coderPartitionD5OmegaLow(14), 209)
    XCTAssertEqual(coderPartitionD5OmegaLow(33), 513)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_low_partition_zero_is_not_in_table
  func testCoderPartitionD5OmegaLowPartitionZeroIsNotInTable() {
    XCTAssertEqual(coderPartitionD5OmegaLow(0), nil)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_low_rejects_out_of_range
  func testCoderPartitionD5OmegaLowRejectsOutOfRange() {
    XCTAssertEqual(coderPartitionD5OmegaLow(34), nil)
    XCTAssertEqual(coderPartitionD5OmegaLow(64), nil)
    XCTAssertEqual(coderPartitionD5OmegaLow(Int(UInt16.max)), nil)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_low_n_plus_1_equals_omega_high_n
  func testCoderPartitionD5OmegaLowNPlus1EqualsOmegaHighN() {
    for n in 0...32 {
      XCTAssertEqual(coderPartitionD5OmegaLow(n + 1), coderPartitionD5OmegaHigh(n))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_anchor_rows
  func testCoderPartitionD5LineRangeAnchorRows() {
    XCTAssertTrue(coderPartitionD5LineRange(1).map { $0 == (1, 17) } ?? false)
    XCTAssertTrue(coderPartitionD5LineRange(13).map { $0 == (193, 209) } ?? false)
    XCTAssertTrue(coderPartitionD5LineRange(14).map { $0 == (209, 225) } ?? false)
    XCTAssertTrue(coderPartitionD5LineRange(32).map { $0 == (497, 513) } ?? false)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_partition_zero_missing_low_boundary
  func testCoderPartitionD5LineRangePartitionZeroMissingLowBoundary() {
    XCTAssertNil(coderPartitionD5LineRange(0))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_partition_thirty_three_missing_high_boundary
  func testCoderPartitionD5LineRangePartitionThirtyThreeMissingHighBoundary() {
    XCTAssertNil(coderPartitionD5LineRange(33))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_rejects_out_of_range
  func testCoderPartitionD5LineRangeRejectsOutOfRange() {
    XCTAssertNil(coderPartitionD5LineRange(34))
    XCTAssertNil(coderPartitionD5LineRange(64))
    XCTAssertNil(coderPartitionD5LineRange(Int(UInt16.max)))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_low_le_high_for_all_in_range
  func testCoderPartitionD5LineRangeLowLeHighForAllInRange() {
    for n in 1...32 {
      let (low, high) = coderPartitionD5LineRange(n)!
      XCTAssertTrue(low <= high)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_strict_inequality_for_all_in_range
  func testCoderPartitionD5LineRangeStrictInequalityForAllInRange() {
    for n in 1...32 {
      let (low, high) = coderPartitionD5LineRange(n)!
      XCTAssertTrue(low < high)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_composes_omega_low_and_omega_high
  func testCoderPartitionD5LineRangeComposesOmegaLowAndOmegaHigh() {
    for n in 1...32 {
      let low = coderPartitionD5OmegaLow(n)!
      let high = coderPartitionD5OmegaHigh(n)!
      XCTAssertTrue(coderPartitionD5LineRange(n).map { $0 == (low, high) } ?? false)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_uses_stride_plus_one_lines
  func testCoderPartitionD5LineRangeUsesStridePlusOneLines() {
    for n in 1...32 {
      let (low, high) = coderPartitionD5LineRange(n)!
      XCTAssertEqual(high - low, CODER_PARTITION_D5_STRIDE)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_line_range_partitions_tile_fft_line_band_two_to_513
  func testCoderPartitionD5LineRangePartitionsTileFftLineBandTwoTo513() {
    var prevHigh: Int?
    for n in 1...32 {
      let (low, high) = coderPartitionD5LineRange(n)!
      if let p = prevHigh {
        XCTAssertEqual(low, p)
      }
      prevHigh = high
    }
    XCTAssertEqual(prevHigh, 513)
    XCTAssertEqual(coderPartitionD5LineRange(1).map({ t in t.0 }), 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_anchor_rows
  func testCoderPartitionD5WidthAnchorRows() {
    XCTAssertEqual(coderPartitionD5Width(0), 0)
    XCTAssertEqual(coderPartitionD5Width(12), 0)
    XCTAssertEqual(coderPartitionD5Width(13), 1)
    XCTAssertEqual(coderPartitionD5Width(32), 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_matches_row_field_for_every_in_range_index
  func testCoderPartitionD5WidthMatchesRowFieldForEveryInRangeIndex() {
    for row in CODER_PARTITION_TABLE_D5 {
      XCTAssertEqual(coderPartitionD5Width(row.index), row.width)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_is_zero_for_lower_block_one_for_upper_block
  func testCoderPartitionD5WidthIsZeroForLowerBlockOneForUpperBlock() {
    for n in 0...12 {
      XCTAssertEqual(coderPartitionD5Width(n), 0)
    }
    for n in 13...32 {
      XCTAssertEqual(coderPartitionD5Width(n), 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_rejects_out_of_range
  func testCoderPartitionD5WidthRejectsOutOfRange() {
    XCTAssertEqual(coderPartitionD5Width(33), nil)
    XCTAssertEqual(coderPartitionD5Width(64), nil)
    XCTAssertEqual(coderPartitionD5Width(Int(UInt16.max)), nil)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_range_is_exactly_zero_or_one
  func testCoderPartitionD5WidthRangeIsExactlyZeroOrOne() {
    for n in 0...32 {
      let w = coderPartitionD5Width(n)!
      XCTAssertTrue(w == 0 || w == 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_transition_is_a_single_step_at_row_thirteen
  func testCoderPartitionD5WidthTransitionIsASingleStepAtRowThirteen() {
    var transitions = 0
    for n in 0...31 {
      let cur = coderPartitionD5Width(n)!
      let nxt = coderPartitionD5Width(n + 1)!
      if cur != nxt {
        transitions += 1
        XCTAssertEqual(n, 12)
        XCTAssertEqual(cur, 0)
        XCTAssertEqual(nxt, 1)
      }
    }
    XCTAssertEqual(transitions, 1)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_width_is_orthogonal_to_omega_boundary
  func testCoderPartitionD5WidthIsOrthogonalToOmegaBoundary() {
    for n in 0...11 {
      XCTAssertEqual(coderPartitionD5Width(n), coderPartitionD5Width(n + 1))
    }
    for n in 13...31 {
      XCTAssertEqual(coderPartitionD5Width(n), coderPartitionD5Width(n + 1))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_span_anchor_rows
  func testCoderPartitionD5SpanAnchorRows() {
    XCTAssertEqual(
      coderPartitionD5Span(1), CoderPartitionD5Span(index: 1, omegaLow: 1, omegaHigh: 17, width: 0))
    XCTAssertEqual(
      coderPartitionD5Span(12),
      CoderPartitionD5Span(index: 12, omegaLow: 177, omegaHigh: 193, width: 0))
    XCTAssertEqual(
      coderPartitionD5Span(13),
      CoderPartitionD5Span(index: 13, omegaLow: 193, omegaHigh: 209, width: 1))
    XCTAssertEqual(
      coderPartitionD5Span(32),
      CoderPartitionD5Span(index: 32, omegaLow: 497, omegaHigh: 513, width: 1))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_span_rejects_edges_and_out_of_range
  func testCoderPartitionD5SpanRejectsEdgesAndOutOfRange() {
    XCTAssertEqual(coderPartitionD5Span(0), nil)
    XCTAssertEqual(coderPartitionD5Span(33), nil)
    XCTAssertEqual(coderPartitionD5Span(34), nil)
    XCTAssertEqual(coderPartitionD5Span(64), nil)
    XCTAssertEqual(coderPartitionD5Span(Int(UInt16.max)), nil)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_span_composes_underlying_accessors_for_every_in_range_index
  func testCoderPartitionD5SpanComposesUnderlyingAccessorsForEveryInRangeIndex() {
    for n in 1...32 {
      let span = coderPartitionD5Span(n)!
      let (low, high) = coderPartitionD5LineRange(n)!
      let width = coderPartitionD5Width(n)!
      XCTAssertEqual(span.index, n)
      XCTAssertEqual(span.omegaLow, low)
      XCTAssertEqual(span.omegaHigh, high)
      XCTAssertEqual(span.width, width)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_span_inclusive_span_is_17_lines_everywhere
  func testCoderPartitionD5SpanInclusiveSpanIs17LinesEverywhere() {
    for n in 1...32 {
      let span = coderPartitionD5Span(n)!
      let inclusiveLen = span.omegaHigh - span.omegaLow + 1
      XCTAssertEqual(inclusiveLen, CODER_PARTITION_D5_STRIDE + 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_span_width_block_structure_is_preserved
  func testCoderPartitionD5SpanWidthBlockStructureIsPreserved() {
    for n in 1...12 {
      let span = coderPartitionD5Span(n)!
      XCTAssertEqual(span.width, 0)
    }
    for n in 13...32 {
      let span = coderPartitionD5Span(n)!
      XCTAssertEqual(span.width, 1)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_span_tiles_the_band
  func testCoderPartitionD5SpanTilesTheBand() {
    for n in 1...31 {
      let cur = coderPartitionD5Span(n)!
      let nxt = coderPartitionD5Span(n + 1)!
      XCTAssertEqual(cur.omegaHigh, nxt.omegaLow)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_span_index_field_matches_input
  func testCoderPartitionD5SpanIndexFieldMatchesInput() {
    for n in 1...32 {
      let span = coderPartitionD5Span(n)!
      XCTAssertEqual(span.index, n)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_span_low_is_strictly_less_than_high
  func testCoderPartitionD5SpanLowIsStrictlyLessThanHigh() {
    for n in 1...32 {
      let span = coderPartitionD5Span(n)!
      XCTAssertTrue(span.omegaLow < span.omegaHigh)
    }
  }

  // upstream-test: src/psy.rs::partition_n_contains_line_inclusive_at_both_boundaries
  func testPartitionNContainsLineInclusiveAtBothBoundaries() {
    for n in 1...32 {
      let span = coderPartitionD5Span(n)!
      XCTAssertEqual(partitionNContainsLine(n, span.omegaLow), true)
      XCTAssertEqual(partitionNContainsLine(n, span.omegaHigh), true)
    }
  }

  // upstream-test: src/psy.rs::partition_n_contains_line_rejects_just_outside_each_boundary
  func testPartitionNContainsLineRejectsJustOutsideEachBoundary() {
    for n in 1...32 {
      let span = coderPartitionD5Span(n)!
      XCTAssertTrue(span.omegaLow >= 1)
      XCTAssertEqual(partitionNContainsLine(n, span.omegaLow - 1), false)
      XCTAssertEqual(partitionNContainsLine(n, span.omegaHigh + 1), false)
    }
  }

  // upstream-test: src/psy.rs::partition_n_contains_line_anchor_lines
  func testPartitionNContainsLineAnchorLines() {
    XCTAssertEqual(partitionNContainsLine(1, 1), true)
    XCTAssertEqual(partitionNContainsLine(1, 17), true)
    XCTAssertEqual(partitionNContainsLine(1, 18), false)
    XCTAssertEqual(partitionNContainsLine(12, 185), true)
    XCTAssertEqual(partitionNContainsLine(12, 177), true)
    XCTAssertEqual(partitionNContainsLine(12, 176), false)
    XCTAssertEqual(partitionNContainsLine(13, 200), true)
    XCTAssertEqual(partitionNContainsLine(13, 209), true)
    XCTAssertEqual(partitionNContainsLine(13, 210), false)
    XCTAssertEqual(partitionNContainsLine(32, 497), true)
    XCTAssertEqual(partitionNContainsLine(32, 513), true)
    XCTAssertEqual(partitionNContainsLine(32, 514), false)
  }

  // upstream-test: src/psy.rs::partition_n_contains_line_rejects_partition_index_edges_and_out_of_range
  func testPartitionNContainsLineRejectsPartitionIndexEdgesAndOutOfRange() {
    for omega in [0, 1, 2, 100, 256, 513, 514, 1024, Int(UInt16.max)] {
      XCTAssertEqual(partitionNContainsLine(0, omega), nil)
      XCTAssertEqual(partitionNContainsLine(33, omega), nil)
      XCTAssertEqual(partitionNContainsLine(34, omega), nil)
      XCTAssertEqual(partitionNContainsLine(64, omega), nil)
      XCTAssertEqual(partitionNContainsLine(Int(UInt16.max), omega), nil)
    }
  }

  // upstream-test: src/psy.rs::partition_n_contains_line_every_in_band_line_belongs_to_exactly_one_partition
  func testPartitionNContainsLineEveryInBandLineBelongsToExactlyOnePartition() {
    for n in 1...31 {
      let span = coderPartitionD5Span(n)!
      XCTAssertEqual(partitionNContainsLine(n, span.omegaHigh), true)
      XCTAssertEqual(partitionNContainsLine(n + 1, span.omegaHigh), true)
      let mid = span.omegaLow + (span.omegaHigh - span.omegaLow) / 2
      XCTAssertEqual(partitionNContainsLine(n, mid), true)
      if n >= 2 {
        XCTAssertEqual(partitionNContainsLine(n - 1, mid), false)
      }
      if n <= 31 {
        XCTAssertEqual(partitionNContainsLine(n + 1, mid), false)
      }
    }
  }

  // upstream-test: src/psy.rs::partition_n_contains_line_matches_descriptor_inequality_for_every_in_range_pair
  func testPartitionNContainsLineMatchesDescriptorInequalityForEveryInRangePair() {
    for n in 1...32 {
      let span = coderPartitionD5Span(n)!
      for omega in 0...520 {
        let byPredicate = partitionNContainsLine(n, omega)!
        let byDescriptor = span.omegaLow <= omega && omega <= span.omegaHigh
        XCTAssertEqual(byPredicate, byDescriptor)
      }
    }
  }

  // upstream-test: src/psy.rs::partition_n_contains_line_out_of_band_omega_is_false_at_every_in_range_partition
  func testPartitionNContainsLineOutOfBandOmegaIsFalseAtEveryInRangePartition() {
    for n in 1...32 {
      XCTAssertEqual(partitionNContainsLine(n, 0), false)
      XCTAssertEqual(partitionNContainsLine(n, 514), false)
      XCTAssertEqual(partitionNContainsLine(n, 1024), false)
      XCTAssertEqual(partitionNContainsLine(n, Int(UInt16.max)), false)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_spans_yields_thirty_two_descriptors
  func testCoderPartitionD5SpansYieldsThirtyTwoDescriptors() {
    XCTAssertEqual(coderPartitionD5Spans().count, 32)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_spans_yields_row_order
  func testCoderPartitionD5SpansYieldsRowOrder() {
    let indices: [Int] = Array(coderPartitionD5Spans().map({ s in s.index }))
    let expected: [Int] = Array((1...32))
    XCTAssertEqual(indices, expected)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_spans_each_descriptor_matches_table_lookup
  func testCoderPartitionD5SpansEachDescriptorMatchesTableLookup() {
    for span in coderPartitionD5Spans() {
      XCTAssertEqual(span, coderPartitionD5Span(span.index))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_spans_skips_boundary_table_gaps
  func testCoderPartitionD5SpansSkipsBoundaryTableGaps() {
    let indices: [Int] = Array(coderPartitionD5Spans().map({ s in s.index }))
    XCTAssertTrue(!indices.contains(0))
    XCTAssertTrue(!indices.contains(33))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_spans_tiles_the_full_band
  func testCoderPartitionD5SpansTilesTheFullBand() {
    let spans: [CoderPartitionD5Span] = Array(coderPartitionD5Spans())
    let first = spans.first!
    let last = spans.last!
    XCTAssertEqual(first.omegaLow, 1)
    XCTAssertEqual(last.omegaHigh, 513)
    for pair in neighboringPairs(spans) {
      let (a, b) = (pair[0], pair[1])
      XCTAssertEqual(a.omegaHigh, b.omegaLow)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_spans_pairs_with_membership_predicate
  func testCoderPartitionD5SpansPairsWithMembershipPredicate() {
    for span in coderPartitionD5Spans() {
      for omega in 0...520 {
        let byPredicate = partitionNContainsLine(span.index, omega)!
        let byDescriptor = span.omegaLow <= omega && omega <= span.omegaHigh
        XCTAssertEqual(byPredicate, byDescriptor)
      }
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_spans_is_clone_and_repeatable
  func testCoderPartitionD5SpansIsCloneAndRepeatable() {
    let firstWalk: [CoderPartitionD5Span] = Array(coderPartitionD5Spans())
    let secondWalk: [CoderPartitionD5Span] = Array(coderPartitionD5Spans())
    XCTAssertEqual(firstWalk, secondWalk)
    XCTAssertEqual(firstWalk.count, 32)
  }

  // upstream-test: src/psy.rs::first_partition_returns_none_below_band
  func testFirstPartitionReturnsNoneBelowBand() {
    XCTAssertEqual(firstPartitionContainingLine(0), nil)
  }

  // upstream-test: src/psy.rs::first_partition_returns_none_above_band
  func testFirstPartitionReturnsNoneAboveBand() {
    XCTAssertEqual(firstPartitionContainingLine(514), nil)
    XCTAssertEqual(firstPartitionContainingLine(10_000), nil)
    XCTAssertEqual(firstPartitionContainingLine(Int(UInt16.max)), nil)
  }

  // upstream-test: src/psy.rs::first_partition_at_table_wide_lower_edge_is_partition_one
  func testFirstPartitionAtTableWideLowerEdgeIsPartitionOne() {
    XCTAssertEqual(firstPartitionContainingLine(1), 1)
  }

  // upstream-test: src/psy.rs::first_partition_at_table_wide_upper_edge_is_partition_thirty_two
  func testFirstPartitionAtTableWideUpperEdgeIsPartitionThirtyTwo() {
    XCTAssertEqual(firstPartitionContainingLine(513), 32)
  }

  // upstream-test: src/psy.rs::first_partition_at_shared_boundary_picks_lower_index
  func testFirstPartitionAtSharedBoundaryPicksLowerIndex() {
    for n in 1...31 {
      let high = coderPartitionD5OmegaHigh(n)!
      let nextLow = coderPartitionD5OmegaLow(n + 1)!
      XCTAssertEqual(high, nextLow)
      XCTAssertEqual(firstPartitionContainingLine(high), n)
    }
  }

  // upstream-test: src/psy.rs::first_partition_at_strict_interior_lines_matches_step_53_descriptor
  func testFirstPartitionAtStrictInteriorLinesMatchesStep53Descriptor() {
    for span in coderPartitionD5Spans() {
      if span.omegaHigh > span.omegaLow {
        let interior = span.omegaLow + 1
        XCTAssertEqual(firstPartitionContainingLine(interior), span.index)
      }
    }
  }

  // upstream-test: src/psy.rs::first_partition_walks_the_full_band_with_no_gaps
  func testFirstPartitionWalksTheFullBandWithNoGaps() {
    for omega in 1...513 {
      XCTAssertTrue((firstPartitionContainingLine(omega) != nil))
    }
  }

  // upstream-test: src/psy.rs::first_partition_n_agrees_with_step_54_membership_predicate
  func testFirstPartitionNAgreesWithStep54MembershipPredicate() {
    for omega in 0...520 {
      if let n = firstPartitionContainingLine(omega) {
        XCTAssertEqual(partitionNContainsLine(n, omega), true)
      }
    }
  }

  // upstream-test: src/psy.rs::first_partition_n_is_the_minimum_of_all_containing_partitions
  func testFirstPartitionNIsTheMinimumOfAllContainingPartitions() {
    for omega in 1...513 {
      let containing: [Int] = Array(
        (1...32).filter({ n in partitionNContainsLine(n, omega) == true }))
      let expected = containing.min()!
      XCTAssertEqual(firstPartitionContainingLine(omega), expected)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_returns_none_for_partition_zero
  func testCoderPartitionD5OmegaIterReturnsNoneForPartitionZero() {
    XCTAssertTrue((coderPartitionD5OmegaIter(0) == nil))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_returns_none_for_partition_thirty_three
  func testCoderPartitionD5OmegaIterReturnsNoneForPartitionThirtyThree() {
    XCTAssertTrue((coderPartitionD5OmegaIter(33) == nil))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_returns_none_for_far_out_of_range_indices
  func testCoderPartitionD5OmegaIterReturnsNoneForFarOutOfRangeIndices() {
    XCTAssertTrue((coderPartitionD5OmegaIter(100) == nil))
    XCTAssertTrue((coderPartitionD5OmegaIter(Int(UInt16.max)) == nil))
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_partition_one_starts_at_table_wide_lower_edge
  func testCoderPartitionD5OmegaIterPartitionOneStartsAtTableWideLowerEdge() {
    let iter = coderPartitionD5OmegaIter(1)!
    let lines: [Int] = Array(iter)
    XCTAssertEqual(lines.first, 1)
    let high = coderPartitionD5OmegaHigh(1)!
    XCTAssertEqual(lines.last, high)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_partition_thirty_two_ends_at_table_wide_upper_edge
  func testCoderPartitionD5OmegaIterPartitionThirtyTwoEndsAtTableWideUpperEdge() {
    let iter = coderPartitionD5OmegaIter(32)!
    let lines: [Int] = Array(iter)
    let low = coderPartitionD5OmegaLow(32)!
    XCTAssertEqual(lines.first, low)
    XCTAssertEqual(lines.last, 513)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_matches_step_51_line_range_for_every_partition
  func testCoderPartitionD5OmegaIterMatchesStep51LineRangeForEveryPartition() {
    for n in 1...32 {
      let (low, high) = coderPartitionD5LineRange(n)!
      let lines: [Int] = Array(coderPartitionD5OmegaIter(n)!)
      XCTAssertEqual(lines.first, low)
      XCTAssertEqual(lines.last, high)
      let expectedCount = Int(high - low + 1)
      XCTAssertEqual(lines.count, expectedCount)
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_emits_ascending_lines_with_no_gaps
  func testCoderPartitionD5OmegaIterEmitsAscendingLinesWithNoGaps() {
    for n in 1...32 {
      let lines: [Int] = Array(coderPartitionD5OmegaIter(n)!)
      for window in neighboringPairs(lines) {
        XCTAssertEqual(window[1], window[0] + 1)
      }
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_every_emitted_line_passes_membership_predicate
  func testCoderPartitionD5OmegaIterEveryEmittedLinePassesMembershipPredicate() {
    for n in 1...32 {
      for omega in coderPartitionD5OmegaIter(n)! {
        XCTAssertEqual(partitionNContainsLine(n, omega), true)
      }
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_shared_boundary_line_is_in_both_partitions
  func testCoderPartitionD5OmegaIterSharedBoundaryLineIsInBothPartitions() {
    for n in 1...31 {
      let boundary = coderPartitionD5OmegaHigh(n)!
      let nLines: [Int] = Array(coderPartitionD5OmegaIter(n)!)
      let nextLines: [Int] = Array(coderPartitionD5OmegaIter(n + 1)!)
      XCTAssertTrue(nLines.contains(boundary))
      XCTAssertTrue(nextLines.contains(boundary))
    }
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_union_covers_table_wide_band
  func testCoderPartitionD5OmegaIterUnionCoversTableWideBand() {
    var seen = Set<Int>()
    for n in 1...32 {
      for omega in coderPartitionD5OmegaIter(n)! {
        seen.insert(omega)
      }
    }
    let expected: Set<Int> = Set(1...513)
    XCTAssertEqual(seen, expected)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_total_line_count_with_boundary_double_counting
  func testCoderPartitionD5OmegaIterTotalLineCountWithBoundaryDoubleCounting() {
    let total: Int = (1...32).map({ n in coderPartitionD5OmegaIter(n)!.count }).reduce(0, +)
    XCTAssertEqual(total, 544)
  }

  // upstream-test: src/psy.rs::coder_partition_d5_omega_iter_supports_step_seven_per_partition_fold
  func testCoderPartitionD5OmegaIterSupportsStepSevenPerPartitionFold() {
    for span in coderPartitionD5Spans() {
      let sum: Double = coderPartitionD5OmegaIter(span.index)!.map(Double.init).reduce(0, +)
      let nTerms = Double(span.omegaHigh - span.omegaLow + 1)
      let endpoints = Double(span.omegaLow) + Double(span.omegaHigh)
      let expected = endpoints * nTerms * 0.5
      XCTAssertTrue(abs((sum - expected)) < 1.0e-9)
    }
  }
}

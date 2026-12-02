import XCTest

@testable import OxideAVMP3

final class Model2TablesTests: XCTestCase {
  // upstream-test: src/psy.rs::table_d3_lengths_and_full_contiguous_line_coverage
  func testTableD3LengthsAndFullContiguousLineCoverage() {
    XCTAssertEqual(MODEL2_PARTITION_D3A.count, 49)
    XCTAssertEqual(MODEL2_PARTITION_D3B.count, 57)
    XCTAssertEqual(MODEL2_PARTITION_D3C.count, 58)
    for fs in ALL_RATES {
      let t = fs.partitions
      XCTAssertEqual(t[0].wlow, 1)
      XCTAssertEqual(t[t.count - 1].whigh, 513)
      for (_, w) in neighboringPairs(t).enumerated() {
        XCTAssertTrue(w[0].wlow <= w[0].whigh)
        XCTAssertEqual(w[1].wlow, w[0].whigh + 1)
      }
    }
  }

  // upstream-test: src/psy.rs::table_d3_columns_are_well_formed
  func testTableD3ColumnsAreWellFormed() {
    for fs in ALL_RATES {
      let t = fs.partitions
      XCTAssertEqual(t[0].bval, 0.00)
      for (_, w) in neighboringPairs(t).enumerated() {
        XCTAssertTrue(w[0].bval < w[1].bval)
        XCTAssertTrue(w[0].tmnDB <= w[1].tmnDB)
      }
      for e in t {
        XCTAssertTrue([0.0, 4.4, 4.5, 3.5, 7.0, 10.0, 15.0, 17.0, 20.0].contains(e.minvalDB))
      }
      XCTAssertEqual(t[0].tmnDB, 24.5)
      XCTAssertTrue(t[t.count - 1].tmnDB <= 40.3)
    }
  }

  // upstream-test: src/psy.rs::table_d3_spot_rows_match_renders
  func testTableD3SpotRowsMatchRenders() {
    let r15 = MODEL2_PARTITION_D3A[14]
    XCTAssertTrue((r15.wlow, r15.whigh) == (42, 45))
    XCTAssertTrue((r15.bval, r15.minvalDB, r15.tmnDB) == (10.28, 4.4, 24.8))
    let a49 = MODEL2_PARTITION_D3A[48]
    XCTAssertTrue((a49.wlow, a49.whigh, a49.bval) == (497, 513, 24.07))
    XCTAssertTrue((a49.minvalDB, a49.tmnDB) == (4.5, 38.6))
    let b57 = MODEL2_PARTITION_D3B[56]
    XCTAssertTrue((b57.wlow, b57.whigh, b57.bval) == (470, 513, 25.33))
    XCTAssertTrue((b57.minvalDB, b57.tmnDB) == (3.5, 39.8))
    let c58 = MODEL2_PARTITION_D3C[57]
    XCTAssertTrue((c58.wlow, c58.whigh, c58.bval) == (508, 513, 25.81))
    XCTAssertTrue((c58.minvalDB, c58.tmnDB) == (3.5, 40.3))
    XCTAssertTrue(Array(MODEL2_PARTITION_D3B[..<16]).allSatisfy({ e in e.wlow == e.whigh }))
    XCTAssertEqual(MODEL2_PARTITION_D3B[16].whigh, 19)
    XCTAssertTrue(Array(MODEL2_PARTITION_D3C[..<17]).allSatisfy({ e in e.wlow == e.whigh }))
    XCTAssertEqual(MODEL2_PARTITION_D3C[17].whigh, 20)
  }

  // upstream-test: src/psy.rs::table_d3_bval_consistent_with_d1_bark_column
  func testTableD3BvalConsistentWithD1BarkColumn() {
    for fs in ALL_RATES {
      let d1 = model1ThresholdTable(MPEGLayer.layerII, fs)!
      let lastLine = model1D1LineForIndex(MPEGLayer.layerII, fs, Int(d1.count))!
      for e in fs.partitions {
        if e.whigh > lastLine {
          continue
        }
        let zLo = model1D1EntryForLine(MPEGLayer.layerII, fs, e.wlow)!.zBark
        let zHi = model1D1EntryForLine(MPEGLayer.layerII, fs, e.whigh)!.zBark
        XCTAssertTrue(zLo - 0.5 <= e.bval && e.bval <= zHi + 0.5)
      }
    }
  }

  // upstream-test: src/psy.rs::model2_bval_extracts_partition_bval_column
  func testModel2BvalExtractsPartitionBvalColumn() {
    for fs in ALL_RATES {
      let bval = fs.partitionBarkValues
      let t = fs.partitions
      XCTAssertEqual(bval.count, t.count)
      XCTAssertTrue(zip(bval, t).allSatisfy({ (b, e) in b == e.bval }))
      XCTAssertTrue((model2StepFSpread(Array(repeating: 1.0, count: bval.count), bval) != nil))
    }
  }

  // upstream-test: src/psy.rs::model2_partition_index_for_line_covers_and_bounds
  func testModel2PartitionIndexForLineCoversAndBounds() {
    for fs in ALL_RATES {
      let t = fs.partitions
      XCTAssertEqual(fs.partitionIndex(for: 0), nil)
      XCTAssertEqual(fs.partitionIndex(for: 514), nil)
      XCTAssertEqual(fs.partitionIndex(for: 1), 1)
      XCTAssertEqual(fs.partitionIndex(for: 513), Int(t.count))
      for (i, e) in t.enumerated() {
        for line in [e.wlow, e.whigh] {
          XCTAssertEqual(fs.partitionIndex(for: line), Int(i) + 1)
        }
      }
    }
  }

  // upstream-test: src/psy.rs::table_d4_lengths_and_coverage_with_printed_quirks
  func testTableD4LengthsAndCoverageWithPrintedQuirks() {
    XCTAssertEqual(MODEL2_ABSTHR_D4A.count, 132)
    XCTAssertEqual(MODEL2_ABSTHR_D4B.count, 130)
    XCTAssertEqual(MODEL2_ABSTHR_D4C.count, 126)
    for (fs, last) in [
      (AnnexDSamplingRate.hz32000, 480), (AnnexDSamplingRate.hz44100, 464),
      (AnnexDSamplingRate.hz48000, 428),
    ] {
      let t = fs.absoluteThresholds
      XCTAssertEqual(t[0].lower, 1)
      XCTAssertEqual(t[t.count - 1].higher, last)
      for (_, w) in neighboringPairs(t).enumerated() {
        XCTAssertTrue(w[0].lower <= w[0].higher)
        if fs == AnnexDSamplingRate.hz32000 && w[0].higher == 57 && w[0].lower == 57 {
          XCTAssertEqual(w[1].lower, 59)
          continue
        }
        XCTAssertEqual(w[1].lower, w[0].higher + 1)
      }
    }
    let quirk = MODEL2_ABSTHR_D4C.first(where: { e in e.lower == 329 })!
    XCTAssertTrue((quirk.higher, quirk.absthrDB) == (332, 61.94))
  }

  // upstream-test: src/psy.rs::model2_absthr_for_line_lookup_and_printed_gap
  func testModel2AbsthrForLineLookupAndPrintedGap() {
    for fs in ALL_RATES {
      XCTAssertEqual(fs.absoluteThreshold(for: 0), nil)
      XCTAssertEqual(fs.absoluteThreshold(for: 481), nil)
    }
    XCTAssertEqual(AnnexDSamplingRate.hz32000.absoluteThreshold(for: 1), 58.23)
    XCTAssertEqual(AnnexDSamplingRate.hz44100.absoluteThreshold(for: 1), 45.05)
    XCTAssertEqual(AnnexDSamplingRate.hz48000.absoluteThreshold(for: 1), 42.10)
    XCTAssertEqual(AnnexDSamplingRate.hz32000.absoluteThreshold(for: 99), -4.82)
    XCTAssertEqual(AnnexDSamplingRate.hz44100.absoluteThreshold(for: 464), 69.13)
    XCTAssertEqual(AnnexDSamplingRate.hz48000.absoluteThreshold(for: 330), 61.94)
    XCTAssertEqual(AnnexDSamplingRate.hz32000.absoluteThreshold(for: 58), nil)
    XCTAssertEqual(AnnexDSamplingRate.hz32000.absoluteThreshold(for: 57), 0.55)
    XCTAssertEqual(AnnexDSamplingRate.hz44100.absoluteThreshold(for: 58), -2.63)
  }

  // upstream-test: src/psy.rs::table_d4_agrees_with_layer2_d1_ltq_on_shared_lines
  func testTableD4AgreesWithLayer2D1LtqOnSharedLines() {
    var mismatches: [(AnnexDSamplingRate, Int, Double, Double)] = []
    for fs in ALL_RATES {
      let d1 = model1ThresholdTable(MPEGLayer.layerII, fs)!
      var ltqByLine = [Int: Double]()
      for i in 1...Int(d1.count) {
        let line = model1D1LineForIndex(MPEGLayer.layerII, fs, i)!
        ltqByLine[line] = d1[Int(i) - 1].ltqDB
      }
      for e in fs.absoluteThresholds {
        guard let ltq = ltqByLine[e.higher] else {
          continue
        }
        if e.absthrDB != ltq {
          mismatches.append((fs, e.higher, e.absthrDB, ltq))
        }
      }
      if fs == AnnexDSamplingRate.hz32000 {
        XCTAssertEqual(ltqByLine[58], 0.55)
      }
    }
    var expected = [
      (AnnexDSamplingRate.hz32000, 480, 51.03, 51.04),
      (AnnexDSamplingRate.hz44100, 52, -1.37, -1.38),
      (AnnexDSamplingRate.hz44100, 104, -1.33, -1.32),
      (AnnexDSamplingRate.hz44100, 148, 2.45, 2.46),
      (AnnexDSamplingRate.hz44100, 256, 15.30, 15.31),
      (AnnexDSamplingRate.hz44100, 272, 19.33, 19.34),
      (AnnexDSamplingRate.hz44100, 312, 33.04, 33.05),
      (AnnexDSamplingRate.hz44100, 320, 36.51, 36.52),
      (AnnexDSamplingRate.hz44100, 328, 40.24, 40.25),
      (AnnexDSamplingRate.hz44100, 336, 44.26, 44.27),
      (AnnexDSamplingRate.hz44100, 344, 48.58, 48.59),
      (AnnexDSamplingRate.hz44100, 352, 53.21, 53.22),
      (AnnexDSamplingRate.hz44100, 360, 58.17, 58.18),
      (AnnexDSamplingRate.hz44100, 368, 63.48, 63.49),
    ]
    expected.append(
      contentsOf: stride(from: (376...464).lowerBound, through: (376...464).upperBound, by: 8).map({
        l in (AnnexDSamplingRate.hz44100, l, 69.13, 68.00)
      }))
    XCTAssertTrue(mismatches.elementsEqual(expected, by: ==))
  }
}

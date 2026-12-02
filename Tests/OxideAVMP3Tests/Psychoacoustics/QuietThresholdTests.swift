import XCTest

@testable import OxideAVMP3

final class QuietThresholdTests: XCTestCase {
  // upstream-test: src/psy.rs::uniform_fills_every_cell
  func testUniformFillsEveryCell() {
    let x = XminThresholds.uniform(1.5)
    XCTAssertTrue(x.long.allSatisfy({ v in v == 1.5 }))
    for row in x.short {
      XCTAssertTrue(row.allSatisfy({ v in v == 1.5 }))
    }
    XCTAssertTrue(x.mixedLong.allSatisfy({ v in v == 1.5 }))
    for row in x.mixedShort {
      XCTAssertTrue(row.allSatisfy({ v in v == 1.5 }))
    }
  }

  // upstream-test: src/psy.rs::ltq_anchors_recovered_exactly
  func testLtqAnchorsRecoveredExactly() {
    let pairs = [
      (62.5, 33.44), (125.0, 19.20), (187.5, 13.87), (250.0, 11.01), (312.5, 9.20), (3375.0, -4.97),
      (15000.0, 51.04),
    ]
    for (hz, expectDB) in pairs {
      let got = XminThresholds.quietThresholdDB(at: hz)
      XCTAssertTrue(abs((got - expectDB)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::ltq_flat_clip_below_first_anchor
  func testLtqFlatClipBelowFirstAnchor() {
    XCTAssertEqual(XminThresholds.quietThresholdDB(at: 10.0), 33.44)
    XCTAssertEqual(XminThresholds.quietThresholdDB(at: 50.0), 33.44)
    XCTAssertEqual(XminThresholds.quietThresholdDB(at: 62.5), 33.44)
  }

  // upstream-test: src/psy.rs::ltq_flat_clip_above_last_anchor
  func testLtqFlatClipAboveLastAnchor() {
    XCTAssertEqual(XminThresholds.quietThresholdDB(at: 15000.0), 51.04)
    XCTAssertEqual(XminThresholds.quietThresholdDB(at: 20000.0), 51.04)
  }

  // upstream-test: src/psy.rs::ltq_monotone_in_log_segment
  func testLtqMonotoneInLogSegment() {
    let midLf = (log10(62.5) + log10(125.0)) * 0.5
    let midHz = Foundation.pow((10.0), midLf)
    let v = XminThresholds.quietThresholdDB(at: midHz)
    XCTAssertTrue(v < 33.44 && v > 19.20)
  }

  // upstream-test: src/psy.rs::db_to_xfsf_energy_is_monotone
  func testDbToXfsfEnergyIsMonotone() {
    let lo = dbToXfsfEnergy(-10.0)
    let mid = dbToXfsfEnergy(0.0)
    let hi = dbToXfsfEnergy(20.0)
    XCTAssertTrue(lo < mid)
    XCTAssertTrue(mid < hi)
  }

  // upstream-test: src/psy.rs::db_to_xfsf_energy_zero_db_is_default_scale
  func testDbToXfsfEnergyZeroDBIsDefaultScale() {
    let v = dbToXfsfEnergy(0.0)
    XCTAssertTrue(abs((v - DEFAULT_XMIN_DB_TO_OUTER_LOOP_SCALE)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_long_high_bitrate_applies_offset
  func testThresholdInQuietLongHighBitrateAppliesOffset() {
    let high = XminThresholds.thresholdInQuietLong(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128,
      shortUniformFallback: 1e6)
    let low = XminThresholds.thresholdInQuietLong(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 64,
      shortUniformFallback: 1e6)
    for sfb in 0..<21 {
      XCTAssertTrue(high.long[sfb] < low.long[sfb])
      let ratio = low.long[sfb] / high.long[sfb]
      XCTAssertTrue(abs((ratio - Foundation.pow(10.0, 12.0 / 10.0))) < 1.0e-6)
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_long_band_shape_is_bowl
  func testThresholdInQuietLongBandShapeIsBowl() {
    let x = XminThresholds.thresholdInQuietLong(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128,
      shortUniformFallback: 1e6)
    let bass = x.long[0]
    let (minSfb, minV) = x.long.enumerated().min { $0.1 < $1.1 }!
    XCTAssertTrue(bass > minV)
    let treble = x.long[21 - 1]
    XCTAssertTrue(treble > minV)
    XCTAssertTrue((1..<21 - 1).contains(minSfb))
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_short_cells_are_uniform_fallback
  func testThresholdInQuietShortCellsAreUniformFallback() {
    let x = XminThresholds.thresholdInQuietLong(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128,
      shortUniformFallback: 1e6)
    for row in x.short {
      for v in row {
        XCTAssertEqual(v, 1e6)
      }
    }
    for row in x.mixedShort {
      for v in row {
        XCTAssertEqual(v, 1e6)
      }
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_long_cells_match_threshold_in_quiet_long
  func testThresholdInQuietLongCellsMatchThresholdInQuietLong() {
    let both = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128)
    let longOnly = XminThresholds.thresholdInQuietLong(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128,
      shortUniformFallback: 1e6)
    for sfb in 0..<21 {
      XCTAssertTrue(abs((both.long[sfb] - longOnly.long[sfb])) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_short_cells_share_per_band_value_across_windows
  func testThresholdInQuietShortCellsSharePerBandValueAcrossWindows() {
    let x = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128)
    for (_, row) in x.short.enumerated().prefix(12) {
      let w0 = row[0]
      for (_, v) in row.enumerated().prefix(3).dropFirst(1) {
        XCTAssertTrue(abs((v - w0)) < 1.0e-12)
      }
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_short_high_bitrate_applies_offset
  func testThresholdInQuietShortHighBitrateAppliesOffset() {
    let high = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128)
    let low = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 64)
    for sfb in 0..<12 {
      let ratio = low.short[sfb][0] / high.short[sfb][0]
      XCTAssertTrue(abs((ratio - Foundation.pow(10.0, 12.0 / 10.0))) < 1.0e-6)
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_short_band_shape_is_bowl
  func testThresholdInQuietShortBandShapeIsBowl() {
    let x = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128)
    let bass = x.short[0][0]
    let treble = x.short[12 - 1][0]
    let (minSfb, minV) = x.short.enumerated().map({ (sfb, row) in (sfb, row[0]) }).min {
      $0.1 < $1.1
    }!
    XCTAssertTrue(bass > minV)
    XCTAssertTrue(treble > minV)
    XCTAssertTrue((1..<12 - 1).contains(minSfb))
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_mixed_short_matches_short
  func testThresholdInQuietMixedShortMatchesShort() {
    let x = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128)
    for sfb in 0..<12 {
      for win in 0..<3 {
        XCTAssertTrue(abs((x.mixedShort[sfb][win] - x.short[sfb][win])) < 1.0e-12)
      }
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_with_offset_db_recovers_spec_high_bitrate_path
  func testThresholdInQuietWithOffsetDBRecoversSpecHighBitratePath() {
    let custom = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, offsetDB: -12.0)
    let spec = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 128)
    for sfb in 0..<21 {
      XCTAssertTrue(abs((custom.long[sfb] - spec.long[sfb])) < 1.0e-9)
      XCTAssertTrue(abs((custom.mixedLong[sfb] - spec.mixedLong[sfb])) < 1.0e-9)
    }
    for sfb in 0..<12 {
      for win in 0..<3 {
        XCTAssertTrue(abs((custom.short[sfb][win] - spec.short[sfb][win])) < 1.0e-9)
        XCTAssertTrue(abs((custom.mixedShort[sfb][win] - spec.mixedShort[sfb][win])) < 1.0e-9)
      }
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_with_offset_db_recovers_spec_low_bitrate_path
  func testThresholdInQuietWithOffsetDBRecoversSpecLowBitratePath() {
    let custom = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, offsetDB: 0.0)
    let spec = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, bitrateKbpsPerChannel: 64)
    for sfb in 0..<21 {
      XCTAssertTrue(abs((custom.long[sfb] - spec.long[sfb])) < 1.0e-9)
    }
    for sfb in 0..<12 {
      for win in 0..<3 {
        XCTAssertTrue(abs((custom.short[sfb][win] - spec.short[sfb][win])) < 1.0e-9)
      }
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_with_offset_db_tightens_below_spec_minus12
  func testThresholdInQuietWithOffsetDBTightensBelowSpecMinus12() {
    let spec = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, offsetDB: -12.0)
    let tighter = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, offsetDB: -24.0)
    let expectedRatio = Foundation.pow(10.0, -12.0 / 10.0)
    for sfb in 0..<21 {
      let ratio = tighter.long[sfb] / spec.long[sfb]
      XCTAssertTrue(abs((ratio - expectedRatio)) < 1.0e-9)
    }
    for sfb in 0..<12 {
      let ratio = tighter.short[sfb][0] / spec.short[sfb][0]
      XCTAssertTrue(abs((ratio - expectedRatio)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_with_offset_db_loosens_above_zero
  func testThresholdInQuietWithOffsetDBLoosensAboveZero() {
    let spec = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, offsetDB: 0.0)
    let looser = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, offsetDB: 6.0)
    let expectedRatio = Foundation.pow(10.0, 6.0 / 10.0)
    for sfb in 0..<21 {
      let ratio = looser.long[sfb] / spec.long[sfb]
      XCTAssertTrue(abs((ratio - expectedRatio)) < 1.0e-6)
    }
  }

  // upstream-test: src/psy.rs::threshold_in_quiet_with_offset_db_preserves_bowl_shape
  func testThresholdInQuietWithOffsetDBPreservesBowlShape() {
    let x = XminThresholds.thresholdInQuiet(
      sampleRate: 44_100, version: MPEGVersion.mpeg1, offsetDB: -30.0)
    let bass = x.long[0]
    let treble = x.long[21 - 1]
    let (minSfb, minV) = x.long.enumerated().min { $0.1 < $1.1 }!
    XCTAssertTrue(bass > minV)
    XCTAssertTrue(treble > minV)
    XCTAssertTrue((1..<21 - 1).contains(minSfb))
  }

  // upstream-test: src/psy.rs::xmin_from_layer3_granule_preserves_ordering_and_scale
  func testXminFromLayer3GranulePreservesOrderingAndScale() {
    let thm: [Double] = Array((0..<21).map({ i in pow(10.0, Double(Int(i) % 7)) }))
    let thmShortOne: [Double] = Array((0..<12).map({ i in pow(10.0, Double(Int(i) % 5)) }))
    let granule = Model2Layer3Granule(
      pe: 0.0, attack: false, en: Array(repeating: 1.0, count: 21), thm: thm,
      ratio: Array(repeating: 1.0, count: 21), thmShort: [thmShortOne, thmShortOne, thmShortOne],
      ratioShort: [
        Array(repeating: 1.0, count: 12), Array(repeating: 1.0, count: 12),
        Array(repeating: 1.0, count: 12),
      ])
    let x = XminThresholds.fromLayer3Granule(granule)
    XCTAssertTrue(x.long.allSatisfy({ v in v.isFinite && v > 0.0 }))
    for row in x.short {
      XCTAssertTrue(row.allSatisfy({ v in v.isFinite && v > 0.0 }))
    }
    for i in 0..<21 {
      for j in 0..<21 {
        let lhs = x.long[i] / x.long[j]
        let rhs = thm[i] / thm[j]
        XCTAssertTrue(abs((lhs - rhs)) <= 1e-9 * max(rhs, 1.0))
      }
    }
    for w in 0..<3 {
      for sfb in 0..<12 {
        let lhs = x.short[sfb][w] / x.short[0][w]
        let rhs = thmShortOne[sfb] / thmShortOne[0]
        XCTAssertTrue(abs((lhs - rhs)) <= 1e-9 * max(rhs, 1.0))
      }
    }
    var all: [Double] = thm
    for _ in 0..<3 {
      all.append(contentsOf: thmShortOne)
    }
    let srcGeo = exp((all.map({ v in log(v) }).reduce(0, +) / Double(all.count)))
    let scale = 1e6 / srcGeo
    XCTAssertTrue(abs((x.long[0] - thm[0] * scale)) <= 1e-3 * max((thm[0] * scale), 1.0))
    XCTAssertEqual(x.mixedLong, x.long)
    XCTAssertEqual(x.mixedShort, x.short)
  }

  // upstream-test: src/psy.rs::xmin_from_layer3_granule_offset_db_translates_anchor_preserving_shape
  func testXminFromLayer3GranuleOffsetDBTranslatesAnchorPreservingShape() {
    let thm: [Double] = Array((0..<21).map({ i in pow(10.0, Double(Int(i) % 7)) }))
    let thmShortOne: [Double] = Array((0..<12).map({ i in pow(10.0, Double(Int(i) % 5)) }))
    let granule = Model2Layer3Granule(
      pe: 0.0, attack: false, en: Array(repeating: 1.0, count: 21), thm: thm,
      ratio: Array(repeating: 1.0, count: 21), thmShort: [thmShortOne, thmShortOne, thmShortOne],
      ratioShort: [
        Array(repeating: 1.0, count: 12), Array(repeating: 1.0, count: 12),
        Array(repeating: 1.0, count: 12),
      ])
    let base = XminThresholds.fromLayer3Granule(granule)
    let zero = XminThresholds.fromLayer3Granule(granule, offsetDB: 0.0)
    XCTAssertEqual(base.long, zero.long)
    XCTAssertEqual(base.short, zero.short)
    let tight = XminThresholds.fromLayer3Granule(granule, offsetDB: -12.0)
    let loose = XminThresholds.fromLayer3Granule(granule, offsetDB: 6.0)
    let expTight = Foundation.pow(10.0, -12.0 / 10.0)
    let expLoose = Foundation.pow(10.0, 6.0 / 10.0)
    for sfb in 0..<21 {
      XCTAssertTrue(tight.long[sfb] < base.long[sfb])
      XCTAssertTrue(loose.long[sfb] > base.long[sfb])
      let rt = tight.long[sfb] / base.long[sfb]
      let rl = loose.long[sfb] / base.long[sfb]
      XCTAssertTrue(abs((rt - expTight)) <= 1e-9 * expTight)
      XCTAssertTrue(abs((rl - expLoose)) <= 1e-9 * expLoose)
    }
  }

  // upstream-test: src/psy.rs::xmin_from_layer3_granule_handles_silence_and_zero_bands
  func testXminFromLayer3GranuleHandlesSilenceAndZeroBands() {
    let silent = Model2Layer3Granule(
      pe: 0.0, attack: false, en: Array(repeating: 0.0, count: 21),
      thm: Array(repeating: 0.0, count: 21), ratio: Array(repeating: 0.0, count: 21),
      thmShort: [
        Array(repeating: 0.0, count: 12), Array(repeating: 0.0, count: 12),
        Array(repeating: 0.0, count: 12),
      ],
      ratioShort: [
        Array(repeating: 0.0, count: 12), Array(repeating: 0.0, count: 12),
        Array(repeating: 0.0, count: 12),
      ])
    let x = XminThresholds.fromLayer3Granule(silent)
    let u = XminThresholds.uniform(1e6)
    XCTAssertEqual(x.long, u.long)
    XCTAssertEqual(x.short, u.short)
    XCTAssertEqual(x.mixedLong, u.mixedLong)
    XCTAssertEqual(x.mixedShort, u.mixedShort)
    var thm = Array(repeating: 100.0, count: 21)
    thm[5] = 0.0
    let mixed = Model2Layer3Granule(
      pe: 0.0, attack: false, en: Array(repeating: 1.0, count: 21), thm: thm,
      ratio: Array(repeating: 1.0, count: 21),
      thmShort: [
        Array(repeating: 100.0, count: 12), Array(repeating: 100.0, count: 12),
        Array(repeating: 100.0, count: 12),
      ],
      ratioShort: [
        Array(repeating: 1.0, count: 12), Array(repeating: 1.0, count: 12),
        Array(repeating: 1.0, count: 12),
      ])
    let x2 = XminThresholds.fromLayer3Granule(mixed)
    XCTAssertTrue(x2.long[5] > 0.0)
    XCTAssertTrue(abs((x2.long[5] - x2.long[0])) <= 1e-6 * x2.long[0])
  }
}

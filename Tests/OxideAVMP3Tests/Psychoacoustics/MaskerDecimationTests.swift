import XCTest

@testable import OxideAVMP3

final class MaskerDecimationTests: XCTestCase {
  // upstream-test: src/psy.rs::step7_window_constants_match_spec_text
  func testStep7WindowConstantsMatchSpecText() {
    XCTAssertTrue(abs((STEP7_NEARBY_MASKER_DZ_LO_FROM_LINE - (-8.0))) < 1.0e-12)
    XCTAssertTrue(abs((STEP7_NEARBY_MASKER_DZ_HI_FROM_LINE - 3.0)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::step7_window_includes_in_range_masker
  func testStep7WindowIncludesInRangeMasker() {
    let m = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 60.0)
    XCTAssertTrue(maskerInStep7WindowOfLine(m, 5.0))
    XCTAssertTrue(maskerInStep7WindowOfLine(m, 3.0))
    XCTAssertTrue(maskerInStep7WindowOfLine(m, 10.0))
  }

  // upstream-test: src/psy.rs::step7_window_high_edge_inclusive
  func testStep7WindowHighEdgeInclusive() {
    let m = Masker(kind: MaskerKind.tonal, zBark: 8.0, splDB: 60.0)
    XCTAssertTrue(maskerInStep7WindowOfLine(m, 5.0))
    let dz = 5.0 - 8.0
    XCTAssertEqual(dz, -3.0)
    XCTAssertTrue((maskingFunctionVf(dz, 60.0) != nil))
  }

  // upstream-test: src/psy.rs::step7_window_high_edge_just_above_excluded
  func testStep7WindowHighEdgeJustAboveExcluded() {
    let m = Masker(kind: MaskerKind.tonal, zBark: 8.0001, splDB: 60.0)
    XCTAssertTrue(!maskerInStep7WindowOfLine(m, 5.0))
  }

  // upstream-test: src/psy.rs::step7_window_low_edge_exclusive
  func testStep7WindowLowEdgeExclusive() {
    let m = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 60.0)
    XCTAssertTrue(!maskerInStep7WindowOfLine(m, 13.0))
    let dz = 13.0 - 5.0
    XCTAssertEqual(dz, 8.0)
    XCTAssertTrue((maskingFunctionVf(dz, 60.0) == nil))
  }

  // upstream-test: src/psy.rs::step7_window_low_edge_just_above_included
  func testStep7WindowLowEdgeJustAboveIncluded() {
    let m = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 60.0)
    XCTAssertTrue(maskerInStep7WindowOfLine(m, 12.999))
  }

  // upstream-test: src/psy.rs::step7_window_matches_individual_threshold_some_set
  func testStep7WindowMatchesIndividualThresholdSomeSet() {
    let zI = 10.0
    var sweepZ = -2.0
    while sweepZ < 20.0 {
      let m = Masker(kind: MaskerKind.nonTonal, zBark: sweepZ, splDB: 50.0)
      let predicate = maskerInStep7WindowOfLine(m, zI)
      let lt = individualMaskingThresholdDB(m, zI)
      XCTAssertEqual(predicate, (lt != nil))
      sweepZ += 0.25
    }
  }

  // upstream-test: src/psy.rs::step7_window_pre_filter_preserves_global_threshold_value
  func testStep7WindowPreFilterPreservesGlobalThresholdValue() {
    let zI = 8.0
    let ltqDB = -3.0
    let maskers = [
      Masker(kind: MaskerKind.tonal, zBark: 7.5, splDB: 65.0),
      Masker(kind: MaskerKind.nonTonal, zBark: 9.5, splDB: 55.0),
      Masker(kind: MaskerKind.tonal, zBark: -5.0, splDB: 90.0),
      Masker(kind: MaskerKind.nonTonal, zBark: 20.0, splDB: 90.0),
    ]
    let full = globalMaskingThresholdDB(maskers, zI, ltqDB)
    let filtered: [Masker] = Array(maskers.filter({ m in maskerInStep7WindowOfLine(m, zI) }))
    XCTAssertEqual(filtered.count, 2)
    let after = globalMaskingThresholdDB(filtered, zI, ltqDB)
    XCTAssertTrue(abs((full - after)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::step5a_keeps_masker_above_ltq
  func testStep5aKeepsMaskerAboveLtq() {
    let mTonal = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 40.0)
    XCTAssertTrue(maskerAboveThresholdInQuiet(mTonal, 20.0))
    let mNt = Masker(kind: MaskerKind.nonTonal, zBark: 5.0, splDB: 40.0)
    XCTAssertTrue(maskerAboveThresholdInQuiet(mNt, 20.0))
  }

  // upstream-test: src/psy.rs::step5a_drops_masker_below_ltq
  func testStep5aDropsMaskerBelowLtq() {
    let mTonal = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 10.0)
    XCTAssertTrue(!maskerAboveThresholdInQuiet(mTonal, 20.0))
    let mNt = Masker(kind: MaskerKind.nonTonal, zBark: 5.0, splDB: -5.0)
    XCTAssertTrue(!maskerAboveThresholdInQuiet(mNt, 0.0))
  }

  // upstream-test: src/psy.rs::step5a_keeps_masker_at_ltq_inclusive
  func testStep5aKeepsMaskerAtLtqInclusive() {
    let m = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 20.0)
    XCTAssertTrue(maskerAboveThresholdInQuiet(m, 20.0))
  }

  // upstream-test: src/psy.rs::step5b_window_constant_is_half_bark
  func testStep5bWindowConstantIsHalfBark() {
    XCTAssertTrue(abs((STEP5_TONAL_DECIMATION_WINDOW_BARK - 0.5)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::step5b_empty_input_returns_empty
  func testStep5bEmptyInputReturnsEmpty() {
    let out = decimateTonalWithinHalfBark([])
    XCTAssertTrue(out.isEmpty)
  }

  // upstream-test: src/psy.rs::step5b_singleton_passes_through
  func testStep5bSingletonPassesThrough() {
    let m = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 60.0)
    let out = decimateTonalWithinHalfBark([m])
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0], m)
  }

  // upstream-test: src/psy.rs::step5b_pair_within_window_keeps_loudest
  func testStep5bPairWithinWindowKeepsLoudest() {
    let quiet = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 40.0)
    let loud = Masker(kind: MaskerKind.tonal, zBark: 5.3, splDB: 70.0)
    let out = decimateTonalWithinHalfBark([quiet, loud])
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0], loud)
  }

  // upstream-test: src/psy.rs::step5b_pair_at_exact_half_bark_both_survive
  func testStep5bPairAtExactHalfBarkBothSurvive() {
    let a = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 40.0)
    let b = Masker(kind: MaskerKind.tonal, zBark: 5.5, splDB: 70.0)
    let out = decimateTonalWithinHalfBark([a, b])
    XCTAssertEqual(out.count, 2)
    XCTAssertEqual(out[0], a)
    XCTAssertEqual(out[1], b)
  }

  // upstream-test: src/psy.rs::step5b_pair_outside_window_both_survive
  func testStep5bPairOutsideWindowBothSurvive() {
    let a = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 60.0)
    let b = Masker(kind: MaskerKind.tonal, zBark: 6.0, splDB: 50.0)
    let out = decimateTonalWithinHalfBark([a, b])
    XCTAssertEqual(out.count, 2)
  }

  // upstream-test: src/psy.rs::step5b_non_tonal_passes_through_unchanged
  func testStep5bNonTonalPassesThroughUnchanged() {
    let a = Masker(kind: MaskerKind.nonTonal, zBark: 5.0, splDB: 40.0)
    let b = Masker(kind: MaskerKind.nonTonal, zBark: 5.1, splDB: 70.0)
    let out = decimateTonalWithinHalfBark([a, b])
    XCTAssertEqual(out.count, 2)
    XCTAssertEqual(out[0], a)
    XCTAssertEqual(out[1], b)
  }

  // upstream-test: src/psy.rs::step5b_cluster_of_three_keeps_only_loudest
  func testStep5bClusterOfThreeKeepsOnlyLoudest() {
    let q1 = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 40.0)
    let loud = Masker(kind: MaskerKind.tonal, zBark: 5.2, splDB: 80.0)
    let q2 = Masker(kind: MaskerKind.tonal, zBark: 5.4, splDB: 55.0)
    let out = decimateTonalWithinHalfBark([q1, loud, q2])
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0], loud)
  }

  // upstream-test: src/psy.rs::step5b_two_separate_clusters_each_collapse_independently
  func testStep5bTwoSeparateClustersEachCollapseIndependently() {
    let a1 = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 50.0)
    let a2Loud = Masker(kind: MaskerKind.tonal, zBark: 5.2, splDB: 75.0)
    let b1 = Masker(kind: MaskerKind.tonal, zBark: 6.0, splDB: 60.0)
    let b2Loud = Masker(kind: MaskerKind.tonal, zBark: 6.1, splDB: 65.0)
    let out = decimateTonalWithinHalfBark([a1, a2Loud, b1, b2Loud])
    XCTAssertEqual(out.count, 2)
    XCTAssertEqual(out[0], a2Loud)
    XCTAssertEqual(out[1], b2Loud)
  }

  // upstream-test: src/psy.rs::step5b_ties_resolve_to_first_encountered
  func testStep5bTiesResolveToFirstEncountered() {
    let first = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 60.0)
    let second = Masker(kind: MaskerKind.tonal, zBark: 5.3, splDB: 60.0)
    let out = decimateTonalWithinHalfBark([first, second])
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0], first)
  }

  // upstream-test: src/psy.rs::step5b_unsorted_input_still_clusters_correctly
  func testStep5bUnsortedInputStillClustersCorrectly() {
    let loud = Masker(kind: MaskerKind.tonal, zBark: 5.2, splDB: 80.0)
    let quietA = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 40.0)
    let quietB = Masker(kind: MaskerKind.tonal, zBark: 5.4, splDB: 50.0)
    let out = decimateTonalWithinHalfBark([loud, quietA, quietB])
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0], loud)
  }

  // upstream-test: src/psy.rs::step5b_mixed_tonal_and_non_tonal_preserves_non_tonal_in_place
  func testStep5bMixedTonalAndNonTonalPreservesNonTonalInPlace() {
    let ntLow = Masker(kind: MaskerKind.nonTonal, zBark: 3.0, splDB: 30.0)
    let tQuiet = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 40.0)
    let tLoud = Masker(kind: MaskerKind.tonal, zBark: 5.2, splDB: 70.0)
    let ntHigh = Masker(kind: MaskerKind.nonTonal, zBark: 7.0, splDB: 35.0)
    let out = decimateTonalWithinHalfBark([ntLow, tQuiet, tLoud, ntHigh])
    XCTAssertEqual(out.count, 3)
    XCTAssertEqual(out[0], ntLow)
    XCTAssertEqual(out[1], tLoud)
    XCTAssertEqual(out[2], ntHigh)
  }

  // upstream-test: src/psy.rs::step5_composes_a_then_b
  func testStep5ComposesAThenB() {
    let ltqDB = 20.0
    let quietBelow = Masker(kind: MaskerKind.tonal, zBark: 4.0, splDB: 10.0)
    let clusterQuiet = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 40.0)
    let clusterLoud = Masker(kind: MaskerKind.tonal, zBark: 5.3, splDB: 70.0)
    let isolated = Masker(kind: MaskerKind.tonal, zBark: 8.0, splDB: 60.0)
    let nonTonal = Masker(kind: MaskerKind.nonTonal, zBark: 10.0, splDB: 50.0)
    let src = [quietBelow, clusterQuiet, clusterLoud, isolated, nonTonal]
    let afterA: [Masker] = Array(src.filter({ m in maskerAboveThresholdInQuiet(m, ltqDB) }))
    XCTAssertEqual(afterA.count, 4)
    let afterB = decimateTonalWithinHalfBark(afterA)
    XCTAssertEqual(afterB.count, 3)
    XCTAssertEqual(afterB[0], clusterLoud)
    XCTAssertEqual(afterB[1], isolated)
    XCTAssertEqual(afterB[2], nonTonal)
  }

  // upstream-test: src/psy.rs::step5_then_step7_feeds_global_threshold_consistently
  func testStep5ThenStep7FeedsGlobalThresholdConsistently() {
    let zI = 5.3
    let ltqDB = 0.0
    let dropA = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 40.0)
    let keep = Masker(kind: MaskerKind.tonal, zBark: 5.3, splDB: 75.0)
    let belowLtq = Masker(kind: MaskerKind.tonal, zBark: 8.0, splDB: -10.0)
    let src = [dropA, keep, belowLtq]
    let afterA: [Masker] = Array(src.filter({ m in maskerAboveThresholdInQuiet(m, ltqDB) }))
    XCTAssertEqual(afterA.count, 2)
    let afterB = decimateTonalWithinHalfBark(afterA)
    XCTAssertEqual(afterB.count, 1)
    XCTAssertEqual(afterB[0], keep)
    let ltg = globalMaskingThresholdDB(afterB, zI, ltqDB)
    XCTAssertTrue(ltg > ltqDB + 30.0)
    let direct = globalMaskingThresholdDB([keep], zI, ltqDB)
    XCTAssertTrue(abs((ltg - direct)) < 1.0e-12)
  }
}

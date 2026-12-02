import XCTest

@testable import OxideAVMP3

final class IndividualMaskingTests: XCTestCase {
  // upstream-test: src/psy.rs::masking_index_tonal_recovers_spec_formula
  func testMaskingIndexTonalRecoversSpecFormula() {
    for zJ in [0.0, 5.0, 12.0, 20.0, 25.0] {
      let got = maskingIndexTonal(zJ)
      let expected = -1.525 - 0.275 * zJ - 4.5
      XCTAssertTrue(abs((got - expected)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::masking_index_non_tonal_recovers_spec_formula
  func testMaskingIndexNonTonalRecoversSpecFormula() {
    for zJ in [0.0, 5.0, 12.0, 20.0, 25.0] {
      let got = maskingIndexNonTonal(zJ)
      let expected = -1.525 - 0.175 * zJ - 0.5
      XCTAssertTrue(abs((got - expected)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::masking_index_tonal_below_non_tonal_at_same_z
  func testMaskingIndexTonalBelowNonTonalAtSameZ() {
    for zJ in [0.0, 5.0, 12.0, 20.0] {
      let tm = maskingIndexTonal(zJ)
      let nm = maskingIndexNonTonal(zJ)
      XCTAssertTrue(tm < nm)
    }
  }

  // upstream-test: src/psy.rs::masking_function_vf_out_of_range_returns_none
  func testMaskingFunctionVfOutOfRangeReturnsNone() {
    XCTAssertTrue((maskingFunctionVf(-3.0001, 60.0) == nil))
    XCTAssertTrue((maskingFunctionVf(-10.0, 60.0) == nil))
    XCTAssertTrue((maskingFunctionVf(8.0, 60.0) == nil))
    XCTAssertTrue((maskingFunctionVf(8.5, 60.0) == nil))
    XCTAssertTrue((maskingFunctionVf(-3.0, 60.0) != nil))
    XCTAssertTrue((maskingFunctionVf(7.999, 60.0) != nil))
  }

  // upstream-test: src/psy.rs::masking_function_vf_branch_far_left_lobe
  func testMaskingFunctionVfBranchFarLeftLobe() {
    let v = maskingFunctionVf(-3.0, 60.0)!
    XCTAssertTrue(abs((v - (-64.0))) < 1.0e-12)
    let v2 = maskingFunctionVf(-2.0, 80.0)!
    XCTAssertTrue(abs((v2 - (-55.0))) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::masking_function_vf_branch_near_left_lobe
  func testMaskingFunctionVfBranchNearLeftLobe() {
    let v = maskingFunctionVf(-1.0, 60.0)!
    XCTAssertTrue(abs((v - (-30.0))) < 1.0e-12)
    let v2 = maskingFunctionVf(-0.5, 60.0)!
    XCTAssertTrue(abs((v2 - (-15.0))) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::masking_function_vf_branch_near_right_lobe
  func testMaskingFunctionVfBranchNearRightLobe() {
    let v = maskingFunctionVf(0.0, 60.0)!
    XCTAssertTrue(abs(v) < 1.0e-12)
    let v2 = maskingFunctionVf(0.5, 60.0)!
    XCTAssertTrue(abs((v2 - (-8.5))) < 1.0e-12)
    let v3 = maskingFunctionVf(0.999, 60.0)!
    XCTAssertTrue(abs((v3 - (-17.0 * 0.999))) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::masking_function_vf_branch_far_right_lobe
  func testMaskingFunctionVfBranchFarRightLobe() {
    let v = maskingFunctionVf(1.0, 60.0)!
    XCTAssertTrue(abs((v - (-17.0))) < 1.0e-12)
    let v2 = maskingFunctionVf(2.0, 60.0)!
    XCTAssertTrue(abs((v2 - (-25.0))) < 1.0e-12)
    let v3 = maskingFunctionVf(5.0, 80.0)!
    XCTAssertTrue(abs((v3 - (-37.0))) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::masking_function_vf_continuous_at_dz_zero
  func testMaskingFunctionVfContinuousAtDzZero() {
    for x in [40.0, 60.0, 80.0, 100.0] {
      let left = maskingFunctionVf(-1.0e-12, x)!
      let at = maskingFunctionVf(0.0, x)!
      XCTAssertTrue(abs(left) < 1.0e-9)
      XCTAssertTrue(abs(at) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::individual_masking_threshold_db_tonal_at_self_is_spl_plus_av
  func testIndividualMaskingThresholdDBTonalAtSelfIsSplPlusAv() {
    let masker = Masker(kind: MaskerKind.tonal, zBark: 10.0, splDB: 80.0)
    let lt = individualMaskingThresholdDB(masker, 10.0)!
    let expected = 80.0 + maskingIndexTonal(10.0)
    XCTAssertTrue(abs((lt - expected)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::individual_masking_threshold_db_non_tonal_at_self_is_spl_plus_av
  func testIndividualMaskingThresholdDBNonTonalAtSelfIsSplPlusAv() {
    let masker = Masker(kind: MaskerKind.nonTonal, zBark: 10.0, splDB: 80.0)
    let lt = individualMaskingThresholdDB(masker, 10.0)!
    let expected = 80.0 + maskingIndexNonTonal(10.0)
    XCTAssertTrue(abs((lt - expected)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::individual_masking_threshold_db_returns_none_outside_window
  func testIndividualMaskingThresholdDBReturnsNoneOutsideWindow() {
    let masker = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 80.0)
    XCTAssertTrue((individualMaskingThresholdDB(masker, 14.0) == nil))
    XCTAssertTrue((individualMaskingThresholdDB(masker, 1.4) == nil))
  }

  // upstream-test: src/psy.rs::individual_masking_threshold_db_tonal_below_non_tonal_at_same_z
  func testIndividualMaskingThresholdDBTonalBelowNonTonalAtSameZ() {
    let zJ = 10.0
    let spl = 80.0
    let tm = Masker(kind: MaskerKind.tonal, zBark: zJ, splDB: spl)
    let nm = Masker(kind: MaskerKind.nonTonal, zBark: zJ, splDB: spl)
    for zI in [9.0, 10.0, 11.5, 14.0, 17.0] {
      let ltT = individualMaskingThresholdDB(tm, zI)!
      let ltN = individualMaskingThresholdDB(nm, zI)!
      XCTAssertTrue(ltT < ltN)
    }
  }

  // upstream-test: src/psy.rs::global_masking_threshold_db_no_maskers_is_ltq
  func testGlobalMaskingThresholdDBNoMaskersIsLtq() {
    let ltg = globalMaskingThresholdDB([], 10.0, -5.0)
    XCTAssertTrue(abs((ltg - (-5.0))) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::global_masking_threshold_db_distant_masker_drops_to_ltq
  func testGlobalMaskingThresholdDBDistantMaskerDropsToLtq() {
    let masker = Masker(kind: MaskerKind.tonal, zBark: 5.0, splDB: 80.0)
    let ltg = globalMaskingThresholdDB([masker], 20.0, 10.0)
    XCTAssertTrue(abs((ltg - 10.0)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::global_masking_threshold_db_strong_local_masker_dominates_ltq
  func testGlobalMaskingThresholdDBStrongLocalMaskerDominatesLtq() {
    let masker = Masker(kind: MaskerKind.tonal, zBark: 10.0, splDB: 80.0)
    let ltg = globalMaskingThresholdDB([masker], 10.0, 0.0)
    let ltAtSelf = individualMaskingThresholdDB(masker, 10.0)!
    XCTAssertTrue(abs((ltg - ltAtSelf)) < 1.0)
    XCTAssertTrue(ltg > 0.0)
  }

  // upstream-test: src/psy.rs::global_masking_threshold_db_sums_energies_monotonically
  func testGlobalMaskingThresholdDBSumsEnergiesMonotonically() {
    let m1 = Masker(kind: MaskerKind.tonal, zBark: 10.0, splDB: 60.0)
    let m2 = Masker(kind: MaskerKind.nonTonal, zBark: 11.0, splDB: 60.0)
    let ltq = -10.0
    let zI = 10.5
    let ltgM1 = globalMaskingThresholdDB([m1], zI, ltq)
    let ltgM2 = globalMaskingThresholdDB([m2], zI, ltq)
    let ltgBoth = globalMaskingThresholdDB([m1, m2], zI, ltq)
    XCTAssertTrue(ltgBoth > ltgM1)
    XCTAssertTrue(ltgBoth > ltgM2)
  }

  // upstream-test: src/psy.rs::global_masking_threshold_db_two_equal_powers_add_three_db
  func testGlobalMaskingThresholdDBTwoEqualPowersAddThreeDB() {
    let m = Masker(kind: MaskerKind.tonal, zBark: 10.0, splDB: 80.0)
    let zI = 10.0
    let ltq = -200.0
    let single = globalMaskingThresholdDB([m], zI, ltq)
    let double = globalMaskingThresholdDB([m, m], zI, ltq)
    let expected = single + 10.0 * log10(2.0)
    XCTAssertTrue(abs((double - expected)) < 1.0e-9)
  }
}

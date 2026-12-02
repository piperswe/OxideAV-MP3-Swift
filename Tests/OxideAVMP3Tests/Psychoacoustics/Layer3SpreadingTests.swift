import XCTest

@testable import OxideAVMP3

final class Layer3SpreadingTests: XCTestCase {
  // upstream-test: src/psy.rs::model2_layer3_spread_db_on_diagonal_is_zero
  func testModel2Layer3SpreadDBOnDiagonalIsZero() {
    for i in [1, 5, 20, 40, 63] {
      XCTAssertEqual(Layer3Masking.spreadDB(i, i), 0.0)
    }
  }

  // upstream-test: src/psy.rs::model2_layer3_spread_db_upward_branch_matches_spec
  func testModel2Layer3SpreadDBUpwardBranchMatchesSpec() {
    let i = 10
    XCTAssertEqual(Layer3Masking.spreadDB(i, i + 1), 3.0)
    XCTAssertEqual(Layer3Masking.spreadDB(i, i + 5), 15.0)
    XCTAssertEqual(Layer3Masking.spreadDB(i, i + 20), 60.0)
  }

  // upstream-test: src/psy.rs::model2_layer3_spread_db_downward_branch_matches_spec
  func testModel2Layer3SpreadDBDownwardBranchMatchesSpec() {
    let i = 30
    XCTAssertEqual(Layer3Masking.spreadDB(i, i - 1), -1.5)
    XCTAssertEqual(Layer3Masking.spreadDB(i, i - 4), -6.0)
    XCTAssertEqual(Layer3Masking.spreadDB(i, i - 20), -30.0)
  }

  // upstream-test: src/psy.rs::model2_layer3_spread_linear_diagonal_is_unity
  func testModel2Layer3SpreadLinearDiagonalIsUnity() {
    for i in [1, 7, 25, 50, 63] {
      XCTAssertEqual(Layer3Masking.spreadLinear(i, i), 1.0)
    }
  }

  // upstream-test: src/psy.rs::model2_layer3_spread_linear_upward_is_above_unity
  func testModel2Layer3SpreadLinearUpwardIsAboveUnity() {
    let i = 10
    let f1 = Layer3Masking.spreadLinear(i, i + 1)
    let f3 = Layer3Masking.spreadLinear(i, i + 3)
    XCTAssertTrue(f1 > 1.0)
    XCTAssertTrue(f3 > f1)
    XCTAssertTrue(abs((f1 - 1.995_262_314_968_88)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::model2_layer3_spread_linear_downward_is_below_unity
  func testModel2Layer3SpreadLinearDownwardIsBelowUnity() {
    let i = 30
    let f1 = Layer3Masking.spreadLinear(i, i - 1)
    let f3 = Layer3Masking.spreadLinear(i, i - 3)
    XCTAssertTrue(f1 < 1.0)
    XCTAssertTrue(f3 < f1)
    XCTAssertTrue(f3 > 0.0)
    XCTAssertTrue(abs((f1 - 0.707_945_784_384_138)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::model2_layer3_spread_linear_clamp_kicks_in_at_minus_60_db
  func testModel2Layer3SpreadLinearClampKicksInAtMinus60DB() {
    let i = 50
    let survives = Layer3Masking.spreadLinear(i, i - 39)
    XCTAssertTrue(survives > MODEL2_LAYER3_SPREAD_LINEAR_MIN)
    let atThreshold = Layer3Masking.spreadLinear(i, i - 40)
    XCTAssertEqual(atThreshold, 0.0)
    let below = Layer3Masking.spreadLinear(i, i - 50)
    XCTAssertEqual(below, 0.0)
  }

  // upstream-test: src/psy.rs::model2_layer3_spread_constants_match_spec_text
  func testModel2Layer3SpreadConstantsMatchSpecText() {
    XCTAssertEqual(MODEL2_LAYER3_SPREAD_LINEAR_MIN, 1.0e-6)
  }

  // upstream-test: src/psy.rs::model2_layer3_spread_branches_agree_at_diagonal
  func testModel2Layer3SpreadBranchesAgreeAtDiagonal() {
    let i = 25
    let upwardAtDiag = Layer3Masking.spreadDB(i, i)
    let downwardExtension = 1.5 * Double(0)
    XCTAssertEqual(upwardAtDiag, downwardExtension)
    XCTAssertEqual(upwardAtDiag, 0.0)
  }
}

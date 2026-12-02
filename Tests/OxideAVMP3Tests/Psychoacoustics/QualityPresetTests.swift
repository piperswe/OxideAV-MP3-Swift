import XCTest

@testable import OxideAVMP3

final class QualityPresetTests: XCTestCase {
  // upstream-test: src/quality.rs::default_is_high
  func testDefaultIsHigh() {
    XCTAssertEqual(QualityPreset(), QualityPreset.high)
    XCTAssertEqual(QualityPreset.defaultPreset, QualityPreset.high)
  }

  // upstream-test: src/quality.rs::high_matches_spec_high_bitrate_offset
  func testHighMatchesSpecHighBitrateOffset() {
    XCTAssertEqual(QualityPreset.high.params.thresholdOffsetDB, -12.0)
  }

  // upstream-test: src/quality.rs::model2_block_type_implies_model2_threshold
  func testModel2BlockTypeImpliesModel2Threshold() {
    for p in [
      QualityPreset.transparent, QualityPreset.high, QualityPreset.standard, QualityPreset.fast,
    ] {
      let params = p.params
      if params.model2BlockType {
        XCTAssertTrue(params.model2Threshold)
      }
    }
  }

  // upstream-test: src/quality.rs::standard_matches_spec_low_bitrate_offset
  func testStandardMatchesSpecLowBitrateOffset() {
    XCTAssertEqual(QualityPreset.standard.params.thresholdOffsetDB, 0.0)
  }

  // upstream-test: src/quality.rs::threshold_offset_is_monotone_from_transparent_to_fast
  func testThresholdOffsetIsMonotoneFromTransparentToFast() {
    let order = [
      QualityPreset.transparent, QualityPreset.high, QualityPreset.standard, QualityPreset.fast,
    ]
    for pair in neighboringPairs(order) {
      let hi = pair[0].params.thresholdOffsetDB
      let lo = pair[1].params.thresholdOffsetDB
      XCTAssertTrue(hi < lo)
    }
  }
}

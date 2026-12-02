import XCTest

@testable import OxideAVMP3

final class CriticalBandTests: XCTestCase {
  // upstream-test: src/psy.rs::d2a_has_24_bands_numbered_0_through_23
  func testD2aHas24BandsNumbered0Through23() {
    XCTAssertEqual(CRITICAL_BANDS_D2A.count, 24)
    for (k, b) in CRITICAL_BANDS_D2A.enumerated() {
      XCTAssertEqual(Int(b.no), k)
    }
  }

  // upstream-test: src/psy.rs::d2b_has_25_bands_numbered_0_through_24
  func testD2bHas25BandsNumbered0Through24() {
    XCTAssertEqual(CRITICAL_BANDS_D2B.count, 25)
    for (k, b) in CRITICAL_BANDS_D2B.enumerated() {
      XCTAssertEqual(Int(b.no), k)
    }
  }

  // upstream-test: src/psy.rs::d2c_has_26_bands_numbered_0_through_25
  func testD2cHas26BandsNumbered0Through25() {
    XCTAssertEqual(CRITICAL_BANDS_D2C.count, 26)
    for (k, b) in CRITICAL_BANDS_D2C.enumerated() {
      XCTAssertEqual(Int(b.no), k)
    }
  }

  // upstream-test: src/psy.rs::d2d_has_25_bands_numbered_0_through_24
  func testD2dHas25BandsNumbered0Through24() {
    XCTAssertEqual(CRITICAL_BANDS_D2D.count, 25)
    for (k, b) in CRITICAL_BANDS_D2D.enumerated() {
      XCTAssertEqual(Int(b.no), k)
    }
  }

  // upstream-test: src/psy.rs::d2e_has_27_bands_numbered_0_through_26
  func testD2eHas27BandsNumbered0Through26() {
    XCTAssertEqual(CRITICAL_BANDS_D2E.count, 27)
    for (k, b) in CRITICAL_BANDS_D2E.enumerated() {
      XCTAssertEqual(Int(b.no), k)
    }
  }

  // upstream-test: src/psy.rs::d2f_has_27_bands_numbered_0_through_26
  func testD2fHas27BandsNumbered0Through26() {
    XCTAssertEqual(CRITICAL_BANDS_D2F.count, 27)
    for (k, b) in CRITICAL_BANDS_D2F.enumerated() {
      XCTAssertEqual(Int(b.no), k)
    }
  }

  // upstream-test: src/psy.rs::d2a_first_row_matches_docs_anchor
  func testD2aFirstRowMatchesDocsAnchor() {
    let row = CRITICAL_BANDS_D2A[0]
    XCTAssertEqual(row.no, 0)
    XCTAssertEqual(row.indexFcb, 1)
    XCTAssertTrue(abs((row.frequencyHz - 62.500)) < 1.0e-9)
    XCTAssertTrue(abs((row.zBark - 0.617)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::d2a_last_row_matches_docs_anchor
  func testD2aLastRowMatchesDocsAnchor() {
    let row = CRITICAL_BANDS_D2A.last!
    XCTAssertEqual(row.no, 23)
    XCTAssertEqual(row.indexFcb, 108)
    XCTAssertTrue(abs((row.frequencyHz - 15000.000)) < 1.0e-9)
    XCTAssertTrue(abs((row.zBark - 23.923)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::d2c_first_and_last_rows_match_docs_anchors
  func testD2cFirstAndLastRowsMatchDocsAnchors() {
    let first = CRITICAL_BANDS_D2C[0]
    XCTAssertTrue((first.no, first.indexFcb) == (0, 1))
    XCTAssertTrue(abs((first.frequencyHz - 93.750)) < 1.0e-9)
    XCTAssertTrue(abs((first.zBark - 0.925)) < 1.0e-9)
    let last = CRITICAL_BANDS_D2C.last!
    XCTAssertTrue((last.no, last.indexFcb) == (25, 102))
    XCTAssertTrue(abs((last.frequencyHz - 20250.000)) < 1.0e-9)
    XCTAssertTrue(abs((last.zBark - 24.597)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::d2e_illegible_band_17_preserves_legible_prefix
  func testD2eIllegibleBand17PreservesLegiblePrefix() {
    let row = CRITICAL_BANDS_D2E[17]
    XCTAssertEqual(row.no, 17)
    XCTAssertEqual(row.indexFcb, 62)
    XCTAssertTrue(abs((row.frequencyHz - 3273.047)) < 1.0e-9)
    XCTAssertTrue(abs((row.zBark - 16.11)) < 1.0e-9)
    XCTAssertTrue(D2E_BAND_17_BARK_IS_ILLEGIBLE)
  }

  // upstream-test: src/psy.rs::all_tables_monotone_in_frequency_and_bark
  func testAllTablesMonotoneInFrequencyAndBark() {
    for (_, table) in [
      ("D.2a", CRITICAL_BANDS_D2A), ("D.2b", CRITICAL_BANDS_D2B), ("D.2c", CRITICAL_BANDS_D2C),
      ("D.2d", CRITICAL_BANDS_D2D), ("D.2e", CRITICAL_BANDS_D2E), ("D.2f", CRITICAL_BANDS_D2F),
    ] {
      for w in neighboringPairs(table) {
        let (a, b) = (w[0], w[1])
        XCTAssertTrue(a.indexFcb < b.indexFcb)
        XCTAssertTrue(a.frequencyHz < b.frequencyHz)
        XCTAssertTrue(a.zBark < b.zBark)
      }
    }
  }

  // upstream-test: src/psy.rs::annex_d_sampling_rate_round_trips
  func testAnnexDSamplingRateRoundTrips() {
    for hz in [32_000, 44_100, 48_000] {
      let fs = AnnexDSamplingRate(rawValue: hz)!
      XCTAssertEqual(fs.rawValue, hz)
    }
    XCTAssertTrue((AnnexDSamplingRate(rawValue: 16_000) == nil))
    XCTAssertTrue((AnnexDSamplingRate(rawValue: 22_050) == nil))
    XCTAssertTrue((AnnexDSamplingRate(rawValue: 24_000) == nil))
  }

  // upstream-test: src/psy.rs::critical_band_boundaries_dispatches_correct_table
  func testCriticalBandBoundariesDispatchesCorrectTable() {
    let cases = [
      (MPEGLayer.layerI, AnnexDSamplingRate.hz32000, CRITICAL_BANDS_D2A),
      (MPEGLayer.layerI, AnnexDSamplingRate.hz44100, CRITICAL_BANDS_D2B),
      (MPEGLayer.layerI, AnnexDSamplingRate.hz48000, CRITICAL_BANDS_D2C),
      (MPEGLayer.layerII, AnnexDSamplingRate.hz32000, CRITICAL_BANDS_D2D),
      (MPEGLayer.layerII, AnnexDSamplingRate.hz44100, CRITICAL_BANDS_D2E),
      (MPEGLayer.layerII, AnnexDSamplingRate.hz48000, CRITICAL_BANDS_D2F),
    ]
    for (layer, fs, expected) in cases {
      let got = criticalBandBoundaries(layer, fs)!
      XCTAssertEqual(got.count, expected.count)
      XCTAssertEqual(got.first, expected.first)
      XCTAssertEqual(got.last, expected.last)
    }
    for fs in [AnnexDSamplingRate.hz32000, AnnexDSamplingRate.hz44100, AnnexDSamplingRate.hz48000] {
      XCTAssertTrue((criticalBandBoundaries(MPEGLayer.layerIII, fs) == nil))
    }
  }

  // upstream-test: src/psy.rs::band_of_fft_line_locates_each_band_correctly
  func testBandOfFftLineLocatesEachBandCorrectly() {
    let t = CRITICAL_BANDS_D2A
    XCTAssertEqual(bandOfFftLine(t, 0), nil)
    XCTAssertEqual(bandOfFftLine(t, 1), 0)
    XCTAssertEqual(bandOfFftLine(t, 2), 1)
    XCTAssertEqual(bandOfFftLine(t, 3), 1)
    XCTAssertEqual(bandOfFftLine(t, 4), 2)
    XCTAssertEqual(bandOfFftLine(t, 5), 2)
    XCTAssertEqual(bandOfFftLine(t, 108), 23)
    XCTAssertEqual(bandOfFftLine(t, 109), nil)
    XCTAssertEqual(bandOfFftLine(t, 999), nil)
  }

  // upstream-test: src/psy.rs::band_of_fft_line_locates_each_d2e_band_correctly
  func testBandOfFftLineLocatesEachD2EBandCorrectly() {
    let t = CRITICAL_BANDS_D2E
    XCTAssertEqual(bandOfFftLine(t, 1), 0)
    XCTAssertEqual(bandOfFftLine(t, 2), 1)
    XCTAssertEqual(bandOfFftLine(t, 3), 2)
    XCTAssertEqual(bandOfFftLine(t, 4), 3)
    XCTAssertEqual(bandOfFftLine(t, 5), 3)
    XCTAssertEqual(bandOfFftLine(t, 6), 4)
    XCTAssertEqual(bandOfFftLine(t, 7), 4)
    XCTAssertEqual(bandOfFftLine(t, 130), 26)
    XCTAssertEqual(bandOfFftLine(t, 131), nil)
  }

  // upstream-test: src/psy.rs::d2e_band_17_z_bark_is_under_estimate_within_typeset_tolerance
  func testD2eBand17ZBarkIsUnderEstimateWithinTypesetTolerance() {
    let b16 = CRITICAL_BANDS_D2E[16]
    let b17 = CRITICAL_BANDS_D2E[17]
    let b18 = CRITICAL_BANDS_D2E[18]
    XCTAssertTrue(b16.zBark < b17.zBark && b17.zBark < b18.zBark)
    XCTAssertTrue(abs((b17.zBark - 16.11)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::d2d_first_row_extends_below_d2a_first_row
  func testD2dFirstRowExtendsBelowD2AFirstRow() {
    let l1 = CRITICAL_BANDS_D2A[0]
    let l2 = CRITICAL_BANDS_D2D[0]
    XCTAssertTrue(l2.frequencyHz < l1.frequencyHz)
  }

  // upstream-test: src/psy.rs::d2_band_counts_match_docs_step_4_summary
  func testD2BandCountsMatchDocsStep4Summary() {
    XCTAssertEqual(CRITICAL_BANDS_D2A.count, 23 + 1)
    XCTAssertEqual(CRITICAL_BANDS_D2B.count, 24 + 1)
    XCTAssertEqual(CRITICAL_BANDS_D2C.count, 25 + 1)
    XCTAssertEqual(CRITICAL_BANDS_D2D.count, 24 + 1)
    XCTAssertEqual(CRITICAL_BANDS_D2E.count, 26 + 1)
    XCTAssertEqual(CRITICAL_BANDS_D2F.count, 26 + 1)
  }

  // upstream-test: src/psy.rs::masker_at_band_uses_band_top_z_bark_for_first_band
  func testMaskerAtBandUsesBandTopZBarkForFirstBand() {
    let m = maskerAtBand(CRITICAL_BANDS_D2A, 0, MaskerKind.tonal, 60.0)!
    XCTAssertEqual(m.kind, MaskerKind.tonal)
    XCTAssertTrue(abs((m.zBark - 0.617)) < 1.0e-9)
    XCTAssertTrue(abs((m.splDB - 60.0)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::masker_at_band_uses_band_top_z_bark_for_last_band
  func testMaskerAtBandUsesBandTopZBarkForLastBand() {
    let m = maskerAtBand(CRITICAL_BANDS_D2A, 23, MaskerKind.nonTonal, 45.0)!
    XCTAssertEqual(m.kind, MaskerKind.nonTonal)
    XCTAssertTrue(abs((m.zBark - 23.923)) < 1.0e-9)
    XCTAssertTrue(abs((m.splDB - 45.0)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::masker_at_band_out_of_range_returns_none
  func testMaskerAtBandOutOfRangeReturnsNone() {
    XCTAssertTrue((maskerAtBand(CRITICAL_BANDS_D2A, 24, MaskerKind.tonal, 60.0) == nil))
    XCTAssertTrue((maskerAtBand(CRITICAL_BANDS_D2A, 999, MaskerKind.nonTonal, 30.0) == nil))
  }

  // upstream-test: src/psy.rs::masker_at_band_dispatches_per_table
  func testMaskerAtBandDispatchesPerTable() {
    let l1 = maskerAtBand(CRITICAL_BANDS_D2A, 0, MaskerKind.tonal, 60.0)!
    let l2 = maskerAtBand(CRITICAL_BANDS_D2D, 0, MaskerKind.tonal, 60.0)!
    XCTAssertTrue(l2.zBark < l1.zBark)
  }

  // upstream-test: src/psy.rs::masker_at_band_then_individual_threshold_reproduces_self_spl_plus_av
  func testMaskerAtBandThenIndividualThresholdReproducesSelfSplPlusAv() {
    let m = maskerAtBand(CRITICAL_BANDS_D2A, 5, MaskerKind.tonal, 70.0)!
    let lt = individualMaskingThresholdDB(m, m.zBark)!
    let av = maskingIndexTonal(m.zBark)
    XCTAssertTrue(abs((lt - (70.0 + av))) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::masker_at_band_then_global_threshold_at_band_top_exceeds_ltq
  func testMaskerAtBandThenGlobalThresholdAtBandTopExceedsLtq() {
    let m = maskerAtBand(CRITICAL_BANDS_D2C, 10, MaskerKind.nonTonal, 80.0)!
    let ltqDB = -4.97
    let ltg = globalMaskingThresholdDB([m], m.zBark, ltqDB)
    XCTAssertTrue(ltg > ltqDB + 30.0)
  }
}

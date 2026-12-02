import XCTest

@testable import OxideAVMP3

final class Model1ComponentsTests: XCTestCase {
  // upstream-test: src/psy.rs::step4_offsets_layer1_ranges
  func testStep4OffsetsLayer1Ranges() {
    XCTAssertTrue((model1Step4TonalCheckOffsets(MPEGLayer.layerI, 0) == nil))
    XCTAssertTrue((model1Step4TonalCheckOffsets(MPEGLayer.layerI, 2) == nil))
    XCTAssertEqual(model1Step4TonalCheckOffsets(MPEGLayer.layerI, 3), [-2, 2])
    XCTAssertEqual(model1Step4TonalCheckOffsets(MPEGLayer.layerI, 62), [-2, 2])
    XCTAssertEqual(model1Step4TonalCheckOffsets(MPEGLayer.layerI, 63), [-3, -2, 2, 3])
    XCTAssertEqual(model1Step4TonalCheckOffsets(MPEGLayer.layerI, 126), [-3, -2, 2, 3])
    let far = model1Step4TonalCheckOffsets(MPEGLayer.layerI, 127)!
    XCTAssertEqual(far.count, 10)
    XCTAssertTrue(!far.contains(-1) && !far.contains(0) && !far.contains(1))
    XCTAssertEqual(far.first, -6)
    XCTAssertEqual(far.last, 6)
    XCTAssertEqual(model1Step4TonalCheckOffsets(MPEGLayer.layerI, 250), far)
    XCTAssertTrue((model1Step4TonalCheckOffsets(MPEGLayer.layerI, 251) == nil))
  }

  // upstream-test: src/psy.rs::step4_offsets_layer2_ranges
  func testStep4OffsetsLayer2Ranges() {
    XCTAssertEqual(
      model1Step4TonalCheckOffsets(MPEGLayer.layerII, 3),
      model1Step4TonalCheckOffsets(MPEGLayer.layerI, 3))
    XCTAssertEqual(
      model1Step4TonalCheckOffsets(MPEGLayer.layerII, 126),
      model1Step4TonalCheckOffsets(MPEGLayer.layerI, 126))
    XCTAssertEqual(model1Step4TonalCheckOffsets(MPEGLayer.layerII, 254)?.count, 10)
    let top = model1Step4TonalCheckOffsets(MPEGLayer.layerII, 255)!
    XCTAssertEqual(top.count, 22)
    XCTAssertEqual(top.first, -12)
    XCTAssertEqual(top.last, 12)
    XCTAssertTrue(!top.contains(-1) && !top.contains(0) && !top.contains(1))
    XCTAssertEqual(model1Step4TonalCheckOffsets(MPEGLayer.layerII, 500), top)
    XCTAssertTrue((model1Step4TonalCheckOffsets(MPEGLayer.layerII, 501) == nil))
    XCTAssertTrue((model1Step4TonalCheckOffsets(MPEGLayer.layerIII, 100) == nil))
  }

  // upstream-test: src/psy.rs::step4_local_maximum_strict_low_nonstrict_high
  func testStep4LocalMaximumStrictLowNonstrictHigh() {
    let x = [0.0, 2.0, 2.0, 1.0, 1.0]
    XCTAssertEqual(model1Step4IsLocalMaximum(x, 1), true)
    XCTAssertEqual(model1Step4IsLocalMaximum(x, 2), false)
    XCTAssertEqual(model1Step4IsLocalMaximum(x, 3), false)
    XCTAssertTrue((model1Step4IsLocalMaximum(x, 0) == nil))
    XCTAssertTrue((model1Step4IsLocalMaximum(x, 4) == nil))
  }

  // upstream-test: src/psy.rs::step4_is_tonal_seven_db_margin_inclusive
  func testStep4IsTonalSevenDBMarginInclusive() {
    var x = flatSpectrumL2(0.0)
    x[20] = 7.0
    XCTAssertEqual(model1Step4IsTonal(x, MPEGLayer.layerII, 20), true)
    x[18] = 0.1
    XCTAssertEqual(model1Step4IsTonal(x, MPEGLayer.layerII, 20), false)
  }

  // upstream-test: src/psy.rs::step4_is_tonal_requires_every_offset
  func testStep4IsTonalRequiresEveryOffset() {
    var x = flatSpectrumL2(-10.0)
    x[300] = 50.0
    x[312] = 44.0
    XCTAssertEqual(model1Step4IsTonal(x, MPEGLayer.layerII, 300), false)
    x[312] = -10.0
    XCTAssertEqual(model1Step4IsTonal(x, MPEGLayer.layerII, 300), true)
  }

  // upstream-test: src/psy.rs::step4_is_tonal_none_outside_examined_ranges
  func testStep4IsTonalNoneOutsideExaminedRanges() {
    let x = flatSpectrumL2(0.0)
    XCTAssertTrue((model1Step4IsTonal(x, MPEGLayer.layerII, 2) == nil))
    XCTAssertTrue((model1Step4IsTonal(x, MPEGLayer.layerII, 501) == nil))
    XCTAssertTrue((model1Step4IsTonal(x, MPEGLayer.layerI, 251) == nil))
    XCTAssertTrue((model1Step4IsTonal(x, MPEGLayer.layerIII, 100) == nil))
  }

  // upstream-test: src/psy.rs::step4_tonal_spl_three_line_power_sum
  func testStep4TonalSplThreeLinePowerSum() {
    let x = [(-Double.infinity), 40.0, 40.0, 40.0, (-Double.infinity)]
    let spl = model1Step4TonalSplDB(x, 2)!
    XCTAssertTrue(abs((spl - (40.0 + 10.0 * log10(3.0)))) < 1e-12)
    XCTAssertEqual(spl, model1Step2XsplDB(Array(x[1...3])))
    XCTAssertTrue((model1Step4TonalSplDB(x, 0) == nil))
    XCTAssertTrue((model1Step4TonalSplDB(x, 4) == nil))
  }

  // upstream-test: src/psy.rs::step4_extract_tonal_lists_and_zeroes_examined_range
  func testStep4ExtractTonalListsAndZeroesExaminedRange() {
    var x = flatSpectrumL2(-20.0)
    x[100] = 30.0
    x[99] = 10.0
    x[101] = 10.0
    let tonal = model1Step4ExtractTonal(&x, MPEGLayer.layerII)!
    XCTAssertEqual(tonal.count, 1)
    XCTAssertEqual(tonal[0].k, 100)
    XCTAssertEqual(tonal[0].kind, MaskerKind.tonal)
    let expectedSpl = 10.0 * log10((Foundation.pow(10.0, 3.0) + 2.0 * Foundation.pow(10.0, 1.0)))
    XCTAssertTrue(abs((tonal[0].splDB - expectedSpl)) < 1e-12)
    for (_, v) in x.enumerated().prefix(103 + 1).dropFirst(97) {
      XCTAssertEqual(v, (-Double.infinity))
    }
    XCTAssertEqual(x[96], -20.0)
    XCTAssertEqual(x[104], -20.0)
  }

  // upstream-test: src/psy.rs::step4_extract_tonal_decisions_use_the_original_spectrum
  func testStep4ExtractTonalDecisionsUseTheOriginalSpectrum() {
    var x = flatSpectrumL2(-20.0)
    x[100] = 30.0
    x[102] = 20.0
    x[105] = 25.0
    let tonal = model1Step4ExtractTonal(&x, MPEGLayer.layerII)!
    XCTAssertEqual(tonal.count, 1)
    XCTAssertEqual(tonal[0].k, 100)
  }

  // upstream-test: src/psy.rs::step4_extract_tonal_rejects_wrong_length_and_layer3
  func testStep4ExtractTonalRejectsWrongLengthAndLayer3() {
    var short = Array(repeating: 0.0, count: MODEL1_FFT_LEN_LAYER1 / 2 + 1)
    XCTAssertTrue((model1Step4ExtractTonal(&short, MPEGLayer.layerII) == nil))
    XCTAssertTrue((model1Step4ExtractTonal(&short, MPEGLayer.layerI) != nil))
    var long = flatSpectrumL2(0.0)
    XCTAssertTrue((model1Step4ExtractTonal(&long, MPEGLayer.layerI) == nil))
    XCTAssertTrue((model1Step4ExtractTonal(&long, MPEGLayer.layerIII) == nil))
  }

  // upstream-test: src/psy.rs::step4_band_line_spans_tile_contiguously_from_line_1
  func testStep4BandLineSpansTileContiguouslyFromLine1() {
    let cases = [
      (MPEGLayer.layerI, AnnexDSamplingRate.hz32000, 240),
      (MPEGLayer.layerI, AnnexDSamplingRate.hz44100, 232),
      (MPEGLayer.layerI, AnnexDSamplingRate.hz48000, 216),
      (MPEGLayer.layerII, AnnexDSamplingRate.hz32000, 480),
      (MPEGLayer.layerII, AnnexDSamplingRate.hz44100, 464),
      (MPEGLayer.layerII, AnnexDSamplingRate.hz48000, 432),
    ]
    for (layer, fs, lastTop) in cases {
      let spans = model1Step4BandLineSpans(layer, fs)!
      let table = criticalBandBoundaries(layer, fs)!
      XCTAssertEqual(spans.count, table.count)
      XCTAssertEqual(spans[0].kFirst, 1)
      var prevLast = 0
      for s in spans {
        XCTAssertEqual(s.kFirst, prevLast + 1)
        XCTAssertTrue(s.kLast >= s.kFirst)
        prevLast = s.kLast
      }
      XCTAssertEqual(prevLast, lastTop)
    }
    XCTAssertTrue((model1Step4BandLineSpans(MPEGLayer.layerIII, AnnexDSamplingRate.hz44100) == nil))
  }

  // upstream-test: src/psy.rs::step4_band_line_spans_d2d_anchor_rows
  func testStep4BandLineSpansD2DAnchorRows() {
    let spans = model1Step4BandLineSpans(MPEGLayer.layerII, AnnexDSamplingRate.hz32000)!
    XCTAssertTrue((spans[0].kFirst, spans[0].kLast) == (1, 1))
    XCTAssertTrue((spans[1].kFirst, spans[1].kLast) == (2, 3))
    XCTAssertTrue((spans[2].kFirst, spans[2].kLast) == (4, 6))
    XCTAssertTrue((spans[23].kFirst, spans[23].kLast) == (297, 368))
    XCTAssertTrue((spans[24].kFirst, spans[24].kLast) == (369, 480))
  }

  // upstream-test: src/psy.rs::step4_non_tonal_flat_spectrum_per_band_power
  func testStep4NonTonalFlatSpectrumPerBandPower() {
    let x = flatSpectrumL2(0.0)
    let spans = model1Step4BandLineSpans(MPEGLayer.layerII, AnnexDSamplingRate.hz32000)!
    let nt = model1Step4NonTonalComponents(x, MPEGLayer.layerII, AnnexDSamplingRate.hz32000)!
    XCTAssertEqual(nt.count, spans.count)
    for (c, s) in zip(nt, spans) {
      XCTAssertEqual(c.kind, MaskerKind.nonTonal)
      let width = Double(s.kLast - s.kFirst + 1)
      XCTAssertTrue(abs((c.splDB - 10.0 * log10(width))) < 1e-12)
      let gm = Int(round(sqrt((Double(s.kFirst) * Double(s.kLast)))))
      XCTAssertEqual(c.k, gm)
      XCTAssertTrue(c.k >= s.kFirst && c.k <= s.kLast)
    }
    XCTAssertEqual(nt[24].k, 421)
  }

  // upstream-test: src/psy.rs::step4_non_tonal_geometric_mean_inside_span_all_tables
  func testStep4NonTonalGeometricMeanInsideSpanAllTables() {
    for layer in [MPEGLayer.layerI, MPEGLayer.layerII] {
      let len = (layer == .layerI ? 257 : 513)
      let x = Array(repeating: -30.0, count: len)
      for fs in [
        AnnexDSamplingRate.hz32000, AnnexDSamplingRate.hz44100, AnnexDSamplingRate.hz48000,
      ] {
        let spans = model1Step4BandLineSpans(layer, fs)!
        let nt = model1Step4NonTonalComponents(x, layer, fs)!
        for (c, s) in zip(nt, spans) {
          XCTAssertTrue(c.k >= s.kFirst && c.k <= s.kLast)
        }
      }
    }
  }

  // upstream-test: src/psy.rs::step4_components_end_to_end_peak_plus_floor
  func testStep4ComponentsEndToEndPeakPlusFloor() {
    var x = flatSpectrumL2(-30.0)
    x[100] = 40.0
    x[99] = 20.0
    x[101] = 20.0
    let (tonal, nonTonal) = model1Step4Components(x, MPEGLayer.layerII, AnnexDSamplingRate.hz44100)!
    XCTAssertEqual(tonal.count, 1)
    XCTAssertEqual(tonal[0].k, 100)
    XCTAssertEqual(nonTonal.count, CRITICAL_BANDS_D2E.count)
    let unzeroed = model1Step4NonTonalComponents(x, MPEGLayer.layerII, AnnexDSamplingRate.hz44100)!
    let spans = model1Step4BandLineSpans(MPEGLayer.layerII, AnnexDSamplingRate.hz44100)!
    let band = spans.firstIndex(where: { s in s.kFirst <= 100 && 100 <= s.kLast })!
    XCTAssertEqual(spans[band].no, 19)
    XCTAssertTrue(nonTonal[band].splDB < unzeroed[band].splDB - 30.0)
    XCTAssertEqual(nonTonal[5].splDB, unzeroed[5].splDB)
  }

  // upstream-test: src/psy.rs::step4_components_from_step1_spectrum_detects_pure_tone
  func testStep4ComponentsFromStep1SpectrumDetectsPureTone() {
    let nFft = MODEL1_FFT_LEN_LAYER2
    let s: [Double] = Array(
      (0..<nFft).map({ l in sin((2.0 * Double.pi * 100.0 * (Double(l)) / (Double(nFft)))) }))
    var x = model1PowerDensitySpectrum(s)!
    _ = model1NormalizeTo96dbSpl(&x)!
    let (tonal, nonTonal) = model1Step4Components(x, MPEGLayer.layerII, AnnexDSamplingRate.hz44100)!
    let loud: [_] = Array(tonal.filter({ c in c.splDB > 0.0 }))
    XCTAssertEqual(loud.count, 1)
    XCTAssertEqual(loud[0].k, 100)
    let expected = MODEL1_SPL_REFERENCE_DB + 10.0 * log10(1.5)
    XCTAssertTrue(abs((loud[0].splDB - expected)) < 1e-6)
    XCTAssertEqual(nonTonal.count, CRITICAL_BANDS_D2E.count)
    for c in nonTonal {
      XCTAssertTrue(c.splDB < 0.0)
    }
  }

  // upstream-test: src/psy.rs::step4_components_silent_spectrum_yields_no_tonal_and_silent_bands
  func testStep4ComponentsSilentSpectrumYieldsNoTonalAndSilentBands() {
    let x = flatSpectrumL2((-Double.infinity))
    let (tonal, nonTonal) = model1Step4Components(x, MPEGLayer.layerII, AnnexDSamplingRate.hz48000)!
    XCTAssertTrue(tonal.isEmpty)
    XCTAssertEqual(nonTonal.count, CRITICAL_BANDS_D2F.count)
    for c in nonTonal {
      XCTAssertEqual(c.splDB, (-Double.infinity))
      XCTAssertEqual(c.kind, MaskerKind.nonTonal)
    }
  }
}

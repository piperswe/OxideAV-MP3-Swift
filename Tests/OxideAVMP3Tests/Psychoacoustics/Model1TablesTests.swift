import XCTest

@testable import OxideAVMP3

final class Model1TablesTests: XCTestCase {
  // upstream-test: src/psy.rs::table_d1_lengths_and_dispatch
  func testTableD1LengthsAndDispatch() {
    let expect = [108, 106, 102, 132, 130, 126]
    for ((table, layer, fs, _), len) in zip(d1Cases(), expect) {
      XCTAssertEqual(table.count, len)
      let dispatched = model1ThresholdTable(layer, fs)!
      XCTAssertEqual(dispatched, table)
    }
    XCTAssertTrue((model1ThresholdTable(MPEGLayer.layerIII, AnnexDSamplingRate.hz44100) == nil))
  }

  // upstream-test: src/psy.rs::table_d1_frequency_column_matches_line_grid
  func testTableD1FrequencyColumnMatchesLineGrid() {
    for (table, layer, fs, nFft) in d1Cases() {
      let deltaF = Double(fs.rawValue) / (Double(nFft))
      for (pos, entry) in table.enumerated() {
        let i = Int(pos) + 1
        let line = model1D1LineForIndex(layer, fs, i)!
        let grid = Double(line) * deltaF
        XCTAssertTrue(abs((entry.frequencyHz - grid)) < 0.006)
      }
      XCTAssertTrue((model1D1LineForIndex(layer, fs, 0) == nil))
      XCTAssertTrue((model1D1LineForIndex(layer, fs, Int(table.count) + 1) == nil))
    }
  }

  // upstream-test: src/psy.rs::table_d1_bark_column_strictly_increasing
  func testTableD1BarkColumnStrictlyIncreasing() {
    for (table, _, _, _) in d1Cases() {
      var prev = (-Double.infinity)
      for entry in table {
        XCTAssertTrue(entry.zBark > prev)
        prev = entry.zBark
        XCTAssertTrue((-4.99...68.0).contains(entry.ltqDB))
      }
    }
  }

  // upstream-test: src/psy.rs::table_d1_layer2_embeds_layer1_rows
  func testTableD1Layer2EmbedsLayer1Rows() {
    for fs in [AnnexDSamplingRate.hz32000, AnnexDSamplingRate.hz44100, AnnexDSamplingRate.hz48000] {
      let t1 = model1ThresholdTable(MPEGLayer.layerI, fs)!
      let t2 = model1ThresholdTable(MPEGLayer.layerII, fs)!
      for (pos, e1) in t1.enumerated() {
        let i1 = Int(pos) + 1
        let line2 = 2 * model1D1LineForIndex(MPEGLayer.layerI, fs, i1)!
        let i2 = model1D1IndexForLine(MPEGLayer.layerII, fs, line2)!
        XCTAssertEqual(model1D1LineForIndex(MPEGLayer.layerII, fs, i2)!, line2)
        let e2 = t2[Int(i2) - 1]
        XCTAssertTrue(abs((e1.frequencyHz - e2.frequencyHz)) < 0.005)
        XCTAssertEqual(e1.zBark, e2.zBark)
        XCTAssertEqual(e1.ltqDB, e2.ltqDB)
      }
    }
  }

  // upstream-test: src/psy.rs::table_d1_agrees_with_d2_boundary_rows
  func testTableD1AgreesWithD2BoundaryRows() {
    let exceptions = [(17, 19, 17.904, 17.905), (20, 22, 20.971, 20.972), (24, 26, 24.573, 24.574)]
    for (table, layer, fs, _) in d1Cases() {
      let boundaries = criticalBandBoundaries(layer, fs)!
      for b in boundaries {
        let entry = table[Int(b.indexFcb) - 1]
        XCTAssertTrue(abs((b.frequencyHz - entry.frequencyHz)) < 0.0051)
        let exception =
          fs == AnnexDSamplingRate.hz44100
          && exceptions.contains(where: { (no1, no2, d2, d1) in
            let no = (layer == .layerI ? no1 : no2)
            return b.no == no && b.zBark == d2 && entry.zBark == d1
          })
        XCTAssertTrue(exception || b.zBark == entry.zBark)
      }
    }
  }

  // upstream-test: src/psy.rs::table_d1_matches_textual_ltq_anchors
  func testTableD1MatchesTextualLtqAnchors() {
    for (i, hz, ltq) in [
      (1, 62.5, 33.44), (2, 125.0, 19.20), (3, 187.5, 13.87), (4, 250.0, 11.01), (5, 312.5, 9.20),
      (51, 3375.0, -4.97), (108, 15000.0, 51.04),
    ] {
      let entry = MODEL1_THRESHOLD_D1A[Int(i) - 1]
      XCTAssertEqual(entry.frequencyHz, hz)
      XCTAssertEqual(entry.ltqDB, ltq)
      XCTAssertTrue(abs((XminThresholds.quietThresholdDB(at: hz) - ltq)) < 1.0e-9)
    }
  }

  // upstream-test: src/psy.rs::table_d1_index_for_line_round_trip_and_nearest
  func testTableD1IndexForLineRoundTripAndNearest() {
    for (table, layer, fs, _) in d1Cases() {
      for i in 1...Int(table.count) {
        let line = model1D1LineForIndex(layer, fs, i)!
        XCTAssertEqual(model1D1IndexForLine(layer, fs, line), i)
      }
    }
    let (l2, fs) = (MPEGLayer.layerII, AnnexDSamplingRate.hz44100)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 51), 49)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 53), 50)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 97), 72)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 98), 72)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 99), 73)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 203), 97)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 205), 98)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 0), nil)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 464), 130)
    XCTAssertEqual(model1D1IndexForLine(l2, fs, 465), nil)
    let (l1, fs32) = (MPEGLayer.layerI, AnnexDSamplingRate.hz32000)
    XCTAssertEqual(model1D1IndexForLine(l1, fs32, 240), 108)
    XCTAssertEqual(model1D1IndexForLine(l1, fs32, 241), nil)
    XCTAssertEqual(model1D1IndexForLine(MPEGLayer.layerIII, fs, 100), nil)
  }

  // upstream-test: src/psy.rs::step5_masker_bridge_places_components_on_table_d1_bark
  func testStep5MaskerBridgePlacesComponentsOnTableD1Bark() {
    let (l2, fs) = (MPEGLayer.layerII, AnnexDSamplingRate.hz44100)
    let tonal = Model1Step4Component(k: 100, splDB: 60.0, kind: MaskerKind.tonal)
    let m = model1MaskerFromComponent(tonal, l2, fs)!
    XCTAssertEqual(m.kind, MaskerKind.tonal)
    XCTAssertEqual(m.zBark, 17.680)
    XCTAssertEqual(m.splDB, 60.0)
    let nonTonal = Model1Step4Component(k: 50, splDB: 40.0, kind: MaskerKind.nonTonal)
    let m2 = model1MaskerFromComponent(nonTonal, l2, fs)!
    XCTAssertEqual(m2.kind, MaskerKind.nonTonal)
    XCTAssertEqual(m2.zBark, 13.578)
    let high = Model1Step4Component(k: 470, splDB: 60.0, kind: MaskerKind.tonal)
    XCTAssertTrue((model1MaskerFromComponent(high, l2, fs) == nil))
    XCTAssertTrue((model1MaskerFromComponent(tonal, MPEGLayer.layerIII, fs) == nil))
  }

  // upstream-test: src/psy.rs::step5_components_screen_and_decimate_end_to_end
  func testStep5ComponentsScreenAndDecimateEndToEnd() {
    let (l2, fs) = (MPEGLayer.layerII, AnnexDSamplingRate.hz44100)
    let t = { (k: Int, splDB: Double) in
      Model1Step4Component(k: k, splDB: splDB, kind: MaskerKind.tonal)
    }
    let n = { (k: Int, splDB: Double) in
      Model1Step4Component(k: k, splDB: splDB, kind: MaskerKind.nonTonal)
    }
    let tonal = [t(100, 60.0), t(101, 50.0), t(24, -10.0)]
    let nonTonal = [n(50, 40.0), n(470, 20.0)]
    let maskers = model1Step5Components(tonal, nonTonal, l2, fs)!
    XCTAssertEqual(maskers.count, 2)
    XCTAssertEqual(maskers[0].kind, MaskerKind.tonal)
    XCTAssertEqual(maskers[0].zBark, 17.680)
    XCTAssertEqual(maskers[0].splDB, 60.0)
    XCTAssertEqual(maskers[1].kind, MaskerKind.nonTonal)
    XCTAssertEqual(maskers[1].zBark, 13.578)
    XCTAssertEqual(maskers[1].splDB, 40.0)
    XCTAssertTrue((model1Step5Components(tonal, nonTonal, MPEGLayer.layerIII, fs) == nil))
  }

  // upstream-test: src/psy.rs::step5_chain_from_step1_pure_tone_through_global_threshold
  func testStep5ChainFromStep1PureToneThroughGlobalThreshold() {
    let nFft = MODEL1_FFT_LEN_LAYER2
    let s: [Double] = Array(
      (0..<nFft).map({ l in sin((2.0 * Double.pi * 100.0 * (Double(l)) / (Double(nFft)))) }))
    var x = model1PowerDensitySpectrum(s)!
    _ = model1NormalizeTo96dbSpl(&x)!
    let (tonal, nonTonal) = model1Step4Components(x, MPEGLayer.layerII, AnnexDSamplingRate.hz44100)!
    let maskers = model1Step5Components(
      tonal, nonTonal, MPEGLayer.layerII, AnnexDSamplingRate.hz44100)!
    XCTAssertEqual(maskers.count, 1)
    XCTAssertEqual(maskers[0].kind, MaskerKind.tonal)
    XCTAssertEqual(maskers[0].zBark, 17.680)
    let expectedSpl = MODEL1_SPL_REFERENCE_DB + 10.0 * log10(1.5)
    XCTAssertTrue(abs((maskers[0].splDB - expectedSpl)) < 1e-6)
    let zI = maskers[0].zBark + 0.32
    let ltqDB = -0.04
    let ltg = globalMaskingThresholdDB(maskers, zI, ltqDB)
    let lt = individualMaskingThresholdDB(maskers[0], zI)!
    XCTAssertTrue(ltg >= lt && ltg < lt + 0.01)
  }
}

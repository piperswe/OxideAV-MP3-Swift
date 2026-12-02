import XCTest

@testable import OxideAVMP3

final class Layer3MaskingTests: XCTestCase {
  // upstream-test: src/psy.rs::layer3_c7_row_counts_and_width_sums
  func testLayer3C7RowCountsAndWidthSums() {
    let casesLong = [
      (AnnexDSamplingRate.hz48000, 62, 481), (AnnexDSamplingRate.hz44100, 63, 465),
      (AnnexDSamplingRate.hz32000, 59, 488),
    ]
    for (fs, rows, sum) in casesLong {
      let t = fs.longPartitions
      XCTAssertEqual(t.count, rows)
      let widths = fs.longPartitionWidths
      XCTAssertEqual(widths, t.map(\.lines))
      let total = widths.reduce(0, +)
      XCTAssertEqual(total, sum)
      XCTAssertTrue(Int(total) <= MODEL2_FFT_LINES)
    }
    let casesShort = [
      (AnnexDSamplingRate.hz48000, 38, 107), (AnnexDSamplingRate.hz44100, 39, 109),
      (AnnexDSamplingRate.hz32000, 42, 110),
    ]
    for (fs, rows, sum) in casesShort {
      let t = fs.shortPartitions
      XCTAssertEqual(t.count, rows)
      let widths = fs.shortPartitionWidths
      XCTAssertEqual(widths, t.map(\.lines))
      let total = widths.reduce(0, +)
      XCTAssertEqual(total, sum)
      XCTAssertTrue(Int(total) <= MODEL2_LAYER3_FFT_LINES_SHORT)
    }
  }

  // upstream-test: src/psy.rs::layer3_c7_bval_monotone_and_column_domains
  func testLayer3C7BvalMonotoneAndColumnDomains() {
    for fs in [AnnexDSamplingRate.hz32000, AnnexDSamplingRate.hz44100, AnnexDSamplingRate.hz48000] {
      let long = fs.longPartitions
      for w in neighboringPairs(long) {
        XCTAssertTrue(w[1].bval > w[0].bval)
      }
      for e in long {
        XCTAssertTrue([24.5, 20.0, 18.0, 12.0, 6.0, 3.0, 0.0].contains(e.minvalDB))
        XCTAssertTrue(e.qthr > 0.0 && e.norm > 0.0 && e.lines >= 1)
      }
      let short = fs.shortPartitions
      for w in neighboringPairs(short) {
        XCTAssertTrue(w[1].bval > w[0].bval)
      }
      for e in short {
        XCTAssertTrue([-8.240, -7.447, -6.990, -6.020, -5.229, -4.559, -3.980].contains(e.snrDB))
        XCTAssertTrue(e.qthr > 0.0 && e.norm > 0.0 && e.lines >= 1)
      }
    }
  }

  // upstream-test: src/psy.rs::layer3_c7_render_anchors
  func testLayer3C7RenderAnchors() {
    let a = LAYER3_PARTITIONS_LONG_C7A
    XCTAssertEqual(
      a[0], Layer3PartitionLong(lines: 1, minvalDB: 24.5, qthr: 4.532, norm: 0.970, bval: 0.000))
    XCTAssertEqual(a[12].bval, 5.437)
    XCTAssertEqual(a[57].qthr, 22.607)
    XCTAssertEqual(a[58].qthr, 22.607)
    XCTAssertEqual(a[54].bval, 22.231)
    XCTAssertEqual(
      a[61], Layer3PartitionLong(lines: 67, minvalDB: 0.0, qthr: 605.867, norm: 0.524, bval: 24.576)
    )
    let b = LAYER3_PARTITIONS_LONG_C7B
    XCTAssertEqual(b[47].norm, 0.527)
    XCTAssertEqual(b[61].lines, 73)
    XCTAssertEqual(b[62].qthr, 162.770)
    let c = LAYER3_PARTITIONS_LONG_C7C
    XCTAssertEqual(c[0].qthr, 9.064)
    XCTAssertEqual(c[58].lines, 12)
    let d = LAYER3_PARTITIONS_SHORT_C7D
    XCTAssertEqual(
      d[37],
      Layer3PartitionShort(lines: 17, qthr: 153.727, norm: 0.538, snrDB: -5.229, bval: 24.312))
    let e = LAYER3_PARTITIONS_SHORT_C7E
    XCTAssertEqual(e[38].lines, 19)
    XCTAssertEqual(e[38].qthr, 171.813)
    let f = LAYER3_PARTITIONS_SHORT_C7F
    XCTAssertEqual(
      f[41], Layer3PartitionShort(lines: 10, qthr: 9.043, norm: 0.512, snrDB: -3.980, bval: 23.321))
    XCTAssertEqual(AnnexDSamplingRate.hz48000.longPartitions[0].norm, 0.970)
    XCTAssertEqual(AnnexDSamplingRate.hz32000.longPartitions[0].norm, 0.997)
  }

  // upstream-test: src/psy.rs::layer3_c8_chains_and_bounds
  func testLayer3C8ChainsAndBounds() {
    for fs in [AnnexDSamplingRate.hz32000, AnnexDSamplingRate.hz44100, AnnexDSamplingRate.hz48000] {
      let long = fs.longConversion
      XCTAssertEqual(long.count, LAYER3_SFB_CONV_LONG_BANDS)
      let short = fs.shortConversion
      XCTAssertEqual(short.count, LAYER3_SFB_CONV_SHORT_BANDS)
      for (conv, nParts) in [(long, fs.longPartitions.count), (short, fs.shortPartitions.count)] {
        XCTAssertEqual(conv[0].bu, 0)
        for w in neighboringPairs(conv) {
          XCTAssertEqual(w[1].bu, w[0].bo)
        }
        for e in conv {
          XCTAssertTrue(e.bu < e.bo)
          XCTAssertTrue(Int(e.bo) < nParts)
          XCTAssertTrue(e.w1 > 0.0 && e.w1 <= 1.0)
          XCTAssertTrue(e.w2 > 0.0 && e.w2 <= 1.0)
        }
      }
    }
    XCTAssertEqual(LAYER3_SFB_CONVERSION_SHORT_C8D[11].bo, 37)
    XCTAssertEqual(LAYER3_SFB_CONVERSION_SHORT_C8E[11].bo, 38)
    XCTAssertEqual(LAYER3_SFB_CONVERSION_SHORT_C8F[11].bo, 41)
    XCTAssertEqual(LAYER3_SFB_CONVERSION_LONG_C8A[20].bo, 60)
    XCTAssertEqual(LAYER3_SFB_CONVERSION_LONG_C8B[20].bo, 61)
    XCTAssertEqual(LAYER3_SFB_CONVERSION_LONG_C8C[20].bo, 58)
  }

  // upstream-test: src/psy.rs::layer3_cw_compose_mapping
  func testLayer3CwComposeMapping() {
    let cwLong: [Double] = Array((0..<MODEL2_FFT_LINES).map({ w in 100.0 + Double(w) }))
    let cwShort: [Double] = Array(
      (0..<MODEL2_LAYER3_FFT_LINES_SHORT).map({ k in 200.0 + Double(k) }))
    let cw = Layer3Masking.compose(long: cwLong, short: cwShort)!
    XCTAssertEqual(cw.count, MODEL2_FFT_LINES)
    for (w, v) in cw.enumerated().prefix(6) {
      XCTAssertEqual(v, 100.0 + Double(w))
    }
    XCTAssertEqual(cw[6], 202.0)
    XCTAssertEqual(cw[9], 202.0)
    XCTAssertEqual(cw[10], 203.0)
    XCTAssertEqual(cw[205], 251.0)
    for v in Array(cw[206...]) {
      XCTAssertEqual(v, MODEL2_LAYER3_CW_ABOVE)
    }
    XCTAssertTrue((Layer3Masking.compose(long: Array(cwLong[..<5]), short: cwShort) == nil))
    XCTAssertTrue((Layer3Masking.compose(long: cwLong, short: Array(cwShort[..<51])) == nil))
    XCTAssertTrue(
      (Layer3Masking.compose(long: Array(cwLong[..<6]), short: Array(cwShort[..<52])) != nil))
  }

  // upstream-test: src/psy.rs::layer3_snr_and_nb_conventions
  func testLayer3SnrAndNbConventions() {
    XCTAssertEqual(Layer3Masking.snrDB(1.0, 0.0), 29.0)
    XCTAssertEqual(Layer3Masking.snrDB(0.0, 0.0), 6.0)
    XCTAssertEqual(Layer3Masking.snrDB(0.0, 24.5), 24.5)
    XCTAssertEqual(Layer3Masking.snrDB(0.5, 3.0), 17.5)
    let nb = Layer3Masking.noise(1000.0, 0.5, 29.0)
    XCTAssertTrue(abs((nb - 1000.0 * 0.5 * Foundation.pow(10, 2.9))) < 1e-9)
    XCTAssertTrue(nb > 1000.0 * 0.5)
    let nbS = Layer3Masking.noise(1000.0, 0.5, -8.240)
    XCTAssertTrue(nbS < 1000.0 * 0.5)
    XCTAssertEqual(nbS, 1000.0 * 0.5 * pow(10.0, -8.240 / 10.0), accuracy: 1e-12)
  }

  // upstream-test: src/psy.rs::layer3_step_m_pre_echo_maximum_and_history
  func testLayer3StepMPreEchoMaximumAndHistory() {
    XCTAssertEqual(Layer3Masking.preEchoThreshold(5.0, 1.0, 1.0, 0.1), 5.0)
    XCTAssertEqual(Layer3Masking.preEchoThreshold(0.1, 7.0, 1.0, 0.1), 7.0)
    XCTAssertEqual(Layer3Masking.preEchoThreshold(0.1, 1.0, 4.0, 0.1), 8.0)
    XCTAssertEqual(Layer3Masking.preEchoThreshold(0.1, 1.0, 1.0, 1.0), 16.0)
    var pe = Model2Layer3PreEcho(partitions: 2)
    XCTAssertEqual(pe.partitionCount, 2)
    let qthr = [0.5, 0.5]
    let thr1 = pe.step(quiet: qthr, noise: [100.0, 0.0])!
    XCTAssertEqual(thr1, [100.0, 0.5])
    let thr2 = pe.step(quiet: qthr, noise: [0.0, 0.0])!
    XCTAssertEqual(thr2, [200.0, 0.5])
    let thr3 = pe.step(quiet: qthr, noise: [0.0, 0.0])!
    XCTAssertEqual(thr3, [1600.0, 0.5])
    let thr4 = pe.step(quiet: qthr, noise: [0.0, 0.0])!
    XCTAssertEqual(thr4, [0.5, 0.5])
    let before = pe
    XCTAssertTrue((pe.step(quiet: qthr, noise: [0.0]) == nil))
    XCTAssertTrue((pe.step(quiet: [0.5], noise: [0.0, 0.0]) == nil))
    XCTAssertEqual(pe, before)
    XCTAssertEqual(Layer3Masking.shortThreshold(0.5, 0.1), 0.5)
    XCTAssertEqual(Layer3Masking.shortThreshold(0.5, 3.0), 3.0)
  }

  // upstream-test: src/psy.rs::layer3_pe_formula_and_attack_threshold
  func testLayer3PeFormulaAndAttackThreshold() {
    let eb = [3.0, 7.0]
    let thr = [4.0, 8.0]
    XCTAssertEqual(
      Layer3Masking.perceptualEntropy(energy: eb, threshold: thr, widths: [1, 2])!, 0.0)
    let pe = Layer3Masking.perceptualEntropy(energy: [9.0], threshold: [1.0], widths: [3])!
    XCTAssertTrue(abs((pe - (-3.0 * log((1.0 / 10.0))))) < 1e-12)
    XCTAssertTrue(pe > 0.0)
    let pe2 = Layer3Masking.perceptualEntropy(energy: [9.0], threshold: [1.0], widths: [6])!
    XCTAssertTrue(abs((pe2 - 2.0 * pe)) < 1e-9)
    XCTAssertTrue(
      (Layer3Masking.perceptualEntropy(energy: [1.0], threshold: [1.0], widths: [1, 2]) == nil))
    XCTAssertTrue(!Layer3Masking.attack(1800.0))
    XCTAssertTrue(Layer3Masking.attack(1800.0 + 1e-9))
    XCTAssertTrue(!Layer3Masking.attack(0.0))
  }

  // upstream-test: src/psy.rs::layer3_window_state_diagram
  func testLayer3WindowStateDiagram() {
    XCTAssertEqual(Layer3WindowSwitcher.next(BlockType.long, attack: false), BlockType.long)
    XCTAssertEqual(Layer3WindowSwitcher.next(BlockType.long, attack: true), BlockType.start)
    XCTAssertEqual(Layer3WindowSwitcher.next(BlockType.start, attack: false), BlockType.short)
    XCTAssertEqual(Layer3WindowSwitcher.next(BlockType.start, attack: true), BlockType.short)
    XCTAssertEqual(Layer3WindowSwitcher.next(BlockType.short, attack: true), BlockType.short)
    XCTAssertEqual(Layer3WindowSwitcher.next(BlockType.short, attack: false), BlockType.end)
    XCTAssertEqual(Layer3WindowSwitcher.next(BlockType.end, attack: false), BlockType.long)
    XCTAssertEqual(Layer3WindowSwitcher.next(BlockType.end, attack: true), BlockType.start)
    var s = BlockType.long
    let attacks = [false, true, false, false, false, false]
    var seq = [BlockType]()
    for a in attacks {
      s = Layer3WindowSwitcher.next(s, attack: a)
      seq.append(s)
    }
    XCTAssertEqual(
      seq,
      [
        BlockType.long, BlockType.start, BlockType.short, BlockType.end, BlockType.long,
        BlockType.long,
      ])
    XCTAssertEqual(
      Layer3WindowSwitcher.retrofit(BlockType.long, current: BlockType.short), BlockType.start)
    XCTAssertEqual(
      Layer3WindowSwitcher.retrofit(BlockType.long, current: BlockType.long), BlockType.long)
    XCTAssertEqual(
      Layer3WindowSwitcher.retrofit(BlockType.start, current: BlockType.short), BlockType.start)
    XCTAssertEqual(
      Layer3WindowSwitcher.retrofit(BlockType.short, current: BlockType.short), BlockType.short)
    XCTAssertEqual(
      Layer3WindowSwitcher.retrofit(BlockType.end, current: BlockType.long), BlockType.end)
  }

  // upstream-test: src/psy.rs::layer3_window_switcher_delays_by_one_block
  func testLayer3WindowSwitcherDelaysByOneBlock() {
    var sw = Layer3WindowSwitcher()
    XCTAssertEqual(sw.push(100.0), nil)
    XCTAssertEqual(sw.push(2000.0), BlockType.long)
    XCTAssertEqual(sw.push(100.0), BlockType.start)
    XCTAssertEqual(sw.push(100.0), BlockType.short)
    XCTAssertEqual(sw.push(100.0), BlockType.end)
    XCTAssertEqual(sw.finish(), BlockType.long)
    XCTAssertEqual(sw.finish(), nil)
    var sw2 = Layer3WindowSwitcher()
    _ = sw2.push(5000.0)
    XCTAssertEqual(sw2.push(5000.0), BlockType.start)
    XCTAssertEqual(sw2.push(5000.0), BlockType.short)
    XCTAssertEqual(sw2.push(100.0), BlockType.short)
    XCTAssertEqual(sw2.push(100.0), BlockType.end)
    XCTAssertEqual(sw2.finish(), BlockType.long)
  }

  // upstream-test: src/psy.rs::layer3_partition_accumulation_and_sfb_conversion
  func testLayer3PartitionAccumulationAndSfbConversion() {
    let r = Array(repeating: 1.0, count: 10)
    let eb = Layer3Masking.energy(r, widths: [1, 2, 3])!
    XCTAssertEqual(eb, [1.0, 2.0, 3.0])
    let cw = Array(repeating: 0.5, count: 10)
    let cb = Layer3Masking.energy(r, weights: cw, widths: [1, 2, 3])!
    XCTAssertEqual(cb, [0.5, 1.0, 1.5])
    XCTAssertTrue((Layer3Masking.energy(r, widths: [6, 5]) == nil))
    XCTAssertTrue((Layer3Masking.energy(r, widths: []) == nil))
    XCTAssertTrue((Layer3Masking.energy(r, weights: Array(cw[..<2]), widths: [1, 2, 3]) == nil))
    let conv = [
      Layer3SfbConversion(cbw: 2, bu: 0, bo: 3, w1: 0.25, w2: 0.75),
      Layer3SfbConversion(cbw: 0, bu: 3, bo: 4, w1: 0.5, w2: 0.5),
    ]
    let v = [1.0, 10.0, 100.0, 1000.0, 10000.0]
    let out = Layer3Masking.partitionsToBands(v, conversion: conv)!
    XCTAssertEqual(out[0], 0.25 * 1.0 + 10.0 + 100.0 + 0.75 * 1000.0)
    XCTAssertEqual(out[1], 0.5 * 1000.0 + 0.5 * 10000.0)
    XCTAssertTrue((Layer3Masking.partitionsToBands(Array(v[..<4]), conversion: conv) == nil))
    let ratio = Layer3Masking.ratio(threshold: [1.0, 2.0], energy: [4.0, 0.0])!
    XCTAssertEqual(ratio, [0.25, 0.0])
    XCTAssertTrue((Layer3Masking.ratio(threshold: [1.0], energy: [1.0, 1.0]) == nil))
  }

  // upstream-test: src/psy.rs::layer3_short_fft_window_and_spectrum
  func testLayer3ShortFftWindowAndSpectrum() {
    XCTAssertTrue((Model2Polar.hann(0, length: 256) == nil))
    XCTAssertTrue((Model2Polar.hann(257, length: 256) == nil))
    for i in 1...MODEL2_LAYER3_FFT_LEN_SHORT {
      let w = Model2Polar.hann(i, length: 256)!
      let wMirror = Model2Polar.hann(257 - i, length: 256)!
      XCTAssertTrue(abs((w - wMirror)) < 1e-12)
      XCTAssertTrue((0.0...1.0).contains(w))
    }
    let s = Array(repeating: 1.0, count: 256)
    let polar = Model2Polar.spectrum(s, length: 256)!
    XCTAssertEqual(polar.r.count, MODEL2_LAYER3_FFT_LINES_SHORT)
    let windowSum: Double = (1...256).map({ i in Model2Polar.hann(i, length: 256)! }).reduce(0, +)
    XCTAssertTrue(abs((polar.r[0] - windowSum)) < 1e-9)
    XCTAssertTrue((Model2Polar.spectrum(Array(s[..<255]), length: 256) == nil))
    let prev: [Double] = Array((0..<256).map(Double.init))
    let new = Array(repeating: -1.0, count: 192)
    let win = model2Reconstruct(window: prev, samples: new, length: 256)!
    XCTAssertEqual(win.count, 256)
    XCTAssertEqual(win[0], 192.0)
    XCTAssertEqual(win[63], 255.0)
    XCTAssertTrue(Array(win[64...]).allSatisfy({ x in x == -1.0 }))
    XCTAssertTrue(
      (model2Reconstruct(window: Array(prev[..<255]), samples: new, length: 256) == nil))
    XCTAssertTrue((model2Reconstruct(window: prev, samples: [], length: 256) == nil))
  }

  // upstream-test: src/psy.rs::layer3_spread_partitions_convolution
  func testLayer3SpreadPartitionsConvolution() {
    let v = [0.0, 0.0, 1.0, 0.0]
    let spread = Layer3Masking.spread(v, matrix: Layer3Masking.spreadingMatrix(v.count))
    XCTAssertTrue(abs((spread[2] - 1.0)) < 1e-12)
    XCTAssertTrue(abs((spread[3] - Foundation.pow(10, 0.3))) < 1e-12)
    XCTAssertTrue(abs((spread[1] - Foundation.pow(10, -0.15))) < 1e-12)
    XCTAssertTrue(abs((spread[0] - Foundation.pow(10, -0.30))) < 1e-12)
  }

  // upstream-test: src/psy.rs::layer3_state_end_to_end_walk
  func testLayer3StateEndToEndWalk() {
    let fs = AnnexDSamplingRate.hz48000
    var state = Model2Layer3State(sampleRate: fs.rawValue)!
    XCTAssertEqual(AnnexDSamplingRate(rawValue: state.sampleRate)!, fs)
    let before = state
    XCTAssertTrue((state.process(Array(repeating: 0.0, count: 575)) == nil))
    XCTAssertEqual(state, before)
    let out = state.process(Array(repeating: 0.0, count: 576))!
    XCTAssertEqual(out.en.count, LAYER3_SFB_CONV_LONG_BANDS)
    XCTAssertEqual(out.thm.count, LAYER3_SFB_CONV_LONG_BANDS)
    XCTAssertEqual(out.ratio.count, LAYER3_SFB_CONV_LONG_BANDS)
    for r in out.ratioShort {
      XCTAssertEqual(r.count, LAYER3_SFB_CONV_SHORT_BANDS)
    }
    for t in out.thmShort {
      XCTAssertEqual(t.count, LAYER3_SFB_CONV_SHORT_BANDS)
      XCTAssertTrue(t.allSatisfy({ v in v.isFinite && v > 0.0 }))
    }
    XCTAssertTrue(out.pe.isFinite)
    XCTAssertTrue(!out.attack)
    XCTAssertTrue(out.en.allSatisfy({ e in e == 0.0 }))
    XCTAssertTrue(out.thm.allSatisfy({ t in t > 0.0 }))
    XCTAssertTrue(out.ratio.allSatisfy({ r in r == 0.0 }))
    var state2 = Model2Layer3State(sampleRate: fs.rawValue)!
    let tone = { (n: Int) in
      Array(
        (0..<576).map({ i in
          let t = Double((n * 576 + i))
          return 2000.0 * sin((2.0 * Double.pi * 1000.0 * t / 48000.0))
        }))
    }
    var last: Model2Layer3Granule?
    for n in 0..<4 {
      last = state2.process(tone(n))
      XCTAssertTrue((last != nil))
    }
    let out2 = last!
    XCTAssertTrue(out2.pe.isFinite)
    XCTAssertTrue(out2.en.allSatisfy({ e in e.isFinite && e >= 0.0 }))
    XCTAssertTrue(out2.en.contains(where: { e in e > 0.0 }))
    XCTAssertTrue(out2.thm.allSatisfy({ t in t.isFinite && t > 0.0 }))
    XCTAssertTrue(out2.ratio.allSatisfy({ r in r.isFinite && r >= 0.0 }))
    for sub in out2.ratioShort {
      XCTAssertTrue(sub.allSatisfy({ r in r.isFinite && r >= 0.0 }))
    }
    XCTAssertNotEqual(state2, Model2Layer3State(sampleRate: fs.rawValue)!)
    for fs in [AnnexDSamplingRate.hz32000, AnnexDSamplingRate.hz44100] {
      var state2 = Model2Layer3State(sampleRate: fs.rawValue)!
      let out2 = state2.process(Array(repeating: 0.25, count: 576))!
      XCTAssertTrue(out2.pe.isFinite)
      XCTAssertEqual(out2.ratio.count, LAYER3_SFB_CONV_LONG_BANDS)
    }
  }
}

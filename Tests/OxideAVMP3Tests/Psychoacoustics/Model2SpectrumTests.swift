import XCTest

@testable import OxideAVMP3

final class Model2SpectrumTests: XCTestCase {
  // upstream-test: src/psy.rs::model2_iblen_range_bounds_are_strict
  func testModel2IblenRangeBoundsAreStrict() {
    XCTAssertTrue(!model2IblenInRange(384))
    XCTAssertTrue(model2IblenInRange(385))
    XCTAssertTrue(model2IblenInRange(576))
    XCTAssertTrue(model2IblenInRange(639))
    XCTAssertTrue(!model2IblenInRange(640))
    XCTAssertTrue(!model2IblenInRange(0))
  }

  // upstream-test: src/psy.rs::model2_step_a_reconstructs_consecutive_samples
  func testModel2StepAReconstructsConsecutiveSamples() {
    let prev: [Double] = Array((0..<1024).map(Double.init))
    let new: [Double] = Array((0..<576).map({ i in Double(2000 + i) }))
    let out = model2Reconstruct(window: prev, samples: new, length: 1024)!
    XCTAssertEqual(out.count, MODEL2_FFT_LEN)
    XCTAssertEqual(Array(out[..<448]), Array(prev[576...]))
    XCTAssertEqual(Array(out[448...]), new)
  }

  // upstream-test: src/psy.rs::model2_step_a_rejects_out_of_domain_lengths
  func testModel2StepARejectsOutOfDomainLengths() {
    let prev = Array(repeating: 0.0, count: 1024)
    XCTAssertTrue((model2Reconstruct(window: prev, samples: [], length: 1024) == nil))
    XCTAssertTrue(
      (model2Reconstruct(window: prev, samples: Array(repeating: 0.0, count: 1025), length: 1024)
        == nil))
    XCTAssertTrue(
      (model2Reconstruct(
        window: Array(repeating: 0.0, count: 1023), samples: Array(repeating: 0.0, count: 576),
        length: 1024) == nil))
    XCTAssertTrue(
      (model2Reconstruct(window: prev, samples: Array(repeating: 1.0, count: 1024), length: 1024)
        != nil))
  }

  // upstream-test: src/psy.rs::model2_hann_window_domain_symmetry_and_values
  func testModel2HannWindowDomainSymmetryAndValues() {
    XCTAssertTrue((Model2Polar.hann(0, length: 1024) == nil))
    XCTAssertTrue((Model2Polar.hann(1025, length: 1024) == nil))
    for i in [1, 2, 100, 512] {
      let a = Model2Polar.hann(i, length: 1024)!
      let b = Model2Polar.hann(1025 - i, length: 1024)!
      XCTAssertTrue(abs((a - b)) < 1.0e-15)
    }
    let w1 = Model2Polar.hann(1, length: 1024)!
    XCTAssertTrue(w1 > 0.0 && w1 < 1.0e-4)
    let wmax = (1...1024).map({ i in Model2Polar.hann(i, length: 1024)! }).reduce(0.0, max)
    XCTAssertTrue(wmax < 1.0 && wmax > 0.999_99)
    let expect = 0.5 - 0.5 * cos((Double.pi / 1024.0))
    XCTAssertTrue(abs((w1 - expect)) < 1.0e-15)
    let power: Double = (1...1024).map({ i in pow(Model2Polar.hann(i, length: 1024)!, Double(2)) })
      .reduce(0, +)
    XCTAssertTrue(abs((power - 384.0)) < 1.0e-9)
  }

  // upstream-test: src/psy.rs::model2_step_b_rejects_wrong_lengths
  func testModel2StepBRejectsWrongLengths() {
    XCTAssertTrue((Model2Polar.spectrum([], length: 1024) == nil))
    XCTAssertTrue((Model2Polar.spectrum(Array(repeating: 0.0, count: 512), length: 1024) == nil))
    XCTAssertTrue((Model2Polar.spectrum(Array(repeating: 0.0, count: 1025), length: 1024) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_b_dc_block_concentrates_at_line_1
  func testModel2StepBDcBlockConcentratesAtLine1() {
    let polar = Model2Polar.spectrum(Array(repeating: 1.0, count: 1024), length: 1024)!
    XCTAssertEqual(polar.r.count, MODEL2_FFT_LINES)
    XCTAssertEqual(polar.f.count, MODEL2_FFT_LINES)
    XCTAssertTrue(abs((polar.r[0] - 512.0)) < 1.0e-9)
    for (_, r) in polar.r.enumerated().dropFirst(3) {
      XCTAssertTrue(r < 1.0e-9 * 512.0)
    }
  }

  // upstream-test: src/psy.rs::model2_step_b_bin_exact_sine_peaks_at_its_line
  func testModel2StepBBinExactSinePeaksAtItsLine() {
    let s: [Double] = Array(
      (0..<1024).map({ n in cos((2.0 * Double.pi * 64.0 * Double(n) / 1024.0)) }))
    let polar = Model2Polar.spectrum(s, length: 1024)!
    XCTAssertTrue(abs((polar.r[64] - 256.0)) < 1.0e-8)
    XCTAssertTrue(abs((polar.r[63] - 128.0)) < 1.0e-8)
    XCTAssertTrue(abs((polar.r[65] - 128.0)) < 1.0e-8)
    XCTAssertTrue(polar.r[60] < 1.0e-6)
    XCTAssertTrue(polar.r[70] < 1.0e-6)
  }

  // upstream-test: src/psy.rs::model2_step_c_prediction_is_linear_extrapolation
  func testModel2StepCPredictionIsLinearExtrapolation() {
    XCTAssertEqual(model2StepCPredict(3.0, 1.0), 5.0)
    XCTAssertEqual(model2StepCPredict(0.0, 0.0), 0.0)
    let prev = Model2Polar(r: [3.0, 2.0], f: [0.5, -0.25])
    let prev2 = Model2Polar(r: [1.0, 2.0], f: [0.25, -0.5])
    let p = Model2Polar.predict(prev, prev2)!
    XCTAssertEqual(p.r, [5.0, 2.0])
    XCTAssertEqual(p.f, [0.75, 0.0])
    XCTAssertTrue((Model2Polar.predict(prev, Model2Polar.zeroed()) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_d_cw_endpoints
  func testModel2StepDCwEndpoints() {
    XCTAssertEqual(Model2Polar.unpredictability(2.0, 0.7, 2.0, 0.7), 0.0)
    XCTAssertTrue(abs((Model2Polar.unpredictability(5.0, 1.2, 0.0, 0.4) - 1.0)) < 1.0e-15)
    let c = Model2Polar.unpredictability(1.0, 0.0, 1.0, Double.pi)
    XCTAssertTrue(abs((c - 1.0)) < 1.0e-15)
    XCTAssertEqual(Model2Polar.unpredictability(0.0, 0.0, 0.0, 0.0), 0.0)
  }

  // upstream-test: src/psy.rs::model2_step_d_cw_lines_partial_limit_sets_0_3
  func testModel2StepDCwLinesPartialLimitSets03() {
    let cur = Model2Polar(r: Array(repeating: 1.0, count: 8), f: Array(repeating: 0.0, count: 8))
    let pred = Model2Polar(r: Array(repeating: 1.0, count: 8), f: Array(repeating: 0.0, count: 8))
    let full = cur.unpredictability(predicted: pred, through: nil)!
    XCTAssertEqual(full, Array(repeating: 0.0, count: 8))
    let partial = cur.unpredictability(predicted: pred, through: 3)!
    XCTAssertEqual(Array(partial[..<3]), Array(repeating: 0.0, count: 3))
    XCTAssertEqual(Array(partial[3...]), Array(repeating: MODEL2_CW_ABOVE_LIMIT, count: 5))
    XCTAssertEqual(cur.unpredictability(predicted: pred, through: 8)!, full)
    XCTAssertTrue((cur.unpredictability(predicted: Model2Polar.zeroed(), through: nil) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_e_partitions_conserve_energy
  func testModel2StepEPartitionsConserveEnergy() {
    let r: [Double] = Array(
      (0..<MODEL2_FFT_LINES).map({ i in Double(((i * 37 + 11) % 101)) / 100.0 }))
    let total: Double = r.map({ x in x * x }).reduce(0, +)
    for fs in ALL_RATES {
      let parts = fs.partitions
      let eb = model2StepEEb(r, parts)!
      XCTAssertEqual(eb.count, parts.count)
      let sum: Double = eb.reduce(0, +)
      XCTAssertTrue(abs((sum - total)) < 1.0e-9 * total)
      let cb = model2StepECb(r, Array(repeating: 1.0, count: r.count), parts)!
      for (a, b) in zip(cb, eb) {
        XCTAssertTrue(abs((a - b)) < 1.0e-12)
      }
    }
  }

  // upstream-test: src/psy.rs::model2_step_e_rejects_short_or_mismatched_slices
  func testModel2StepERejectsShortOrMismatchedSlices() {
    let parts = AnnexDSamplingRate.hz32000.partitions
    XCTAssertTrue((model2StepEEb(Array(repeating: 0.0, count: 512), parts) == nil))
    XCTAssertTrue((model2StepEEb([], parts) == nil))
    XCTAssertTrue((model2StepEEb(Array(repeating: 0.0, count: 513), []) == nil))
    XCTAssertTrue(
      (model2StepECb(Array(repeating: 0.0, count: 513), Array(repeating: 0.0, count: 512), parts)
        == nil))
    XCTAssertTrue(
      (model2StepECb(Array(repeating: 0.0, count: 512), Array(repeating: 0.0, count: 512), parts)
        == nil))
  }

  // upstream-test: src/psy.rs::model2_state_walk_matches_manual_primitive_chain
  func testModel2StateWalkMatchesManualPrimitiveChain() {
    let fs = AnnexDSamplingRate.hz44100
    let iblen = 576
    let halfLsbDB = -20.0
    let block: [Double] = Array(
      (0..<iblen).map({ n in sin((2.0 * Double.pi * Double(n) / 32.0)) * 0.25 }))
    var state = Model2State()
    _ = state.smr(block, fs, halfLsbDB, nil)!
    _ = state.smr(block, fs, halfLsbDB, nil)!
    var window = Array(repeating: 0.0, count: MODEL2_FFT_LEN)
    var (r1, f1) = (Array(repeating: 0.0, count: 513), Array(repeating: 0.0, count: 513))
    var (r2, f2) = (Array(repeating: 0.0, count: 513), Array(repeating: 0.0, count: 513))
    for _ in 0..<2 {
      window = model2Reconstruct(window: window, samples: block, length: 1024)!
      let p = Model2Polar.spectrum(window, length: 1024)!
      (r2, f2) = (r1, f1)
      (r1, f1) = (p.r, p.f)
    }
    let window3 = model2Reconstruct(window: window, samples: block, length: 1024)!
    let polar = Model2Polar.spectrum(window3, length: 1024)!
    let predicted = Model2Polar.predict(Model2Polar(r: r1, f: f1), Model2Polar(r: r2, f: f2))!
    let cw = polar.unpredictability(predicted: predicted, through: nil)!
    let parts = fs.partitions
    let eb = model2StepEEb(polar.r, parts)!
    let cbRaw = model2StepECb(polar.r, cw, parts)!
    let bval = fs.partitionBarkValues
    let ecb = model2StepFSpread(eb, bval)!
    let ct = model2StepFSpread(cbRaw, bval)!
    let cb = model2StepFCb(ct, ecb)!
    let rnorm = model2StepFRnorm(bval)
    let en = model2StepFEn(ecb, rnorm)!
    let tb: [Double] = Array(cb.map({ c in Layer3Masking.tonality(c) }))
    let snr = model2StepHSnr(tb, parts)!
    let bc: [Double] = Array(snr.map({ s in model2StepIBc(s) }))
    let nb = model2StepJNb(en, bc)!
    let nbLines = model2StepKNbLines(nb, parts)!
    let absthr: [Double] = Array(
      (1...Int(nbLines.count)).map({ line in
        fs.absoluteThreshold(for: line).map({ db in model2AbsthrEnergy(db, halfLsbDB) }) ?? 0.0
      }))
    let thr = model2StepLThrLines(nbLines, absthr)!
    let expect = model2StepNSmr(polar.r, thr)!
    let got = state.smr(block, fs, halfLsbDB, nil)!
    XCTAssertEqual(got, expect)
  }

  // upstream-test: src/psy.rs::model2_state_steady_sine_is_tonal_and_smr_positive_at_the_tone
  func testModel2StateSteadySineIsTonalAndSmrPositiveAtTheTone() {
    let fs = AnnexDSamplingRate.hz44100
    var state = Model2State()
    var smr = [Double]()
    for call in 0..<4 {
      let base = call * 512
      let block: [Double] = Array(
        (0..<512).map({ n in cos((2.0 * Double.pi * 64.0 * Double((base + n)) / 1024.0)) * 1000.0 })
      )
      smr = state.smr(block, fs, -96.0, nil)!
      XCTAssertEqual(smr.count, 32)
    }
    let tonePartition = firstPartitionContainingLine(65)!
    let toneSmr = smr[Int(tonePartition) - 1]
    XCTAssertTrue(toneSmr.isFinite && toneSmr > 10.0)
  }

  // upstream-test: src/psy.rs::model2_state_rejects_bad_blocks_and_stays_usable
  func testModel2StateRejectsBadBlocksAndStaysUsable() {
    let fs = AnnexDSamplingRate.hz32000
    var state = Model2State()
    let before = state
    XCTAssertTrue((state.smr([], fs, 0.0, nil) == nil))
    XCTAssertTrue((state.smr(Array(repeating: 0.0, count: 1025), fs, 0.0, nil) == nil))
    XCTAssertEqual(state, before)
    let out = state.smr(Array(repeating: 0.0, count: 576), fs, 0.0, nil)!
    XCTAssertEqual(out.count, 32)
    XCTAssertEqual(state, before)
    let out2 = state.smr(Array(repeating: 0.5, count: 576), fs, 0.0, nil)!
    XCTAssertEqual(out2.count, 32)
    XCTAssertNotEqual(state, before)
  }
}

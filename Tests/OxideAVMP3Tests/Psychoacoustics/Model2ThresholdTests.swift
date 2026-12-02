import XCTest

@testable import OxideAVMP3

final class Model2ThresholdTests: XCTestCase {
  // upstream-test: src/psy.rs::model2_sprdngf_diagonal_is_unity_within_printed_constant_rounding
  func testModel2SprdngfDiagonalIsUnityWithinPrintedConstantRounding() {
    for z in [0.0, 0.63, 5.17, 12.83, 24.5] {
      let f = model2Sprdngf(z, z)
      XCTAssertTrue(abs((f - 1.0)) < 1.0e-5)
      XCTAssertEqual(model2SprdngfXDB(model2SprdngfTmpx(z, z)), 0.0)
    }
  }

  // upstream-test: src/psy.rs::model2_sprdngf_x_parabola_active_only_on_near_upward_skirt
  func testModel2SprdngfXParabolaActiveOnlyOnNearUpwardSkirt() {
    XCTAssertEqual(model2SprdngfXDB(0.5), 0.0)
    XCTAssertEqual(model2SprdngfXDB(2.5), 0.0)
    XCTAssertEqual(model2SprdngfXDB(0.0), 0.0)
    XCTAssertEqual(model2SprdngfXDB(-3.0), 0.0)
    XCTAssertEqual(model2SprdngfXDB(4.0), 0.0)
    XCTAssertEqual(model2SprdngfXDB(1.5), -8.0)
    for tmpx in [0.6, 1.0, 2.0, 2.4] {
      let x = model2SprdngfXDB(tmpx)
      XCTAssertTrue((-8.0..<0.0).contains(x))
    }
  }

  // upstream-test: src/psy.rs::model2_sprdngf_matches_hand_substituted_one_bark_up
  func testModel2SprdngfMatchesHandSubstitutedOneBarkUp() {
    let x = 8.0 * (0.55 * 0.55 - 2.0 * 0.55)
    XCTAssertTrue(abs((x + 6.38)) < 1.0e-12)
    let tmpy = 15.811_389 + 7.5 * 1.524 - 17.5 * sqrt((1.0 + 1.524 * 1.524))
    let expected = Foundation.pow((10.0), (x + tmpy) / 10.0)
    let got = model2Sprdngf(10.0, 11.0)
    XCTAssertTrue(abs((got - expected)) < 1.0e-12)
    XCTAssertTrue(abs((model2SprdngfTmpyDB(1.05) - tmpy)) < 1.0e-12)
    XCTAssertTrue(abs((model2SprdngfXDB(1.05) - x)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::model2_sprdngf_tmpy_cutoff_zeroes_far_spreads
  func testModel2SprdngfTmpyCutoffZeroesFarSpreads() {
    XCTAssertTrue(model2SprdngfTmpyDB(-6.3) < MODEL2_SPRDNGF_TMPY_CUTOFF_DB)
    XCTAssertEqual(model2Sprdngf(10.0, 4.0), 0.0)
    XCTAssertTrue(model2SprdngfTmpyDB(12.6) < MODEL2_SPRDNGF_TMPY_CUTOFF_DB)
    XCTAssertEqual(model2Sprdngf(4.0, 16.0), 0.0)
    XCTAssertTrue(model2SprdngfTmpyDB(-4.2) > MODEL2_SPRDNGF_TMPY_CUTOFF_DB)
    XCTAssertTrue(model2Sprdngf(10.0, 6.0) > 0.0)
  }

  // upstream-test: src/psy.rs::model2_sprdngf_upward_reach_exceeds_downward_reach
  func testModel2SprdngfUpwardReachExceedsDownwardReach() {
    let z = 12.0
    XCTAssertTrue(model2Sprdngf(z, z + 5.0) > 0.0)
    XCTAssertEqual(model2Sprdngf(z, z - 5.0), 0.0)
    let up1 = model2Sprdngf(z, z + 1.0)
    let up3 = model2Sprdngf(z, z + 3.0)
    let dn1 = model2Sprdngf(z, z - 1.0)
    let dn3 = model2Sprdngf(z, z - 3.0)
    XCTAssertTrue(up1 < 1.0 && up3 < up1)
    XCTAssertTrue(dn1 < 1.0 && dn3 < dn1)
    XCTAssertTrue(dn3 < up3)
  }

  // upstream-test: src/psy.rs::model2_step_f_spread_impulse_recovers_sprdngf_row
  func testModel2StepFSpreadImpulseRecoversSprdngfRow() {
    let bval = D3A_BVAL_ANCHOR_20
    var e = Array(repeating: 0.0, count: 20)
    e[4] = 1.0
    let ecb = model2StepFSpread(e, bval)!
    XCTAssertEqual(ecb.count, 20)
    for (b, got) in ecb.enumerated() {
      let expected = model2Sprdngf(bval[4], bval[b])
      XCTAssertTrue(abs((got - expected)) < 1.0e-12)
    }
    let peak = ecb.reduce((-Double.greatestFiniteMagnitude), max)
    XCTAssertTrue(abs((ecb[4] - peak)) < 1.0e-12)
  }

  // upstream-test: src/psy.rs::model2_step_f_length_mismatches_return_none
  func testModel2StepFLengthMismatchesReturnNone() {
    let bval = D3A_BVAL_ANCHOR_20
    XCTAssertTrue((model2StepFSpread(Array(repeating: 1.0, count: 19), bval) == nil))
    XCTAssertTrue(
      (model2StepFCb(Array(repeating: 1.0, count: 3), Array(repeating: 1.0, count: 4)) == nil))
    XCTAssertTrue(
      (model2StepFEn(Array(repeating: 1.0, count: 4), Array(repeating: 1.0, count: 3)) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_f_rnorm_normalizes_uniform_energy
  func testModel2StepFRnormNormalizesUniformEnergy() {
    let bval = D3A_BVAL_ANCHOR_20
    let ones = Array(repeating: 1.0, count: 20)
    let ecb = model2StepFSpread(ones, bval)!
    let rnorm = model2StepFRnorm(bval)
    XCTAssertTrue(rnorm.allSatisfy({ r in r > 0.0 && r <= 1.0 }))
    let en = model2StepFEn(ecb, rnorm)!
    for enB in en {
      XCTAssertTrue(abs((enB - 1.0)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::model2_step_f_cb_recovers_constant_unpredictability
  func testModel2StepFCbRecoversConstantUnpredictability() {
    let bval = D3A_BVAL_ANCHOR_20
    let e: [Double] = Array((0..<20).map({ b in 1.0 + 0.5 * Double(b) }))
    let c: [Double] = Array(e.map({ eb in 0.3 * eb }))
    let ecb = model2StepFSpread(e, bval)!
    let ct = model2StepFSpread(c, bval)!
    let cb = model2StepFCb(ct, ecb)!
    for cbB in cb {
      XCTAssertTrue(abs((cbB - 0.3)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::model2_step_f_cb_zero_energy_partition_yields_zero
  func testModel2StepFCbZeroEnergyPartitionYieldsZero() {
    let bval = D3A_BVAL_ANCHOR_20
    let zeros = Array(repeating: 0.0, count: 20)
    let ecb = model2StepFSpread(zeros, bval)!
    let cb = model2StepFCb(ecb, ecb)!
    XCTAssertTrue(cb.allSatisfy({ v in v == 0.0 }))
  }

  // upstream-test: src/psy.rs::model2_step_g_tonality_clamps_at_both_ends
  func testModel2StepGTonalityClampsAtBothEnds() {
    XCTAssertEqual(Layer3Masking.tonality(1.0), 0.0)
    XCTAssertEqual(Layer3Masking.tonality(0.6), 0.0)
    XCTAssertEqual(Layer3Masking.tonality(0.0), 1.0)
    XCTAssertEqual(Layer3Masking.tonality(0.01), 1.0)
  }

  // upstream-test: src/psy.rs::model2_step_g_tonality_matches_formula_and_is_monotone
  func testModel2StepGTonalityMatchesFormulaAndIsMonotone() {
    for cb in [0.05, 0.1, 0.2, 0.3, 0.45] {
      let expected = -0.299 - 0.43 * log(cb)
      let got = Layer3Masking.tonality(cb)
      XCTAssertTrue(abs((got - expected)) < 1.0e-12)
      XCTAssertTrue((0.0...1.0).contains(got))
    }
    let t1 = Layer3Masking.tonality(0.06)
    let t2 = Layer3Masking.tonality(0.2)
    let t3 = Layer3Masking.tonality(0.45)
    XCTAssertTrue(t1 > t2 && t2 > t3)
  }

  // upstream-test: src/psy.rs::model2_step_h_interpolates_tmn_to_nmt
  func testModel2StepHInterpolatesTmnToNmt() {
    XCTAssertEqual(model2StepHSnrDB(1.0, 0.0, 24.5), 24.5)
    XCTAssertEqual(model2StepHSnrDB(0.0, 0.0, 24.5), MODEL2_NMT_DB)
    for tb in [0.25, 0.5, 0.75] {
      let expected = tb * 24.5 + (1.0 - tb) * 5.5
      let got = model2StepHSnrDB(tb, 0.0, 24.5)
      XCTAssertTrue(abs((got - expected)) < 1.0e-12)
    }
  }

  // upstream-test: src/psy.rs::model2_step_h_minval_is_a_lower_limit
  func testModel2StepHMinvalIsALowerLimit() {
    XCTAssertEqual(model2StepHSnrDB(0.0, 20.0, 24.5), 20.0)
    XCTAssertEqual(model2StepHSnrDB(1.0, 20.0, 24.5), 24.5)
  }

  // upstream-test: src/psy.rs::model2_step_h_slice_reads_d3_columns
  func testModel2StepHSliceReadsD3Columns() {
    let partitions = Array(MODEL2_PARTITION_D3A[..<3])
    let snr = model2StepHSnr(Array(repeating: 0.0, count: 3), partitions)!
    XCTAssertEqual(snr, [5.5, 5.5, 20.0])
    XCTAssertTrue((model2StepHSnr(Array(repeating: 0.0, count: 4), partitions) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_i_power_ratio
  func testModel2StepIPowerRatio() {
    XCTAssertTrue(abs((model2StepIBc(0.0) - 1.0)) < 1.0e-15)
    XCTAssertTrue(abs((model2StepIBc(10.0) - 0.1)) < 1.0e-15)
    XCTAssertTrue(abs((model2StepIBc(20.0) - 0.01)) < 1.0e-15)
    XCTAssertTrue(model2StepIBc(5.5) > model2StepIBc(24.5))
    XCTAssertTrue(model2StepIBc(24.5) > 0.0)
  }

  // upstream-test: src/psy.rs::model2_step_j_threshold_energy
  func testModel2StepJThresholdEnergy() {
    let nb = model2StepJNb([2.0, 3.0, 0.5], [0.1, 0.01, 1.0])!
    XCTAssertEqual(nb, [0.2, 0.03, 0.5])
    XCTAssertTrue(
      (model2StepJNb(Array(repeating: 1.0, count: 3), Array(repeating: 1.0, count: 4)) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_k_spreads_and_conserves_energy
  func testModel2StepKSpreadsAndConservesEnergy() {
    let partitions = AnnexDSamplingRate.hz32000.partitions
    let nb: [Double] = Array((0..<partitions.count).map({ b in 1.0 + Double(b) }))
    let lines = model2StepKNbLines(nb, partitions)!
    XCTAssertEqual(lines.count, 513)
    XCTAssertEqual(lines[0], nb[0])
    for w in 2...4 {
      XCTAssertTrue(abs((lines[w - 1] - nb[1] / 3.0)) < 1.0e-15)
    }
    let total: Double = lines.reduce(0, +)
    let expected: Double = nb.reduce(0, +)
    XCTAssertTrue(abs((total - expected)) < 1.0e-9)
    XCTAssertTrue((model2StepKNbLines(Array(nb[..<3]), partitions) == nil))
    XCTAssertTrue((model2StepKNbLines([], []) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_l_floors_at_absolute_threshold
  func testModel2StepLFloorsAtAbsoluteThreshold() {
    XCTAssertEqual(model2StepLThr(2.0, 1.0), 2.0)
    XCTAssertEqual(model2StepLThr(1.0, 2.0), 2.0)
    XCTAssertTrue(abs((model2AbsthrEnergy(0.0, 0.0) - 1.0)) < 1.0e-15)
    XCTAssertTrue(abs((model2AbsthrEnergy(10.0, 0.0) - 10.0)) < 1.0e-15)
    XCTAssertTrue(abs((model2AbsthrEnergy(0.0, 20.0) - 100.0)) < 1.0e-12)
    let thr = model2StepLThrLines([1.0, 0.5, 3.0], [2.0, 0.0, 1.0])!
    XCTAssertEqual(thr, [2.0, 0.5, 3.0])
    XCTAssertTrue(
      (model2StepLThrLines(Array(repeating: 1.0, count: 2), Array(repeating: 1.0, count: 3)) == nil)
    )
  }

  // upstream-test: src/psy.rs::model2_step_n_epart_sums_squared_magnitudes
  func testModel2StepNEpartSumsSquaredMagnitudes() {
    let r = Array(repeating: 1.0, count: 513)
    let span1 = coderPartitionD5Span(1)!
    XCTAssertEqual(model2StepNEpart(r, span1)!, 17.0)
    var r2 = Array(repeating: 0.0, count: 513)
    r2[0] = 3.0
    r2[16] = 2.0
    XCTAssertEqual(model2StepNEpart(r2, span1)!, 13.0)
    XCTAssertTrue((model2StepNEpart(Array(r[..<16]), span1) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_n_npart_width_split
  func testModel2StepNNpartWidthSplit() {
    let span1 = coderPartitionD5Span(1)!
    XCTAssertEqual(span1.width, 0)
    var thr = Array(repeating: 2.0, count: 513)
    thr[4] = 0.5
    let npart = model2StepNNpart(thr, span1)!
    XCTAssertTrue(abs((npart - 0.5 * 17.0)) < 1.0e-12)
    thr[6] = 0.0
    let npart2 = model2StepNNpart(thr, span1)!
    XCTAssertTrue(abs((npart2 - 0.5 * 17.0)) < 1.0e-12)
    let zeros = Array(repeating: 0.0, count: 513)
    XCTAssertEqual(model2StepNNpart(zeros, span1)!, 0.0)
    let span13 = coderPartitionD5Span(13)!
    XCTAssertEqual(span13.width, 1)
    let thr2 = Array(repeating: 0.25, count: 513)
    let lines = Double(span13.omegaHigh - span13.omegaLow + 1)
    let npart3 = model2StepNNpart(thr2, span13)!
    XCTAssertTrue(abs((npart3 - 0.25 * lines)) < 1.0e-12)
    XCTAssertTrue((model2StepNNpart(Array(thr2[..<200]), span13) == nil))
  }

  // upstream-test: src/psy.rs::model2_step_n_smr_full_vector
  func testModel2StepNSmrFullVector() {
    XCTAssertTrue(abs((model2StepNSmrDB(1.0, 1.0))) < 1.0e-15)
    XCTAssertTrue(abs((model2StepNSmrDB(10.0, 1.0) - 10.0)) < 1.0e-12)
    let r = Array(repeating: 1.0, count: 513)
    let thr = Array(repeating: 0.1, count: 513)
    let smr = model2StepNSmr(r, thr)!
    XCTAssertEqual(smr.count, 32)
    for s in smr {
      XCTAssertTrue(abs((s - 10.0)) < 1.0e-9)
    }
    XCTAssertTrue((model2StepNSmr(Array(r[..<512]), thr) == nil))
    XCTAssertTrue((model2StepNSmr(r, Array(thr[..<512])) == nil))
  }

  // upstream-test: src/psy.rs::model2_steps_h_to_l_chain_to_line_thresholds
  func testModel2StepsHToLChainToLineThresholds() {
    let fs = AnnexDSamplingRate.hz32000
    let partitions = fs.partitions
    let nparts = partitions.count
    let tb = Array(repeating: 0.0, count: nparts)
    let snr = model2StepHSnr(tb, partitions)!
    XCTAssertTrue(snr.allSatisfy({ s in (5.5...20.0).contains(s) }))
    let bc: [Double] = Array(snr.map({ s in model2StepIBc(s) }))
    let en = Array(repeating: 1.0, count: nparts)
    let nb = model2StepJNb(en, bc)!
    let nbLines = model2StepKNbLines(nb, partitions)!
    XCTAssertEqual(nbLines.count, 513)
    let expected = Foundation.pow((10.0), -0.55)
    XCTAssertTrue(abs((nbLines[0] - expected)) < 1.0e-12)
    let absthr: [Double] = Array(
      (1...513).map({ w in
        fs.absoluteThreshold(for: w).map({ db in model2AbsthrEnergy(db, 0.0) }) ?? 0.0
      }))
    let thr = model2StepLThrLines(nbLines, absthr)!
    XCTAssertTrue(abs((thr[0] - Foundation.pow((10.0), 5.823))) < 1.0e-6 * thr[0])
    for w in 0..<513 {
      XCTAssertTrue(thr[w] >= nbLines[w] && thr[w] >= absthr[w])
    }
  }
}

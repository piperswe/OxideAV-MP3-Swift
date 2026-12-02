import XCTest

@testable import OxideAVMP3

final class Model1SpectrumTests: XCTestCase {
  // upstream-test: src/psy.rs::hann_window_domain_and_endpoints
  func testHannWindowDomainAndEndpoints() {
    XCTAssertEqual(model1HannWindow(0, 0), nil)
    XCTAssertEqual(model1HannWindow(1024, 1024), nil)
    XCTAssertEqual(model1HannWindow(Int.max, 1024), nil)
    XCTAssertEqual(model1HannWindow(0, 1024), 0.0)
    let mid = model1HannWindow(512, 1024)!
    XCTAssertTrue(abs((mid - sqrt((8.0 / 3.0)))) < 1e-15)
  }

  // upstream-test: src/psy.rs::hann_window_symmetry_and_unit_power
  func testHannWindowSymmetryAndUnitPower() {
    let n = MODEL1_FFT_LEN_LAYER2
    for i in 1..<n {
      let a = model1HannWindow(i, n)!
      let b = model1HannWindow(n - i, n)!
      XCTAssertTrue(abs((a - b)) < 1e-12)
    }
    let power: Double = (0..<n).map({ i in
      let h = model1HannWindow(i, n)!
      return h * h
    }).reduce(0, +)
    XCTAssertTrue(abs((power - Double(n))) < 1e-6)
  }

  // upstream-test: src/psy.rs::power_density_rejects_non_spec_lengths
  func testPowerDensityRejectsNonSpecLengths() {
    XCTAssertTrue((model1PowerDensitySpectrum([]) == nil))
    XCTAssertTrue((model1PowerDensitySpectrum(Array(repeating: 0.0, count: 100)) == nil))
    XCTAssertTrue((model1PowerDensitySpectrum(Array(repeating: 0.0, count: 576)) == nil))
    XCTAssertTrue((model1PowerDensitySpectrum(Array(repeating: 0.0, count: 2048)) == nil))
  }

  // upstream-test: src/psy.rs::power_density_output_is_inclusive_half_spectrum
  func testPowerDensityOutputIsInclusiveHalfSpectrum() {
    let x1 = model1PowerDensitySpectrum(Array(repeating: 0.5, count: MODEL1_FFT_LEN_LAYER1))!
    XCTAssertEqual(x1.count, MODEL1_FFT_LEN_LAYER1 / 2 + 1)
    let x2 = model1PowerDensitySpectrum(Array(repeating: 0.5, count: MODEL1_FFT_LEN_LAYER2))!
    XCTAssertEqual(x2.count, MODEL1_FFT_LEN_LAYER2 / 2 + 1)
  }

  // upstream-test: src/psy.rs::power_density_dc_anchor
  func testPowerDensityDcAnchor() {
    let n = MODEL1_FFT_LEN_LAYER2
    let x = model1PowerDensitySpectrum(Array(repeating: 1.0, count: n))!
    let expectDc = 10.0 * log10((2.0 / 3.0))
    XCTAssertTrue(abs((x[0] - expectDc)) < 1e-9)
    for (_, line) in x.enumerated().dropFirst(2) {
      XCTAssertTrue(line < -250.0)
    }
  }

  // upstream-test: src/psy.rs::power_density_pure_tone_anchors
  func testPowerDensityPureToneAnchors() {
    let n = MODEL1_FFT_LEN_LAYER2
    let k0 = 100
    let s: [Double] = Array(
      (0..<n).map({ l in sin((2.0 * Double.pi * (Double(k0)) * (Double(l)) / (Double(n)))) }))
    let x = model1PowerDensitySpectrum(s)!
    let peakExpect = 10.0 * log10((1.0 / 6.0))
    let sideExpect = 10.0 * log10((1.0 / 24.0))
    XCTAssertTrue(abs((x[k0] - peakExpect)) < 1e-9)
    XCTAssertTrue(abs((x[k0 - 1] - sideExpect)) < 1e-9)
    XCTAssertTrue(abs((x[k0 + 1] - sideExpect)) < 1e-9)
    for (k, line) in x.enumerated() {
      if k + 2 <= k0 || k >= k0 + 2 {
        XCTAssertTrue(line < -250.0)
      }
    }
    XCTAssertTrue(abs(((x[k0] - x[k0 + 1]) - 10.0 * log10(4.0))) < 1e-9)
  }

  // upstream-test: src/psy.rs::power_density_matches_direct_dft_evaluation
  func testPowerDensityMatchesDirectDftEvaluation() {
    for n in [MODEL1_FFT_LEN_LAYER1, MODEL1_FFT_LEN_LAYER2] {
      let s = lcgSamples(n, 0x0D15_EA5E)
      let fast = model1PowerDensitySpectrum(s)!
      let slow = directPowerDensity(s)
      XCTAssertEqual(fast.count, slow.count)
      for (_, (a, b)) in zip(fast, slow).enumerated() {
        XCTAssertTrue(abs((a - b)) < 1e-8)
      }
    }
  }

  // upstream-test: src/psy.rs::power_density_silent_block_is_negative_infinity
  func testPowerDensitySilentBlockIsNegativeInfinity() {
    let x = model1PowerDensitySpectrum(Array(repeating: 0.0, count: MODEL1_FFT_LEN_LAYER2))!
    XCTAssertTrue(x.allSatisfy({ v in v == (-Double.infinity) }))
  }

  // upstream-test: src/psy.rs::normalize_pins_maximum_to_96db_and_preserves_deltas
  func testNormalizePinsMaximumTo96DbAndPreservesDeltas() {
    var x = [-30.0, -7.5, 12.25, 3.0, (-Double.infinity)]
    let offset = model1NormalizeTo96dbSpl(&x)!
    XCTAssertEqual(offset, MODEL1_SPL_REFERENCE_DB - 12.25)
    let max = x.reduce((-Double.infinity), max)
    XCTAssertEqual(max, MODEL1_SPL_REFERENCE_DB)
    XCTAssertEqual(x[2] - x[0], 12.25 - (-30.0))
    XCTAssertEqual(x[2] - x[1], 12.25 - (-7.5))
    XCTAssertEqual(x[4], (-Double.infinity))
  }

  // upstream-test: src/psy.rs::normalize_already_at_reference_is_identity
  func testNormalizeAlreadyAtReferenceIsIdentity() {
    var x = [96.0, 50.0, -10.0]
    let offset = model1NormalizeTo96dbSpl(&x)!
    XCTAssertEqual(offset, 0.0)
    XCTAssertEqual(x, [96.0, 50.0, -10.0])
  }

  // upstream-test: src/psy.rs::normalize_refuses_spectra_without_finite_maximum
  func testNormalizeRefusesSpectraWithoutFiniteMaximum() {
    var empty: [Double] = []
    XCTAssertEqual(model1NormalizeTo96dbSpl(&empty), nil)
    var silent = Array(repeating: (-Double.infinity), count: 5)
    XCTAssertEqual(model1NormalizeTo96dbSpl(&silent), nil)
    XCTAssertTrue(silent.allSatisfy({ v in v == (-Double.infinity) }))
  }

  // upstream-test: src/psy.rs::step1_pipeline_tone_normalizes_to_reference
  func testStep1PipelineToneNormalizesToReference() {
    let n = MODEL1_FFT_LEN_LAYER2
    let k0 = 64
    let s: [Double] = Array(
      (0..<n).map({ l in 0.25 * sin((2.0 * Double.pi * (Double(k0)) * (Double(l)) / (Double(n)))) })
    )
    var x = model1PowerDensitySpectrum(s)!
    let offset = model1NormalizeTo96dbSpl(&x)!
    XCTAssertTrue(offset.isFinite)
    XCTAssertEqual(x[k0], MODEL1_SPL_REFERENCE_DB)
    XCTAssertTrue(abs(((x[k0] - x[k0 + 1]) - 10.0 * log10(4.0))) < 1e-9)
  }

  // upstream-test: src/psy.rs::step2_scf_term_anchors
  func testStep2ScfTermAnchors() {
    let unit = model1Step2ScfTermDB(1.0)
    let expect = 20.0 * log10(32768.0) - 10.0
    XCTAssertTrue(abs((unit - expect)) < 1e-12)
    XCTAssertTrue(abs((unit - 80.30899869919435)) < 1e-9)
    let tiny = model1Step2ScfTermDB(1.0 / 32768.0)
    XCTAssertTrue(abs((tiny - (-MODEL1_STEP2_PEAK_RMS_CORRECTION_DB))) < 1e-12)
    let doubled = model1Step2ScfTermDB(2.0)
    XCTAssertTrue(abs(((doubled - unit) - 20.0 * log10(2.0))) < 1e-12)
  }

  // upstream-test: src/psy.rs::step2_lsb_is_outer_maximum
  func testStep2LsbIsOuterMaximum() {
    let scfTerm = model1Step2ScfTermDB(0.5)
    XCTAssertEqual(model1Step2LsbDB(scfTerm + 5.0, 0.5), scfTerm + 5.0)
    XCTAssertEqual(model1Step2LsbDB(scfTerm - 5.0, 0.5), scfTerm)
    XCTAssertEqual(model1Step2LsbDB((-Double.infinity), 0.5), scfTerm)
  }

  // upstream-test: src/psy.rs::step2_xspl_power_sum_anchors
  func testStep2XsplPowerSumAnchors() {
    XCTAssertTrue(abs((model1Step2XsplDB([-7.5]) - (-7.5))) < 1e-12)
    let two = model1Step2XsplDB([20.0, 20.0])
    XCTAssertTrue(abs(((two - 20.0) - 10.0 * log10(2.0))) < 1e-12)
    let withSilence = model1Step2XsplDB([20.0, (-Double.infinity)])
    XCTAssertTrue(abs((withSilence - 20.0)) < 1e-12)
    XCTAssertEqual(model1Step2XsplDB([]), (-Double.infinity))
    XCTAssertEqual(
      model1Step2XsplDB(Array(repeating: (-Double.infinity), count: 4)), (-Double.infinity))
  }

  // upstream-test: src/psy.rs::step2_subband_accessors_reject_bad_inputs
  func testStep2SubbandAccessorsRejectBadInputs() {
    let x = Array(repeating: 0.0, count: MODEL1_FFT_LEN_LAYER2 / 2 + 1)
    XCTAssertTrue((model1Step2SubbandMaxLineDB(x, 0) == nil))
    XCTAssertTrue((model1Step2SubbandMaxLineDB(x, 33) == nil))
    XCTAssertTrue((model1Step2SubbandXsplDB(x, 0) == nil))
    XCTAssertTrue((model1Step2SubbandXsplDB(x, 33) == nil))
    let short = Array(repeating: 0.0, count: MODEL1_FFT_LEN_LAYER1 / 2 + 1)
    XCTAssertTrue((model1Step2SubbandMaxLineDB(short, 1) == nil))
    XCTAssertTrue((model1Step2SubbandXsplDB(short, 1) == nil))
  }

  // upstream-test: src/psy.rs::step2_subband_max_finds_planted_line_via_d5_span
  func testStep2SubbandMaxFindsPlantedLineViaD5Span() {
    for n in 1...32 {
      let (low, high) = coderPartitionD5LineRange(n)!
      var x = Array(repeating: -300.0, count: MODEL1_FFT_LEN_LAYER2 / 2 + 1)
      let k = (Int(low) - 1) + (Int(high) - Int(low)) / 2
      x[k] = -3.25
      XCTAssertEqual(model1Step2SubbandMaxLineDB(x, n), -3.25)
    }
  }

  // upstream-test: src/psy.rs::step2_subband_spans_share_boundary_cells
  func testStep2SubbandSpansShareBoundaryCells() {
    let n = 7
    let (_, high) = coderPartitionD5LineRange(n)!
    var x = Array(repeating: -300.0, count: MODEL1_FFT_LEN_LAYER2 / 2 + 1)
    x[Int(high) - 1] = 1.5
    XCTAssertEqual(model1Step2SubbandMaxLineDB(x, n), 1.5)
    XCTAssertEqual(model1Step2SubbandMaxLineDB(x, n + 1), 1.5)
  }

  // upstream-test: src/psy.rs::step2_xspl_dominates_max_line_on_broadband_spectrum
  func testStep2XsplDominatesMaxLineOnBroadbandSpectrum() {
    let s = lcgSamples(MODEL1_FFT_LEN_LAYER2, 0xFEED_F00D)
    let x = model1PowerDensitySpectrum(s)!
    for n in 1...32 {
      let maxLine = model1Step2SubbandMaxLineDB(x, n)!
      let xspl = model1Step2SubbandXsplDB(x, n)!
      XCTAssertTrue(xspl >= maxLine - 1e-12)
    }
  }

  // upstream-test: src/psy.rs::step2_lsb_end_to_end_from_step1_spectrum
  func testStep2LsbEndToEndFromStep1Spectrum() {
    let nFft = MODEL1_FFT_LEN_LAYER2
    let k0 = 100
    let s: [Double] = Array(
      (0..<nFft).map({ l in sin((2.0 * Double.pi * (Double(k0)) * (Double(l)) / (Double(nFft)))) }))
    var x = model1PowerDensitySpectrum(s)!
    _ = model1NormalizeTo96dbSpl(&x)!
    let part = firstPartitionContainingLine(101)!
    XCTAssertEqual(part, 7)
    let maxLine = model1Step2SubbandMaxLineDB(x, part)!
    XCTAssertEqual(maxLine, MODEL1_SPL_REFERENCE_DB)
    let lsb = model1Step2LsbDB(maxLine, 1.0 / 32768.0)
    XCTAssertEqual(lsb, MODEL1_SPL_REFERENCE_DB)
    let hugeScfTerm = model1Step2ScfTermDB(100.0)
    XCTAssertTrue(hugeScfTerm > MODEL1_SPL_REFERENCE_DB)
    XCTAssertEqual(model1Step2LsbDB(maxLine, 100.0), hugeScfTerm)
  }
}

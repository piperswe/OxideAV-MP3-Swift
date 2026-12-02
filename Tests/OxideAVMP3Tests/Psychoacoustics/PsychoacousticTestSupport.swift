import XCTest

@testable import OxideAVMP3

func neighboringPairs<C: Collection>(_ values: C) -> [[C.Element]] {
  zip(values, values.dropFirst()).map { [$0, $1] }
}

func overheadFixture() -> BitAllocOverhead {
  BitAllocOverhead(cb: 1000, bhdr: 32, bcrc: 0, bbal: 64, banc: 0)
}

func lcgSamples(_ count: Int, _ initial: UInt64) -> [Double] {
  var state = initial
  return (0..<count).map { _ in
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(state >> 32) / 2147483648.0 - 1
  }
}

func directPowerDensity(_ samples: [Double]) -> [Double] {
  let n = samples.count
  let inverse = 1.0 / Double(n)
  return (0...n / 2).map { k in
    var real = 0.0
    var imaginary = 0.0
    for (i, sample) in samples.enumerated() {
      let value = model1HannWindow(i, n)! * sample
      let angle = -2 * Double.pi * Double(k) * Double(i) / Double(n)
      real += value * cos(angle)
      imaginary += value * sin(angle)
    }
    let r = real * inverse
    let im = imaginary * inverse
    return 10 * log10(r * r + im * im)
  }
}

func flatSpectrumL2(_ level: Double) -> [Double] {
  Array(repeating: level, count: 513)
}

func d1Cases() -> [([Model1ThresholdEntry], MPEGLayer, AnnexDSamplingRate, Int)] {
  [
    (MODEL1_THRESHOLD_D1A, .layerI, .hz32000, 512), (MODEL1_THRESHOLD_D1B, .layerI, .hz44100, 512),
    (MODEL1_THRESHOLD_D1C, .layerI, .hz48000, 512),
    (MODEL1_THRESHOLD_D1D, .layerII, .hz32000, 1024),
    (MODEL1_THRESHOLD_D1E, .layerII, .hz44100, 1024),
    (MODEL1_THRESHOLD_D1F, .layerII, .hz48000, 1024),
  ]
}

let D3A_BVAL_ANCHOR_20 = [
  0.00, 0.63, 1.56, 2.50, 3.44, 4.34, 5.17, 5.94, 6.63, 7.28,
  7.90, 8.50, 9.06, 9.65, 10.28, 10.87, 11.41, 11.92, 12.39, 12.83,
]

let ALL_RATES = AnnexDSamplingRate.allCases

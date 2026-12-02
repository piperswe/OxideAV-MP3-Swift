import Foundation

enum AnnexDSamplingRate: Int, CaseIterable, Sendable {
    case hz32000 = 32000, hz44100 = 44100, hz48000 = 48000

    func partitionIndex(for line: Int) -> Int? {
        partitions.firstIndex { $0.wlow <= line && line <= $0.whigh }.map { $0 + 1 }
    }

    func absoluteThreshold(for line: Int) -> Double? {
        absoluteThresholds.first { $0.lower <= line && line <= $0.higher }?.absthrDB
    }

    var longPartitions: [Layer3PartitionLong] {
        switch self {
        case .hz48000: LAYER3_PARTITIONS_LONG_C7A
        case .hz44100: LAYER3_PARTITIONS_LONG_C7B
        case .hz32000: LAYER3_PARTITIONS_LONG_C7C
        }
    }

    var shortPartitions: [Layer3PartitionShort] {
        switch self {
        case .hz48000: LAYER3_PARTITIONS_SHORT_C7D
        case .hz44100: LAYER3_PARTITIONS_SHORT_C7E
        case .hz32000: LAYER3_PARTITIONS_SHORT_C7F
        }
    }

    var partitionBarkValues: [Double] { partitions.map(\.bval) }
    var longPartitionWidths: [Int] { longPartitions.map(\.lines) }
    var shortPartitionWidths: [Int] { shortPartitions.map(\.lines) }

    var longConversion: [Layer3SfbConversion] {
        switch self {
        case .hz48000: LAYER3_SFB_CONVERSION_LONG_C8A
        case .hz44100: LAYER3_SFB_CONVERSION_LONG_C8B
        case .hz32000: LAYER3_SFB_CONVERSION_LONG_C8C
        }
    }

    var shortConversion: [Layer3SfbConversion] {
        switch self {
        case .hz48000: LAYER3_SFB_CONVERSION_SHORT_C8D
        case .hz44100: LAYER3_SFB_CONVERSION_SHORT_C8E
        case .hz32000: LAYER3_SFB_CONVERSION_SHORT_C8F
        }
    }

    var partitions: [Model2PartitionEntry] {
        switch self {
        case .hz32000: MODEL2_PARTITION_D3A
        case .hz44100: MODEL2_PARTITION_D3B
        case .hz48000: MODEL2_PARTITION_D3C
        }
    }

    var absoluteThresholds: [Model2AbsThrEntry] {
        switch self {
        case .hz32000: MODEL2_ABSTHR_D4A
        case .hz44100: MODEL2_ABSTHR_D4B
        case .hz48000: MODEL2_ABSTHR_D4C
        }
    }
}

/// Unnormalized radix-two FFT. The operation order follows the reference butterflies.
func psychoFFT(real: inout [Double], imaginary: inout [Double]) {
    let count = real.count
    var j = 0
    for i in 1..<count {
        var bit = count >> 1
        while j & bit != 0 {
            j ^= bit
            bit >>= 1
        }
        j |= bit
        if i < j {
            real.swapAt(i, j)
            imaginary.swapAt(i, j)
        }
    }
    var length = 2
    while length <= count {
        let half = length / 2
        let angle = -2 * Double.pi / Double(length)
        let stepRe = cos(angle), stepIm = sin(angle)
        for base in stride(from: 0, to: count, by: length) {
            var wr = 1.0, wi = 0.0
            for k in base..<(base + half) {
                let ur = real[k], ui = imaginary[k]
                let tr = real[k + half], ti = imaginary[k + half]
                let vr = tr * wr - ti * wi
                let vi = tr * wi + ti * wr
                real[k] = ur + vr
                imaginary[k] = ui + vi
                real[k + half] = ur - vr
                imaginary[k + half] = ui - vi
                let nextRe = wr * stepRe - wi * stepIm
                wi = wr * stepIm + wi * stepRe
                wr = nextRe
            }
        }
        length <<= 1
    }
}

struct Model2Polar: Equatable, Sendable {
    let r: [Double]
    let f: [Double]

    static func zeroed(lines: Int = MODEL2_FFT_LINES) -> Self {
        let zero = Array(repeating: 0.0, count: lines)
        return Self(r: zero, f: zero)
    }

    static func hann(_ oneBasedIndex: Int, length: Int) -> Double? {
        guard (1...length).contains(oneBasedIndex) else { return nil }
        return 0.5 - 0.5 * cos(2 * Double.pi * (Double(oneBasedIndex) - 0.5) / Double(length))
    }

    static func spectrum(_ samples: [Double], length: Int) -> Self? {
        guard samples.count == length && (length == MODEL2_LAYER3_FFT_LEN_SHORT || length == MODEL2_FFT_LEN) else { return nil }
        var real = samples.enumerated().map { hann($0.offset + 1, length: length)! * $0.element }
        var imaginary = Array(repeating: 0.0, count: length)
        psychoFFT(real: &real, imaginary: &imaginary)
        let lines = 0...length / 2
        return Self(r: lines.map { hypot(real[$0], imaginary[$0]) },
                    f: lines.map { atan2(imaginary[$0], real[$0]) })
    }

    static func predict(_ recent: Self, _ older: Self) -> Self? {
        guard recent.r.count == recent.f.count, older.r.count == older.f.count,
              recent.r.count == older.r.count else { return nil }
        return Self(r: zip(recent.r, older.r).map(model2StepCPredict),
                    f: zip(recent.f, older.f).map(model2StepCPredict))
    }

    static func unpredictability(_ r: Double, _ f: Double, _ predictedR: Double, _ predictedF: Double) -> Double {
        let den = r + abs(predictedR)
        if den == 0 { return 0 }
        let dre = r * cos(f) - predictedR * cos(predictedF)
        let dim = r * sin(f) - predictedR * sin(predictedF)
        return hypot(dre, dim) / den
    }

    func unpredictability(predicted: Self, through limit: Int? = nil) -> [Double]? {
        guard r.count == f.count, r.count == predicted.r.count, r.count == predicted.f.count else { return nil }
        return r.indices.map { i in
            if let limit, i + 1 > limit { return MODEL2_CW_ABOVE_LIMIT }
            return Self.unpredictability(r[i], f[i], predicted.r[i], predicted.f[i])
        }
    }
}

func model2Reconstruct(window: [Double], samples: [Double], length: Int) -> [Double]? {
    guard window.count == length, !samples.isEmpty, samples.count <= length else { return nil }
    return window.dropFirst(samples.count) + samples
}

func model2IblenInRange(_ size: Int) -> Bool { size > 384 && size < 640 }

func model2StepCPredict(_ recent: Double, _ older: Double) -> Double { 2 * recent - older }

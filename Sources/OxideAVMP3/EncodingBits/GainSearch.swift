// Scale the unit-gain spectrum once for all gain trials. At a rounding
// boundary use the Float quantizer, which defines the bitstream exactly.
import Foundation

struct GainSearch {
    private let normalized: [Float]
    private let powers: [Double]
    private let peaks: [(Float, QuantizationBand)]

    init(_ quantizer: SpectralQuantizer) {
        var magnitudes = [Float](repeating: 0, count: 576)
        var powers = [Double](repeating: 0, count: 576)
        var peaks: [(Float, QuantizationBand)] = []
        for band in quantizer.bands {
            let step = exp2(Float(-2 * band.subblockGain)) * band.scale
            var peak: Float = 0
            for i in band.range {
                let value = quantizer.spectrum[i]
                peak = max(peak, abs(value))
                let ratio = abs(value) / step
                magnitudes[i] = ratio.isFinite ? ratio : 0
                let magnitude = pow(Double(abs(value)) / Double(step), 0.75)
                powers[i] = value < 0 ? -magnitude : magnitude
            }
            if peak > 0 { peaks.append((peak, band)) }
        }
        self.peaks = peaks
        self.powers = powers
        normalized = magnitudes.sorted()
    }

    func overReach(at gain: Int, limit: Int) -> Bool {
        peaks.contains { peak, band in
            let step = exp2(Float(gain - 210 - 8 * band.subblockGain) * 0.25) * band.scale
            return quantizeLine(peak, step) > limit
        }
    }

    // Every nonzero symbol costs at least one sign bit.
    // Count only symbols comfortably above the 0.5 rounding threshold.
    func bitFloor(at gain: Int) -> Int {
        let threshold = Float(pow(0.5, 4.0 / 3) * exp2(Double(gain - 210) / 4) * 1.001)
        var low = 0
        var high = normalized.count
        while low < high {
            let mid = (low + high) / 2
            if normalized[mid] < threshold { low = mid + 1 } else { high = mid }
        }
        return normalized.count - low
    }

    func scaledLines(at gain: Int) -> [Int]? {
        let scale = exp2(-3 * Double(gain - 210) / 16)
        var result = [Int](repeating: 0, count: powers.count)
        for i in powers.indices {
            let value = abs(powers[i]) * scale
            guard value < 1e6, abs(value - floor(value) - 0.5) > value * 4e-6 + 1e-6 else { return nil }
            let magnitude = Int(value.rounded())
            result[i] = powers[i] < 0 ? -magnitude : magnitude
        }
        return result
    }
}

// Scale the unit-gain spectrum once for all gain trials. At a rounding
// boundary use the Float quantizer, which defines the bitstream exactly.
import Foundation

// A pair costs at least half the sum of the two per-magnitude code
// floors. Each nonzero line also contributes a sign bit. Cap the code
// floor for magnitude 1 so it also holds for the count1 partition.
private let bitFloorSteps: [(threshold: Double, halfBits: Int)] = {
    let reaches = selectableBigTables.map(bigTableReach)
    let maximum = reaches.max()!
    let magnitudes = Set(Array(1...15) + reaches.filter { $0 >= 15 && $0 < maximum }.map { $0 + 1 }).sorted()
    var floors = magnitudes.map(minimumPairBits)
    for i in floors.indices.dropLast().reversed() { floors[i] = min(floors[i], floors[i + 1]) }
    var charged = 0
    var steps: [(Double, Int)] = []
    for (magnitude, floor) in zip(magnitudes, floors) {
        let charge = 2 + (magnitude == 1 ? min(floor, 2) : floor)
        if charge > charged {
            steps.append((pow(Double(magnitude) - 0.5, 4.0 / 3) * 1.001, charge - charged))
            charged = charge
        }
    }
    return steps
}()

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
                let root = (Double(abs(value)) / Double(step)).squareRoot()
                let magnitude = root * root.squareRoot()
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
            quantizeLine(peak, band.step(at: gain)) > limit
        }
    }

    func bitFloor(at gain: Int) -> Int {
        let scale = exp2(Double(gain - 210) / 4)
        var halfBits = 0
        for (unitThreshold, cost) in bitFloorSteps {
            let threshold = Float(unitThreshold * scale)
            var low = 0
            var high = normalized.count
            while low < high {
                let mid = (low + high) / 2
                if normalized[mid] < threshold { low = mid + 1 } else { high = mid }
            }
            let count = normalized.count - low
            if count == 0 { break }
            halfBits += count * cost
        }
        return halfBits / 2
    }

    func scaledLines(at gain: Int) -> [Int]? {
        let scale = exp2(-3 * Double(gain - 210) / 16)
        var result = [Int](repeating: 0, count: powers.count)
        for i in powers.indices {
            let value = abs(powers[i]) * scale
            let lower = value.rounded(.down)
            let fraction = value - lower
            guard value < 1e6, abs(fraction - 0.5) > value * 4e-6 + 1e-6 else { return nil }
            let magnitude = Int(lower) + (fraction >= 0.5 ? 1 : 0)
            result[i] = powers[i] < 0 ? -magnitude : magnitude
        }
        return result
    }
}

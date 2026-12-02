import Foundation

/// Modified discrete cosine transform for the encoder's hybrid filterbank.
enum ForwardMDCT {
    private static func coefficients(_ n: Int) -> [[Double]] {
        let scale = Double.pi / (2 * Double(n))
        return (0..<n).map { i in
            let a = Double(2 * i + 1 + n / 2)
            return (0..<n / 2).map { k in cos(scale * a * Double(2 * k + 1)) }
        }
    }

    private static let longCosines = coefficients(36)
    private static let shortCosines = coefficients(12)
    static let longSines = (0..<36).map { sin((Double.pi / 36) * (Double($0) + 0.5)) }
    static let shortSines = (0..<12).map { sin((Double.pi / 12) * (Double($0) + 0.5)) }

    static func transform(_ samples: [Double]) -> [Double] {
        let n = samples.count
        let matrix: [[Double]]
        switch n {
        case 36: matrix = longCosines
        case 12: matrix = shortCosines
        default:
            // Only the two codec sizes share a cached matrix. Keep storage
            // linear for callers evaluating other transform lengths.
            let scale = Double.pi / (2 * Double(n))
            return (0..<n / 2).map { k in
                let phase = Double(2 * k + 1)
                var bin = 0.0
                for (i, sample) in samples.enumerated() {
                    let position = Double(2 * i + 1 + n / 2)
                    bin += sample * cos(scale * position * phase)
                }
                return bin
            }
        }
        var bins = [Double](repeating: 0, count: n / 2)
        for (i, sample) in samples.enumerated() {
            for k in bins.indices { bins[k] += sample * matrix[i][k] }
        }
        return bins
    }

    static func longWindow(_ samples: [Double], type: BlockType) -> [Double] {
        precondition(samples.count == 36)
        return samples.indices.map { i in
            switch (type, i) {
            case (.start, 18..<24), (.end, 12..<18): return samples[i]
            case (.start, 24..<30): return samples[i] * shortSines[i - 18]
            case (.end, 6..<12): return samples[i] * shortSines[i - 6]
            case (.start, 30..<36), (.end, 0..<6): return 0
            default: return samples[i] * longSines[i]
            }
        }
    }

    static func shortWindows(_ samples: [Double]) -> [[Double]] {
        precondition(samples.count == 36)
        return (0..<3).map { j in
            (0..<12).map { k in samples[6 + 6 * j + k] * shortSines[k] }
        }
    }

    /// Convert subband order to scalefactor-band/window order for transmission.
    static func forwardReorder(_ spectrum: [Float], short: Bool, mixed: Bool, bandStarts: [Int]) -> [Float] {
        guard short else { return spectrum }
        precondition(bandStarts.count >= 13 && spectrum.count == 576)
        var result = spectrum
        for sfb in (mixed ? 3 : 0)..<13 {
            let base = bandStarts[sfb] * 3
            let width = (sfb == 12 ? 192 : bandStarts[sfb + 1]) - bandStarts[sfb]
            for win in 0..<3 {
                for k in 0..<width { result[base + win * width + k] = spectrum[base + 3 * k + win] }
            }
        }
        return result
    }
}

/// The 18 previous samples of a single subband.
struct MDCTState {
    private(set) var saved = [Double](repeating: 0, count: 18)

    mutating func forwardOverlap(_ current: [Double]) -> [Double] {
        precondition(current.count == 18)
        let input = saved + current
        saved = current
        return input
    }

    mutating func forwardShort(_ current: [Double]) -> [Float] {
        precondition(current.count == 18)
        let windows = ForwardMDCT.shortWindows(saved + current)
        var spectrum = [Float](repeating: 0, count: 18)
        for (index, window) in windows.enumerated() {
            for (k, bin) in ForwardMDCT.transform(window).enumerated() {
                spectrum[3 * k + index] = Float(bin / 3)
            }
        }
        saved = current
        return spectrum
    }
}

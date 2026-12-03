import Foundation

// ISO/IEC 11172-3, Table B.9 and §2.4.3.4.10.
let aliasCoefficients: [Double] = [-0.6, -0.535, -0.33, -0.185, -0.095, -0.041, -0.0142, -0.0037]
let aliasCS = aliasCoefficients.map { Float(1 / sqrt(1 + $0 * $0)) }
let aliasCA = aliasCoefficients.map { Float($0 / sqrt(1 + $0 * $0)) }

func aliasReduce(_ lines: [Float], _ gc: GranuleChannel) -> [Float] {
    let short = gc.windowSwitchingFlag && gc.blockType == .short
    if short && !gc.mixedBlockFlag { return lines }
    var output = lines
    for sb in 1..<(short ? 2 : 32) {
        for i in 0..<8 {
            let lo = sb * 18 - i - 1
            let hi = sb * 18 + i
            output[lo] = lines[lo] * aliasCS[i] - lines[hi] * aliasCA[i]
            output[hi] = lines[hi] * aliasCS[i] + lines[lo] * aliasCA[i]
        }
    }
    return output
}

struct IMDCTState {
    fileprivate var previous = [Float](repeating: 0, count: 576)

    func overlap(_ subband: Int) -> [Float] {
        guard (0..<32).contains(subband) else { return Array(repeating: 0, count: 18) }
        let start = 18 * subband
        return Array(previous[start..<start + 18])
    }
}

enum HybridTransform {
    static let longWindow = sineWindow(36)
    static let shortWindow = sineWindow(12)
    static let longCosines = cosines(36)
    static let shortCosines = cosines(12)

    private static func sineWindow(_ n: Int) -> [Double] {
        (0..<n).map { sin(Double.pi / Double(n) * (Double($0) + 0.5)) }
    }

    static func cosine(_ n: Int, _ i: Int, _ k: Int) -> Double {
        let scale = Double.pi / (2 * Double(n))
        return cos(scale * Double(2 * i + 1 + n / 2) * Double(2 * k + 1))
    }

    private static func cosines(_ n: Int) -> SIMDTransformMatrix {
        SIMDTransformMatrix(inputs: n / 2, outputs: n) { i, k in cosine(n, i, k) }
    }

    static func imdct(_ coefficients: [Double]) -> [Double] {
        let n = coefficients.count * 2
        var output = [Double](repeating: 0, count: n)
        switch n {
        case 36: longCosines.transform(coefficients, into: &output)
        case 12: shortCosines.transform(coefficients, into: &output)
        default:
            for (k, x) in coefficients.enumerated() {
                for i in output.indices { output[i] += x * cosine(n, i, k) }
            }
        }
        return output
    }

    static func windowLong(_ x: [Double], _ type: BlockType) -> [Double] {
        (0..<36).map { i in
            switch (type, i) {
            case (.start, 18..<24), (.end, 12..<18): return x[i]
            case (.start, 24..<30): return x[i] * shortWindow[i - 18]
            case (.end, 6..<12): return x[i] * shortWindow[i - 6]
            case (.start, 30..<36), (.end, 0..<6): return 0
            default: return x[i] * longWindow[i]
            }
        }
    }

    static func windowShort(_ blocks: [[Double]]) -> [Double] {
        var result = [Double](repeating: 0, count: 36)
        for win in 0..<3 { addShortWindow(blocks[win], at: win, into: &result) }
        return result
    }

    private static func addShortWindow(_ block: [Double], at win: Int, into output: inout [Double]) {
        let start = 6 + 6 * win
        for t in 0..<12 {
            let value = block[t] * shortWindow[t]
            if win > 0 && t < 6 {
                output[start + t] += value
            } else {
                output[start + t] = value
            }
        }
    }

    private static let startWindow = Array(longWindow.prefix(18))
        + Array(repeating: 1.0, count: 6) + Array(shortWindow.suffix(6))
    private static let endWindow = Array(repeating: 0.0, count: 6) + Array(shortWindow.prefix(6))
        + Array(repeating: 1.0, count: 6) + Array(longWindow.suffix(18))

    static func block(_ lines: [Float], at base: Int, type: BlockType,
                      into output: inout [Double], shortScratch: inout [Double]) {
        switch type {
        case .short:
            for i in 0..<6 {
                output[i] = 0
                output[30 + i] = 0
            }
            for win in 0..<3 {
                shortCosines.transform(into: &shortScratch) { Double(lines[base + 3 * $0 + win]) }
                addShortWindow(shortScratch, at: win, into: &output)
            }
        case .long, .start, .end:
            longCosines.transform(into: &output) { Double(lines[base + $0]) }
            let window: [Double]
            let active: Range<Int>
            switch type {
            case .start: (window, active) = (startWindow, 0..<30)
            case .end: (window, active) = (endWindow, 6..<36)
            default: (window, active) = (longWindow, 0..<36)
            }
            for i in active { output[i] *= window[i] }
            for i in 0..<active.lowerBound { output[i] = 0 }
            for i in active.upperBound..<36 { output[i] = 0 }
        }
    }
}

// Keep the overlap-added samples in synthesis order: one contiguous
// 32-subband row for each of the 18 time slots.
func imdctTimeRows(_ lines: [Float], _ gc: GranuleChannel, _ state: inout IMDCTState)
    -> (samples: [Double], activeSubbands: Int)
{
    var output = [Double](repeating: 0, count: 576)
    var z = [Double](repeating: 0, count: 36)
    var shortScratch = [Double](repeating: 0, count: 12)
    let type = !gc.windowSwitchingFlag && gc.blockType == .short ? .long : gc.blockType
    var active = 0
    for sb in 0..<32 {
        let base = 18 * sb
        let blockType = gc.windowSwitchingFlag && gc.mixedBlockFlag && sb < 2 ? .long : type
        if lines[base..<base + 18].allSatisfy({ $0 == 0 }) {
            for i in z.indices { z[i] = 0 }
        } else {
            HybridTransform.block(lines, at: base, type: blockType, into: &z, shortScratch: &shortScratch)
        }
        var nonzero = false
        for i in 0..<18 {
            let value = Float(z[i]) + state.previous[base + i]
            output[32 * i + sb] = (sb & i & 1) == 1 ? -Double(value) : Double(value)
            state.previous[base + i] = Float(z[i + 18])
            nonzero = nonzero || value != 0
        }
        if nonzero { active = sb + 1 }
    }
    return (output, active)
}

func imdctGranule(_ lines: [Float], _ gc: GranuleChannel, _ state: inout IMDCTState) -> [[Float]] {
    let rows = imdctTimeRows(lines, gc, &state).samples
    return (0..<32).map { sb in (0..<18).map { Float(rows[32 * $0 + sb]) } }
}

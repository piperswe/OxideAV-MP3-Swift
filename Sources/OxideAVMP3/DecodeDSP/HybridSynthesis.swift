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

    // Coefficients for each input line occupy a contiguous row.
    private static func cosines(_ n: Int) -> [Double] {
        (0..<n / 2).flatMap { k in (0..<n).map { i in cosine(n, i, k) } }
    }

    static func imdct(_ coefficients: [Double]) -> [Double] {
        let n = coefficients.count * 2
        let table: [Double]
        switch n {
        case 36: table = longCosines
        case 12: table = shortCosines
        default: table = cosines(n)
        }
        var output = [Double](repeating: 0, count: n)
        for (k, x) in coefficients.enumerated() {
            for i in output.indices {
                output[i] += x * table[k * n + i]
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
        for win in 0..<3 {
            let start = 6 + 6 * win
            for t in 0..<12 {
                let value = blocks[win][t] * shortWindow[t]
                if win > 0 && t < 6 {
                    result[start + t] += value
                } else {
                    result[start + t] = value
                }
            }
        }
        return result
    }

    static func block(_ lines: ArraySlice<Float>, _ gc: GranuleChannel, _ subband: Int) -> [Double] {
        let mixedLow = gc.windowSwitchingFlag && gc.mixedBlockFlag && subband < 2
        if mixedLow || !gc.windowSwitchingFlag || gc.blockType != .short {
            return windowLong(imdct(lines.map(Double.init)), mixedLow ? .long : gc.blockType)
        }
        let blocks = (0..<3).map { win in
            imdct((0..<6).map { k in Double(lines[lines.startIndex + 3 * k + win]) })
        }
        return windowShort(blocks)
    }
}

func imdctGranule(_ lines: [Float], _ gc: GranuleChannel, _ state: inout IMDCTState) -> [[Float]] {
    var output = [[Float]]()
    output.reserveCapacity(32)
    for sb in 0..<32 {
        let base = 18 * sb
        let z = HybridTransform.block(lines[base..<base + 18], gc, sb)
        var row = [Float](repeating: 0, count: 18)
        for i in 0..<18 {
            let value = Float(z[i]) + state.previous[base + i]
            row[i] = (sb & i & 1) == 1 ? -value : value
            state.previous[base + i] = Float(z[i + 18])
        }
        output.append(row)
    }
    return output
}

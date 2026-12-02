import Foundation

extension MP3Encoder {
    struct Intensity {
        var long = [Int](repeating: 7, count: 21)
        var short = [[Int]](repeating: [7, 7, 7], count: 12)
        var active = false
        var shortStart = 12
        var msEnd = 576
    }

    static func position(left: Double, right: Double, lsf: Bool) -> Int {
        guard right > 0 else { return 6 }
        if !lsf { return Int(min(6, max(0, (atan(sqrt(left / right)) * 12 / .pi).rounded()))) }
        guard left > 0 else { return 5 }
        let units = log(left / right) / (log(2.0) * 0.5)
        let grid = [0.0, -1, 1, -2, 2, -3, 3]
        return grid.indices.min { abs(grid[$0] - units) < abs(grid[$1] - units) }!
    }

    func coupleIntensity(_ pair: inout [[Float]], block: Block) -> Intensity {
        var result = Intensity()
        guard let floor = settings.intensityStartBand else { return result }
        let long = longBandStarts(rate, version)
        let short = shortBandStarts(rate, version)
        var left = pair[0]
        var right = pair[1]
        func fold(_ range: Range<Int>) -> Int {
            var l = 0.0
            var r = 0.0
            for i in range {
                l += Double(left[i]) * Double(left[i])
                r += Double(right[i]) * Double(right[i])
                left[i] += right[i]
                right[i] = 0
            }
            return Self.position(left: l, right: r, lsf: version.isLSF)
        }
        result.msEnd = long[floor]
        var start = floor
        let isShort = block.type == .short
        if !isShort, let threshold = settings.intensityAutoThreshold {
            start = 21
            for sfb in (floor..<21).reversed() {
                var total = 0.0
                var side = 0.0
                for i in long[sfb]..<long[sfb + 1] {
                    let l = Double(left[i])
                    let r = Double(right[i])
                    total += l * l + r * r
                    side += (l - r) * (l - r)
                }
                if total > 0 && side / (2 * total) > threshold { break }
                start = sfb
            }
        }
        let end = isShort ? (block.mixed ? 8 : 0) : 21
        if start < end {
            result.active = true
            for band in start..<end { result.long[band] = fold(long[band]..<long[band + 1]) }
            if !isShort { _ = fold(long[21]..<576) }
        }
        if isShort {
            let mapped = (0..<12).first { short[$0] >= long[floor] } ?? 11
            let first = max(block.mixed ? 3 : 0, mapped)
            result.shortStart = first
            result.active = true
            if !block.mixed { result.msEnd = 3 * short[first] }
            for band in first..<12 {
                let width = short[band + 1] - short[band]
                for w in 0..<3 {
                    let base = 3 * short[band] + w * width
                    result.short[band][w] = fold(base..<base + width)
                }
            }
            _ = fold(3 * short[12]..<576)
        }
        pair = [left, right]
        return result
    }

    func applyMidSide(_ spectra: inout [[[Float]]], regions: [Int]) -> Bool {
        switch settings.stereo {
        case .independent: return false
        case .midSide: break
        case .automatic(let threshold):
            for g in spectra.indices {
                var lr = 0.0
                var side = 0.0
                for i in 0..<regions[g] {
                    let l = Double(spectra[g][0][i])
                    let r = Double(spectra[g][1][i])
                    lr += l * l + r * r
                    side += (l - r) * (l - r)
                }
                if lr > 0 && side / (2 * lr) > threshold { return false }
            }
        }
        let invSqrt2 = Float(1 / sqrt(2.0))
        for g in spectra.indices {
            for i in 0..<regions[g] {
                let l = spectra[g][0][i]
                let r = spectra[g][1][i]
                spectra[g][0][i] = (l + r) * invSqrt2
                spectra[g][1][i] = (l - r) * invSqrt2
            }
        }
        return true
    }

    func writePositions(_ positions: Intensity, block: Block, lines: [Int], into factors: inout ScaleFactors) {
        guard let start = settings.intensityStartBand else { return }
        let isShort = block.type == .short
        let long = longBandStarts(rate, version)
        let longEnd = isShort ? (block.mixed ? 8 : 0) : 21
        if longEnd > 0 {
            let upper = isShort ? long[8] : 576
            let last = lines[..<upper].lastIndex { $0 != 0 }
            let tail = last.map { line in (0..<longEnd).first { long[$0 + 1] > line }.map { $0 + 1 } ?? longEnd } ?? 0
            for band in 0..<longEnd {
                if band >= start {
                    factors.long[band] = positions.long[band]
                } else if band >= tail {
                    factors.long[band] = 7
                }
            }
        }
        if isShort {
            let short = shortBandStarts(rate, version)
            let first = block.mixed ? 3 : 0
            for w in 0..<3 {
                var tail = first
                for band in first..<12 {
                    let width = short[band + 1] - short[band]
                    let base = 3 * short[band] + w * width
                    if lines[base..<base + width].contains(where: { $0 != 0 }) { tail = band + 1 }
                }
                for band in first..<12 {
                    if band >= positions.shortStart {
                        factors.short[band][w] = positions.short[band][w]
                    } else if band >= tail {
                        factors.short[band][w] = 7
                    }
                }
            }
        }
    }
}

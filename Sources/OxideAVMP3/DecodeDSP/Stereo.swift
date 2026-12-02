import Foundation

private let inverseSquareRootOfTwo = Float(0.7071067811865475244 as Double)

private func integerPower(_ value: Float, _ exponent: Int) -> Float {
    var base = value
    var n = exponent
    var result: Float = 1
    while n > 0 {
        if n & 1 == 1 { result *= base }
        n >>= 1
        if n > 0 { base *= base }
    }
    return result
}

private func intensityFactors(_ position: Int, _ scale: Bool, _ version: MPEGVersion) -> (Float, Float) {
    if version == .mpeg1 {
        let ratio = tan(Float(position) * Float(Double.pi) / 12)
        return (ratio / (1 + ratio), 1 / (1 + ratio))
    }
    guard position != 0 else { return (1, 1) }
    let base = scale ? inverseSquareRootOfTwo : sqrt(inverseSquareRootOfTwo)
    let factor = integerPower(base, (position + 1) / 2)
    return position % 2 == 1 ? (factor, 1) : (1, factor)
}

/// Apply the MS matrix below the intensity bound, then reconstruct the
/// intensity-coded bands. A short block has a separate bound for each window.
func processStereo(_ left: inout [Float], _ right: inout [Float],
                   _ rightSF: ScaleFactors, _ rightGC: GranuleChannel,
                   _ modeExtension: Int, _ sampleRate: Int, _ version: MPEGVersion) {
    let ms = modeExtension & 2 != 0
    let intensity = modeExtension & 1 != 0

    func process(_ lo: Int, _ hi: Int, step: Int, position: Int?) {
        if let position {
            let (kl, kr) = intensityFactors(position, rightSF.intensityScale, version)
            for i in stride(from: lo, to: hi, by: step) {
                let input = left[i]
                left[i] = input * kl
                right[i] = input * kr
            }
        } else if ms {
            for i in stride(from: lo, to: hi, by: step) {
                let mid = left[i]
                let side = right[i]
                left[i] = (mid + side) * inverseSquareRootOfTwo
                right[i] = (mid - side) * inverseSquareRootOfTwo
            }
        }
    }

    guard intensity else {
        if ms { process(0, 576, step: 1, position: nil) }
        return
    }
    let illegal = version == .mpeg1 ? nil : lsfIllegalIntensityPositions(rightGC)
    let short = rightGC.windowSwitchingFlag && rightGC.blockType == .short
    let shortBands = shortBandStarts(sampleRate, version) + [192]
    let longEnd = short ? (rightGC.mixedBlockFlag ? 3 * shortBands[3] : 0) : 576
    if longEnd > 0 {
        let longBands = longBandStarts(sampleRate, version) + [576]
        let last = right[..<longEnd].lastIndex(where: { $0 != 0 }) ?? -1
        for band in 0..<22 where longBands[band] < longEnd {
            let index = min(band, 20)
            let pos = rightSF.long[index]
            let legal = pos != (illegal?.long[index] ?? 7)
            process(longBands[band], min(longBands[band + 1], longEnd), step: 1,
                    position: legal && longBands[band] > last ? pos : nil)
        }
    }

    if short {
        let first = rightGC.mixedBlockFlag ? 3 : 0
        for window in 0..<3 {
            let last = stride(from: 573 + window, through: 3 * shortBands[first] + window, by: -3)
                .first(where: { right[$0] != 0 }) ?? -1
            for band in first..<13 {
                let index = min(band, 11)
                let pos = rightSF.short[index][window]
                let legal = pos != (illegal?.short[index][window] ?? 7)
                let start = 3 * shortBands[band] + window
                process(start, 3 * shortBands[band + 1], step: 3,
                        position: legal && start > last ? pos : nil)
            }
        }
    }
}

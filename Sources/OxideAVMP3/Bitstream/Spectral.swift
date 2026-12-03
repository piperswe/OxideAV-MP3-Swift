import Foundation

let pretab = [0,0,0,0,0,0,0,0,0,0,0,1,1,1,1,2,2,3,3,3,2]

func longBandStarts(_ rate: Int, _ version: MPEGVersion) -> [Int] {
    switch rate {
    case 16000, 22050, 11025, 12000:
        return [0,6,12,18,24,30,36,44,54,66,80,96,116,140,168,200,238,284,336,396,464,522]
    case 24000:
        return [0,6,12,18,24,30,36,44,54,66,80,96,114,136,162,194,232,278,332,394,464,540]
    case 32000:
        return [0,4,8,12,16,20,24,30,36,44,54,66,82,102,126,156,194,240,296,364,448,550]
    case 48000:
        return [0,4,8,12,16,20,24,30,36,42,50,60,72,88,106,128,156,190,230,276,330,384]
    case 8000:
        return [0,12,24,36,48,60,72,88,108,132,160,192,232,280,336,400,476,566,568,570,572,574]
    default:
        return [0,4,8,12,16,20,24,30,36,44,52,62,74,90,110,134,162,196,238,288,342,418]
    }
}

func shortBandStarts(_ rate: Int, _ version: MPEGVersion) -> [Int] {
    switch rate {
    case 16000, 12000, 11025: return [0,4,8,12,18,26,36,48,62,80,104,134,174]
    case 22050: return [0,4,8,12,18,24,32,42,56,74,100,132,174]
    case 24000: return [0,4,8,12,18,26,36,48,62,80,104,136,180]
    case 32000: return [0,4,8,12,16,22,30,42,58,78,104,138,180]
    case 48000: return [0,4,8,12,16,22,28,38,50,64,80,100,126]
    case 8000: return [0,8,16,24,36,52,72,96,124,160,162,164,166]
    default: return [0,4,8,12,16,22,30,40,52,66,84,106,136]
    }
}

private let maximumHuffmanMagnitude = 8206
// Center the lookup at zero so signed Huffman values use one indexing path.
private let pow43Lookup: [Float] = {
    let positive = (0...maximumHuffmanMagnitude).map { pow(Float($0), Float(4) / 3) }
    return positive.dropFirst().reversed().map { -$0 } + positive
}()

func signedPow43(_ line: Int) -> Float { signedPow43(line, lookup: pow43Lookup) }

@inline(__always)
private func signedPow43(_ line: Int, lookup: [Float]) -> Float {
    if (-maximumHuffmanMagnitude...maximumHuffmanMagnitude).contains(line) {
        return lookup[line + maximumHuffmanMagnitude]
    }
    let value = pow(Float(line.magnitude), Float(4) / 3)
    return line < 0 ? -value : value
}

func mixedLongLines(_ rate: Int, _ version: MPEGVersion) -> Int {
    3 * shortBandStarts(rate, version)[3]
}

func scalefactorMultiplier(_ scale: Bool) -> Float { scale ? 1 : 0.5 }

func requantizeLongRange(_ output: inout [Float], _ lines: [Int], _ sf: ScaleFactors,
                         _ range: Range<Int>, _ globalGain: Int, _ multiplier: Float, _ starts: [Int]) {
    let gain = exp2(Float(globalGain - 210) * 0.25)
    let lookup = pow43Lookup
    for band in starts.indices {
        let lower = max(range.lowerBound, starts[band])
        let upper = min(range.upperBound, band < 21 ? starts[band + 1] : 576)
        guard lower < upper else { continue }
        let scale = band < 21 ? sf.long[band] + (sf.preflag ? pretab[band] : 0) : 0
        let factor = exp2(-multiplier * Float(scale))
        // Keep the gain and band factor as two Float multiplications.
        var index = lower
        while index + 4 <= upper {
            let values = SIMD4(
                signedPow43(lines[index], lookup: lookup),
                signedPow43(lines[index + 1], lookup: lookup),
                signedPow43(lines[index + 2], lookup: lookup),
                signedPow43(lines[index + 3], lookup: lookup))
            let scaled = values * gain * factor
            output[index] = scaled[0]
            output[index + 1] = scaled[1]
            output[index + 2] = scaled[2]
            output[index + 3] = scaled[3]
            index += 4
        }
        for tail in index..<upper {
            output[tail] = signedPow43(lines[tail], lookup: lookup) * gain * factor
        }
    }
}

func requantize(
    _ lines: [Int], _ gc: GranuleChannel, _ sf: ScaleFactors, _ rate: Int, _ version: MPEGVersion,
    lineLimit: Int = 576
) -> [Float] {
    var output = Array(repeating: Float.zero, count: 576)
    let gainExponent = gc.globalGain - 210
    let multiplier = scalefactorMultiplier(gc.scalefacScale)
    if !gc.shortBlock || gc.mixedBlockFlag {
        let end = gc.shortBlock ? min(lineLimit, mixedLongLines(rate, version)) : lineLimit
        requantizeLongRange(&output, lines, sf, 0..<end, gc.globalGain, multiplier, longBandStarts(rate, version))
    }
    if gc.shortBlock {
        let short = shortBandStarts(rate, version) + [192]
        let windowGain = gc.subblockGain.map { exp2(Float(gainExponent - 8 * $0) * 0.25) }
        let lookup = pow43Lookup
        for band in (gc.mixedBlockFlag ? 3 : 0)..<13 where 3 * short[band] < lineLimit {
            let width = short[band + 1] - short[band]
            for win in 0..<3 {
                let first = 3 * short[band] + win * width
                let end = min(first + width, lineLimit)
                guard first < end else { break }
                let scale = band < 12 ? sf.short[band][win] : 0
                let factor = windowGain[win] * exp2(-multiplier * Float(scale))
                for index in first..<end {
                    output[index] = signedPow43(lines[index], lookup: lookup) * factor
                }
            }
        }
    }
    return output
}

func reorder(_ lines: [Float], _ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion) -> [Float] {
    guard gc.shortBlock else { return lines }
    let starts = shortBandStarts(rate, version) + [192]
    var output = lines
    for band in (gc.mixedBlockFlag ? 3 : 0)..<13 {
        let width = starts[band + 1] - starts[band]
        let base = 3 * starts[band]
        for window in 0..<3 {
            for k in 0..<width {
                output[base + 3 * k + window] = lines[base + window * width + k]
            }
        }
    }
    return output
}

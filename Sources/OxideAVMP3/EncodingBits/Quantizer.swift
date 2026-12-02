import Foundation

func quantizeLine(_ value: Float, _ step: Float) -> Int {
    guard value != 0, step != 0 else { return 0 }
    let q = max(0, abs(value) / step)
    let root = q.squareRoot()
    let fast = root * root.squareRoot()
    let distance = abs((fast - floor(fast)) - 0.5)
    let power = fast < 1e6 && distance > fast * 1e-6 ? fast : pow(q, 0.75)
    guard power.isFinite else { return 0 }
    let magnitude = min(Int(Int32.max), Int(min(power.rounded(), Float(Int32.max))))
    return value.sign == .minus ? -magnitude : magnitude
}

struct QuantizationBand {
    let range: Range<Int>
    let scale: Float
    let subblockGain: Int

    func step(at gain: Int) -> Float {
        exp2(Float(gain - 210 - 8 * subblockGain) * 0.25) * scale
    }
}

private func quantizationBands(
    _ gc: GranuleChannel, _ sf: ScaleFactors, _ rate: Int,
    _ version: MPEGVersion
) -> [QuantizationBand] {
    let short = gc.windowSwitchingFlag && gc.blockType == .short
    let starts = shortBandStarts(rate, version)
    let longEnd = short ? (gc.mixedBlockFlag ? 3 * starts[3] : 0) : 576
    let mult: Float = gc.scalefacScale ? 1 : 0.5
    var bands: [QuantizationBand] = []
    if longEnd > 0 {
        let long = longBandStarts(rate, version) + [576]
        for band in 0..<22 where long[band] < longEnd {
            let sfValue = band == 21 ? 0 : sf.long[band] + (sf.preflag ? pretab[band] : 0)
            bands.append(
                .init(
                    range: long[band]..<min(longEnd, long[band + 1]),
                    scale: exp2(-mult * Float(sfValue)), subblockGain: 0))
        }
    }
    if short {
        let ends = starts + [192]
        for band in (gc.mixedBlockFlag ? 3 : 0)..<13 {
            let width = ends[band + 1] - starts[band]
            for window in 0..<3 {
                let start = starts[band] * 3 + window * width
                let sfValue = band < 12 ? sf.short[band][window] : 0
                bands.append(
                    .init(
                        range: start..<start + width,
                        scale: exp2(-mult * Float(sfValue)), subblockGain: gc.subblockGain[window]))
            }
        }
    }
    return bands
}

struct SpectralQuantizer {
    let spectrum: [Float]
    let bands: [QuantizationBand]
    init(_ xr: [Float], _ gc: GranuleChannel, _ sf: ScaleFactors, _ rate: Int, _ version: MPEGVersion) {
        spectrum = xr
        bands = quantizationBands(gc, sf, rate, version)
    }
    func lines(at gain: Int) -> [Int] {
        var result = [Int](repeating: 0, count: 576)
        for band in bands {
            let step = band.step(at: gain)
            for i in band.range { result[i] = quantizeLine(spectrum[i], step) }
        }
        return result
    }
}

func quantize(_ xr: [Float], _ gc: GranuleChannel, _ sf: ScaleFactors, _ rate: Int, _ version: MPEGVersion)
    -> [Int]
{
    SpectralQuantizer(xr, gc, sf, rate, version).lines(at: gc.globalGain)
}

func maxAbs(_ lines: [Int]) -> Int { lines.reduce(0) { max($0, abs($1)) } }

func coarseBitEstimate(_ lines: [Int]) -> Int {
    lines.reduce(0) { bits, value in
        value == 0 ? bits : bits + 1 + UInt.bitWidth - value.magnitude.leadingZeroBitCount
    }
}

struct SubdivideBands {
    let regionEnds: (Int, Int)
    let region0Count, region1Count: Int
}

func subdivideBands(_ rate: Int, _ version: MPEGVersion, _ pairs: Int) -> SubdivideBands {
    let end = 2 * pairs
    guard end > 0 else { return .init(regionEnds: (0, 0), region0Count: 0, region1Count: 0) }
    let starts = longBandStarts(rate, version)
    let c0 = min(15, max(0, (starts.lastIndex { $0 <= end / 3 } ?? 0) - 1))
    let b0 = c0 + 1
    let c1 = min(7, max(0, (starts.lastIndex { $0 <= end * 3 / 4 } ?? 0) - b0 - 1))
    let b1 = b0 + c1 + 1
    return .init(
        regionEnds: (min(end, starts[b0]), min(end, b1 < starts.count ? starts[b1] : 576)),
        region0Count: c0, region1Count: c1)
}

struct ExactBitCount {
    let split: PartitionSplit
    let regionEnds: (Int, Int)
    let tableSelect: [Int]
    let count1tableB: Bool
    let bits: Int
}

private func subdivide(_ gc: GranuleChannel, _ pairs: Int) -> (Int, Int) {
    if gc.windowSwitchingFlag && gc.blockType == .short { return (2 * (pairs / 2), 2 * pairs) }
    return (2 * (pairs / 3), 2 * (pairs - pairs / 4))
}

private func exactCount(_ lines: [Int], _ regions: (Int, Int), _ split: PartitionSplit) -> ExactBitCount? {
    let end = split.bigPairs * 2
    guard let a = chooseBestTableForRegion(lines, 0, regions.0),
        let b = chooseBestTableForRegion(lines, regions.0, regions.1),
        let c = chooseBestTableForRegion(lines, regions.1, end)
    else { return nil }
    let quads = chooseBestCount1Table(lines, end, end + 4 * split.count1Quads)
    return ExactBitCount(
        split: split, regionEnds: regions, tableSelect: [a.0, b.0, c.0],
        count1tableB: quads.0, bits: a.1 + b.1 + c.1 + quads.1)
}

func exactBitCount(_ lines: [Int], _ gc: GranuleChannel) -> ExactBitCount? {
    let split = partitionSplit(lines)
    return exactCount(lines, subdivide(gc, split.bigPairs), split)
}

func exactBitCountBandAligned(_ lines: [Int], _ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion)
    -> ExactBitCount?
{
    let split = partitionSplit(lines)
    let regions =
        gc.windowSwitchingFlag && gc.blockType == .short
        ? subdivide(gc, split.bigPairs)
        : subdivideBands(rate, version, split.bigPairs).regionEnds
    return exactCount(lines, regions, split)
}

struct InnerLoopResult {
    let globalGain: Int
    let lines: [Int]
    let maxAbs: Int
    let satisfied: Bool
}

private func firstGain(limit: Int, quantizer: SpectralQuantizer) -> Int {
    // Every line in a band shares a step, so its largest finite magnitude decides the clamp.
    let peaks = quantizer.bands.map { band in
        quantizer.spectrum[band.range].reduce(Float.zero) { peak, value in
            value.isFinite ? max(peak, abs(value)) : peak
        }
    }
    var low = 0
    var high = 256
    while low < high {
        let mid = (low + high) / 2
        let exceedsLimit = quantizer.bands.indices.contains { index in
            let band = quantizer.bands[index]
            let step = band.step(at: mid)
            let peak = peaks[index]
            if step > 0 && (peak / step).isInfinite {
                // quantizeLine maps overflow to zero. A smaller line may still exceed the limit.
                return quantizer.spectrum[band.range].contains { abs(quantizeLine($0, step)) > limit }
            }
            return quantizeLine(peak, step) > limit
        }
        if exceedsLimit { low = mid + 1 } else { high = mid }
    }
    return low
}

func searchMagnitudeClamp(
    _ xr: [Float], _ gc: GranuleChannel, _ sf: ScaleFactors,
    _ rate: Int, _ version: MPEGVersion
) -> InnerLoopResult {
    let quantizer = SpectralQuantizer(xr, gc, sf, rate, version)
    let gain = firstGain(limit: 8191, quantizer: quantizer)
    let lines = quantizer.lines(at: min(255, gain))
    return .init(globalGain: min(255, gain), lines: lines, maxAbs: maxAbs(lines), satisfied: gain < 256)
}

private func searchBudget(
    _ xr: [Float], _ gc: GranuleChannel, _ sf: ScaleFactors, _ rate: Int,
    _ version: MPEGVersion, _ budget: Int, aligned: Bool
) -> InnerLoopResult {
    let quantizer = SpectralQuantizer(xr, gc, sf, rate, version)
    let search = GainSearch(quantizer)
    var lowest = 0
    var upper = 255
    while lowest < upper {
        let mid = (lowest + upper) / 2
        if search.bitFloor(at: mid) > budget {
            lowest = mid + 1
        } else {
            upper = mid
        }
    }
    // Magnitudes are monotone, while the exact Huffman cost can increase across a
    // codebook switch. Visit each codable gain in order to find the first fit.
    for gain in lowest..<256 where !search.overReach(at: gain, limit: 8206) {
        let lines = search.scaledLines(at: gain) ?? quantizer.lines(at: gain)
        let count = aligned ? exactBitCountBandAligned(lines, gc, rate, version) : exactBitCount(lines, gc)
        if let count, count.bits <= budget {
            return .init(globalGain: gain, lines: lines, maxAbs: maxAbs(lines), satisfied: true)
        }
    }
    let lines = quantizer.lines(at: 255)
    return .init(globalGain: 255, lines: lines, maxAbs: maxAbs(lines), satisfied: false)
}

func searchBitBudget(
    _ xr: [Float], _ gc: GranuleChannel, _ sf: ScaleFactors, _ rate: Int,
    _ version: MPEGVersion, _ budget: Int
) -> InnerLoopResult {
    searchBudget(xr, gc, sf, rate, version, budget, aligned: false)
}

func searchBitBudgetBandAligned(
    _ xr: [Float], _ gc: GranuleChannel, _ sf: ScaleFactors, _ rate: Int,
    _ version: MPEGVersion, _ budget: Int
) -> InnerLoopResult {
    searchBudget(xr, gc, sf, rate, version, budget, aligned: true)
}

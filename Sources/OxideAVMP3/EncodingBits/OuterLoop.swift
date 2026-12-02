import Foundation

struct OuterLoopStats: Equatable {
    var iterations = 1
    var bandsAmplified = 0
    var converged = false
}

struct OuterLoopResult {
    var scalefactors: ScaleFactors
    var globalGain: Int
    var lines: [Int]
    var scalefacScale: Bool
    var subblockGain: [Int]
    var stats: OuterLoopStats
    var preflag: Bool { scalefactors.preflag }
}

func scalefacLongUpperLimit(_ band: Int) -> Int { band <= 10 ? 15 : 7 }
func scalefacShortUpperLimit(_ band: Int) -> Int { band <= 5 ? 15 : 7 }

/// Index a distortion threshold by long band or by short band and window.
private struct DistortionBand {
    let band: Int
    let window: Int?
    let range: Range<Int>
    let threshold: Double
    var cap: Int { window == nil ? scalefacLongUpperLimit(band) : scalefacShortUpperLimit(band) }

    func value(_ sf: ScaleFactors) -> Int {
        if let window { return sf.short[band][window] }
        return sf.long[band]
    }

    func set(_ sf: inout ScaleFactors, _ value: Int) {
        if let window { sf.short[band][window] = value } else { sf.long[band] = value }
    }

    func distortion(_ xr: [Float], _ decoded: [Float], _ sf: ScaleFactors, _ scale: Bool) -> Double {
        guard !range.isEmpty else { return 0 }
        var sum = 0.0
        for i in range {
            let difference = Double(abs(xr[i])) - Double(abs(decoded[i]))
            sum += difference * difference
        }
        let pre = window == nil && sf.preflag ? pretab[band] : 0
        return sum / Double(range.count) * exp2(Double((scale ? 2 : 1) * (value(sf) + pre)))
    }
}

private func distortionBands(
    _ rate: Int, _ version: MPEGVersion, _ long: [Double], _ short: [[Double]],
    mixed: Bool
) -> [DistortionBand] {
    var cells: [DistortionBand] = []
    let ls = longBandStarts(rate, version)
    let ss = shortBandStarts(rate, version)
    for b in 0..<min(long.count, mixed ? 8 : 21) {
        cells.append(.init(band: b, window: nil, range: ls[b]..<ls[b + 1], threshold: long[b]))
    }
    for b in short.indices where !mixed || b >= 3 {
        let width = ss[b + 1] - ss[b]
        for w in 0..<3 {
            let base = ss[b] * 3 + width * w
            cells.append(.init(band: b, window: w, range: base..<base + width, threshold: short[b][w]))
        }
    }
    return cells
}

private func outerSearch(
    _ xr: [Float], _ template: GranuleChannel, _ rate: Int, _ version: MPEGVersion,
    _ budget: Int, _ long: [Double], _ short: [[Double]], _ maxIterations: Int
) -> OuterLoopResult {
    var gc = template
    gc.scalefacCompress = 15
    gc.scalefacScale = false
    gc.preflag = false
    if !short.isEmpty { gc.subblockGain = [0, 0, 0] }
    let mixed = !long.isEmpty && !short.isEmpty
    let cells = distortionBands(rate, version, long, short, mixed: mixed)
    var amplified = [Bool](repeating: false, count: cells.count)
    var sf = ScaleFactors()
    var stats = OuterLoopStats()
    var previous: OuterLoopResult?
    var decidedPreflag = false
    while true {
        let fitting = searchBitBudgetBandAligned(xr, gc, sf, rate, version, budget)
        let clamp = searchMagnitudeClamp(xr, gc, sf, rate, version)
        let solution = clamp.globalGain > fitting.globalGain ? clamp : fitting
        gc.globalGain = solution.globalGain
        gc.preflag = sf.preflag
        let decoded = requantize(solution.lines, gc, sf, rate, version)
        let over = cells.map { $0.distortion(xr, decoded, sf, gc.scalefacScale) > $0.threshold }
        var current = OuterLoopResult(
            scalefactors: sf, globalGain: gc.globalGain, lines: solution.lines,
            scalefacScale: gc.scalefacScale, subblockGain: gc.subblockGain, stats: stats)
        if previous == nil { previous = current }
        if !short.isEmpty && !clamp.satisfied {
            var bumped = false
            let windowCells = distortionBands(rate, version, [], short, mixed: false)
            for w in 0..<3 where gc.subblockGain[w] < 7 {
                if windowCells.contains(where: { cell in
                    cell.window == w && cell.range.contains(where: { abs(solution.lines[$0]) > 8191 })
                }) {
                    gc.subblockGain[w] += 1
                    bumped = true
                }
            }
            if bumped {
                stats.iterations += 1
                if stats.iterations >= maxIterations {
                    current.subblockGain = gc.subblockGain
                    current.stats = stats
                    return current
                }
                continue
            }
        }
        if short.isEmpty && !decidedPreflag {
            decidedPreflag = true
            if over[17...20].allSatisfy({ $0 }) {
                sf.preflag = true
                stats.iterations += 1
                continue
            }
        }
        if !over.contains(true) {
            current.stats.converged = true
            return current
        }
        let capped = cells.indices.contains { over[$0] && cells[$0].value(sf) >= cells[$0].cap }
        if capped && !gc.scalefacScale {
            gc.scalefacScale = true
            for cell in cells { cell.set(&sf, (cell.value(sf) + 1) / 2) }
            amplified = [Bool](repeating: false, count: cells.count)
            stats.iterations += 1
            continue
        }
        if capped || !amplified.contains(false) || stats.iterations >= maxIterations {
            var result = previous ?? current
            result.stats = stats
            return result
        }
        previous = current
        for i in cells.indices where over[i] {
            cells[i].set(&sf, cells[i].value(sf) + 1)
            if !amplified[i] {
                amplified[i] = true
                stats.bandsAmplified += 1
            }
        }
        stats.iterations += 1
    }
}

func bandDistortionLong(
    _ xr: [Float], _ back: [Float], _ sf: ScaleFactors, _ scale: Bool,
    _ rate: Int, _ version: MPEGVersion
) -> [Double] {
    distortionBands(rate, version, [Double](repeating: 0, count: 21), [], mixed: false)
        .map { $0.distortion(xr, back, sf, scale) }
}

private func shortThresholds(_ value: Double) -> [[Double]] {
    Array(repeating: Array(repeating: value, count: 3), count: 12)
}

func bandDistortionShort(
    _ xr: [Float], _ back: [Float], _ sf: ScaleFactors, _ scale: Bool,
    _ rate: Int, _ version: MPEGVersion
) -> [[Double]] {
    var result = shortThresholds(0)
    for cell in distortionBands(rate, version, [], result, mixed: false) {
        result[cell.band][cell.window!] = cell.distortion(xr, back, sf, scale)
    }
    return result
}

func bandDistortionMixedLong(
    _ xr: [Float], _ back: [Float], _ sf: ScaleFactors, _ scale: Bool,
    _ rate: Int, _ version: MPEGVersion
) -> [Double] {
    var result = [Double](repeating: 0, count: 21)
    var sf = sf
    sf.preflag = false
    for cell in distortionBands(rate, version, result, [], mixed: true) {
        result[cell.band] = cell.distortion(xr, back, sf, scale)
    }
    return result
}

func bandDistortionMixedShort(
    _ xr: [Float], _ back: [Float], _ sf: ScaleFactors, _ scale: Bool,
    _ rate: Int, _ version: MPEGVersion
) -> [[Double]] {
    var result = shortThresholds(0)
    for cell in distortionBands(rate, version, [], result, mixed: true) {
        result[cell.band][cell.window!] = cell.distortion(xr, back, sf, scale)
    }
    return result
}

func outerLoopSearchLongPerBand(
    _ xr: [Float], _ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion,
    _ budget: Int, _ thresholds: [Double], _ iterations: Int
) -> OuterLoopResult {
    outerSearch(xr, gc, rate, version, budget, thresholds, [], iterations)
}
func outerLoopSearchLong(
    _ xr: [Float], _ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion,
    _ budget: Int, _ threshold: Double, _ iterations: Int
) -> OuterLoopResult {
    outerLoopSearchLongPerBand(xr, gc, rate, version, budget, Array(repeating: threshold, count: 21), iterations)
}
func outerLoopSearchShortPerBand(
    _ xr: [Float], _ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion,
    _ budget: Int, _ thresholds: [[Double]], _ iterations: Int
) -> OuterLoopResult {
    outerSearch(xr, gc, rate, version, budget, [], thresholds, iterations)
}
func outerLoopSearchShort(
    _ xr: [Float], _ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion,
    _ budget: Int, _ threshold: Double, _ iterations: Int
) -> OuterLoopResult {
    outerLoopSearchShortPerBand(xr, gc, rate, version, budget, shortThresholds(threshold), iterations)
}
func outerLoopSearchMixedPerBand(
    _ xr: [Float], _ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion,
    _ budget: Int, _ long: [Double], _ short: [[Double]], _ iterations: Int
) -> OuterLoopResult {
    outerSearch(xr, gc, rate, version, budget, long, short, iterations)
}
func outerLoopSearchMixed(
    _ xr: [Float], _ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion,
    _ budget: Int, _ threshold: Double, _ iterations: Int
) -> OuterLoopResult {
    outerLoopSearchMixedPerBand(
        xr, gc, rate, version, budget, Array(repeating: threshold, count: 21),
        shortThresholds(threshold), iterations)
}

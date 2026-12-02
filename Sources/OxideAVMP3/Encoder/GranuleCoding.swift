// Per-granule quantization, entropy-table selection and rate control.
extension MP3Encoder {
    func frameLength(kbps: Int) -> Int { (version.isLSF ? 72_000 : 144_000) * kbps / rate }
    var crcBytes: Int { settings.crcEnabled ? 2 : 0 }

    func encodeGranule(_ spectrum: [Float], block: Block, intensity: Intensity?)
        -> (GranuleChannel, ScaleFactors, GranuleChannelData)
    {
        let maximum = settings.vbr?.upperBound ?? settings.bitrateKbps
        let capacity = frameLength(kbps: maximum) + (settings.vbr == nil ? 0 : 1) - 4 - sideBytes - crcBytes
        let budget = min(4095, max(0, capacity * 8 / (granules * channels) - 16))
        let part2 = block.type == .short ? (block.mixed ? 122 : 126) : 74
        var gc = block.side
        var sf = ScaleFactors()
        var gain: Int
        if let threshold = settings.outerLoopThreshold {
            gc.scalefacCompress = 15
            let allowed = max(0, budget - part2)
            let result: OuterLoopResult
            switch (block.type, block.mixed, thresholds) {
            case (.short, true, .some(let t)):
                result = outerLoopSearchMixedPerBand(
                    spectrum, gc, rate, version, allowed, t.mixedLong, t.mixedShort, 64)
            case (.short, true, nil):
                result = outerLoopSearchMixed(spectrum, gc, rate, version, allowed, threshold, 64)
            case (.short, false, .some(let t)):
                result = outerLoopSearchShortPerBand(spectrum, gc, rate, version, allowed, t.short, 64)
            case (.short, false, nil):
                result = outerLoopSearchShort(spectrum, gc, rate, version, allowed, threshold, 64)
            case (_, _, .some(let t)):
                result = outerLoopSearchLongPerBand(spectrum, gc, rate, version, allowed, t.long, 64)
            default:
                result = outerLoopSearchLong(spectrum, gc, rate, version, allowed, threshold, 64)
            }
            sf = result.scalefactors
            gain = result.globalGain
            gc.scalefacScale = result.scalefacScale
            gc.subblockGain = result.subblockGain
        } else {
            gain = searchMagnitudeClamp(spectrum, gc, sf, rate, version).globalGain
            if settings.vbr == nil {
                gain = max(gain, searchBitBudgetBandAligned(spectrum, gc, sf, rate, version, budget).globalGain)
            }
        }
        let coupled = intensity?.active == true
        let explicit = settings.outerLoopThreshold != nil || coupled
        gc.scalefacCompress = coupled && version.isLSF ? 258 : (explicit ? (version.isLSF ? 399 : 15) : 0)
        if version.isLSF && sf.preflag {
            let pretab = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 3, 3, 3, 2]
            if (0..<21).allSatisfy({ sf.long[$0] + pretab[$0] <= ($0 < 11 ? 15 : 7) }) {
                for i in 0..<21 { sf.long[i] += pretab[i] }
            }
            sf.preflag = false
        }
        gc.preflag = sf.preflag
        let long = longBandStarts(rate, version)
        let short = shortBandStarts(rate, version)
        while true {
            gc.globalGain = gain
            let lines = quantize(spectrum, gc, sf, rate, version).map { max(-8191, min(8191, $0)) }
            let split = partitionSplit(lines)
            let end = 2 * split.bigPairs
            gc.bigValues = split.bigPairs
            let r0: Int
            let r1: Int
            if block.type != .long {
                r0 = min(end, block.type == .short ? 3 * short[3] : long[8])
                r1 = end
            } else if end == 0 {
                r0 = 0
                r1 = 0
                gc.region0Count = 0
                gc.region1Count = 0
            } else {
                let last = (1...21).last { long[$0] <= end / 3 } ?? 1
                gc.region0Count = min(15, last - 1)
                let band = gc.region0Count + 1
                let second = ((band + 1)...21).last { long[$0] <= end * 3 / 4 } ?? band + 1
                gc.region1Count = min(7, second - band - 1)
                let finalBand = band + gc.region1Count + 1
                r0 = min(long[band], end)
                r1 = min(finalBand >= long.count ? 576 : long[finalBand], end)
            }
            func best(_ a: Int, _ b: Int) -> Int { chooseBestTableForRegion(lines, a, b)?.0 ?? 23 }
            let shared = block.type == .short && block.mixed
            let t0 = best(0, shared ? r1 : r0)
            let t1 = shared ? t0 : best(r0, r1)
            let t2 = best(r1, end)
            gc.tableSelect = [t0, t1, t2]
            let countEnd = end + split.count1Quads * 4
            let (countB, countBits) = chooseBestCount1Table(lines, end, countEnd)
            gc.count1tableSelect = countB
            var bits = countBits
            for (start, stop, table) in [(0, r0, t0), (r0, r1, t1), (r1, end, t2)] where stop > start {
                bits += regionBitsWithTable(lines, start, stop, table) ?? 100_000
            }
            if bits <= max(0, budget - (explicit ? part2 : 0)) || gain == 255 {
                if coupled, let intensity { writePositions(intensity, block: block, lines: lines, into: &sf) }
                return (gc, sf, .init(lines: lines, bigPairs: split.bigPairs, count1Quads: split.count1Quads))
            }
            gain += 1
        }
    }
}

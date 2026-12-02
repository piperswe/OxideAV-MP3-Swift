import Foundation

func model2SprdngfTmpx(_ i: Double, _ j: Double) -> Double { 1.05 * (j - i) }
func model2SprdngfXDB(_ tmp: Double) -> Double {
    let u = tmp - 0.5
    return 8 * fmin(u*u - 2*u, 0)
}
func model2SprdngfTmpyDB(_ tmp: Double) -> Double {
    let v = tmp + 0.474
    return 15.811389 + 7.5*v - 17.5*sqrt(1 + v*v)
}
func model2Sprdngf(_ i: Double, _ j: Double) -> Double {
    let x = model2SprdngfTmpx(i, j)
    let y = model2SprdngfTmpyDB(x)
    return y < MODEL2_SPRDNGF_TMPY_CUTOFF_DB ? 0 : pow(10, (model2SprdngfXDB(x) + y) / 10)
}

func model2StepEEb(_ r: [Double], _ partitions: [Model2PartitionEntry]) -> [Double]? {
    guard !partitions.isEmpty, partitions.allSatisfy({ $0.wlow >= 1 && $0.whigh >= $0.wlow && $0.whigh <= r.count }) else { return nil }
    return partitions.map { p in r[(p.wlow-1)..<p.whigh].reduce(0) { $0 + $1*$1 } }
}
func model2StepECb(_ r: [Double], _ cw: [Double], _ partitions: [Model2PartitionEntry]) -> [Double]? {
    guard r.count == cw.count, !partitions.isEmpty,
          partitions.allSatisfy({ $0.wlow >= 1 && $0.whigh >= $0.wlow && $0.whigh <= r.count }) else { return nil }
    return partitions.map { p in ((p.wlow-1)..<p.whigh).reduce(0) { $0 + r[$1]*r[$1]*cw[$1] } }
}
func model2StepFSpread(_ values: [Double], _ bval: [Double]) -> [Double]? {
    guard values.count == bval.count else { return nil }
    return bval.map { b in zip(values, bval).reduce(0) { $0 + $1.0 * model2Sprdngf($1.1, b) } }
}
func model2StepFRnorm(_ bval: [Double]) -> [Double] {
    bval.map { b in 1 / bval.reduce(0) { $0 + model2Sprdngf($1, b) } }
}
func model2StepFCb(_ ct: [Double], _ ecb: [Double]) -> [Double]? {
    guard ct.count == ecb.count else { return nil }
    return zip(ct, ecb).map { $1 == 0 ? 0 : $0 / $1 }
}
func model2StepFEn(_ ecb: [Double], _ norm: [Double]) -> [Double]? {
    guard ecb.count == norm.count else { return nil }
    return zip(ecb, norm).map(*)
}
func model2StepHSnrDB(_ tb: Double, _ minval: Double, _ tmn: Double) -> Double { fmax(minval, tb*tmn + (1-tb)*MODEL2_NMT_DB) }
func model2StepHSnr(_ tonality: [Double], _ parts: [Model2PartitionEntry]) -> [Double]? {
    guard tonality.count == parts.count else { return nil }
    return zip(tonality, parts).map { model2StepHSnrDB($0, $1.minvalDB, $1.tmnDB) }
}
func model2StepIBc(_ snr: Double) -> Double { pow(10, -snr/10) }
func model2StepJNb(_ en: [Double], _ bc: [Double]) -> [Double]? { model2StepFEn(en, bc) }
func model2StepKNbLines(_ nb: [Double], _ parts: [Model2PartitionEntry]) -> [Double]? {
    guard let end = parts.last?.whigh, nb.count == parts.count, end >= 0,
          parts.allSatisfy({ $0.wlow >= 1 && $0.wlow <= $0.whigh && $0.whigh <= end }) else { return nil }
    var out = Array(repeating: 0.0, count: end)
    for (noise, part) in zip(nb, parts) {
        let lineNoise = noise / Double(part.whigh - part.wlow + 1)
        for line in (part.wlow - 1)..<part.whigh { out[line] = lineNoise }
    }
    return out
}
func model2AbsthrEnergy(_ db: Double, _ halfLSB: Double) -> Double { pow(10, (db + halfLSB)/10) }
func model2StepLThr(_ noise: Double, _ quiet: Double) -> Double { fmax(noise, quiet) }

func model2StepLThrLines(_ nb: [Double], _ absolute: [Double]) -> [Double]? {
    guard nb.count == absolute.count else { return nil }
    return zip(nb, absolute).map(model2StepLThr)
}
func model2StepNEpart(_ r: [Double], _ span: CoderPartitionD5Span) -> Double? {
    guard span.omegaLow >= 1, span.omegaHigh >= span.omegaLow, span.omegaHigh <= r.count else { return nil }
    return r[(span.omegaLow-1)..<span.omegaHigh].reduce(0) { $0 + $1*$1 }
}
func model2StepNNpart(_ thr: [Double], _ span: CoderPartitionD5Span) -> Double? {
    guard span.omegaLow >= 1, span.omegaHigh >= span.omegaLow, span.omegaHigh <= thr.count else { return nil }
    let lines = thr[(span.omegaLow-1)..<span.omegaHigh]
    if span.width == 1 { return lines.reduce(0, +) }
    guard let minimum = lines.filter({ $0 > 0 }).min(), minimum.isFinite else { return 0 }
    return minimum * Double(lines.count)
}
func model2StepNSmrDB(_ energy: Double, _ noise: Double) -> Double { 10*log10(energy/noise) }
func model2StepNSmr(_ r: [Double], _ thresholds: [Double]) -> [Double]? {
    var out = [Double]()
    for span in coderPartitionD5Spans() {
        guard let energy = model2StepNEpart(r, span), let noise = model2StepNNpart(thresholds, span) else { return nil }
        out.append(model2StepNSmrDB(energy, noise))
    }
    return out
}

struct Model2State: Equatable {
    private var window = Array(repeating: 0.0, count: 1024)
    private var prev = Model2Polar.zeroed(), prev2 = Model2Polar.zeroed()

    mutating func smr(_ samples: [Double], _ rate: AnnexDSamplingRate, _ halfLSB: Double, _ through: Int?) -> [Double]? {
        let parts = rate.partitions
        let bval = rate.partitionBarkValues
        guard let win = model2Reconstruct(window: window, samples: samples, length: 1024),
              let polar = Model2Polar.spectrum(win, length: 1024),
              let prediction = Model2Polar.predict(prev, prev2),
              let cw = polar.unpredictability(predicted: prediction, through: through),
              let eb = model2StepEEb(polar.r, parts), let cbRaw = model2StepECb(polar.r, cw, parts),
              let ecb = model2StepFSpread(eb, bval), let ct = model2StepFSpread(cbRaw, bval),
              let cb = model2StepFCb(ct, ecb), let en = model2StepFEn(ecb, model2StepFRnorm(bval)),
              let snr = model2StepHSnr(cb.map(Layer3Masking.tonality), parts),
              let nb = model2StepJNb(en, snr.map(model2StepIBc)), let lines = model2StepKNbLines(nb, parts) else { return nil }
        let absolute = lines.indices.map { i in
            rate.absoluteThreshold(for: i + 1)
                .map { model2AbsthrEnergy($0, halfLSB) } ?? 0
        }
        guard let thr = model2StepLThrLines(lines, absolute), let smr = model2StepNSmr(polar.r, thr) else { return nil }
        window = win
        prev2 = prev
        prev = polar
        return smr
    }
}

import Foundation

enum MaskerKind: Equatable { case tonal, nonTonal }
struct Masker: Equatable {
    let kind: MaskerKind
    let zBark, splDB: Double
}

func maskingIndexTonal(_ bark: Double) -> Double { -1.525 - 0.275 * bark - 4.5 }
func maskingIndexNonTonal(_ bark: Double) -> Double { -1.525 - 0.175 * bark - 0.5 }

func maskingFunctionVf(_ dz: Double, _ spl: Double) -> Double? {
    guard (MASKING_FUNCTION_DZ_LO..<MASKING_FUNCTION_DZ_HI).contains(dz) else { return nil }
    if dz < -1 { return 17 * (dz + 1) - (0.4 * spl + 6) }
    if dz < 0 { return (0.4 * spl + 6) * dz }
    if dz < 1 { return -17 * dz }
    return -(dz - 1) * (17 - 0.15 * spl) - 17
}

func individualMaskingThresholdDB(_ masker: Masker, _ bark: Double) -> Double? {
    guard let vf = maskingFunctionVf(bark - masker.zBark, masker.splDB) else { return nil }
    let av = masker.kind == .tonal ? maskingIndexTonal(masker.zBark) : maskingIndexNonTonal(masker.zBark)
    return masker.splDB + av + vf
}

func globalMaskingThresholdDB(_ maskers: [Masker], _ bark: Double, _ quiet: Double) -> Double {
    let sum = maskers.reduce(pow(10, quiet / 10)) { sum, masker in
        sum + (individualMaskingThresholdDB(masker, bark).map { pow(10, $0 / 10) } ?? 0)
    }
    return 10 * log10(sum)
}

func criticalBandBoundaries(_ layer: MPEGLayer, _ rate: AnnexDSamplingRate) -> [CriticalBandBoundary]? {
    switch (layer, rate) {
    case (.layerI, .hz32000): CRITICAL_BANDS_D2A
    case (.layerI, .hz44100): CRITICAL_BANDS_D2B
    case (.layerI, .hz48000): CRITICAL_BANDS_D2C
    case (.layerII, .hz32000): CRITICAL_BANDS_D2D
    case (.layerII, .hz44100): CRITICAL_BANDS_D2E
    case (.layerII, .hz48000): CRITICAL_BANDS_D2F
    case (.layerIII, _): nil
    }
}

func bandOfFftLine(_ boundaries: [CriticalBandBoundary], _ line: Int) -> Int? {
    line > 0 ? boundaries.first { line <= $0.indexFcb }?.no : nil
}

func maskerAtBand(_ bounds: [CriticalBandBoundary], _ number: Int, _ kind: MaskerKind, _ spl: Double) -> Masker? {
    guard bounds.indices.contains(number) else { return nil }
    return Masker(kind: kind, zBark: bounds[number].zBark, splDB: spl)
}

func maskerInStep7WindowOfLine(_ masker: Masker, _ bark: Double) -> Bool {
    let difference = masker.zBark - bark
    return difference > STEP7_NEARBY_MASKER_DZ_LO_FROM_LINE && difference <= STEP7_NEARBY_MASKER_DZ_HI_FROM_LINE
}

func maskerAboveThresholdInQuiet(_ masker: Masker, _ quiet: Double) -> Bool { masker.splDB >= quiet }

func decimateTonalWithinHalfBark(_ maskers: [Masker]) -> [Masker] {
    let indices = maskers.indices.filter { maskers[$0].kind == .tonal }.sorted {
        if maskers[$0].zBark == maskers[$1].zBark { return $0 < $1 }
        return maskers[$0].zBark < maskers[$1].zBark
    }
    var dropped = Set<Int>()
    var start = 0
    while start < indices.count {
        var end = start + 1, best = start
        while end < indices.count && maskers[indices[end]].zBark - maskers[indices[end - 1]].zBark < STEP5_TONAL_DECIMATION_WINDOW_BARK {
            if maskers[indices[end]].splDB > maskers[indices[best]].splDB { best = end }
            end += 1
        }
        for i in start..<end where i != best { dropped.insert(indices[i]) }
        start = end
    }
    return maskers.indices.filter { !dropped.contains($0) }.map { maskers[$0] }
}

func model1HannWindow(_ index: Int, _ n: Int) -> Double? {
    guard n > 0, (0..<n).contains(index) else { return nil }
    return sqrt(8.0 / 3) * 0.5 * (1 - cos(2 * Double.pi * Double(index) / Double(n)))
}

func model1PowerDensitySpectrum(_ samples: [Double]) -> [Double]? {
    let n = samples.count
    guard n == MODEL1_FFT_LEN_LAYER1 || n == MODEL1_FFT_LEN_LAYER2 else { return nil }
    var real = samples.indices.map { model1HannWindow($0, n)! * samples[$0] }
    var imaginary = Array(repeating: 0.0, count: n)
    psychoFFT(real: &real, imaginary: &imaginary)
    let scale = 1 / Double(n)
    return (0...n/2).map { i in
        let re = real[i] * scale, im = imaginary[i] * scale
        return 10 * log10(re * re + im * im)
    }
}

func model1NormalizeTo96dbSpl(_ lines: inout [Double]) -> Double? {
    guard let peak = lines.filter({ !$0.isNaN }).max(), peak.isFinite else { return nil }
    let offset = MODEL1_SPL_REFERENCE_DB - peak
    for i in lines.indices { lines[i] += offset }
    return offset
}

func model1Step2ScfTermDB(_ scf: Double) -> Double { 20 * log10(scf * MODEL1_STEP2_FULL_SCALE) - MODEL1_STEP2_PEAK_RMS_CORRECTION_DB }
func model1Step2LsbDB(_ subband: Double, _ scf: Double) -> Double { fmax(subband, model1Step2ScfTermDB(scf)) }
func model1Step2XsplDB<S: Sequence>(_ lines: S) -> Double where S.Element == Double {
    10 * log10(lines.reduce(0) { $0 + pow(10, $1 / 10) })
}

func model1Step2SubbandMaxLineDB(_ x: [Double], _ n: Int) -> Double? {
    guard x.count == 513, let span = coderPartitionD5Span(n) else { return nil }
    return x[(span.omegaLow-1)..<span.omegaHigh].reduce(-Double.infinity, fmax)
}

func model1Step2SubbandXsplDB(_ x: [Double], _ n: Int) -> Double? {
    guard x.count == 513, let span = coderPartitionD5Span(n) else { return nil }
    return model1Step2XsplDB(x[(span.omegaLow-1)..<span.omegaHigh])
}

func model1Step4TonalCheckOffsets(_ layer: MPEGLayer, _ k: Int) -> [Int]? {
    guard layer != .layerIII, k >= 3 else { return nil }
    switch k {
    case ...62: return [-2, 2]
    case ...126: return [-3, -2, 2, 3]
    case ...(layer == .layerI ? 250 : 254): return Array(-6 ... -2) + Array(2...6)
    case ...500 where layer == .layerII: return Array(-12 ... -2) + Array(2...12)
    default: return nil
    }
}

func model1Step4IsLocalMaximum(_ x: [Double], _ k: Int) -> Bool? {
    guard k > 0, k < x.count - 1 else { return nil }
    return x[k] > x[k - 1] && x[k] >= x[k + 1]
}

func model1Step4IsTonal(_ x: [Double], _ layer: MPEGLayer, _ k: Int) -> Bool? {
    guard let offsets = model1Step4TonalCheckOffsets(layer, k), let width = offsets.last,
          let local = model1Step4IsLocalMaximum(x, k), k >= width, k + width < x.count else { return nil }
    return local && offsets.allSatisfy { x[k] - x[k + $0] >= MODEL1_STEP4_TONAL_DELTA_DB }
}

func model1Step4TonalSplDB(_ x: [Double], _ k: Int) -> Double? {
    guard k > 0, k < x.count - 1 else { return nil }
    return model1Step2XsplDB(x[(k-1)...(k+1)])
}

struct Model1Step4Component: Equatable {
    let k: Int
    let splDB: Double
    let kind: MaskerKind
}

func model1Step4ExtractTonal(_ x: inout [Double], _ layer: MPEGLayer) -> [Model1Step4Component]? {
    guard layer != .layerIII, x.count == (layer == .layerI ? 257 : 513) else { return nil }
    let original = x
    var components = [Model1Step4Component]()
    for k in 3..<(x.count-1) where model1Step4IsTonal(original, layer, k) == true {
        let spl = model1Step4TonalSplDB(original, k)!
        components.append(.init(k: k, splDB: spl, kind: .tonal))
        let radius = model1Step4TonalCheckOffsets(layer, k)!.last!
        for line in (k-radius)...(k+radius) { x[line] = -.infinity }
    }
    return components
}

struct Model1Step4BandSpan: Equatable { let no, kFirst, kLast: Int }

func model1Step4BandLineSpans(_ layer: MPEGLayer, _ rate: AnnexDSamplingRate) -> [Model1Step4BandSpan]? {
    guard let bands = criticalBandBoundaries(layer, rate) else { return nil }
    let length = layer == .layerI ? 512.0 : 1024.0
    var previous = 0
    return bands.map { band in
        let top = Int((band.frequencyHz * length / Double(rate.rawValue)).rounded())
        defer { previous = top }
        return Model1Step4BandSpan(no: band.no, kFirst: previous + 1, kLast: top)
    }
}

func model1Step4NonTonalComponents(_ x: [Double], _ layer: MPEGLayer, _ rate: AnnexDSamplingRate) -> [Model1Step4Component]? {
    guard x.count == (layer == .layerI ? 257 : 513), let spans = model1Step4BandLineSpans(layer, rate) else { return nil }
    return spans.map { span in
        let k = Int(sqrt(Double(span.kFirst * span.kLast)).rounded())
        return .init(k: k, splDB: model1Step2XsplDB(x[span.kFirst...span.kLast]), kind: .nonTonal)
    }
}

func model1Step4Components(_ x: [Double], _ layer: MPEGLayer, _ rate: AnnexDSamplingRate)
    -> ([Model1Step4Component], [Model1Step4Component])? {
    var residue = x
    guard let tonal = model1Step4ExtractTonal(&residue, layer),
          let noise = model1Step4NonTonalComponents(residue, layer, rate) else { return nil }
    return (tonal, noise)
}

func model1ThresholdTable(_ layer: MPEGLayer, _ rate: AnnexDSamplingRate) -> [Model1ThresholdEntry]? {
    switch (layer, rate) {
    case (.layerI, .hz32000): MODEL1_THRESHOLD_D1A
    case (.layerI, .hz44100): MODEL1_THRESHOLD_D1B
    case (.layerI, .hz48000): MODEL1_THRESHOLD_D1C
    case (.layerII, .hz32000): MODEL1_THRESHOLD_D1D
    case (.layerII, .hz44100): MODEL1_THRESHOLD_D1E
    case (.layerII, .hz48000): MODEL1_THRESHOLD_D1F
    case (.layerIII, _): nil
    }
}

func model1D1LineForIndex(_ layer: MPEGLayer, _ rate: AnnexDSamplingRate, _ index: Int) -> Int? {
    guard let table = model1ThresholdTable(layer, rate), index >= 1, index <= table.count else { return nil }
    switch index {
    case ...48: return index
    case ...72: return 2 * index - 48
    case ...96: return 4 * index - 192
    default: return layer == .layerI ? 4 * index - 192 : 8 * index - 576
    }
}

func model1D1IndexForLine(_ layer: MPEGLayer, _ rate: AnnexDSamplingRate, _ k: Int) -> Int? {
    guard let count = model1ThresholdTable(layer, rate)?.count, k >= 1,
          k <= model1D1LineForIndex(layer, rate, count)! else { return nil }
    var low = 1, high = count
    while low < high {
        let mid = (low + high + 1) / 2
        if model1D1LineForIndex(layer, rate, mid)! <= k { low = mid } else { high = mid - 1 }
    }
    if low < count && model1D1LineForIndex(layer, rate, low + 1)! - k < k - model1D1LineForIndex(layer, rate, low)! { low += 1 }
    return low
}

func model1D1EntryForLine(_ layer: MPEGLayer, _ rate: AnnexDSamplingRate, _ k: Int) -> Model1ThresholdEntry? {
    guard let index = model1D1IndexForLine(layer, rate, k) else { return nil }
    return model1ThresholdTable(layer, rate)?[index-1]
}

func model1MaskerFromComponent(_ component: Model1Step4Component, _ layer: MPEGLayer, _ rate: AnnexDSamplingRate) -> Masker? {
    guard let entry = model1D1EntryForLine(layer, rate, component.k) else { return nil }
    return Masker(kind: component.kind, zBark: entry.zBark, splDB: component.splDB)
}

func model1Step5Components(_ tonal: [Model1Step4Component], _ nonTonal: [Model1Step4Component],
                           _ layer: MPEGLayer, _ rate: AnnexDSamplingRate) -> [Masker]? {
    guard model1ThresholdTable(layer, rate) != nil else { return nil }
    let screened = (tonal + nonTonal).compactMap { component -> Masker? in
        guard let entry = model1D1EntryForLine(layer, rate, component.k), component.splDB >= entry.ltqDB else { return nil }
        return Masker(kind: component.kind, zBark: entry.zBark, splDB: component.splDB)
    }
    return decimateTonalWithinHalfBark(screened)
}
